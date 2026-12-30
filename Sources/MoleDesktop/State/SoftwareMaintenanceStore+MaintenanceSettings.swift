import AppKit
import Foundation
import MoleDesktopCore

extension SoftwareMaintenanceStore {
    // MARK: - Maintenance (Optimize) Immutable Plan, Preflight Recheck & Execution (`R3-01`, `R3-06`, `R3-10`)

    /// Builds a truthful `MaintenanceExecutionPlan` reflecting Core's `executionScopeCapability`,
    /// `whitelist_optimize` Fail-Closed status, `excludedMaintenanceTaskIDs`, and live `NSWorkspace` database apps.
    func buildMaintenancePlan(for result: OptimizeScanResult) -> MaintenanceExecutionPlan {
        if let simulated = simulatedRunningDatabaseApps {
            // Deterministic inspector wrapper for offline documentation rendering without mutating Core logic
            struct FixedRunningAppInspector: RunningApplicationInspecting {
                let apps: [RunningAppDescriptor]
                func runningApplications() -> [RunningAppDescriptor] { apps }
            }
            let svc = OptimizeService(
                cli: cli,
                whitelistService: whitelistService,
                runningAppInspector: FixedRunningAppInspector(apps: simulated),
                executionScopeCapability: result.executionScopeCapability
            )
            return svc.prepareExecutionPlan(from: result, excludedTaskIDs: excludedMaintenanceTaskIDs)
        }
        return optimizeService.prepareExecutionPlan(from: result, excludedTaskIDs: excludedMaintenanceTaskIDs)
    }

    var currentMaintenancePlan: MaintenanceExecutionPlan? {
        guard let result = optimizeResult else { return nil }
        return buildMaintenancePlan(for: result)
    }

    var runningAppsToCloseBeforeSQLiteMaintenance: [String] {
        liveRunningDatabaseApps.map(\.displayName)
    }

    func toggleMaintenanceTaskExclusion(_ task: OptimizeTaskItem) {
        guard task.outcome == .wouldApply else { return }
        if excludedMaintenanceTaskIDs.contains(task.actionID) || excludedMaintenanceTaskIDs.contains(task.id) {
            excludedMaintenanceTaskIDs.remove(task.actionID)
            excludedMaintenanceTaskIDs.remove(task.id)
        } else {
            excludedMaintenanceTaskIDs.insert(task.actionID)
        }
    }

    func clearMaintenanceExclusions() {
        excludedMaintenanceTaskIDs.removeAll()
    }

    /// Persists the excluded or database-blocked task action IDs to `~/.config/mole/whitelist_optimize`
    /// so `mo optimize` CLI deterministically skips them (`R3-01`).
    func persistMaintenanceExclusionsToWhitelist(_ actionIDs: [String]) {
        guard !actionIDs.isEmpty else { return }
        do {
            try optimizeService.persistTaskExclusionsToOptimizeWhitelist(actionIDs)
            for id in actionIDs {
                excludedMaintenanceTaskIDs.remove(id)
            }
            reloadProtectionAndScanConfig()
            optimizeFeedback = WorkbenchFeedbackBanner(
                "Saved \(ByteFormatting.pluralized(actionIDs.count, singular: "exclusion")) to Maintenance Protection Whitelist.",
                detail: "Excluded tasks will now be skipped by Mole CLI during maintenance.",
                tone: .success
            )
        } catch {
            optimizeFeedback = WorkbenchFeedbackBanner(
                "Could not update Maintenance Protection Whitelist.",
                detail: error.localizedDescription,
                tone: .error
            )
        }
    }

    func requestMaintenanceConfirmation() {
        guard !isOptimizePreviewStaleAfterFailure else {
            optimizeScanWarning = WorkbenchFeedbackBanner(
                "Maintenance preview is invalidated after a failed scan.",
                detail: "Run Preview Checks before applying system optimizations.",
                tone: .warning
            )
            return
        }
        guard let result = optimizeResult else { return }
        reloadProtectionAndScanConfig()
        refreshRunningApplicationsStatus()
        pendingMaintenancePlan = buildMaintenancePlan(for: result)
    }

    func recheckPendingMaintenancePlan() -> MaintenancePreflightRecheckResult? {
        reloadProtectionAndScanConfig()
        refreshRunningApplicationsStatus()
        if let result = optimizeResult {
            let refreshed = buildMaintenancePlan(for: result)
            pendingMaintenancePlan = refreshed
            return optimizeService.recheckBeforeExecute(plan: refreshed)
        }
        return nil
    }

    /// Re-runs dry-run preview after closing database apps so confirmation checklist reflects real CLI scope (`R3-01`).
    func refreshDryRunFromConfirmation() {
        pendingMaintenancePlan = nil
        scanOptimizeDryRun(preserveFeedback: false)
    }

    func scanOptimizeDryRun(preserveFeedback: Bool = false) {
        guard !isScanningOptimize && !isExecutingOptimize else { return }
        optimizeScanTask?.cancel()
        isScanningOptimize = true
        optimizeLoadState = .loading
        if !preserveFeedback { optimizeFeedback = nil }
        optimizeScanWarning = nil
        optimizeLogs = ["$ mo optimize --dry-run"]
        reloadProtectionAndScanConfig()
        refreshRunningApplicationsStatus()

        optimizeScanTask = Task { [weak self] in
            guard let self else { return }
            do {
                let res = try await self.optimizeService.runDryRun { [weak self] line in
                    Task { @MainActor in self?.optimizeLogs.append(line) }
                }
                guard !Task.isCancelled else { return }
                self.isOptimizePreviewStaleAfterFailure = false
                self.optimizeScanWarning = nil
                self.optimizeResult = res
                self.excludedMaintenanceTaskIDs.removeAll()
                self.optimizeLoadState = res.tasks.isEmpty ? .empty : .loaded
            } catch is CancellationError {
                self.optimizeLoadState = self.optimizeResult == nil ? .cancelled : .loaded
            } catch let cliError as MoleCLIError where cliError == .cancelled {
                self.optimizeLoadState = self.optimizeResult == nil ? .cancelled : .loaded
            } catch {
                // R3-06: Invalidate stale preview & close pending plan on scan failure
                self.isOptimizePreviewStaleAfterFailure = true
                self.pendingMaintenancePlan = nil
                self.optimizeLoadState = .failed(message: error.localizedDescription)
                let warning = WorkbenchFeedbackBanner(
                    "Maintenance preview failed.",
                    detail: error.localizedDescription,
                    tone: .error
                )
                if preserveFeedback && self.optimizeFeedback != nil {
                    self.optimizeScanWarning = warning
                } else {
                    self.optimizeScanWarning = warning
                }
            }
            self.isScanningOptimize = false
        }
    }

    func cancelOptimizeScan() {
        optimizeScanTask?.cancel()
        optimizeScanTask = nil
        isScanningOptimize = false
        if optimizeResult == nil { optimizeLoadState = .cancelled }
    }

    /// Commits a frozen `MaintenanceExecutionPlan` with instant pre-commit recheck and strict exit-code handling (`R3-01`, `R3-06`, `R3-10`).
    func commitMaintenancePlan(_ plan: MaintenanceExecutionPlan) {
        guard !isExecutingOptimize && !isScanningOptimize else { return }
        optimizeExecuteTask?.cancel()
        isExecutingOptimize = true
        optimizeLogs.append(contentsOf: ["", "$ mo optimize"])

        optimizeExecuteTask = Task { [weak self] in
            guard let self else { return }
            do {
                let receipt = try await self.optimizeService.execute(plan: plan) { [weak self] line in
                    Task { @MainActor in self?.optimizeLogs.append(line) }
                }
                self.lastMaintenanceReceipt = receipt
                self.optimizeResult = receipt.scanResult
                self.pendingMaintenancePlan = nil
                self.excludedMaintenanceTaskIDs.removeAll()
                self.isExecutingOptimize = false

                if receipt.completedWithoutFailures {
                    self.optimizeFeedback = WorkbenchFeedbackBanner(
                        "System maintenance completed: \(ByteFormatting.pluralized(receipt.appliedTasks.count, singular: "task")) applied.",
                        detail: receipt.scanResult.summaryHeadline.isEmpty ? nil : receipt.scanResult.summaryHeadline,
                        tone: .success
                    )
                } else if let abnormalReason = receipt.abnormalRunExplanation {
                    // R3-06: Zero tasks, all skipped/unavailable, unparsed output, or scope mismatch MUST NEVER show green success
                    let headline = receipt.appliedTasks.isEmpty
                        ? "Maintenance completed with no verified changes applied."
                        : "Maintenance completed with scope mismatch against confirmed plan."
                    self.optimizeFeedback = WorkbenchFeedbackBanner(
                        headline,
                        detail: abnormalReason,
                        tone: .warning
                    )
                } else {
                    var details: [String] = []
                    details.append(contentsOf: receipt.failedTasks.map { "Failed · \($0.title): \($0.description)" })
                    details.append(contentsOf: receipt.attentionTasks.map { "Needs Attention · \($0.title): \($0.description)" })
                    let failedPhrase = ByteFormatting.pluralized(receipt.failedTasks.count, singular: "failed item")
                    let attentionPhrase = ByteFormatting.pluralized(receipt.attentionTasks.count, singular: "attention item")
                    self.optimizeFeedback = WorkbenchFeedbackBanner(
                        "Maintenance finished with \(failedPhrase) and \(attentionPhrase).",
                        details: details,
                        tone: receipt.failedTasks.isEmpty ? .warning : .error
                    )
                }
                self.refreshEnvironment()
            } catch let execError as OptimizeExecutionError {
                self.isExecutingOptimize = false
                self.refreshRunningApplicationsStatus()
                if let result = self.optimizeResult {
                    self.pendingMaintenancePlan = self.buildMaintenancePlan(for: result)
                }
                self.optimizeFeedback = WorkbenchFeedbackBanner(
                    "Maintenance paused by pre-commit safety check.",
                    detail: execError.localizedDescription,
                    tone: .warning
                )
            } catch is CancellationError {
                self.isExecutingOptimize = false
                self.pendingMaintenancePlan = nil
                self.optimizeFeedback = WorkbenchFeedbackBanner("Maintenance execution was cancelled.", tone: .warning)
            } catch let cliError as MoleCLIError where cliError == .cancelled {
                self.isExecutingOptimize = false
                self.pendingMaintenancePlan = nil
                self.optimizeFeedback = WorkbenchFeedbackBanner("Maintenance execution was cancelled.", tone: .warning)
            } catch {
                self.isExecutingOptimize = false
                self.pendingMaintenancePlan = nil
                self.optimizeFeedback = WorkbenchFeedbackBanner(
                    "Maintenance execution failed.",
                    detail: error.localizedDescription,
                    tone: .error
                )
            }
        }
    }

    func cancelOptimizeExecution() {
        optimizeExecuteTask?.cancel()
        optimizeExecuteTask = nil
    }

    func executeOptimize() {
        guard let result = optimizeResult else { return }
        let plan = buildMaintenancePlan(for: result)
        commitMaintenancePlan(plan)
    }

    // MARK: - Environment, History (`R3-19`) & Separated Protection vs Scan Roots (`R3-03`)

    func refreshEnvironment() {
        Task {
            isCheckingEnvironment = true
            historyLoadState = .loading
            environmentInfo = await cli.inspectEnvironment()
            do {
                let snapshot = try await optimizeService.loadHistoryThrowing(limit: 20)
                historySnapshot = snapshot
                let hasSessions = !(snapshot.sessions ?? []).isEmpty
                historyLoadState = hasSessions ? .loaded : .empty
            } catch {
                historySnapshot = nil
                historyLoadState = .failed(message: error.localizedDescription)
            }
            isCheckingEnvironment = false
        }
    }

    func reloadProtectionAndScanConfig() {
        cleanWhitelistOutcome = whitelistService.loadCleanProtectionOutcome()
        optimizeWhitelistOutcome = whitelistService.loadOptimizeProtectionOutcome()
        uninstallWhitelistOutcome = whitelistService.loadUninstallProtectionOutcome()
        projectScanRootsOutcome = whitelistService.loadConfiguredProjectScanRootsOutcome()

        // R3-03: Never wipe last known valid protection rules to [] when a config file becomes unreadable;
        // fail-closed blocking remains enforced via `*WhitelistOutcome` and `whitelistLoadErrors`.
        if let clean = try? cleanWhitelistOutcome.patternsOrThrow() {
            cleanProtectionPaths = clean
        }
        if let opt = try? optimizeWhitelistOutcome.patternsOrThrow() {
            optimizeProtectionPaths = opt
        }
        if let uninstall = try? uninstallWhitelistOutcome.patternsOrThrow() {
            uninstallProtectionPaths = uninstall
        }
        if let configuredRoots = try? projectScanRootsOutcome.patternsOrThrow() {
            configuredProjectScanRootPaths = configuredRoots
            projectScanRoots = whitelistService.loadProjectScanRoots(includeDefaultFallback: true)
        }
    }

    var whitelistLoadErrors: [WhitelistLoadError] {
        [cleanWhitelistOutcome, optimizeWhitelistOutcome, uninstallWhitelistOutcome, projectScanRootsOutcome]
            .compactMap(\.failureError)
    }

    func addCleanProtectionPath(_ path: String) throws {
        try whitelistService.addCleanProtectionPath(path)
        reloadProtectionAndScanConfig()
        onCleanWhitelistMutated?()
    }

    func removeCleanProtectionPath(_ path: String) throws {
        try whitelistService.removeCleanProtectionPath(path)
        reloadProtectionAndScanConfig()
        onCleanWhitelistMutated?()
    }

    func addOptimizeProtectionPath(_ path: String) throws {
        try whitelistService.addOptimizeProtectionPath(path)
        reloadProtectionAndScanConfig()
    }

    func removeOptimizeProtectionPath(_ path: String) throws {
        try whitelistService.removeOptimizeProtectionPath(path)
        reloadProtectionAndScanConfig()
    }

    func addUninstallProtectionPath(_ path: String) throws {
        try whitelistService.addUninstallProtectionPath(path)
        reloadProtectionAndScanConfig()
    }

    func removeUninstallProtectionPath(_ path: String) throws {
        try whitelistService.removeUninstallProtectionPath(path)
        reloadProtectionAndScanConfig()
    }

    func addProjectScanRoot(_ path: String) throws {
        try whitelistService.addProjectScanRoot(path)
        reloadProtectionAndScanConfig()
        onProjectScanRootsChanged?()
    }

    func removeProjectScanRoot(_ path: String) throws {
        try whitelistService.removeProjectScanRoot(path)
        reloadProtectionAndScanConfig()
        onProjectScanRootsChanged?()
    }

    // MARK: - Legacy Phase 0–5 Settings Bridges

    var legacyWhitelistEntries: [WhitelistEntry] {
        (selectedWhitelistKind == .clean ? cleanProtectionPaths : optimizeProtectionPaths)
            .map { WhitelistEntry(pattern: $0) }
    }

    var legacyCurrentWhitelistPath: String {
        whitelistService.filePath(for: selectedWhitelistKind)
    }

    func addLegacyWhitelistPattern() {
        let pattern = newWhitelistPattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pattern.isEmpty else { return }
        try? whitelistService.addPattern(pattern, kind: selectedWhitelistKind)
        newWhitelistPattern = ""
        reloadProtectionAndScanConfig()
    }

    func removeLegacyWhitelistEntry(_ entry: WhitelistEntry) {
        try? whitelistService.removePattern(entry.pattern, kind: selectedWhitelistKind)
        reloadProtectionAndScanConfig()
    }
}
