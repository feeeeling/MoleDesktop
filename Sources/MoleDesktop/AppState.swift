import SwiftUI
import AppKit
import MoleDesktopCore

/// Six sections of the fixed-size 760×540 left-sidebar Settings window (Spec §4.3).
enum SettingsSection: String, CaseIterable, Identifiable, Hashable {
    case general
    case appearance
    case menuBar
    case safety
    case history
    case about

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .general: return "globe"
        case .appearance: return "paintpalette.fill"
        case .menuBar: return "menubar.rectangle"
        case .safety: return "shield.lefthalf.filled"
        case .history: return "clock.arrow.circlepath"
        case .about: return "cpu"
        }
    }

    var glyphTone: PrismGlyphTone {
        switch self {
        case .general: return .settings
        case .appearance: return .connection
        case .menuBar: return .data
        case .safety: return .connection
        case .history: return .data
        case .about: return .system
        }
    }

    func title(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .general: return L10n.settingsGeneral(lang)
        case .appearance: return L10n.settingsAppearance(lang)
        case .menuBar: return L10n.settingsMenuBar(lang)
        case .safety: return L10n.settingsSafety(lang)
        case .history: return L10n.settingsHistory(lang)
        case .about: return L10n.settingsAbout(lang)
        }
    }
}

/// Thin root coordinator holding the isolated `@Observable` stores so 5s telemetry
/// and 1s keep-awake ticks never trigger unrelated view-tree redraws.
@Observable
@MainActor
final class AppState {
    static weak var active: AppState?

    let theme: ThemeStore
    let l10n: LocalizationStore
    let navigation: WorkbenchNavigationStore
    let hudPreferences: HUDPreferencesStore
    let telemetry: TelemetryStore
    let thermalFan: ThermalFanStore
    let hudTelemetry: HUDTelemetryCoordinator
    let systemControls: SystemControlsStore
    let audioRouting: AudioRoutingStore
    let keepAwake: KeepAwakeStore
    let storage: StorageWorkbenchStore
    let softwareMaintenance: SoftwareMaintenanceStore

    var selectedSettingsSection: SettingsSection = .general
    var cleanScreenActive = false
    var activeCleanInputMode: CleanInputMode? = nil
    var cleanKeyboardNeedsAccessibilityPrompt = false

    @ObservationIgnored private let cleanScreenController = CleanScreenController()
    @ObservationIgnored private var localeObserver: NSObjectProtocol?

    init(
        whitelistService: WhitelistService = WhitelistService(),
        startLiveServices: Bool = true,
        defaults: UserDefaults = .standard
    ) {
        let themeStore = ThemeStore(defaults: defaults)
        let l10nStore = LocalizationStore(defaults: defaults)
        let navStore = WorkbenchNavigationStore()
        let hudPrefs = HUDPreferencesStore(defaults: defaults)
        let telemetryStore = TelemetryStore(initialMenuBarStyle: hudPrefs.legacyMenuBarMetricStyle)
        let thermalStore = ThermalFanStore(
            defaults: defaults,
            languageProvider: { [weak l10nStore] in l10nStore?.resolved ?? .en }
        )
        let hudCoord = HUDTelemetryCoordinator(
            preferences: hudPrefs,
            telemetry: telemetryStore,
            thermalFan: thermalStore,
            languageProvider: { [weak l10nStore] in l10nStore?.resolved ?? .en },
            startLoop: startLiveServices
        )
        let sharedAudioControl = AudioControlService()
        let controlsStore = SystemControlsStore(
            audioService: sharedAudioControl,
            languageProvider: { [weak l10nStore] in l10nStore?.resolved ?? .en },
            startObservingAudio: startLiveServices
        )
        let audioRoutingStore = AudioRoutingStore(
            preferences: hudPrefs,
            audioControl: sharedAudioControl,
            onAudioHardwareChanged: { [weak controlsStore] in
                controlsStore?.refreshAudioNow()
            },
            startLiveServices: startLiveServices
        )
        let keepAwakeStore = KeepAwakeStore()
        let storageStore = StorageWorkbenchStore(
            whitelistService: whitelistService,
            languageProvider: { [weak l10nStore] in l10nStore?.resolved ?? .en }
        )
        let softwareStore = SoftwareMaintenanceStore(whitelistService: whitelistService)

        self.theme = themeStore
        self.l10n = l10nStore
        self.navigation = navStore
        self.hudPreferences = hudPrefs
        self.telemetry = telemetryStore
        self.thermalFan = thermalStore
        self.hudTelemetry = hudCoord
        self.systemControls = controlsStore
        self.audioRouting = audioRoutingStore
        self.keepAwake = keepAwakeStore
        self.storage = storageStore
        self.softwareMaintenance = softwareStore

        AppState.active = self

        self.telemetry.menuBarLayoutProvider = { [weak hudPrefs] in
            hudPrefs?.menuBarConfig.layout ?? .legacySingleLine
        }
        self.telemetry.onLegacyMenuBarStyleChanged = { [weak hudPrefs] style in
            if hudPrefs?.legacyMenuBarMetricStyle != style {
                hudPrefs?.legacyMenuBarMetricStyle = style
            }
        }
        self.storage.onWhitelistMutated = { [weak self] in
            self?.softwareMaintenance.reloadProtectionAndScanConfig()
        }
        self.storage.onEnvironmentShouldRefresh = { [weak self] in
            self?.softwareMaintenance.refreshEnvironment()
        }
        self.softwareMaintenance.onProjectScanRootsChanged = { [weak self] in
            self?.storage.reloadProjectScanRoots()
        }
        self.softwareMaintenance.onCleanWhitelistMutated = { [weak self] in
            self?.storage.reloadCleanProtectionRules()
        }

        self.localeObserver = NotificationCenter.default.addObserver(
            forName: NSLocale.currentLocaleDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.l10n.refreshSystemLocaleIfNeeded()
            }
        }

        if startLiveServices {
            self.softwareMaintenance.refreshEnvironment()
            self.theme.applySystemAppearance()
            self.theme.applyRuntimeAppIcon()
            Task { @MainActor [weak self] in
                await self?.systemControls.refreshAll()
            }
        } else {
            self.telemetry.stopPolling()
            self.hudTelemetry.stopPollingLoop()
        }
    }

    deinit {
        if let obs = localeObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    // MARK: - Window, Settings & Clean Screen Coordination

    func openSettings(section: SettingsSection? = nil) {
        if let section {
            selectedSettingsSection = section
        }
        navigation.openSettings()
        openMainWindow()
    }

    func toggleSettings() {
        if navigation.isSettingsPresented {
            navigation.closeSettings()
        } else {
            openSettings()
        }
    }

    func openMainWindow() {
        telemetry.setMainWindowVisible(true)
        NSApp.activate(ignoringOtherApps: true)
        if let handler = navigation.openMainWindowHandler {
            handler()
            return
        }
        if let window = NSApp.windows.first(where: { win in
            win.canBecomeMain
                && win.level == .normal
                && !(win is NSPanel)
                && (win.identifier?.rawValue == "main" || win.title == "Mole Workbench" || win.title == "MoleDesktop")
        }) {
            window.makeKeyAndOrderFront(nil)
        }
    }

    func handleMainWindowDidClose() {
        telemetry.setMainWindowVisible(false)
        storage.releaseTransientCachesWhenWindowClosed()
        softwareMaintenance.releaseTransientCachesWhenWindowClosed()
    }

    func startCleanScreen() {
        cleanKeyboardNeedsAccessibilityPrompt = false
        let result = cleanScreenController.activate(mode: .cleanScreen, language: l10n.resolved) { [weak self] in
            Task { @MainActor in
                self?.cleanScreenActive = false
                self?.activeCleanInputMode = nil
            }
        }
        if case .activated = result {
            cleanScreenActive = true
            activeCleanInputMode = .cleanScreen
        }
    }

    @discardableResult
    func startCleanKeyboard(blockPointer: Bool? = nil) -> CleanInputActivationResult {
        let shouldBlockPointer = blockPointer ?? hudPreferences.blockPointerDuringKeyboardClean
        let mode: CleanInputMode = .cleanKeyboard(blockPointer: shouldBlockPointer)
        let result = cleanScreenController.activate(mode: mode, language: l10n.resolved) { [weak self] in
            Task { @MainActor in
                self?.cleanScreenActive = false
                self?.activeCleanInputMode = nil
            }
        }
        switch result {
        case .activated:
            cleanKeyboardNeedsAccessibilityPrompt = false
            cleanScreenActive = true
            activeCleanInputMode = mode
        case .requiresAccessibilityPermission:
            cleanKeyboardNeedsAccessibilityPrompt = true
        case .alreadyActive:
            break
        }
        return result
    }

    func stopCleanScreenIfNeeded() {
        cleanScreenController.deactivate()
        activeCleanInputMode = nil
    }

    func refreshCurrentView() {
        if navigation.isSettingsPresented {
            softwareMaintenance.refreshEnvironment()
            softwareMaintenance.reloadProtectionAndScanConfig()
            return
        }
        switch navigation.selectedDomain {
        case .home:
            Task { await telemetry.refreshNow() }
        case .storage:
            switch navigation.storageTab {
            case .caches: storage.scanCleanDryRun()
            case .installers: storage.scanInstallersDryRun()
            case .buildArtifacts: storage.scanPurgeDryRun()
            case .diskMap: storage.startDiskAnalysis(path: storage.currentAnalyzeNode?.path ?? storage.analyzeRootPath)
            }
        case .software:
            switch navigation.softwareTab {
            case .applications: softwareMaintenance.reloadInstalledApps()
            case .launchItems: softwareMaintenance.reloadLaunchAgents()
            }
        case .maintenance:
            softwareMaintenance.scanOptimizeDryRun()
        }
    }

    // MARK: - Backward-Compatible Forwarders

    var selectedItem: NavigationItem {
        get { navigation.legacySelectedItem }
        set {
            if newValue == .settings { openSettings() }
            else { navigation.legacySelectedItem = newValue }
        }
    }

    var environmentInfo: MoleEnvironmentInfo { softwareMaintenance.environmentInfo }
    var isCheckingEnvironment: Bool { softwareMaintenance.isCheckingEnvironment }
    var historySnapshot: MoleHistorySnapshot? { softwareMaintenance.historySnapshot }
    func refreshEnvironment() { softwareMaintenance.refreshEnvironment() }

    var statusSnapshot: StatusSnapshot { telemetry.snapshot }
    var isRefreshingStatus: Bool { telemetry.isRefreshing }
    var menuBarMetricStyle: MenuBarMetricStyle {
        get { telemetry.menuBarMetricStyle }
        set { telemetry.menuBarMetricStyle = newValue }
    }
    var menuBarLabelText: String { telemetry.menuBarLabelText }
    func refreshStatus() async { await telemetry.refreshNow() }

    var keepScreenOn: Bool { keepAwake.isActive }
    var keepScreenOnEndsAt: Date? { keepAwake.endsAt }
    var keepScreenOnDurationMinutes: Int? { keepAwake.durationMinutes }
    var keepScreenOnRemainingText: String { keepAwake.remainingText }
    func enableKeepScreenOn(durationMinutes: Int? = nil) { keepAwake.enable(durationMinutes: durationMinutes) }
    func disableKeepScreenOn() { keepAwake.disable() }
    func toggleKeepScreenOn() { keepAwake.toggle() }

    var cleanTab: CleanTab {
        get { navigation.legacyCleanTab }
        set { navigation.legacyCleanTab = newValue }
    }
    var cleanResult: CleanScanResult? { storage.cleanResult }
    var cleanLogs: [String] { storage.cleanLogs }
    var isScanningClean: Bool { storage.isScanningClean }
    var isExecutingClean: Bool { storage.isExecutingClean }
    var installers: [InstallerEntry] { storage.installers }
    var isScanningInstallers: Bool { storage.isScanningInstallers }
    var purgeArtifacts: [PurgeArtifactEntry] { storage.purgeArtifacts }
    var purgeCLIOutput: String { storage.purgeCLIOutput }
    var isScanningPurge: Bool { storage.isScanningPurge }
    var cleanFeedback: (message: String, isError: Bool)? {
        get { storage.feedbackBanner.map { ($0.message, $0.isError) } }
        set { storage.feedbackBanner = newValue.map { WorkbenchFeedbackBanner($0.message, tone: $0.isError ? .error : .success) } }
    }
    func scanCleanDryRun() { storage.scanCleanDryRun() }
    func toggleCleanCategory(_ id: String, selected: Bool) { storage.toggleCleanCategory(id, selected: selected) }
    func toggleCleanFile(categoryID: String, fileID: String) { storage.toggleCleanFile(categoryID: categoryID, fileID: fileID) }
    func addPathToCleanWhitelist(_ path: String) { storage.addPathToCleanWhitelist(path) }
    func trashSelectedCleanFiles() { storage.trashSelectedCleanFiles() }
    func executeFullCLIClean() { storage.executeFullCLIClean() }
    func scanInstallersDryRun() { storage.scanInstallersDryRun() }
    func toggleInstaller(_ id: String) { storage.toggleInstaller(id) }
    func trashSelectedInstallers() { storage.trashSelectedInstallers() }
    func scanPurgeDryRun() { storage.scanPurgeDryRun() }
    func togglePurgeArtifact(_ id: String) { storage.togglePurgeArtifact(id) }
    func trashSelectedPurgeArtifacts() { storage.trashSelectedPurgeArtifacts() }

    var analyzeRootPath: String { storage.analyzeRootPath }
    var analyzeRootNode: DiskNode? { storage.analyzeRootNode }
    var analyzeBreadcrumbs: [DiskNode] { storage.analyzeBreadcrumbs }
    var isAnalyzing: Bool { storage.isAnalyzing }
    var analyzeProgress: DiskScanProgress { storage.analyzeProgress }
    var analyzeFeedback: (message: String, isError: Bool)? {
        get { storage.analyzeFeedback.map { ($0.message, $0.isError) } }
        set { storage.analyzeFeedback = newValue.map { WorkbenchFeedbackBanner($0.message, tone: $0.isError ? .error : .success) } }
    }
    var currentAnalyzeNode: DiskNode? { storage.currentAnalyzeNode }
    func startDiskAnalysis(path: String? = nil) { storage.startDiskAnalysis(path: path) }
    func cancelDiskAnalysis() { storage.cancelDiskAnalysis() }
    func drillDown(into node: DiskNode) { storage.drillDown(into: node) }
    func navigateBreadcrumb(to index: Int) { storage.navigateBreadcrumb(to: index) }
    func trashAnalyzedNode(_ node: DiskNode) { storage.trashAnalyzedNode(node) }

    var softwareTab: SoftwareTab {
        get { navigation.legacySoftwareTab }
        set { navigation.legacySoftwareTab = newValue }
    }
    var installedApps: [InstalledApp] { softwareMaintenance.installedApps }
    var selectedAppID: String? { softwareMaintenance.selectedAppID }
    var selectedAppLeftovers: [AppLeftover] { softwareMaintenance.selectedAppLeftovers }
    var launchAgents: [LaunchAgentEntry] { softwareMaintenance.launchAgents }
    var isLoadingApps: Bool { softwareMaintenance.isLoadingApps }
    var isLoadingLeftovers: Bool { softwareMaintenance.isLoadingLeftovers }
    var isLoadingLaunchAgents: Bool { softwareMaintenance.isLoadingLaunchAgents }
    var softwareSearchText: String {
        get { softwareMaintenance.softwareSearchText }
        set { softwareMaintenance.softwareSearchText = newValue }
    }
    var softwareFeedback: (message: String, isError: Bool)? {
        get { softwareMaintenance.softwareFeedback.map { ($0.message, $0.isError) } }
        set { softwareMaintenance.softwareFeedback = newValue.map { WorkbenchFeedbackBanner($0.message, tone: $0.isError ? .error : .success) } }
    }
    var filteredApps: [InstalledApp] { softwareMaintenance.filteredApps }
    var selectedApp: InstalledApp? { softwareMaintenance.selectedApp }
    func loadSoftwareDataIfNeeded() { softwareMaintenance.loadSoftwareDataIfNeeded() }
    func reloadInstalledApps() { softwareMaintenance.reloadInstalledApps() }
    func selectApp(_ app: InstalledApp) { softwareMaintenance.selectApp(app) }
    func toggleLeftover(_ id: String) { softwareMaintenance.toggleLeftover(id) }
    func trashSelectedAppAndLeftovers() { softwareMaintenance.trashSelectedAppAndLeftovers() }
    func reloadLaunchAgents() { softwareMaintenance.reloadLaunchAgents() }

    var optimizeResult: OptimizeScanResult? { softwareMaintenance.optimizeResult }
    var optimizeLogs: [String] { softwareMaintenance.optimizeLogs }
    var isScanningOptimize: Bool { softwareMaintenance.isScanningOptimize }
    var isExecutingOptimize: Bool { softwareMaintenance.isExecutingOptimize }
    var optimizeFeedback: (message: String, isError: Bool)? {
        get { softwareMaintenance.optimizeFeedback.map { ($0.message, $0.isError) } }
        set { softwareMaintenance.optimizeFeedback = newValue.map { WorkbenchFeedbackBanner($0.message, tone: $0.isError ? .error : .success) } }
    }
    func scanOptimizeDryRun() { softwareMaintenance.scanOptimizeDryRun() }
    func executeOptimize() { softwareMaintenance.executeOptimize() }

    var selectedWhitelistKind: WhitelistKind {
        get { softwareMaintenance.selectedWhitelistKind }
        set { softwareMaintenance.selectedWhitelistKind = newValue }
    }
    var whitelistEntries: [WhitelistEntry] { softwareMaintenance.legacyWhitelistEntries }
    var newWhitelistPattern: String {
        get { softwareMaintenance.newWhitelistPattern }
        set { softwareMaintenance.newWhitelistPattern = newValue }
    }
    var currentWhitelistPath: String { softwareMaintenance.legacyCurrentWhitelistPath }
    func reloadWhitelist() { softwareMaintenance.reloadProtectionAndScanConfig() }
    func addWhitelistPattern() { softwareMaintenance.addLegacyWhitelistPattern() }
    func removeWhitelistEntry(_ entry: WhitelistEntry) { softwareMaintenance.removeLegacyWhitelistEntry(entry) }
}
