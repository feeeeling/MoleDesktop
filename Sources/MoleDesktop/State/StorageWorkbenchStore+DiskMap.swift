import Foundation
import MoleDesktopCore

extension StorageWorkbenchStore {
    // MARK: - Disk Map Analysis with Generation Guard & Committed Root Separation (`R3-17`)

    func startDiskAnalysis(path: String? = nil, preserveFeedback: Bool = false) {
        let targetPath = PathSafetyGuard.expandAndStandardize(path ?? analyzeRootPath)
        analyzeTask?.cancel()
        analyzeGeneration &+= 1
        let gen = analyzeGeneration

        // Keep committed `analyzeRootPath` untouched until scan completes so cancellation/failure restores prior tree cleanly (`R3-17`).
        pendingAnalyzeRootPath = targetPath
        isAnalyzing = true
        diskMapLoadState = .loading
        analyzeScanWarning = nil
        if !preserveFeedback {
            analyzeFeedback = nil
        }
        analyzeProgress = DiskScanProgress(generation: gen, rootPath: targetPath)

        analyzeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let root = try await self.diskAnalyzer.scanDirectory(
                    at: targetPath,
                    maxDepthForTree: 3,
                    generation: gen,
                    cancellationCheck: { Task.isCancelled }
                ) { [weak self] progress in
                    guard progress.isValid(forGeneration: gen, expectedRootPath: targetPath) else { return }
                    Task { @MainActor in
                        guard let self, self.analyzeGeneration == gen, self.isAnalyzing else { return }
                        self.analyzeProgress = progress
                    }
                }
                guard !Task.isCancelled, self.analyzeGeneration == gen else { return }
                self.pendingAnalyzeRootPath = nil
                self.isAnalyzing = false

                // R3-17: Validate root readability BEFORE replacing the committed valid tree!
                // R3-08: Never overwrite `analyzeFeedback` during automatic post-Trash rescans!
                if root.isUnreadable {
                    let errMsg = root.readState.errorSummary ?? "Directory could not be read due to permissions."
                    let errBanner = WorkbenchFeedbackBanner(
                        preserveFeedback
                            ? "Post-Trash Disk Map rescan could not read \(URL(fileURLWithPath: targetPath).lastPathComponent)."
                            : "Cannot switch Disk Map root to \(URL(fileURLWithPath: targetPath).lastPathComponent).",
                        detail: errMsg,
                        tone: .error
                    )
                    if preserveFeedback && self.analyzeFeedback != nil {
                        self.analyzeScanWarning = errBanner
                    } else {
                        self.analyzeFeedback = errBanner
                    }
                    if let existingRoot = self.analyzeRootNode {
                        self.diskMapLoadState = Self.loadState(for: existingRoot)
                    } else {
                        self.diskMapLoadState = .failed(message: errMsg)
                    }
                    return
                }

                self.analyzeRootPath = targetPath
                self.analyzeRootNode = root
                self.analyzeBreadcrumbs = [root]
                self.focusedDiskNodePath = root.children.first?.path ?? root.path
                self.diskMapLoadState = Self.loadState(for: root)
            } catch is CancellationError {
                guard self.analyzeGeneration == gen else { return }
                self.pendingAnalyzeRootPath = nil
                self.isAnalyzing = false
                if let existingRoot = self.analyzeRootNode {
                    self.diskMapLoadState = Self.loadState(for: existingRoot)
                } else {
                    self.diskMapLoadState = .cancelled
                }
            } catch {
                guard self.analyzeGeneration == gen else { return }
                self.pendingAnalyzeRootPath = nil
                self.isAnalyzing = false
                if let existingRoot = self.analyzeRootNode {
                    self.diskMapLoadState = Self.loadState(for: existingRoot)
                } else {
                    self.diskMapLoadState = .failed(message: error.localizedDescription)
                }
                let errBanner = WorkbenchFeedbackBanner(
                    preserveFeedback
                        ? "Post-Trash Disk Map rescan failed for \(URL(fileURLWithPath: targetPath).lastPathComponent)."
                        : "Disk analysis failed for \(URL(fileURLWithPath: targetPath).lastPathComponent).",
                    detail: error.localizedDescription,
                    tone: .error
                )
                if preserveFeedback && self.analyzeFeedback != nil {
                    self.analyzeScanWarning = errBanner
                } else {
                    self.analyzeFeedback = errBanner
                }
            }
        }
    }

    private nonisolated static func loadState(for root: DiskNode) -> WorkbenchLoadState {
        switch root.readState {
        case .readable:
            return root.children.isEmpty ? .empty : .loaded
        case .partiallyReadable(_, let sample):
            return .partial(detail: root.readState.errorSummary ?? sample)
        case .permissionDenied(let detail), .readFailed(let detail):
            return .failed(message: root.readState.errorSummary ?? detail)
        }
    }

    func cancelDiskAnalysis() {
        analyzeGeneration &+= 1
        analyzeTask?.cancel()
        analyzeTask = nil
        pendingAnalyzeRootPath = nil
        isAnalyzing = false
        if let existingRoot = analyzeRootNode {
            diskMapLoadState = Self.loadState(for: existingRoot)
        } else {
            diskMapLoadState = .cancelled
        }
    }

    func drillDown(into node: DiskNode) {
        guard node.isDirectory else { return }
        if !node.children.isEmpty {
            analyzeBreadcrumbs.append(node)
            focusedDiskNodePath = node.children.first?.path ?? node.path
        } else if node.isUnreadable {
            focusedDiskNodePath = node.path
            analyzeFeedback = WorkbenchFeedbackBanner(
                "Cannot open \(node.name)",
                detail: node.readState.errorSummary ?? "Directory is unreadable due to macOS permissions.",
                tone: .warning
            )
        } else {
            startDiskAnalysis(path: node.path)
        }
    }

    func navigateBreadcrumb(to index: Int) {
        guard index >= 0 && index < analyzeBreadcrumbs.count else { return }
        analyzeBreadcrumbs = Array(analyzeBreadcrumbs.prefix(index + 1))
        focusedDiskNodePath = currentAnalyzeNode?.children.first?.path ?? currentAnalyzeNode?.path
    }

    func trashAnalyzedNode(_ node: DiskNode) {
        guard !node.isUnreadable else {
            analyzeFeedback = WorkbenchFeedbackBanner(
                "Cannot move unreadable directory to Trash.",
                detail: node.readState.errorSummary ?? "Permission denied.",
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
        commitTrashPlan(plan)
    }

    // MARK: - Complete Multi-Reason Receipt Summarizer (`R3-08`)

    nonisolated static func summarize(
        report: TrashBatchExecutionReport,
        noun: String,
        wasCancelled: Bool = false,
        plannedCount: Int? = nil,
        unprocessedPaths: [String] = []
    ) -> WorkbenchFeedbackBanner {
        let trashed = report.trashedCount
        let reasons = report.failureReasons
        let plural = trashed == 1 ? noun : "\(noun)s"

        // Build complete per-item audit details (succeeded, pre-blocked/failed, and unprocessed on cancel)
        var auditLines: [String] = []
        for outcome in report.outcomes where outcome.didMoveToTrash {
            auditLines.append("Trashed · \(outcome.path)")
        }
        for reason in reasons {
            auditLines.append("Blocked/Failed · \(reason)")
        }
        for pending in unprocessedPaths {
            auditLines.append("Not Processed (Cancelled) · \(pending)")
        }

        if wasCancelled {
            let total = plannedCount ?? (report.outcomes.count + unprocessedPaths.count)
            let remaining = unprocessedPaths.isEmpty ? max(0, total - report.outcomes.count) : unprocessedPaths.count
            let msg = trashed > 0
                ? "Cancelled after moving \(trashed) \(plural) to Trash (\(ByteFormatting.format(report.freedBytes))); \(remaining) not processed."
                : "Operation cancelled before moving items to Trash (\(remaining) not processed)."
            return WorkbenchFeedbackBanner(msg, details: auditLines, tone: .warning)
        }

        if reasons.isEmpty && trashed > 0 {
            return WorkbenchFeedbackBanner(
                "Moved \(trashed) \(plural) to Trash (\(ByteFormatting.format(report.freedBytes))).",
                details: auditLines,
                tone: .success
            )
        }

        if trashed == 0 {
            return WorkbenchFeedbackBanner(
                reasons.first ?? "No \(noun)s moved to Trash.",
                details: auditLines.isEmpty ? reasons : auditLines,
                tone: .warning
            )
        }

        return WorkbenchFeedbackBanner(
            "Moved \(trashed) \(plural) to Trash (\(ByteFormatting.format(report.freedBytes))); \(reasons.count) blocked or failed.",
            details: auditLines,
            tone: .warning
        )
    }
}
