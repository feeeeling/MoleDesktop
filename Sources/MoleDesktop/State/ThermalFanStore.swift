import Foundation
import Observation
import MoleDesktopCore

/// Owns read-only multi-channel thermal telemetry and 4-mode SMC fan control
/// (System Auto / Max Cooling / Manual RPM / Hysteresis Custom Curve) plus optional helper lifecycle.
@Observable
@MainActor
final class ThermalFanStore {
    private static let curveRuleDefaultsKey = "mole.v2.fanCurveRule"

    var snapshot: ThermalAndFanSnapshot = .empty
    var mode: FanControlMode = .systemAuto
    var curveRule: FanCurveRule {
        didSet {
            if let data = try? JSONEncoder().encode(curveRule) {
                defaults.set(data, forKey: Self.curveRuleDefaultsKey)
            }
            if case .customCurve = mode {
                mode = .customCurve(curveRule)
            }
        }
    }

    /// Explicit opt-in required before 0 RPM fan stop is allowed; defaults strictly to `false`.
    var allowFanStop: Bool = false
    var helperStatus: SMCHelperStatus = .notInstalled
    var isRefreshing: Bool = false
    var isApplyingControl: Bool = false
    var isManagingHelper: Bool = false
    var lastError: String? = nil
    var lastStatusMessage: String? = nil

    @ObservationIgnored private let service: ThermalAndFanService
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let languageProvider: @MainActor () -> ResolvedLanguage
    @ObservationIgnored private var lastAppliedCurvePercent: Double? = nil
    @ObservationIgnored private var lastAppliedCurveTempC: Double? = nil

    init(
        service: ThermalAndFanService = ThermalAndFanService(),
        defaults: UserDefaults = .standard,
        languageProvider: @escaping @MainActor () -> ResolvedLanguage = { .en }
    ) {
        self.service = service
        self.defaults = defaults
        self.languageProvider = languageProvider
        if let data = defaults.data(forKey: Self.curveRuleDefaultsKey),
           let decoded = try? JSONDecoder().decode(FanCurveRule.self, from: data)
        {
            self.curveRule = decoded
        } else {
            self.curveRule = .balancedDefault
        }
        self.helperStatus = service.helperManager.helperStatus()
    }

    // MARK: - Read-Only Hardware Refresh (Zero Privileges)

    func refreshNow() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        let svc = service
        let sampled = await Task.detached(priority: .utility) {
            svc.sampleReadOnly()
        }.value
        snapshot = sampled
        isRefreshing = false

        await evaluateCustomCurveIfNeeded()
    }

    func refreshHelperStatus() {
        helperStatus = service.helperManager.helperStatus()
    }

    // MARK: - 4-Mode Fan Control Actions

    func setSystemAuto() async {
        lastError = nil
        lastAppliedCurvePercent = nil
        lastAppliedCurveTempC = nil
        let previousMode = mode

        // On fanless Macs or already-auto when never overridden, switch cleanly without touching SMC
        guard snapshot.capability.supportsControl else {
            mode = .systemAuto
            return
        }
        if previousMode.isAutomatic && !snapshot.fans.contains(where: \.isManualMode) {
            mode = .systemAuto
            return
        }

        isApplyingControl = true
        defer { isApplyingControl = false }
        do {
            try await service.restoreSystemAuto()
            mode = .systemAuto
            lastStatusMessage = languageProvider() == .zhHans ? "已恢复系统自动温控" : "Restored System Auto fan control"
            await refreshNow()
        } catch {
            handleControlError(error)
        }
    }

    func setMaxSpeed() async {
        lastError = nil
        guard snapshot.capability.supportsControl, !snapshot.fans.isEmpty else {
            lastError = snapshot.capability.localizedDescription(languageProvider())
            return
        }

        isApplyingControl = true
        defer { isApplyingControl = false }
        do {
            try await service.applyMaxSpeed(currentFans: snapshot.fans)
            mode = .maxSpeed
            lastAppliedCurvePercent = nil
            lastAppliedCurveTempC = nil
            lastStatusMessage = languageProvider() == .zhHans ? "已开启最大强冷模式" : "Max Cooling engaged"
            await refreshNow()
        } catch {
            handleControlError(error)
        }
    }

    func setManual(targetsRPM: [Int: Double], synchronized: Bool = true) async {
        lastError = nil
        guard snapshot.capability.supportsControl, !snapshot.fans.isEmpty else {
            lastError = snapshot.capability.localizedDescription(languageProvider())
            return
        }

        var clampedMap: [Int: Double] = [:]
        for fan in snapshot.fans {
            let requested = targetsRPM[fan.index] ?? fan.targetRPM
            clampedMap[fan.index] = SMCKeySecurityPolicy.clampTargetRPM(
                requested,
                minRPM: fan.minRPM,
                maxRPM: fan.maxRPM,
                allowFanStop: allowFanStop
            )
        }

        isApplyingControl = true
        defer { isApplyingControl = false }
        do {
            try await service.applyManualTargets(
                targetsRPM: clampedMap,
                currentFans: snapshot.fans,
                allowFanStop: allowFanStop
            )
            mode = .manual(targetsRPM: clampedMap, synchronized: synchronized)
            lastAppliedCurvePercent = nil
            lastAppliedCurveTempC = nil
            lastStatusMessage = languageProvider() == .zhHans ? "已应用手动转速设定" : "Applied manual fan RPM"
            await refreshNow()
        } catch {
            handleControlError(error)
        }
    }

    func setManualPercent(_ percent: Double, fanIndex: Int? = nil, synchronized: Bool = true) async {
        let clampedPct = min(100.0, max(0.0, percent))
        var targets: [Int: Double] = [:]
        if case .manual(let existing, _) = mode {
            targets = existing
        }
        for fan in snapshot.fans {
            if synchronized || fanIndex == nil || fanIndex == fan.index {
                let rawRPM = fan.minRPM + (max(0, fan.maxRPM - fan.minRPM) * (clampedPct / 100.0))
                targets[fan.index] = SMCKeySecurityPolicy.clampTargetRPM(
                    rawRPM,
                    minRPM: fan.minRPM,
                    maxRPM: fan.maxRPM,
                    allowFanStop: allowFanStop
                )
            }
        }
        await setManual(targetsRPM: targets, synchronized: synchronized)
    }

    func setCustomCurve(_ rule: FanCurveRule) async {
        lastError = nil
        curveRule = rule
        guard snapshot.capability.supportsControl, !snapshot.fans.isEmpty else {
            lastError = snapshot.capability.localizedDescription(languageProvider())
            return
        }

        mode = .customCurve(rule)
        lastAppliedCurvePercent = nil
        lastAppliedCurveTempC = nil
        await evaluateCustomCurveIfNeeded(forceApply: true)
    }

    /// Evaluates the active custom temperature curve with hysteresis anti-oscillation.
    /// Never writes on fanless or read-only Macs.
    func evaluateCustomCurveIfNeeded(forceApply: Bool = false) async {
        guard case .customCurve(let rule) = mode else { return }
        guard snapshot.capability.supportsControl, !snapshot.fans.isEmpty else { return }
        guard !isApplyingControl else { return }
        guard let tempC = snapshot.temperatureForCurveSensor(rule.sensorID) else { return }

        let decision = rule.evaluateWithHysteresis(
            currentTempC: tempC,
            previousTargetPercent: forceApply ? nil : lastAppliedCurvePercent,
            previousAppliedTempC: forceApply ? nil : lastAppliedCurveTempC
        )
        guard forceApply || decision.shouldApply else { return }

        var targets: [Int: Double] = [:]
        for fan in snapshot.fans {
            targets[fan.index] = rule.rpm(
                forPercent: decision.targetPercent,
                minRPM: fan.minRPM,
                maxRPM: fan.maxRPM,
                allowFanStop: allowFanStop
            )
        }

        isApplyingControl = true
        defer { isApplyingControl = false }
        do {
            try await service.applyManualTargets(
                targetsRPM: targets,
                currentFans: snapshot.fans,
                allowFanStop: allowFanStop
            )
            lastAppliedCurvePercent = decision.targetPercent
            lastAppliedCurveTempC = tempC
        } catch {
            // If user cancelled auth on initial curve activation, drop back to systemAuto cleanly
            if let secErr = error as? SMCWriteSecurityError, secErr == .authorizationCancelled {
                mode = .systemAuto
            }
            handleControlError(error)
        }
    }

    // MARK: - Optional Local SMC Fan Helper Lifecycle

    func installHelper() async {
        guard !isManagingHelper else { return }
        isManagingHelper = true
        lastError = nil
        defer { isManagingHelper = false }

        do {
            try await service.helperManager.installHelper()
            refreshHelperStatus()
            lastStatusMessage = languageProvider() == .zhHans
                ? "已安装本地 SMC 控速助手，后续调速无需重复输入密码。"
                : "Installed local SMC fan helper for passwordless fan control."
        } catch {
            handleControlError(error)
        }
    }

    func uninstallHelper() async {
        guard !isManagingHelper else { return }
        isManagingHelper = true
        lastError = nil
        defer { isManagingHelper = false }

        if !mode.isAutomatic {
            await setSystemAuto()
        }
        do {
            try await service.helperManager.uninstallHelper()
            refreshHelperStatus()
            lastStatusMessage = languageProvider() == .zhHans
                ? "已彻底卸载本地 SMC 控速助手并清理授权配置。"
                : "Uninstalled local SMC fan helper cleanly."
        } catch {
            handleControlError(error)
        }
    }

    // MARK: - Termination Safety Guarantee

    func restoreSystemAutoOnTerminate() {
        guard snapshot.capability.supportsControl else { return }
        guard !mode.isAutomatic || snapshot.fans.contains(where: \.isManualMode) else { return }
        service.restoreSystemAutoSynchronouslyOnTerminate()
        mode = .systemAuto
    }

    private func handleControlError(_ error: Error) {
        let lang = languageProvider()
        if let secErr = error as? SMCWriteSecurityError {
            switch secErr {
            case .authorizationCancelled:
                lastError = lang == .zhHans ? "已取消管理员授权，风扇保持当前模式。" : "Administrator authorization cancelled."
            case .fanlessDeviceBlocked:
                lastError = lang == .zhHans ? "当前 Mac 无可控风扇，不支持调速。" : "This Mac has no controllable fans."
            default:
                lastError = secErr.localizedDescription
            }
        } else {
            lastError = error.localizedDescription
        }
    }
}
