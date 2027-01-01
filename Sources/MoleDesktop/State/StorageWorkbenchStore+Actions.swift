import Foundation
import MoleDesktopCore

extension StorageWorkbenchStore {
    // MARK: - Caches Scan, Immutable Plan Freezing & Cancellable Execution (`R3-02`..`R3-08`)

    func scanCleanDryRun(preserveFeedback: Bool = false) {
        guard !isScanningClean && !isExecutingClean && !isExecutingDeepClean else { return }
        cleanScanTask?.cancel()
        cleanGeneration &+= 1
        let gen = cleanGeneration
        isScanningClean = true
        cleanLoadState = .loading
        if !preserveFeedback {
            feedbackBanner = nil
            isFeedbackBannerMirroredByReceipt = false
        }
        scanWarningBanner = nil
        cleanLogs = ["$ mo clean --dry-run"]
        reloadCleanProtectionRules()

        cleanScanTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await self.cleanService.runDryRunScan { [weak self] line in
                    Task { @MainActor in self?.cleanLogs.append(line) }
                }
                guard !Task.isCancelled, self.cleanGeneration == gen else { return }
                self.isCleanPreviewStaleAfterFailure = false
                self.scanWarningBanner = nil
                self.cleanResult = result
                self.selectedEntryPaths = Set(result.allSelectedFiles.map(\.path))
                self.syncSelectionAgainstProtectionRules()
                self.forceExpandAllEntries = false
                self.showSelectedOnly = false

                if let first = result.categories.first(where: \.hasCleanableContent) ?? result.categories.first {
                    self.focusedCategoryID = first.id
                    self.expandedCategoryIDs = [first.id]
                    self.focusedEntryPath = first.files.first?.path
                } else {
                    self.focusedCategoryID = nil
                    self.expandedCategoryIDs = []
                    self.focusedEntryPath = nil
                }

                if result.categories.isEmpty && result.potentialSpaceBytes == 0 {
                    self.cleanLoadState = .empty
                } else if result.staleDetailListRejected {
                    self.cleanLoadState = .partial(detail: "Stale cache detail file was rejected; only freshly verified summary items are shown.")
                } else {
                    self.cleanLoadState = .loaded
                }
                self.isScanningClean = false
            } catch is CancellationError {
                guard self.cleanGeneration == gen else { return }
                self.isScanningClean = false
                self.cleanLoadState = self.cleanResult == nil ? .cancelled : .loaded
            } catch let cliError as MoleCLIError where cliError == .cancelled {
                guard self.cleanGeneration == gen else { return }
                self.isScanningClean = false
                self.cleanLoadState = self.cleanResult == nil ? .cancelled : .loaded
            } catch {
                guard self.cleanGeneration == gen else { return }
                self.isScanningClean = false
                // R3-06: Invalidate stale preview & cancel any open plan on scan failure
                self.isCleanPreviewStaleAfterFailure = true
                self.pendingTrashPlan = nil
                self.isTrashConfirmationPresented = false
                self.cleanLoadState = .failed(message: error.localizedDescription)
                // R3-08: Never overwrite an existing execution receipt when a post-commit auto-rescan fails!
                let errBanner = WorkbenchFeedbackBanner(
                    preserveFeedback ? "Post-cleanup refresh scan failed (prior preview invalidated)." : "Cache preview scan failed.",
                    detail: error.localizedDescription,
                    tone: .error
                )
                if preserveFeedback && self.feedbackBanner != nil {
                    self.scanWarningBanner = errBanner
                } else {
                    self.scanWarningBanner = errBanner
                }
            }
        }
    }

    func cancelCleanScan() {
        cleanScanTask?.cancel()
        cleanScanTask = nil
        isScanningClean = false
        if cleanResult == nil {
            cleanLoadState = .cancelled
        }
    }

    // MARK: - Immutable CleanExecutionPlan Builders (`R3-02`, `R3-03`, `R3-04`)

    @discardableResult
    func revalidateSelectedBeforeCommit(customPaths: [String]? = nil) -> PreCommitValidationReport {
        reloadCleanProtectionRules()
        let paths = customPaths ?? selectedEntries.map(\.path)
        let report = PathSafetyGuard.revalidateBeforeCommit(
            paths: paths,
            whitelist: cleanWhitelistPatterns,
            whitelistOutcome: cleanWhitelistOutcome
        )
        preCommitReport = report
        return report
    }

    /// Freezes a unique immutable `CleanExecutionPlan` for Caches and presents the confirmation sheet.
    func requestTrashConfirmation() {
        guard !isCleanPreviewStaleAfterFailure else {
            scanWarningBanner = WorkbenchFeedbackBanner(
                "Preview is invalidated after a failed scan.",
                detail: "Run a fresh preview scan before moving files to Trash.",
                tone: .warning
            )
            return
        }
        reloadCleanProtectionRules()
        let entries = selectedEntries
        let plan = cleanService.prepareExecutionPlan(from: entries, source: .systemCaches)
        pendingTrashPlan = plan
        isTrashConfirmationPresented = true
    }

    /// Freezes a unique immutable `CleanExecutionPlan` for Installers, consistently excluding items already staged in Caches (`R4-02`).
    func requestInstallersTrashConfirmation() {
        guard !isInstallersPreviewStaleAfterFailure else {
            scanWarningBanner = WorkbenchFeedbackBanner(
                "Installer preview is invalidated after a failed scan.",
                detail: "Rescan Installers before moving items to Trash.",
                tone: .warning
            )
            return
        }
        reloadCleanProtectionRules()
        let plan = cleanService.prepareExecutionPlan(
            from: installers,
            excluding: selectedCachesDeduplicationIndex
        )
        pendingTrashPlan = plan
        isTrashConfirmationPresented = true
    }

    /// Freezes a unique immutable `CleanExecutionPlan` for Build Artifacts.
    func requestPurgeArtifactsTrashConfirmation() {
        guard !isPurgePreviewStaleAfterFailure else {
            scanWarningBanner = WorkbenchFeedbackBanner(
                "Build artifacts preview is invalidated after a failed scan.",
                detail: "Rescan Build Artifacts before moving items to Trash.",
                tone: .warning
            )
            return
        }
        reloadCleanProtectionRules()
        let plan = cleanService.prepareExecutionPlan(from: purgeArtifacts)
        pendingTrashPlan = plan
        isTrashConfirmationPresented = true
    }

    /// Freezes a unique immutable `CleanExecutionPlan` for a single Disk Map node (`R3-17`).
    func requestDiskNodeTrashConfirmation(_ node: DiskNode) {
        guard !node.isUnreadable else {
            analyzeFeedback = WorkbenchFeedbackBanner(
                "Cannot move unreadable directory to Trash.",
                detail: node.readState.errorSummary ?? "macOS permissions prevented inspecting \(node.name).",
                tone: .warning
            )
            return
        }
        if let gen = node.scanGeneration, gen != analyzeGeneration {
            analyzeFeedback = WorkbenchFeedbackBanner(
                "Disk Map scan is outdated.",
                detail: "Rescan before moving \(node.name) to Trash.",
                tone: .warning
            )
            return
        }
        reloadCleanProtectionRules()
        let candidate = CleanExecutionCandidate(
            path: node.path,
            category: "Disk Map",
            sizeBytes: node.sizeBytes,
            scannedIdentity: node.identitySnapshot
        )
        let plan = cleanService.prepareExecutionPlan(
            candidates: [candidate],
            source: .diskMap,
            scanGeneration: node.scanGeneration ?? analyzeGeneration
        )
        pendingTrashPlan = plan
        isTrashConfirmationPresented = true
    }

    /// Commits ONLY the frozen `CleanExecutionPlan` approved in the confirmation sheet (`R3-04`).
    /// Never re-reads mutable checkbox collections. Enforces Disk Map generation freshness (`R3-17`),
    /// propagates true cooperative cancellation into the detached worker task (`R3-07`), and preserves
    /// full per-item receipts across post-commit rescans (`R3-08`).
    func commitTrashPlan(_ plan: CleanExecutionPlan) {
        guard !isExecutingClean && !isExecutingDeepClean else { return }
        if plan.source == .diskMap && !plan.isGenerationCurrent(analyzeGeneration) {
            pendingTrashPlan = nil
            isTrashConfirmationPresented = false
            analyzeFeedback = WorkbenchFeedbackBanner(
                "Disk Map scan generation expired; Trash operation blocked.",
                detail: "The folder tree was rescanned or cancelled after this confirmation opened. Rescan before moving items to Trash.",
                tone: .warning
            )
            return
        }
        guard plan.canCommit else {
            let isZh = currentLanguage == .zhHans
            let reason = plan.whitelistLoadError?.errorDescription
                ?? (isZh ? "没有已通过校验的可清理项目。" : "No verified items are ready to move to Trash.")
            feedbackBanner = WorkbenchFeedbackBanner(
                isZh ? "无法移至废纸篓。" : "Cannot move items to Trash.",
                detail: reason,
                tone: .error
            )
            isFeedbackBannerMirroredByReceipt = false
            return
        }

        cleanWorkerTask?.cancel()
        cleanExecutionTask?.cancel()
        isExecutingClean = true
        isCancellingExecution = false
        trashProgressCompleted = 0
        trashProgressTotal = plan.readyItems.count

        let whitelistSvc = whitelistService
        cleanExecutionTask = Task { [weak self] in
            guard let self else { return }

            let worker = Task.detached(priority: .userInitiated) { () -> (TrashBatchExecutionReport, Bool, [String]) in
                let liveOutcome = whitelistSvc.loadCleanProtectionOutcome()
                let liveEffective = (try? whitelistSvc.effectiveCleanProtectionPatterns(from: liveOutcome)) ?? []
                let mergedWhitelist = Array(
                    Set(plan.frozenWhitelistPatterns + liveEffective)
                )

                var outcomes: [SafeTrashOutcome] = []
                outcomes.reserveCapacity(plan.readyItems.count)
                var freedBytes: Int64 = 0
                var wasCancelled = false
                var unprocessed: [String] = []

                for (index, item) in plan.readyItems.enumerated() {
                    if Task.isCancelled {
                        wasCancelled = true
                        unprocessed = plan.readyItems[index...].map(\.standardizedPath)
                        break
                    }
                    let outcome = PathSafetyGuard.safeTrashItemDetailed(
                        at: item.standardizedPath,
                        whitelist: mergedWhitelist,
                        whitelistOutcome: liveOutcome,
                        expectedIdentity: item.frozenIdentity
                    )
                    outcomes.append(outcome)
                    if outcome.didMoveToTrash {
                        freedBytes += item.sizeBytes
                    }
                    let doneCount = index + 1
                    await MainActor.run {
                        self.trashProgressCompleted = doneCount
                    }
                }

                let report = TrashBatchExecutionReport(
                    outcomes: outcomes,
                    preBlockedItems: plan.blockedItems,
                    freedBytes: freedBytes
                )
                return (report, wasCancelled, unprocessed)
            }
            self.cleanWorkerTask = worker

            let result = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }

            let (report, wasCancelled, unprocessedPaths) = result
            self.cleanWorkerTask = nil
            self.isExecutingClean = false
            self.isCancellingExecution = false
            self.pendingTrashPlan = nil
            self.isTrashConfirmationPresented = false
            self.lastTrashPlanID = plan.id
            self.lastTrashPlanSource = plan.source
            self.lastTrashReport = report
            self.lastTrashOutcomes = report.outcomes
            self.lastTrashWasCancelled = wasCancelled
            self.lastTrashUnprocessedPaths = unprocessedPaths

            let noun: String
            switch plan.source {
            case .systemCaches: noun = "item"
            case .installers: noun = "installer"
            case .buildArtifacts: noun = "build artifact"
            case .diskMap: noun = "item"
            }

            let summaryBanner = Self.summarize(
                report: report,
                noun: noun,
                wasCancelled: wasCancelled,
                plannedCount: plan.readyItems.count,
                unprocessedPaths: unprocessedPaths,
                language: self.currentLanguage
            )

            switch plan.source {
            case .systemCaches:
                let trashedSet = Set(report.outcomes.filter(\.didMoveToTrash).map(\.path))
                if !trashedSet.isEmpty, let existing = self.cleanResult {
                    let pruned = existing.removingTrashedPaths(trashedSet)
                    self.cleanResult = pruned
                    self.selectedEntryPaths.subtract(trashedSet)
                }
                self.feedbackBanner = summaryBanner
                self.isFeedbackBannerMirroredByReceipt = true
                self.scanCleanDryRun(preserveFeedback: true)
            case .installers:
                let trashedSet = Set(report.outcomes.filter(\.didMoveToTrash).map(\.path))
                self.installers.removeAll { item in
                    item.resolvedPath.map { trashedSet.contains(PathSafetyGuard.expandAndStandardize($0)) } ?? false
                }
                if self.installers.isEmpty { self.installersLoadState = .empty }
                self.feedbackBanner = summaryBanner
                self.isFeedbackBannerMirroredByReceipt = true
            case .buildArtifacts:
                let trashedSet = Set(report.outcomes.filter(\.didMoveToTrash).map(\.path))
                self.purgeArtifacts.removeAll { trashedSet.contains(PathSafetyGuard.expandAndStandardize($0.path)) }
                if self.purgeArtifacts.isEmpty { self.purgeLoadState = .empty }
                self.feedbackBanner = summaryBanner
                self.isFeedbackBannerMirroredByReceipt = true
            case .diskMap:
                self.analyzeFeedback = summaryBanner
                if report.trashedCount > 0, let currentPath = self.currentAnalyzeNode?.path {
                    self.startDiskAnalysis(path: currentPath, preserveFeedback: true)
                }
            }
        }
    }

    func cancelActiveCleanExecution() {
        isCancellingExecution = true
        cleanWorkerTask?.cancel()
        cleanExecutionTask?.cancel()
    }

    /// Legacy convenience forwarder: freezes a plan from current selection and commits immediately.
    func trashSelectedCleanFiles() {
        let plan = cleanService.prepareExecutionPlan(from: selectedEntries, source: .systemCaches)
        commitTrashPlan(plan)
    }

    // MARK: - Deep Clean with Dedicated Execution & Cancellation State (`R3-06`, `R3-07`)

    func executeFullCLIClean() {
        guard !isExecutingClean && !isExecutingDeepClean && !isScanningClean else { return }
        deepCleanTask?.cancel()
        isExecutingDeepClean = true
        isExecutingClean = true
        isDeepCleanConfirmationPresented = false
        cleanLogs.append(contentsOf: ["", "$ mo clean"])

        deepCleanTask = Task { [weak self] in
            guard let self else { return }
            do {
                let res = try await self.cleanService.executeFullMoleClean { [weak self] line in
                    Task { @MainActor in self?.cleanLogs.append(line) }
                }
                self.isExecutingDeepClean = false
                self.isExecutingClean = false
                if res.exitCode == 0 {
                    let isZh = self.currentLanguage == .zhHans
                    self.feedbackBanner = WorkbenchFeedbackBanner(
                        isZh ? "深度清理已完成。" : "Deep clean completed successfully.",
                        detail: isZh ? "正在刷新缓存预检以确认剩余项目。" : "Refreshing cache preview to verify remaining items.",
                        tone: .success
                    )
                    self.isFeedbackBannerMirroredByReceipt = false
                    self.scanCleanDryRun(preserveFeedback: true)
                    self.onEnvironmentShouldRefresh?()
                } else {
                    let isZh = self.currentLanguage == .zhHans
                    self.feedbackBanner = WorkbenchFeedbackBanner(
                        isZh ? "深度清理失败（退出码 \(res.exitCode)）。" : "Deep clean failed (exit code \(res.exitCode)).",
                        detail: res.combinedOutput,
                        tone: .error
                    )
                    self.isFeedbackBannerMirroredByReceipt = false
                }
            } catch is CancellationError {
                self.isExecutingDeepClean = false
                self.isExecutingClean = false
                self.feedbackBanner = WorkbenchFeedbackBanner(
                    "Deep clean was cancelled.",
                    detail: "Rescan preview to confirm current disk state.",
                    tone: .warning
                )
            } catch let cliError as MoleCLIError where cliError == .cancelled {
                self.isExecutingDeepClean = false
                self.isExecutingClean = false
                self.feedbackBanner = WorkbenchFeedbackBanner(
                    "Deep clean was cancelled.",
                    detail: "Rescan preview to confirm current disk state.",
                    tone: .warning
                )
            } catch {
                self.isExecutingDeepClean = false
                self.isExecutingClean = false
                self.feedbackBanner = WorkbenchFeedbackBanner(
                    "Deep clean failed.",
                    detail: error.localizedDescription,
                    tone: .error
                )
            }
        }
    }

    func cancelDeepClean() {
        deepCleanTask?.cancel()
        deepCleanTask = nil
    }

    func addPathToCleanWhitelist(_ path: String) {
        let isZh = currentLanguage == .zhHans
        do {
            try whitelistService.addCleanProtectionPath(path)
            reloadCleanProtectionRules()
            onWhitelistMutated?()
            let name = URL(fileURLWithPath: path).lastPathComponent
            feedbackBanner = WorkbenchFeedbackBanner(
                isZh ? "已加入清理保护白名单：\(name)" : "Protected in clean whitelist: \(name)",
                tone: .success
            )
            isFeedbackBannerMirroredByReceipt = false
        } catch {
            feedbackBanner = WorkbenchFeedbackBanner(
                isZh ? "无法更新清理保护白名单。" : "Could not update clean protection whitelist.",
                detail: error.localizedDescription,
                tone: .error
            )
            isFeedbackBannerMirroredByReceipt = false
        }
    }

    // MARK: - Installers & Build Artifacts (`R3-07`, `R3-19`)

    func scanInstallersDryRun(preserveFeedback: Bool = false) {
        guard !isScanningInstallers else { return }
        installersScanTask?.cancel()
        isScanningInstallers = true
        installersLoadState = .loading
        if !preserveFeedback { feedbackBanner = nil }
        scanWarningBanner = nil

        installersScanTask = Task { [weak self] in
            guard let self else { return }
            do {
                let items = try await self.cleanService.runInstallersDryRun()
                guard !Task.isCancelled else { return }
                self.isInstallersPreviewStaleAfterFailure = false
                self.installers = items
                self.installersLoadState = items.isEmpty ? .empty : .loaded
            } catch is CancellationError {
                self.installersLoadState = self.installers.isEmpty ? .cancelled : .loaded
            } catch let cliError as MoleCLIError where cliError == .cancelled {
                self.installersLoadState = self.installers.isEmpty ? .cancelled : .loaded
            } catch {
                self.isInstallersPreviewStaleAfterFailure = true
                self.pendingTrashPlan = nil
                self.installersLoadState = .failed(message: error.localizedDescription)
                self.scanWarningBanner = WorkbenchFeedbackBanner("Installer scan failed.", detail: error.localizedDescription, tone: .error)
            }
            self.isScanningInstallers = false
        }
    }

    func cancelInstallersScan() {
        installersScanTask?.cancel()
        installersScanTask = nil
        isScanningInstallers = false
        if installers.isEmpty { installersLoadState = .cancelled }
    }

    func toggleInstaller(_ id: String) {
        guard let idx = installers.firstIndex(where: { $0.id == id }) else { return }
        installers[idx].isSelected.toggle()
    }

    func trashSelectedInstallers() {
        let plan = cleanService.prepareExecutionPlan(
            from: installers,
            excluding: selectedCachesDeduplicationIndex
        )
        commitTrashPlan(plan)
    }

    func scanPurgeDryRun(preserveFeedback: Bool = false) {
        guard !isScanningPurge else { return }
        purgeScanTask?.cancel()
        reloadProjectScanRoots()
        isScanningPurge = true
        purgeLoadState = .loading
        if !preserveFeedback { feedbackBanner = nil }
        scanWarningBanner = nil

        purgeScanTask = Task { [weak self] in
            guard let self else { return }
            do {
                let detailed = try await self.cleanService.runPurgeDryRunDetailed()
                guard !Task.isCancelled else { return }
                self.isPurgePreviewStaleAfterFailure = false
                self.purgeCLIOutput = detailed.output
                self.purgeArtifacts = detailed.entries
                if !detailed.readErrors.isEmpty {
                    let detail = detailed.readErrors.first ?? "Some project folders could not be read."
                    self.purgeLoadState = .partial(detail: "\(ByteFormatting.pluralized(detailed.readErrors.count, singular: "folder")) unreadable: \(detail)")
                    self.scanWarningBanner = WorkbenchFeedbackBanner(
                        "Some project scan folders could not be read.",
                        details: detailed.readErrors,
                        tone: .warning
                    )
                } else {
                    self.purgeLoadState = detailed.entries.isEmpty ? .empty : .loaded
                }
            } catch is CancellationError {
                self.purgeLoadState = self.purgeArtifacts.isEmpty ? .cancelled : .loaded
            } catch let cliError as MoleCLIError where cliError == .cancelled {
                self.purgeLoadState = self.purgeArtifacts.isEmpty ? .cancelled : .loaded
            } catch {
                self.isPurgePreviewStaleAfterFailure = true
                self.pendingTrashPlan = nil
                self.purgeLoadState = .failed(message: error.localizedDescription)
                self.scanWarningBanner = WorkbenchFeedbackBanner("Build artifact scan failed.", detail: error.localizedDescription, tone: .error)
            }
            self.isScanningPurge = false
        }
    }

    func cancelPurgeScan() {
        purgeScanTask?.cancel()
        purgeScanTask = nil
        isScanningPurge = false
        if purgeArtifacts.isEmpty { purgeLoadState = .cancelled }
    }

    func togglePurgeArtifact(_ id: String) {
        guard let idx = purgeArtifacts.firstIndex(where: { $0.id == id }) else { return }
        purgeArtifacts[idx].isSelected.toggle()
    }

    func trashSelectedPurgeArtifacts() {
        let plan = cleanService.prepareExecutionPlan(from: purgeArtifacts)
        commitTrashPlan(plan)
    }
}
