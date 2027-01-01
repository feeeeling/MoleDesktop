import AppKit
import Foundation
import Observation
import MoleDesktopCore

/// Owns the Status-Trio-inspired System Triad controls (Audio, Wi-Fi/Bluetooth, Power/Battery)
/// plus System Quick Actions and Mole Trash inspection for the Floating Control Center.
@Observable
@MainActor
final class SystemControlsStore {
    var audio: AudioStateSnapshot = .empty
    var wifi: WiFiSnapshot = .empty
    var bluetooth: BluetoothSnapshot = .empty
    var power: PowerBatterySnapshot = .empty
    var trash: TrashStatusSnapshot = .empty

    var isSystemDarkMode: Bool = false
    var isSystemAppearanceAuto: Bool = false
    var nightShift: NightShiftState = .unsupported
    var isLowPowerMode: Bool = false
    var isAccessibilityTrusted: Bool = false
    var hasFullDiskAccess: Bool = false

    var isRefreshing: Bool = false
    var isRefreshingBluetooth: Bool = false
    var isRequestingBluetoothAuthorization: Bool = false
    var isEmptyingTrash: Bool = false
    var pendingBluetoothAddress: String? = nil
    var lastActionFeedback: (message: String, isError: Bool)? = nil

    @ObservationIgnored private let audioService: AudioControlService
    @ObservationIgnored private let networkBluetoothService: NetworkBluetoothService
    @ObservationIgnored private let powerBatteryService: PowerBatteryService
    @ObservationIgnored private let quickActionsService: QuickActionsService
    @ObservationIgnored private let languageProvider: @MainActor () -> ResolvedLanguage
    @ObservationIgnored private var appDidBecomeActiveObserver: NSObjectProtocol?
    @ObservationIgnored private var bluetoothAuthTimeoutTask: Task<Void, Never>?

    init(
        audioService: AudioControlService = AudioControlService(),
        networkBluetoothService: NetworkBluetoothService = NetworkBluetoothService(),
        powerBatteryService: PowerBatteryService = PowerBatteryService(),
        quickActionsService: QuickActionsService = QuickActionsService(),
        languageProvider: @escaping @MainActor () -> ResolvedLanguage = { .en },
        startObservingAudio: Bool = true
    ) {
        self.audioService = audioService
        self.networkBluetoothService = networkBluetoothService
        self.powerBatteryService = powerBatteryService
        self.quickActionsService = quickActionsService
        self.languageProvider = languageProvider

        if startObservingAudio {
            self.audioService.startObserving { [weak self] in
                Task { @MainActor in
                    self?.refreshAudioNow()
                }
            }
            self.appDidBecomeActiveObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isRequestingBluetoothAuthorization = false
                    self.bluetoothAuthTimeoutTask?.cancel()
                    self.bluetoothAuthTimeoutTask = nil
                    await self.refreshPermissionsAndSystemTogglesOnForeground()
                }
            }
        }
    }

    deinit {
        audioService.stopObserving()
        bluetoothAuthTimeoutTask?.cancel()
        if let observer = appDidBecomeActiveObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - Refresh

    func refreshAll() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let audioSvc = audioService
        let netBtSvc = networkBluetoothService
        let powerSvc = powerBatteryService
        let quickSvc = quickActionsService

        let results = await Task.detached(priority: .utility) {
            let a = audioSvc.readSnapshot()
            let w = netBtSvc.readWiFiSnapshot()
            let b = netBtSvc.readBluetoothSnapshot()
            let p = powerSvc.readSnapshot()
            let t = quickSvc.inspectTrashStatus()
            let dark = quickSvc.isSystemDarkModeEnabled()
            let autoDark = quickSvc.isSystemAppearanceAuto()
            let ns = quickSvc.readNightShiftState()
            let lpm = quickSvc.isLowPowerModeEnabled()
            let ax = quickSvc.isAccessibilityTrusted()
            let fda = quickSvc.hasFullDiskAccess()
            return (a, w, b, p, t, dark, autoDark, ns, lpm, ax, fda)
        }.value

        audio = results.0
        wifi = results.1
        bluetooth = results.2
        power = results.3
        trash = results.4
        isSystemDarkMode = results.5
        isSystemAppearanceAuto = results.6
        nightShift = results.7
        isLowPowerMode = results.8
        isAccessibilityTrusted = results.9
        hasFullDiskAccess = results.10
    }

    /// Lightweight refresh executed automatically when returning from System Settings so
    /// Bluetooth, Wi-Fi Location Privacy, Accessibility, Full Disk Access, and Night Shift stay in sync.
    func refreshPermissionsAndSystemTogglesOnForeground() async {
        await refreshBluetoothNow()
        let netBtSvc = networkBluetoothService
        let quickSvc = quickActionsService
        let refreshed = await Task.detached(priority: .utility) {
            let w = netBtSvc.readWiFiSnapshot()
            let ns = quickSvc.readNightShiftState()
            let dark = quickSvc.isSystemDarkModeEnabled()
            let autoDark = quickSvc.isSystemAppearanceAuto()
            let lpm = quickSvc.isLowPowerModeEnabled()
            let ax = quickSvc.isAccessibilityTrusted()
            let fda = quickSvc.hasFullDiskAccess()
            return (w, ns, dark, autoDark, lpm, ax, fda)
        }.value

        wifi = refreshed.0
        nightShift = refreshed.1
        isSystemDarkMode = refreshed.2
        isSystemAppearanceAuto = refreshed.3
        isLowPowerMode = refreshed.4
        isAccessibilityTrusted = refreshed.5
        hasFullDiskAccess = refreshed.6
        if isAccessibilityTrusted {
            AppState.active?.cleanKeyboardNeedsAccessibilityPrompt = false
        }
    }

    func refreshAudioNow() {
        audio = audioService.readSnapshot()
    }

    func refreshBluetoothNow() async {
        guard !isRefreshingBluetooth else { return }
        isRefreshingBluetooth = true
        defer { isRefreshingBluetooth = false }

        let netBtSvc = networkBluetoothService
        bluetooth = await Task.detached(priority: .userInitiated) {
            netBtSvc.readBluetoothSnapshot()
        }.value
        if bluetooth.authorizationStatus != .notDetermined {
            isRequestingBluetoothAuthorization = false
            bluetoothAuthTimeoutTask?.cancel()
            bluetoothAuthTimeoutTask = nil
        }
    }

    func requestBluetoothAuthorization() {
        let current = networkBluetoothService.currentBluetoothAuthorizationStatus()
        guard current == .notDetermined else {
            Task { @MainActor [weak self] in
                await self?.refreshBluetoothNow()
            }
            if current.requiresSettingsAction {
                openBluetoothPrivacySettings()
            }
            return
        }

        isRequestingBluetoothAuthorization = true
        bluetoothAuthTimeoutTask?.cancel()
        bluetoothAuthTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.isRequestingBluetoothAuthorization = false
            await self.refreshBluetoothNow()
        }

        networkBluetoothService.requestBluetoothAuthorization { [weak self] status in
            guard let self else { return }
            self.bluetoothAuthTimeoutTask?.cancel()
            self.bluetoothAuthTimeoutTask = nil
            self.isRequestingBluetoothAuthorization = (status == .notDetermined)
            Task { @MainActor [weak self] in
                await self?.refreshBluetoothNow()
            }
        }
    }

    func refreshTrashStatus() async {
        let quickSvc = quickActionsService
        trash = await Task.detached(priority: .utility) {
            quickSvc.inspectTrashStatus()
        }.value
    }

    // MARK: - Audio Controls

    func setOutputVolume(_ volume: Float) {
        if audioService.setOutputVolume(volume) {
            refreshAudioNow()
        }
    }

    func toggleOutputMute() {
        if audioService.setOutputMuted(!audio.isOutputMuted) {
            refreshAudioNow()
        }
    }

    func selectOutputDevice(_ deviceID: UInt32) {
        if audioService.setDefaultOutputDevice(deviceID) {
            refreshAudioNow()
        }
    }

    func setInputVolume(_ volume: Float) {
        if audioService.setInputVolume(volume) {
            refreshAudioNow()
        }
    }

    func toggleInputMute() {
        if audioService.setInputMuted(!audio.isInputMuted) {
            refreshAudioNow()
        }
    }

    func selectInputDevice(_ deviceID: UInt32) {
        if audioService.setDefaultInputDevice(deviceID) {
            refreshAudioNow()
        }
    }

    // MARK: - Wi-Fi & Bluetooth Controls

    func setWiFiPower(_ on: Bool) async {
        let svc = networkBluetoothService
        let ok = await Task.detached(priority: .userInitiated) {
            svc.setWiFiPower(on)
        }.value
        if !ok {
            let lang = languageProvider()
            lastActionFeedback = (
                lang == .zhHans ? "切换 Wi-Fi 状态失败，可在系统网络设置中调整。" : "Could not toggle Wi-Fi power directly.",
                true
            )
        }
        try? await Task.sleep(nanoseconds: 250_000_000)
        wifi = await Task.detached(priority: .utility) { svc.readWiFiSnapshot() }.value
    }

    func toggleWiFiPower() async {
        await setWiFiPower(!wifi.isPoweredOn)
    }

    func toggleBluetoothDeviceConnection(_ device: BluetoothDeviceInfo) async {
        guard pendingBluetoothAddress == nil else { return }
        pendingBluetoothAddress = device.address
        defer { pendingBluetoothAddress = nil }

        let ok: Bool
        if device.isConnected {
            ok = await networkBluetoothService.disconnectBluetoothDevice(address: device.address)
        } else {
            ok = await networkBluetoothService.connectBluetoothDevice(address: device.address)
        }

        if !ok {
            let lang = languageProvider()
            lastActionFeedback = (
                lang == .zhHans
                    ? "无法\(device.isConnected ? "断开" : "连接") \(device.name)，请检查设备是否开机或在附近。"
                    : "Unable to \(device.isConnected ? "disconnect" : "connect") \(device.name).",
                true
            )
        }
        try? await Task.sleep(nanoseconds: 350_000_000)
        let svc = networkBluetoothService
        bluetooth = await Task.detached(priority: .utility) { svc.readBluetoothSnapshot() }.value
    }

    func openNetworkSettings() { networkBluetoothService.openNetworkSettings() }
    func openBluetoothSettings() { networkBluetoothService.openBluetoothSettings() }
    func openBluetoothPrivacySettings() { networkBluetoothService.openBluetoothPrivacySettings() }
    func openLocationPrivacySettings() { networkBluetoothService.openLocationPrivacySettings() }

    // MARK: - Quick Actions & Mole Trash

    func toggleDarkMode() async {
        let outcome = await quickActionsService.toggleSystemDarkMode()
        isSystemDarkMode = quickActionsService.isSystemDarkModeEnabled()
        isSystemAppearanceAuto = quickActionsService.isSystemAppearanceAuto()
        recordOutcome(outcome)
    }

    func setDarkMode(_ setting: SystemDarkModeSetting) async {
        let outcome = await quickActionsService.setSystemDarkMode(setting)
        isSystemDarkMode = quickActionsService.isSystemDarkModeEnabled()
        isSystemAppearanceAuto = quickActionsService.isSystemAppearanceAuto()
        recordOutcome(outcome)
    }

    func lockScreen() async {
        let outcome = await quickActionsService.lockScreenNow()
        recordOutcome(outcome)
    }

    func startScreenSaver() async {
        let outcome = await quickActionsService.startScreenSaver()
        recordOutcome(outcome)
    }

    func toggleNightShift() async {
        let target = !nightShift.isEnabled
        let outcome = await quickActionsService.setNightShiftEnabled(target)
        if case .performed = outcome {
            // Apply optimistic state immediately, then verify via short readback retries in case
            // CoreBrightness commits the status transition asynchronously.
            nightShift = NightShiftState(isSupported: true, isEnabled: target)
            for attempt in 0..<3 {
                let confirmed = quickActionsService.readNightShiftState()
                if confirmed.isSupported && confirmed.isEnabled == target {
                    nightShift = confirmed
                    break
                }
                if attempt < 2 {
                    try? await Task.sleep(nanoseconds: 60_000_000)
                } else if confirmed.isSupported {
                    nightShift = confirmed
                }
            }
        } else {
            nightShift = quickActionsService.readNightShiftState()
        }
        recordOutcome(outcome)
    }

    func openBatterySettings() { quickActionsService.openBatterySettings() }
    func openDisplaySettings() { quickActionsService.openDisplaySettings() }
    func openAccessibilitySettings() { quickActionsService.openAccessibilitySettings() }
    func openFullDiskAccessSettings() { quickActionsService.openFullDiskAccessSettings() }
    func openAppManagementSettings() { quickActionsService.openAppManagementSettings() }

    /// Caller MUST confirm with user before invoking. Safely delegates to Finder AppleScript (never `rm -rf`).
    func emptyTrashViaFinderConfirmed() async {
        guard !isEmptyingTrash else { return }
        isEmptyingTrash = true
        defer { isEmptyingTrash = false }

        let outcome = await quickActionsService.emptyTrashViaFinder()
        recordOutcome(outcome)
        try? await Task.sleep(nanoseconds: 350_000_000)
        await refreshTrashStatus()
    }

    private func recordOutcome(_ outcome: QuickActionOutcome) {
        switch outcome {
        case .performed(let msg), .openedSettings(let msg):
            lastActionFeedback = (msg, false)
        case .requiresPermission(_, let msg), .failed(let msg):
            lastActionFeedback = (msg, true)
        }
    }
}
