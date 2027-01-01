import AppKit
import Foundation
import Observation
import MoleDesktopCore

/// Three-segment tabs for the Liquid Glass Audio Control Center detail drawer.
enum HUDAudioDetailTab: String, CaseIterable, Identifiable, Sendable {
    case output
    case apps
    case input

    var id: String { rawValue }

    func title(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .output: return lang == .zhHans ? "输出设备" : "Output"
        case .apps: return lang == .zhHans ? "应用音量" : "App Mixer"
        case .input: return lang == .zhHans ? "输入" : "Input"
        }
    }

    var systemImage: String {
        switch self {
        case .output: return "speaker.wave.2.fill"
        case .apps: return "slider.vertical.3"
        case .input: return "mic.fill"
        }
    }
}

/// Coordinates Driverless CoreAudio Multi-Output (`MultiOutputAudioService`) and
/// Opt-In macOS Process Tap per-app volume/routing + ms anti-echo delay alignment
/// (`ProcessAudioRoutingService`), persisted via `HUDPreferencesStore.audioRouting`.
@Observable
@MainActor
final class AudioRoutingStore {
    var multiOutputState: MultiOutputSessionState = .inactive
    var activeAudioApps: [ActiveAudioAppInfo] = []
    var tapPermissionState: AudioTapPermissionState = .notRequested
    var selectedDetailTab: HUDAudioDetailTab = .output
    var isDelayAlignmentExpanded: Bool = false
    var activeTapCount: Int = 0
    var statusNotice: String? = nil

    @ObservationIgnored private let preferences: HUDPreferencesStore
    @ObservationIgnored private let audioControl: AudioControlService
    @ObservationIgnored private let multiOutputService: MultiOutputAudioService
    @ObservationIgnored private let processRoutingService: ProcessAudioRoutingService
    @ObservationIgnored private let onAudioHardwareChanged: @MainActor () -> Void
    @ObservationIgnored private let liveServicesEnabled: Bool
    @ObservationIgnored private var activeAppRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var appDidBecomeActiveObserver: NSObjectProtocol?

    init(
        preferences: HUDPreferencesStore,
        audioControl: AudioControlService,
        multiOutputService: MultiOutputAudioService? = nil,
        processRoutingService: ProcessAudioRoutingService? = nil,
        onAudioHardwareChanged: @escaping @MainActor () -> Void = {},
        startLiveServices: Bool = true
    ) {
        self.preferences = preferences
        self.audioControl = audioControl
        self.multiOutputService = multiOutputService ?? MultiOutputAudioService(audioControl: audioControl)
        self.processRoutingService = processRoutingService ?? ProcessAudioRoutingService(audioControl: audioControl)
        self.onAudioHardwareChanged = onAudioHardwareChanged
        self.liveServicesEnabled = startLiveServices
        self.tapPermissionState = self.processRoutingService.currentPermissionState()

        if startLiveServices {
            // Safe startup: clean up any leftover orphan Mole Multi-Output aggregate from abnormal exit.
            // NEVER creates a Process Tap on cold launch (strict zero-disturbance opt-in).
            _ = self.multiOutputService.cleanupOrphanedAggregateIfNeeded()

            self.multiOutputService.startObserving { [weak self] newState in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.multiOutputState = newState
                    self.onAudioHardwareChanged()
                    if self.preferences.audioRouting.enhancedAudioEngineEnabled {
                        self.reconcileProcessTaps()
                    }
                }
            }

            self.appDidBecomeActiveObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.refreshPermissionStateOnForeground()
                }
            }
        }
    }

    deinit {
        activeAppRefreshTask?.cancel()
        if let observer = appDidBecomeActiveObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - Computed Projections

    var routingPreferences: AudioRoutingPreferences {
        preferences.audioRouting
    }

    var isMultiOutputActive: Bool {
        multiOutputState.isActive && multiOutputState.memberUIDs.count >= 2
    }

    var isEnhancedEngineEnabled: Bool {
        preferences.audioRouting.enhancedAudioEngineEnabled
    }

    var activeCustomAppRuleCount: Int {
        preferences.audioRouting.activeCustomRuleCount
    }

    var savedPerAppRulesSorted: [PerAppAudioRule] {
        preferences.audioRouting.perAppRulesByBundleID.values
            .filter(\.hasCustomEffect)
            .sorted { lhs, rhs in
                let lName = lhs.displayName.isEmpty ? lhs.bundleID : lhs.displayName
                let rName = rhs.displayName.isEmpty ? rhs.bundleID : rhs.displayName
                return lName.localizedCaseInsensitiveCompare(rName) == .orderedAscending
            }
    }

    func isMemberSelected(_ uid: String) -> Bool {
        if isMultiOutputActive {
            return multiOutputState.memberUIDs.contains(uid)
        }
        return preferences.audioRouting.multiOutputDeviceUIDs.contains(uid)
    }

    func delayMs(for uid: String) -> Int {
        preferences.audioRouting.delayMs(for: uid)
    }

    func rule(for app: ActiveAudioAppInfo) -> PerAppAudioRule {
        preferences.audioRouting.perAppRulesByBundleID[app.bundleID]
            ?? PerAppAudioRule(bundleID: app.bundleID, displayName: app.displayName)
    }

    // MARK: - Refresh & Periodic Live Enumeration (Read-Only HAL Query, Zero TCC)

    func refreshActiveAudioApps(reconcileIfEnabled: Bool = true) {
        guard liveServicesEnabled else { return }
        let procSvc = processRoutingService
        let multiSvc = multiOutputService

        Task { @MainActor [weak self] in
            let (apps, syncedMulti) = await Task.detached(priority: .utility) {
                let discovered = procSvc.enumerateActiveAudioApps(includeIdleRegisteredClients: false)
                let multi = multiSvc.syncFromHardware()
                return (discovered, multi)
            }.value

            guard let self else { return }
            self.activeAudioApps = apps
            if syncedMulti.isActive {
                self.multiOutputState = syncedMulti
            }
            if reconcileIfEnabled && self.preferences.audioRouting.enhancedAudioEngineEnabled {
                self.reconcileProcessTaps()
            }
        }
    }

    func startDetailAutoRefresh() {
        guard liveServicesEnabled else { return }
        activeAppRefreshTask?.cancel()
        refreshActiveAudioApps(reconcileIfEnabled: true)
        activeAppRefreshTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard !Task.isCancelled, let self else { break }
                self.refreshActiveAudioApps(reconcileIfEnabled: true)
            }
        }
    }

    func stopDetailAutoRefresh() {
        activeAppRefreshTask?.cancel()
        activeAppRefreshTask = nil
    }

    // MARK: - Multi-Output Controls (Driverless, Zero Permissions)

    func setMultiOutputEnabled(_ enabled: Bool, availableDevices: [AudioDeviceInfo]) {
        let physical = availableDevices.filter { !$0.isMoleManagedAggregate && $0.isOutput }
        var prefs = preferences.audioRouting

        if !enabled {
            prefs.multiOutputEnabled = false
            preferences.audioRouting = prefs
            if liveServicesEnabled {
                multiOutputState = multiOutputService.deactivate()
                onAudioHardwareChanged()
                reconcileProcessTaps()
            } else {
                multiOutputState = .inactive
            }
            return
        }

        let validUIDs = Set(physical.map(\.uid))
        var targetUIDs = prefs.multiOutputDeviceUIDs.filter { validUIDs.contains($0) }
        if targetUIDs.count < 2 {
            // Seed with current default physical output + next available physical output
            if let defUID = physical.first(where: \.isDefaultOutput)?.uid, !targetUIDs.contains(defUID) {
                targetUIDs.insert(defUID, at: 0)
            }
            for dev in physical where targetUIDs.count < 2 && !targetUIDs.contains(dev.uid) {
                targetUIDs.append(dev.uid)
            }
        }

        prefs.multiOutputDeviceUIDs = targetUIDs
        prefs.multiOutputEnabled = targetUIDs.count >= 2
        preferences.audioRouting = prefs

        guard targetUIDs.count >= 2 else {
            statusNotice = nil
            return
        }

        if liveServicesEnabled {
            multiOutputState = multiOutputService.activate(memberUIDs: targetUIDs)
            onAudioHardwareChanged()
            reconcileProcessTaps()
        } else {
            multiOutputState = previewMultiOutputState(memberUIDs: targetUIDs, devices: physical)
        }
    }

    func toggleMultiOutputMember(uid: String, availableDevices: [AudioDeviceInfo]) {
        let physical = availableDevices.filter { !$0.isMoleManagedAggregate && $0.isOutput }
        let validUIDs = Set(physical.map(\.uid))
        guard validUIDs.contains(uid) else { return }

        var prefs = preferences.audioRouting
        var selected = (isMultiOutputActive ? multiOutputState.memberUIDs : prefs.multiOutputDeviceUIDs)
            .filter { validUIDs.contains($0) }

        if selected.isEmpty, let currentDefault = physical.first(where: \.isDefaultOutput)?.uid {
            selected.append(currentDefault)
        }

        if let existingIdx = selected.firstIndex(of: uid) {
            selected.remove(at: existingIdx)
        } else {
            selected.append(uid)
        }

        prefs.multiOutputDeviceUIDs = selected
        prefs.multiOutputEnabled = selected.count >= 2
        preferences.audioRouting = prefs

        if selected.count >= 2 {
            if liveServicesEnabled {
                multiOutputState = multiOutputService.activate(memberUIDs: selected)
                onAudioHardwareChanged()
                reconcileProcessTaps()
            } else {
                multiOutputState = previewMultiOutputState(memberUIDs: selected, devices: physical)
            }
        } else {
            let fallbackUID = selected.first
            if liveServicesEnabled {
                multiOutputState = multiOutputService.deactivate(restoreFallbackUID: fallbackUID)
                onAudioHardwareChanged()
                reconcileProcessTaps()
            } else {
                multiOutputState = .inactive
            }
        }
    }

    func setMasterVolume(_ volume: Float) {
        guard isMultiOutputActive else { return }
        if liveServicesEnabled {
            multiOutputState = multiOutputService.setMasterVolume(volume)
            onAudioHardwareChanged()
            syncDelayStreamsGainAndMute()
        } else {
            let clamped = min(1, max(0, volume))
            multiOutputState = MultiOutputSessionState(
                isActive: true,
                aggregateDeviceID: multiOutputState.aggregateDeviceID,
                memberUIDs: multiOutputState.memberUIDs,
                clockMasterUID: multiOutputState.clockMasterUID,
                masterVolume: clamped,
                isMasterMuted: clamped <= 0.001 ? multiOutputState.isMasterMuted : false,
                deviceVolumesByUID: multiOutputState.deviceVolumesByUID,
                deviceMutesByUID: multiOutputState.deviceMutesByUID
            )
        }
    }

    func toggleMasterMute() {
        guard isMultiOutputActive else { return }
        let targetMuted = !multiOutputState.isMasterMuted
        if liveServicesEnabled {
            multiOutputState = multiOutputService.setMasterMuted(targetMuted)
            onAudioHardwareChanged()
            syncDelayStreamsGainAndMute()
        } else {
            multiOutputState = MultiOutputSessionState(
                isActive: true,
                aggregateDeviceID: multiOutputState.aggregateDeviceID,
                memberUIDs: multiOutputState.memberUIDs,
                clockMasterUID: multiOutputState.clockMasterUID,
                masterVolume: multiOutputState.masterVolume,
                isMasterMuted: targetMuted,
                deviceVolumesByUID: multiOutputState.deviceVolumesByUID,
                deviceMutesByUID: multiOutputState.deviceMutesByUID
            )
        }
    }

    func setDeviceVolume(uid: String, volume: Float) {
        let clamped = min(1, max(0, volume))
        if liveServicesEnabled {
            if isMultiOutputActive && multiOutputState.memberUIDs.contains(uid) {
                multiOutputState = multiOutputService.setDeviceVolume(uid: uid, volume: clamped)
            } else if let devID = audioControl.deviceID(forUID: uid) {
                _ = audioControl.setOutputVolume(clamped, deviceID: devID)
            }
            processRoutingService.updateLiveMultiOutputDelayDSP(deviceUID: uid, delayMs: delayMs(for: uid), gain: clamped)
            onAudioHardwareChanged()
        } else {
            var vols = multiOutputState.deviceVolumesByUID
            vols[uid] = clamped
            multiOutputState = MultiOutputSessionState(
                isActive: multiOutputState.isActive,
                aggregateDeviceID: multiOutputState.aggregateDeviceID,
                memberUIDs: multiOutputState.memberUIDs,
                clockMasterUID: multiOutputState.clockMasterUID,
                masterVolume: vols.values.max() ?? multiOutputState.masterVolume,
                isMasterMuted: multiOutputState.isMasterMuted,
                deviceVolumesByUID: vols,
                deviceMutesByUID: multiOutputState.deviceMutesByUID
            )
        }
    }

    func toggleDeviceMute(uid: String, currentlyMuted: Bool) {
        let targetMuted = !currentlyMuted
        if liveServicesEnabled {
            if isMultiOutputActive && multiOutputState.memberUIDs.contains(uid) {
                multiOutputState = multiOutputService.setDeviceMuted(uid: uid, muted: targetMuted)
            } else if let devID = audioControl.deviceID(forUID: uid) {
                _ = audioControl.setOutputMuted(targetMuted, deviceID: devID)
            }
            processRoutingService.updateLiveMultiOutputDelayDSP(deviceUID: uid, delayMs: delayMs(for: uid), isMuted: targetMuted)
            onAudioHardwareChanged()
        } else {
            var mutes = multiOutputState.deviceMutesByUID
            mutes[uid] = targetMuted
            multiOutputState = MultiOutputSessionState(
                isActive: multiOutputState.isActive,
                aggregateDeviceID: multiOutputState.aggregateDeviceID,
                memberUIDs: multiOutputState.memberUIDs,
                clockMasterUID: multiOutputState.clockMasterUID,
                masterVolume: multiOutputState.masterVolume,
                isMasterMuted: multiOutputState.isMasterMuted,
                deviceVolumesByUID: multiOutputState.deviceVolumesByUID,
                deviceMutesByUID: mutes
            )
        }
    }

    // MARK: - Anti-Echo Millisecond Delay Alignment (0–300 ms)

    func setDeviceDelayMs(uid: String, delayMs: Int) {
        let clamped = AudioRoutingPreferences.clampDelayMs(delayMs)
        var prefs = preferences.audioRouting
        let previousNonZero = prefs.hasAnyNonZeroDelay(for: multiOutputState.memberUIDs)

        if clamped == 0 {
            prefs.deviceDelayMsByUID.removeValue(forKey: uid)
        } else {
            prefs.deviceDelayMsByUID[uid] = clamped
            // Opt-in on demand when user actively dials a non-zero anti-echo offset
            if !prefs.enhancedAudioEngineEnabled {
                prefs.enhancedAudioEngineEnabled = true
            }
        }
        preferences.audioRouting = prefs

        guard liveServicesEnabled else { return }

        let nowNonZero = prefs.hasAnyNonZeroDelay(for: multiOutputState.memberUIDs)
        if previousNonZero && nowNonZero && activeTapCount > 0 {
            // Hot-update delay atomically without rebuilding CoreAudio tap streams
            processRoutingService.updateLiveMultiOutputDelayDSP(deviceUID: uid, delayMs: clamped)
        } else {
            reconcileProcessTaps()
        }
    }

    func nudgeDeviceDelayMs(uid: String, delta: Int) {
        setDeviceDelayMs(uid: uid, delayMs: delayMs(for: uid) + delta)
    }

    func resetAllDelays() {
        var prefs = preferences.audioRouting
        prefs.deviceDelayMsByUID.removeAll()
        preferences.audioRouting = prefs
        if liveServicesEnabled {
            reconcileProcessTaps()
        }
    }

    // MARK: - On-Demand Process Tap Engine & Per-App Controls

    func setEnhancedAudioEngineEnabled(_ enabled: Bool) {
        var prefs = preferences.audioRouting
        prefs.enhancedAudioEngineEnabled = enabled
        preferences.audioRouting = prefs

        guard liveServicesEnabled else {
            tapPermissionState = enabled ? .active : .notRequested
            return
        }

        if !enabled {
            processRoutingService.teardownAllTaps()
            activeTapCount = 0
            tapPermissionState = ProcessAudioRoutingService.isProcessTapSupportedOS ? .notRequested : .unsupportedOS
        } else {
            refreshActiveAudioApps(reconcileIfEnabled: true)
            reconcileProcessTaps()
        }
    }

    func setAppVolume(bundleID: String, displayName: String, volume: Float) {
        let clamped = PerAppAudioRule.clampVolume(volume)
        var prefs = preferences.audioRouting
        var rule = prefs.perAppRulesByBundleID[bundleID] ?? PerAppAudioRule(bundleID: bundleID, displayName: displayName)
        let wasCustom = rule.hasCustomEffect
        rule.displayName = displayName.isEmpty ? rule.displayName : displayName
        rule.volume = clamped
        if clamped > 0.005 && rule.isMuted {
            rule.isMuted = false
        }

        if rule.hasCustomEffect {
            prefs.perAppRulesByBundleID[bundleID] = rule
            if !prefs.enhancedAudioEngineEnabled {
                prefs.enhancedAudioEngineEnabled = true
            }
        } else {
            prefs.perAppRulesByBundleID.removeValue(forKey: bundleID)
        }
        preferences.audioRouting = prefs

        guard liveServicesEnabled else { return }
        if wasCustom && rule.hasCustomEffect && activeTapCount > 0 {
            // Smooth zero-glitch atomic gain ramp on the already-running tap
            processRoutingService.updateLiveAppDSP(bundleID: bundleID, volume: rule.volume, isMuted: rule.isMuted)
        } else {
            reconcileProcessTaps()
        }
    }

    func toggleAppMute(bundleID: String, displayName: String) {
        var prefs = preferences.audioRouting
        var rule = prefs.perAppRulesByBundleID[bundleID] ?? PerAppAudioRule(bundleID: bundleID, displayName: displayName)
        let wasCustom = rule.hasCustomEffect
        rule.displayName = displayName.isEmpty ? rule.displayName : displayName
        rule.isMuted.toggle()

        if rule.hasCustomEffect {
            prefs.perAppRulesByBundleID[bundleID] = rule
            if !prefs.enhancedAudioEngineEnabled {
                prefs.enhancedAudioEngineEnabled = true
            }
        } else {
            prefs.perAppRulesByBundleID.removeValue(forKey: bundleID)
        }
        preferences.audioRouting = prefs

        guard liveServicesEnabled else { return }
        if wasCustom && rule.hasCustomEffect && activeTapCount > 0 {
            processRoutingService.updateLiveAppDSP(bundleID: bundleID, volume: rule.volume, isMuted: rule.isMuted)
        } else {
            reconcileProcessTaps()
        }
    }

    func setAppPreferredOutput(bundleID: String, displayName: String, outputUID: String?) {
        var prefs = preferences.audioRouting
        var rule = prefs.perAppRulesByBundleID[bundleID] ?? PerAppAudioRule(bundleID: bundleID, displayName: displayName)
        rule.displayName = displayName.isEmpty ? rule.displayName : displayName
        rule.preferredOutputUID = outputUID

        if rule.hasCustomEffect {
            prefs.perAppRulesByBundleID[bundleID] = rule
            if !prefs.enhancedAudioEngineEnabled {
                prefs.enhancedAudioEngineEnabled = true
            }
        } else {
            prefs.perAppRulesByBundleID.removeValue(forKey: bundleID)
        }
        preferences.audioRouting = prefs

        if liveServicesEnabled {
            reconcileProcessTaps()
        }
    }

    func resetAppRule(bundleID: String) {
        var prefs = preferences.audioRouting
        prefs.perAppRulesByBundleID.removeValue(forKey: bundleID)
        preferences.audioRouting = prefs
        if liveServicesEnabled {
            reconcileProcessTaps()
        }
    }

    func resetAllAppRules() {
        var prefs = preferences.audioRouting
        prefs.perAppRulesByBundleID.removeAll()
        preferences.audioRouting = prefs
        if liveServicesEnabled {
            reconcileProcessTaps()
        }
    }

    func openSystemAudioCapturePrivacySettings() {
        if let url = URL(string: AudioTapPermissionState.systemAudioCapturePrivacyURLString) {
            NSWorkspace.shared.open(url)
        }
    }

    /// Re-checks System Audio Capture permission automatically when returning from System Settings.
    func refreshPermissionStateOnForeground() {
        guard liveServicesEnabled else { return }
        if case .denied = tapPermissionState {
            reconcileProcessTaps()
        } else if preferences.audioRouting.enhancedAudioEngineEnabled {
            reconcileProcessTaps()
        } else {
            tapPermissionState = processRoutingService.currentPermissionState()
        }
    }

    func reconcileProcessTaps() {
        guard liveServicesEnabled else { return }
        let snap = audioControl.readSnapshot()
        let physicalUIDs = Set(snap.physicalOutputDevices.map(\.uid))
        let defaultUID = snap.defaultOutputDevice?.uid
        let state = processRoutingService.reconcileRouting(
            preferences: preferences.audioRouting,
            activeApps: activeAudioApps,
            defaultOutputUID: defaultUID,
            multiOutputState: multiOutputState,
            availablePhysicalUIDs: physicalUIDs
        )
        tapPermissionState = state
        activeTapCount = processRoutingService.activeTapCount()
    }

    /// Synchronous clean-up invoked from `applicationWillTerminate()`.
    /// 1. Stops all Process Taps so no app stays muted.
    /// 2. Restores previous physical output BEFORE destroying Mole Multi-Output aggregate.
    func teardownOnTerminate() {
        activeAppRefreshTask?.cancel()
        activeAppRefreshTask = nil
        processRoutingService.teardownOnTerminate()
        multiOutputService.teardownOnTerminate()
        activeTapCount = 0
        multiOutputState = .inactive
    }

    // MARK: - Helpers

    private func syncDelayStreamsGainAndMute() {
        guard liveServicesEnabled, preferences.audioRouting.enhancedAudioEngineEnabled else { return }
        for uid in multiOutputState.memberUIDs {
            let canHW = audioControl.deviceID(forUID: uid).map { audioControl.canControlOutputVolume(deviceID: $0) } ?? true
            if !canHW {
                let vol = multiOutputState.deviceVolumesByUID[uid] ?? multiOutputState.masterVolume
                let muted = multiOutputState.deviceMutesByUID[uid] ?? multiOutputState.isMasterMuted
                processRoutingService.updateLiveMultiOutputDelayDSP(
                    deviceUID: uid,
                    delayMs: delayMs(for: uid),
                    gain: vol,
                    isMuted: muted
                )
            }
        }
    }

    private func previewMultiOutputState(memberUIDs: [String], devices: [AudioDeviceInfo]) -> MultiOutputSessionState {
        let byUID = Dictionary(uniqueKeysWithValues: devices.map { ($0.uid, $0) })
        var vols: [String: Float] = [:]
        var mutes: [String: Bool] = [:]
        for uid in memberUIDs {
            vols[uid] = byUID[uid]?.volume ?? 0.72
            mutes[uid] = byUID[uid]?.isMuted ?? false
        }
        return MultiOutputSessionState(
            isActive: memberUIDs.count >= 2,
            aggregateDeviceID: 9999,
            memberUIDs: memberUIDs,
            clockMasterUID: memberUIDs.first,
            masterVolume: vols.values.max() ?? 0.72,
            isMasterMuted: false,
            deviceVolumesByUID: vols,
            deviceMutesByUID: mutes
        )
    }
}
