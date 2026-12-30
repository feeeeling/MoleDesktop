import SwiftUI
import AppKit
import MoleDesktopCore

/// Thin root coordinator holding the 5 isolated `@Observable` stores so 5s telemetry
/// and 1s keep-awake ticks never trigger unrelated view-tree redraws.
/// Retains backward-compatible forwarders for legacy Phase 0–5 views until Track 6B/6C replace them.
@Observable
@MainActor
final class AppState {
    static weak var active: AppState?

    let navigation: WorkbenchNavigationStore
    let telemetry: TelemetryStore
    let keepAwake: KeepAwakeStore
    let storage: StorageWorkbenchStore
    let softwareMaintenance: SoftwareMaintenanceStore

    var cleanScreenActive = false

    @ObservationIgnored private let cleanScreenController = CleanScreenController()

    init(whitelistService: WhitelistService = WhitelistService(), startLiveServices: Bool = true) {
        self.navigation = WorkbenchNavigationStore()
        self.telemetry = TelemetryStore()
        self.keepAwake = KeepAwakeStore()
        self.storage = StorageWorkbenchStore(whitelistService: whitelistService)
        self.softwareMaintenance = SoftwareMaintenanceStore(whitelistService: whitelistService)

        AppState.active = self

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
        if startLiveServices {
            self.softwareMaintenance.refreshEnvironment()
        } else {
            self.telemetry.stopPolling()
        }
    }

    // MARK: - Window, Settings & Clean Screen Coordination

    func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        if let handler = navigation.openSettingsHandler {
            handler()
        } else {
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        }
    }

    func openMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let handler = navigation.openMainWindowHandler {
            handler()
            return
        }
        // Fallback: strictly locate the primary workbench window and never focus Settings/NSPanel (R3-16).
        if let window = NSApp.windows.first(where: { win in
            win.canBecomeMain
                && win.level == .normal
                && !(win is NSPanel)
                && (win.identifier?.rawValue == "main" || win.title == "Mole Workbench" || win.title == "MoleDesktop")
        }) {
            window.makeKeyAndOrderFront(nil)
        }
    }

    func startCleanScreen() {
        cleanScreenActive = true
        cleanScreenController.activate { [weak self] in
            Task { @MainActor in
                self?.cleanScreenActive = false
            }
        }
    }

    func stopCleanScreenIfNeeded() {
        cleanScreenController.deactivate()
    }

    func refreshCurrentView() {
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

    // MARK: - Backward-Compatible Forwarders for Legacy Views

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

    // Telemetry & HUD
    var statusSnapshot: StatusSnapshot { telemetry.snapshot }
    var isRefreshingStatus: Bool { telemetry.isRefreshing }
    var menuBarMetricStyle: MenuBarMetricStyle {
        get { telemetry.menuBarMetricStyle }
        set { telemetry.menuBarMetricStyle = newValue }
    }
    var menuBarLabelText: String { telemetry.menuBarLabelText }
    func refreshStatus() async { await telemetry.refreshNow() }

    // Keep Screen On
    var keepScreenOn: Bool { keepAwake.isActive }
    var keepScreenOnEndsAt: Date? { keepAwake.endsAt }
    var keepScreenOnDurationMinutes: Int? { keepAwake.durationMinutes }
    var keepScreenOnRemainingText: String { keepAwake.remainingText }
    func enableKeepScreenOn(durationMinutes: Int? = nil) { keepAwake.enable(durationMinutes: durationMinutes) }
    func disableKeepScreenOn() { keepAwake.disable() }
    func toggleKeepScreenOn() { keepAwake.toggle() }

    // Storage (Clean + Analyze)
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

    // Software, Maintenance & Whitelist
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
