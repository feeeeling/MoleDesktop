import AppKit
import Foundation
import Observation
import MoleDesktopCore

/// Explicitly separates destructive full app uninstall (`.app` + leftovers) from Trash-First leftover cleanup.
enum UninstallMode: String, CaseIterable, Identifiable, Sendable {
    case removeAppAndLeftovers
    case leftoversOnly

    var id: String { rawValue }

    var title: String {
        self == .removeAppAndLeftovers ? "App & Leftovers" : "Leftovers Only"
    }
}

/// Owns Software (Applications & LaunchAgents), Maintenance (Optimize), Environment, History,
/// live `NSWorkspace` running-app detection (`R3-09`/`R3-10`), immutable execution plans (`R3-01`/`R3-05`),
/// and strictly separated Fail-Closed Protection Whitelists vs Project Scan Roots (`R3-03`).
@Observable
@MainActor
final class SoftwareMaintenanceStore {
    // MARK: - Applications & Uninstall Mode
    var installedApps: [InstalledApp] = []
    var appsLoadState: WorkbenchLoadState = .idle
    var selectedAppID: String?
    var selectedAppLeftovers: [AppLeftover] = []
    var leftoverBytesByAppID: [String: Int64] = [:]
    var uninstallMode: UninstallMode = .removeAppAndLeftovers
    var isLoadingApps = false
    var isLoadingLeftovers = false
    var isExecutingUninstall = false
    var isCancellingUninstall = false
    var softwareSearchText = ""
    /// Dedicated search text for Launch Items so Applications filter never leaks into Launch Items (`R3-15`).
    var launchItemsSearchText = ""
    var softwareFeedback: WorkbenchFeedbackBanner?
    var lastUninstallOutcomes: [SafeTrashOutcome] = []
    var lastUninstallReceipt: UninstallExecutionReceipt?
    var pendingUninstallPlan: UninstallExecutionPlan?
    var permissionDeniedRetryPlan: UninstallExecutionPlan?
    var selectedAppRunningInstances: [RunningAppDescriptor] = []
    /// Monotonic counter incremented ONLY after a new `installedApps` list is committed (`R3-18`).
    var appsRefreshToken: Int = 0
    var appsReadErrors: [String] = []
    var selectedAppLeftoverReadErrors: [String] = []
    var launchAgentsReadErrors: [String] = []

    // MARK: - LaunchAgents (Read-Only Diagnostics & Orphan Alerts)
    var launchAgents: [LaunchAgentEntry] = []
    var launchAgentsLoadState: WorkbenchLoadState = .idle
    var isLoadingLaunchAgents = false
    var focusedLaunchAgentID: String?

    // MARK: - Maintenance (Optimize) (`R3-01`, `R3-10`)
    var optimizeResult: OptimizeScanResult?
    var optimizeLoadState: WorkbenchLoadState = .idle
    var optimizeLogs: [String] = []
    var isScanningOptimize = false
    var isExecutingOptimize = false
    var optimizeFeedback: WorkbenchFeedbackBanner?
    var optimizeScanWarning: WorkbenchFeedbackBanner?
    var isOptimizePreviewStaleAfterFailure: Bool = false
    var excludedMaintenanceTaskIDs: Set<String> = []
    var pendingMaintenancePlan: MaintenanceExecutionPlan?
    var lastMaintenanceReceipt: MaintenanceExecutionReceipt?
    var liveRunningDatabaseApps: [RunningAppDescriptor] = []
    /// Optional deterministic override used exclusively by the offline documentation renderer dataset.
    var simulatedRunningDatabaseApps: [RunningAppDescriptor]? = nil

    // MARK: - Environment, History & Separated Protection vs Scan Roots (`R3-03`, `R3-19`)
    var environmentInfo: MoleEnvironmentInfo = MoleEnvironmentInfo()
    var isCheckingEnvironment = false
    var historySnapshot: MoleHistorySnapshot?
    var historyLoadState: WorkbenchLoadState = .idle
    var cleanProtectionPaths: [String] = []
    var optimizeProtectionPaths: [String] = []
    var uninstallProtectionPaths: [String] = []
    var cleanWhitelistOutcome: WhitelistLoadOutcome = .unconfigured(filePath: "")
    var optimizeWhitelistOutcome: WhitelistLoadOutcome = .unconfigured(filePath: "")
    var uninstallWhitelistOutcome: WhitelistLoadOutcome = .unconfigured(filePath: "")
    var projectScanRootsOutcome: WhitelistLoadOutcome = .unconfigured(filePath: "")
    var projectScanRoots: [ProjectScanRoot] = []
    var configuredProjectScanRootPaths: [String] = []

    // Legacy Settings bridge
    var selectedWhitelistKind: WhitelistKind = .clean
    var newWhitelistPattern: String = ""

    @ObservationIgnored let cli: MoleCLI
    @ObservationIgnored let softwareService: SoftwareService
    @ObservationIgnored let optimizeService: OptimizeService
    @ObservationIgnored let whitelistService: WhitelistService
    @ObservationIgnored var appsLoadTask: Task<Void, Never>?
    @ObservationIgnored var leftoverTask: Task<Void, Never>?
    @ObservationIgnored var uninstallTask: Task<Void, Never>?
    @ObservationIgnored var uninstallWorkerTask: Task<(UninstallExecutionReceipt, Bool), Never>?
    @ObservationIgnored var launchAgentsTask: Task<Void, Never>?
    @ObservationIgnored var optimizeScanTask: Task<Void, Never>?
    @ObservationIgnored var optimizeExecuteTask: Task<Void, Never>?
    @ObservationIgnored var appsLoadGeneration: UInt64 = 0
    @ObservationIgnored var leftoverGeneration: UInt64 = 0
    @ObservationIgnored var onProjectScanRootsChanged: (() -> Void)?
    @ObservationIgnored var onCleanWhitelistMutated: (() -> Void)?
    @ObservationIgnored private var workspaceObservers: [NSObjectProtocol] = []

    init(
        cli: MoleCLI = .shared,
        softwareService: SoftwareService = SoftwareService(),
        optimizeService: OptimizeService = OptimizeService(),
        whitelistService: WhitelistService = WhitelistService()
    ) {
        self.cli = cli
        self.softwareService = softwareService
        self.optimizeService = optimizeService
        self.whitelistService = whitelistService
        reloadProtectionAndScanConfig()
        refreshRunningApplicationsStatus()
        installWorkspaceObservers()
    }

    deinit {
        appsLoadTask?.cancel()
        leftoverTask?.cancel()
        uninstallWorkerTask?.cancel()
        uninstallTask?.cancel()
        launchAgentsTask?.cancel()
        optimizeScanTask?.cancel()
        optimizeExecuteTask?.cancel()
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    private func installWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        let launchObs = center.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshRunningApplicationsStatus() }
        }
        let terminateObs = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshRunningApplicationsStatus() }
        }
        workspaceObservers = [launchObs, terminateObs]
    }

    func refreshRunningApplicationsStatus() {
        if let simulated = simulatedRunningDatabaseApps {
            liveRunningDatabaseApps = simulated
        } else {
            liveRunningDatabaseApps = optimizeService.detectRunningDatabaseApps()
        }
        if let app = selectedApp {
            selectedAppRunningInstances = softwareService.detectRunningInstances(of: app)
        } else {
            selectedAppRunningInstances = []
        }
        // R3-01: Keep open maintenance confirmation sheet synchronized with live app launches/quits
        if pendingMaintenancePlan != nil, let result = optimizeResult {
            pendingMaintenancePlan = buildMaintenancePlan(for: result)
        }
    }

    /// Releases heavy transient caches when the main workbench window closes while idle.
    func releaseTransientCachesWhenWindowClosed() {
        if !isScanningOptimize && !isExecutingOptimize && optimizeLogs.count > 120 {
            optimizeLogs.removeAll(keepingCapacity: false)
        }
        if !isLoadingApps && !isExecutingUninstall {
            SoftwareAppIconView.IconCache.shared.clearAll()
        }
    }

    // MARK: - Computed Software Projections

    var filteredApps: [InstalledApp] {
        let q = softwareSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return installedApps }
        return installedApps.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.bundleID.localizedCaseInsensitiveContains(q)
        }
    }

    var selectedApp: InstalledApp? { installedApps.first(where: { $0.id == selectedAppID }) }

    /// True when the currently selected application is hidden by the active search query (`R3-18`).
    var isSelectedAppHiddenByFilter: Bool {
        guard let selected = selectedApp else { return false }
        return !filteredApps.contains(where: { $0.id == selected.id })
    }

    var includesAppBundleInSelection: Bool { selectedAppLeftovers.contains { $0.kind == .appBundle && $0.isSelected } }

    /// LaunchAgents with `.missing` executable OR `.unreadable` plist require attention (`R3-21`).
    var attentionLaunchAgents: [LaunchAgentEntry] { launchAgents.filter { $0.binaryStatus != .verified } }
    var orphanedLaunchAgents: [LaunchAgentEntry] { attentionLaunchAgents }

    /// Pins missing & unreadable LaunchAgents to the top for immediate triage without ever deleting them automatically (`R3-21`).
    var sortedLaunchAgents: [LaunchAgentEntry] {
        launchAgents.sorted { lhs, rhs in
            let lRank = lhs.binaryStatus == .verified ? 2 : (lhs.binaryStatus == .unreadable ? 0 : 1)
            let rRank = rhs.binaryStatus == .verified ? 2 : (rhs.binaryStatus == .unreadable ? 0 : 1)
            if lRank != rRank { return lRank < rRank }
            if lhs.scope != rhs.scope { return lhs.scope < rhs.scope }
            return lhs.label.localizedCaseInsensitiveCompare(rhs.label) == .orderedAscending
        }
    }

    // MARK: - Applications & Leftovers (`R3-05`, `R3-07`, `R3-09`, `R3-18`)

    func loadSoftwareDataIfNeeded() {
        if installedApps.isEmpty && !isLoadingApps { reloadInstalledApps() }
        if launchAgents.isEmpty && !isLoadingLaunchAgents { reloadLaunchAgents() }
    }

    /// Forces full cache invalidation and rescans installed apps with generation guard (`R3-18`, `R3-19`).
    /// Increments `appsRefreshToken` AFTER committing the new list so background leftover indexing never runs on stale apps.
    func reloadInstalledApps(preserveFeedback: Bool = false) {
        appsLoadTask?.cancel()
        appsLoadGeneration &+= 1
        let gen = appsLoadGeneration
        isLoadingApps = true
        appsLoadState = .loading
        if !preserveFeedback { softwareFeedback = nil }
        leftoverBytesByAppID.removeAll()
        appsReadErrors = []

        let previousSelectedID = selectedAppID
        appsLoadTask = Task { [weak self] in
            guard let self else { return }
            let detailed = await self.softwareService.loadInstalledAppsDetailed()
            guard !Task.isCancelled, self.appsLoadGeneration == gen else { return }
            let apps = detailed.apps
            self.appsReadErrors = detailed.readErrors
            // R3-18: Clear again right before committing the new generation so no in-flight pre-refresh index can persist
            self.leftoverBytesByAppID.removeAll()
            self.installedApps = apps
            self.appsRefreshToken &+= 1
            self.isLoadingApps = false

            if !detailed.readErrors.isEmpty {
                let summary = detailed.readErrors.first ?? "Could not read applications directory."
                self.appsLoadState = apps.isEmpty ? .failed(message: summary) : .partial(detail: summary)
                self.softwareFeedback = WorkbenchFeedbackBanner(
                    "Some application folders could not be read.",
                    details: detailed.readErrors,
                    tone: .warning
                )
            } else {
                self.appsLoadState = apps.isEmpty ? .empty : .loaded
            }

            if let prevID = previousSelectedID, let existing = apps.first(where: { $0.id == prevID }) {
                self.selectApp(existing)
            } else if let first = apps.first {
                self.selectApp(first)
            } else {
                self.selectedAppID = nil
                self.selectedAppLeftovers = []
                self.selectedAppRunningInstances = []
            }
        }
    }

    func cancelAppsLoad() {
        appsLoadTask?.cancel()
        appsLoadTask = nil
        isLoadingApps = false
        if installedApps.isEmpty { appsLoadState = .cancelled }
    }

    func selectApp(_ app: InstalledApp) {
        selectedAppID = app.id
        selectedAppRunningInstances = softwareService.detectRunningInstances(of: app)
        leftoverTask?.cancel()
        leftoverGeneration &+= 1
        let gen = leftoverGeneration
        let appsGen = appsLoadGeneration
        isLoadingLeftovers = true
        selectedAppLeftovers = []
        selectedAppLeftoverReadErrors = []

        leftoverTask = Task { [weak self] in
            guard let self else { return }
            // R3-19: Preserve & surface leftover directory readErrors instead of discarding them.
            let detailed = await self.softwareService.discoverLeftoversDetailed(for: app)
            guard !Task.isCancelled,
                  self.leftoverGeneration == gen,
                  self.appsLoadGeneration == appsGen,
                  self.selectedAppID == app.id
            else { return }
            let items = detailed.leftovers
            self.selectedAppLeftoverReadErrors = detailed.readErrors
            self.selectedAppLeftovers = items
            self.applyUninstallMode(self.uninstallMode)
            self.leftoverBytesByAppID[app.id] = items
                .filter { $0.kind != .appBundle }
                .reduce(Int64(0)) { $0 + $1.sizeBytes }
            self.selectedAppRunningInstances = self.softwareService.detectRunningInstances(of: app)
            self.isLoadingLeftovers = false
        }
    }

    func applyUninstallMode(_ mode: UninstallMode) {
        uninstallMode = mode
        for idx in selectedAppLeftovers.indices where selectedAppLeftovers[idx].kind == .appBundle {
            selectedAppLeftovers[idx].isSelected = (mode == .removeAppAndLeftovers)
        }
    }

    func toggleLeftover(_ id: String) {
        guard let idx = selectedAppLeftovers.firstIndex(where: { $0.id == id }) else { return }
        selectedAppLeftovers[idx].isSelected.toggle()
        uninstallMode = includesAppBundleInSelection ? .removeAppAndLeftovers : .leftoversOnly
    }

    /// Freezes an immutable `UninstallExecutionPlan` using Core's Fail-Closed `uninstallProtection` whitelist
    /// and live `NSWorkspace` running-app check (`R3-05`, `R3-09`).
    func requestUninstallConfirmation() {
        guard let app = selectedApp else { return }
        reloadProtectionAndScanConfig()
        refreshRunningApplicationsStatus()
        pendingUninstallPlan = softwareService.prepareUninstallPlan(for: app, leftovers: selectedAppLeftovers)
    }

    /// Re-evaluates running status and whitelist rules inside an open uninstall confirmation sheet (`R3-09`).
    func recheckPendingUninstallPlan() {
        guard let current = pendingUninstallPlan else { return }
        reloadProtectionAndScanConfig()
        refreshRunningApplicationsStatus()
        pendingUninstallPlan = softwareService.prepareUninstallPlan(for: current.app, leftovers: selectedAppLeftovers)
    }

    /// True when the last uninstall attempt hit at least one macOS permission restriction.
    var lastUninstallHadPermissionDenied: Bool {
        lastUninstallOutcomes.contains {
            if case .permissionDenied = $0 { return true }
            return false
        } || (lastUninstallReceipt?.plan.blockedItems.contains {
            if case .permissionDenied = $0.reason { return true }
            return false
        } ?? false)
    }

    /// True when any permission-denied item resides inside a TCC App-Data protected container.
    var lastUninstallDeniedInsideContainers: Bool {
        let paths = lastUninstallOutcomes.compactMap { outcome -> String? in
            if case .permissionDenied(let path, _) = outcome { return path }
            return nil
        }
        return paths.contains {
            $0.contains("/Library/Containers/") || $0.contains("/Library/Group Containers/")
        }
    }

    /// Commits the exact frozen `UninstallExecutionPlan` approved by the user with cooperative cancellation (`R3-05`, `R3-07`, `R3-08`, `R3-09`, `R4-01`).
    /// Uses `PathSafetyGuard.interactiveTrashExecutor` (direct `FileManager.trashItem` with automatic Finder fallback on permission denied).
    func commitUninstallPlan(_ plan: UninstallExecutionPlan) {
        executeUninstallPlan(plan, useAdministratorPrivileges: false)
    }

    /// Retries only the remaining permission-denied items from the last uninstall using a single native macOS administrator authorization prompt.
    func retryPermissionDeniedWithAdministratorPrivileges() {
        guard let retryPlan = permissionDeniedRetryPlan, !isExecutingUninstall else { return }
        executeUninstallPlan(retryPlan, useAdministratorPrivileges: true)
    }

    func openAppManagementSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles") {
            NSWorkspace.shared.open(url)
        }
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    private func executeUninstallPlan(_ plan: UninstallExecutionPlan, useAdministratorPrivileges: Bool) {
        guard !isExecutingUninstall else { return }
        isExecutingUninstall = true
        isCancellingUninstall = false
        permissionDeniedRetryPlan = nil

        let service = softwareService
        uninstallWorkerTask?.cancel()
        uninstallTask?.cancel()
        uninstallTask = Task { [weak self] in
            guard let self else { return }
            let worker = Task.detached(priority: .userInitiated) { () -> (UninstallExecutionReceipt, Bool) in
                let receipt: UninstallExecutionReceipt
                if useAdministratorPrivileges {
                    receipt = service.commitUninstallPlanWithAdministratorPrivileges(plan)
                } else {
                    receipt = service.commitUninstallPlan(
                        plan,
                        trashExecutor: PathSafetyGuard.interactiveTrashExecutor
                    )
                }
                let wasCancelled = Task.isCancelled
                return (receipt, wasCancelled)
            }
            self.uninstallWorkerTask = worker

            let (receipt, wasCancelled) = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }

            self.uninstallWorkerTask = nil
            self.isExecutingUninstall = false
            self.isCancellingUninstall = false
            self.lastUninstallReceipt = receipt
            self.lastUninstallOutcomes = receipt.batchReport.outcomes

            if receipt.didAbortBeforeTrash {
                // Re-present refreshed plan with live blocker reasons rather than failing silently
                let reasons = receipt.blockedByCommitPreflight.map(\.userFacingExplanation)
                self.softwareFeedback = WorkbenchFeedbackBanner(
                    "Uninstall paused before moving files to Trash.",
                    details: reasons,
                    tone: .warning
                )
                self.recheckPendingUninstallPlan()
                return
            }

            self.pendingUninstallPlan = nil
            let report = receipt.batchReport
            let modeLabel = plan.includesAppBundle ? "app & leftovers" : "leftovers"
            let reasons = report.failureReasons

            // Capture remaining permission-denied items for optional one-click administrator retry
            let deniedPaths = Set(report.outcomes.compactMap { outcome -> String? in
                if case .permissionDenied(let path, _) = outcome { return path }
                return nil
            })
            if !deniedPaths.isEmpty {
                let retryReadyItems = plan.readyItems.filter { deniedPaths.contains($0.standardizedPath) }
                if !retryReadyItems.isEmpty {
                    self.permissionDeniedRetryPlan = UninstallExecutionPlan(
                        app: plan.app,
                        readyItems: retryReadyItems,
                        blockedItems: [],
                        runningInstances: [],
                        frozenUninstallWhitelist: plan.frozenUninstallWhitelist,
                        commitBlockReasons: []
                    )
                }
            }

            let msg: String
            if wasCancelled {
                let remaining = max(0, plan.readyItems.count - report.outcomes.count)
                msg = "Uninstall cancelled after moving \(ByteFormatting.pluralized(report.trashedCount, singular: "item")) to Trash (\(ByteFormatting.format(report.freedBytes))); \(remaining) not processed."
            } else if reasons.isEmpty && report.trashedCount > 0 {
                msg = "Moved \(ByteFormatting.pluralized(report.trashedCount, singular: "\(modeLabel) item")) for \(plan.app.name) to Trash (\(ByteFormatting.format(report.freedBytes)))."
            } else if !deniedPaths.isEmpty && report.trashedCount == 0 {
                msg = "macOS permission restricted moving \(plan.app.name) to Trash. Grant App Management or retry with administrator privileges."
            } else if report.trashedCount == 0 {
                msg = reasons.first ?? "No items for \(plan.app.name) were moved to Trash."
            } else {
                msg = "Moved \(ByteFormatting.pluralized(report.trashedCount, singular: "item")) for \(plan.app.name) (\(ByteFormatting.format(report.freedBytes))); \(reasons.count) blocked or failed."
            }

            self.softwareFeedback = WorkbenchFeedbackBanner(
                msg,
                details: reasons,
                tone: (!wasCancelled && reasons.isEmpty && report.trashedCount > 0) ? .success : .warning
            )

            if !FileManager.default.fileExists(atPath: plan.app.path) {
                self.installedApps.removeAll { $0.id == plan.app.id }
                self.leftoverBytesByAppID.removeValue(forKey: plan.app.id)
                self.selectedAppID = self.installedApps.first?.id
                if let next = self.selectedApp { self.selectApp(next) }
                else {
                    self.selectedAppLeftovers = []
                    self.selectedAppRunningInstances = []
                }
            } else {
                self.selectApp(plan.app)
            }
        }
    }

    func cancelActiveUninstall() {
        isCancellingUninstall = true
        uninstallWorkerTask?.cancel()
        uninstallTask?.cancel()
    }

    func trashSelectedAppAndLeftovers() {
        guard let app = selectedApp else { return }
        let plan = softwareService.prepareUninstallPlan(for: app, leftovers: selectedAppLeftovers)
        commitUninstallPlan(plan)
    }

    // MARK: - LaunchAgents (Inspect Only)

    func reloadLaunchAgents() {
        launchAgentsTask?.cancel()
        isLoadingLaunchAgents = true
        launchAgentsLoadState = .loading
        launchAgentsReadErrors = []

        launchAgentsTask = Task { [weak self] in
            guard let self else { return }
            let detailed = await Task.detached(priority: .userInitiated) { [service = self.softwareService] in
                service.loadLaunchAgentsDetailed()
            }.value
            guard !Task.isCancelled else { return }
            self.launchAgents = detailed.agents
            self.launchAgentsReadErrors = detailed.readErrors
            self.isLoadingLaunchAgents = false
            if !detailed.readErrors.isEmpty {
                let firstErr = detailed.readErrors.first ?? "Could not read LaunchAgents directory."
                self.launchAgentsLoadState = detailed.agents.isEmpty ? .failed(message: firstErr) : .partial(detail: firstErr)
            } else {
                self.launchAgentsLoadState = detailed.agents.isEmpty ? .empty : .loaded
            }
        }
    }

    func cancelLaunchAgentsLoad() {
        launchAgentsTask?.cancel()
        launchAgentsTask = nil
        isLoadingLaunchAgents = false
        if launchAgents.isEmpty { launchAgentsLoadState = .cancelled }
    }

    func revealLaunchAgentInFinder(_ agent: LaunchAgentEntry) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: agent.plistPath)])
    }
}
