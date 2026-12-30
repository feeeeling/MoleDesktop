import Darwin
import Foundation

public final class CleanService: Sendable {
    private let cli: MoleCLI
    private let whitelistService: WhitelistService
    private let homeDirectory: String

    public init(
        cli: MoleCLI = .shared,
        whitelistService: WhitelistService = WhitelistService(),
        homeDirectory: String = NSHomeDirectory()
    ) {
        self.cli = cli
        self.whitelistService = whitelistService
        self.homeDirectory = homeDirectory
    }

    /// Runs `mo clean --dry-run` with strict exit-code verification and anti-stale `clean-list.txt` validation (`R3-06`).
    /// Clears any stale default `clean-list.txt` buffer prior to running and refuses to read any detail list file
    /// whose modification timestamp/identity was not freshly produced during this invocation.
    public func runDryRunScan(onLine: (@Sendable (String) -> Void)? = nil) async throws -> CleanScanResult {
        let defaultListPath = PathSafetyGuard.expandAndStandardize(
            "\(homeDirectory)/.config/mole/clean-list.txt",
            homeDirectory: homeDirectory
        )

        // Pre-scan hygiene: snapshot any pre-existing file and attempt to clear stale buffer in ~/.config/mole/clean-list.txt
        let preExistingDefaultMeta = PreviewListMetadata.capture(atPath: defaultListPath)
        if preExistingDefaultMeta != nil {
            try? FileManager.default.removeItem(atPath: defaultListPath)
        }
        let postRemovalPreMeta = PreviewListMetadata.capture(atPath: defaultListPath)
        let scanStart = Date()

        let res = try await cli.run(arguments: ["clean", "--dry-run"], timeout: 180, allowNonZeroExit: false, onLine: onLine)
        let scanEnd = Date()
        guard res.exitCode == 0 else {
            throw MoleCLIError.executionFailed(exitCode: res.exitCode, message: res.combinedOutput)
        }

        let parsedPreliminary = MoleOutputParser.parseCleanDryRun(stdout: res.stdout, homeDirectory: homeDirectory)
        let candidateListPath: String
        if let explicitPath = parsedPreliminary.detailListPath, !explicitPath.isEmpty {
            candidateListPath = PathSafetyGuard.expandAndStandardize(explicitPath, homeDirectory: homeDirectory)
        } else {
            candidateListPath = defaultListPath
        }

        var verifiedListContent: String? = nil
        var staleRejected = false

        if let postMeta = PreviewListMetadata.capture(atPath: candidateListPath) {
            let wasUnchangedCarryOver = (candidateListPath == defaultListPath && postRemovalPreMeta != nil && postMeta == postRemovalPreMeta)
            // R3-06: Tight execution-window binding + header/category verification so stale or concurrent
            // clean-list.txt files cannot be misattributed to this scan.
            let isWithinRunWindow = postMeta.modificationDate >= scanStart.addingTimeInterval(-0.25)
                && postMeta.modificationDate <= scanEnd.addingTimeInterval(1.0)

            if !wasUnchangedCarryOver && isWithinRunWindow,
               let candidateText = try? String(contentsOfFile: candidateListPath, encoding: .utf8),
               Self.verifyCleanListContentBinding(
                   candidateText,
                   preliminaryScan: parsedPreliminary,
                   scanStart: scanStart,
                   scanEnd: scanEnd
               )
            {
                verifiedListContent = candidateText
            } else {
                staleRejected = true
            }
        }

        var finalResult = MoleOutputParser.parseCleanDryRun(
            stdout: res.stdout,
            cleanListContent: verifiedListContent,
            homeDirectory: homeDirectory
        )
        finalResult.staleDetailListRejected = staleRejected
        if staleRejected {
            finalResult.detailListPath = nil
        }
        return finalResult
    }

    public func runInstallersDryRun() async throws -> [InstallerEntry] {
        let res = try await cli.run(arguments: ["installer", "--dry-run"], timeout: 90, allowNonZeroExit: false)
        guard res.exitCode == 0 else {
            throw MoleCLIError.executionFailed(exitCode: res.exitCode, message: res.combinedOutput)
        }
        return MoleOutputParser.parseInstallerDryRun(res.stdout, homeDirectory: homeDirectory)
    }

    public func runPurgeDryRun() async throws -> (output: String, entries: [PurgeArtifactEntry]) {
        let detailed = try await runPurgeDryRunDetailed()
        return (detailed.output, detailed.entries)
    }

    public func runPurgeDryRunDetailed() async throws -> (output: String, entries: [PurgeArtifactEntry], readErrors: [String]) {
        let res = try await cli.run(arguments: ["purge", "--dry-run"], timeout: 90, allowNonZeroExit: false)
        guard res.exitCode == 0 else {
            throw MoleCLIError.executionFailed(exitCode: res.exitCode, message: res.combinedOutput)
        }
        let cleaned = MoleOutputParser.stripANSI(res.stdout)
        let nativeArtifacts = scanConfiguredProjectArtifactsDetailed()
        return (cleaned, nativeArtifacts.entries, nativeArtifacts.readErrors)
    }

    // MARK: - Immutable CleanExecutionPlan Builder & Commit Pipeline (R3-02, R3-03, R3-04, R3-08)

    /// Freezes an immutable `CleanExecutionPlan` from candidate items, enforcing:
    /// - Fail-Closed whitelist loading & effective engine-aligned default/safety rules (`R3-03`),
    /// - Strict requirement that every production candidate already holds a verified scan-time `FileIdentitySnapshot`
    ///   (`allowUncapturedCandidates == false` by default; `nil` snapshots are NEVER lazily recaptured, `R3-02`),
    /// - `.alreadyInTrash` checks and physical `(st_dev, st_ino)` deduplication.
    public func prepareExecutionPlan(
        candidates: [CleanExecutionCandidate],
        source: CleanPlanSource = .systemCaches,
        homeDirectory customHome: String? = nil,
        allowUncapturedCandidates: Bool = false,
        scanGeneration: UInt64? = nil
    ) -> CleanExecutionPlan {
        let effectiveHome = customHome ?? homeDirectory
        let whitelistOutcome = whitelistService.loadCleanProtectionOutcome()

        if case .failed(_, let error) = whitelistOutcome {
            let detail = error.errorDescription ?? "Clean protection whitelist could not be safely read."
            let blockedAll = candidates.map { item in
                PreCommitBlockedItem(
                    path: item.path,
                    standardizedPath: PathSafetyGuard.expandAndStandardize(item.path, homeDirectory: effectiveHome),
                    reason: .whitelistUnavailable(detail: detail)
                )
            }
            return CleanExecutionPlan(
                source: source,
                readyItems: [],
                blockedItems: blockedAll,
                frozenWhitelistPatterns: [],
                whitelistLoadError: error,
                scanGeneration: scanGeneration
            )
        }

        let patterns = (try? whitelistService.effectiveCleanProtectionPatterns(from: whitelistOutcome)) ?? []
        var expectedIdentities: [String: FileIdentitySnapshot] = [:]
        var candidateByStandardized: [String: CleanExecutionCandidate] = [:]

        for candidate in candidates {
            let std = PathSafetyGuard.expandAndStandardize(candidate.path, homeDirectory: effectiveHome)
            if candidateByStandardized[std] == nil {
                candidateByStandardized[std] = candidate
            }
            if let scannedIdentity = candidate.scannedIdentity {
                expectedIdentities[std] = scannedIdentity
            }
        }

        let report = PathSafetyGuard.revalidateBeforeCommit(
            paths: candidates.map(\.path),
            whitelist: patterns,
            whitelistOutcome: whitelistOutcome,
            expectedIdentities: expectedIdentities,
            requireExpectedIdentity: !allowUncapturedCandidates,
            homeDirectory: effectiveHome
        )

        var readyItems: [CleanPlannedItem] = []
        readyItems.reserveCapacity(report.readyPaths.count)
        var extraBlocked = report.blockedItems

        for readyStdPath in report.readyPaths {
            // R3-02: Never fall back to lazy FileIdentitySnapshot.capture when scan identity was required
            let frozenIdentity: FileIdentitySnapshot?
            if allowUncapturedCandidates {
                frozenIdentity = expectedIdentities[readyStdPath] ?? report.readyIdentities[readyStdPath]
            } else {
                frozenIdentity = expectedIdentities[readyStdPath]
            }
            guard let frozenIdentity else {
                extraBlocked.append(
                    PreCommitBlockedItem(
                        path: candidateByStandardized[readyStdPath]?.path ?? readyStdPath,
                        standardizedPath: readyStdPath,
                        reason: .missingScanIdentity
                    )
                )
                continue
            }
            let meta = candidateByStandardized[readyStdPath]
            readyItems.append(
                CleanPlannedItem(
                    originalPath: meta?.path ?? readyStdPath,
                    standardizedPath: readyStdPath,
                    category: meta?.category ?? source.rawValue,
                    sizeBytes: meta?.sizeBytes ?? 0,
                    frozenIdentity: frozenIdentity
                )
            )
        }

        return CleanExecutionPlan(
            source: source,
            readyItems: readyItems,
            blockedItems: extraBlocked,
            frozenWhitelistPatterns: patterns,
            whitelistLoadError: nil,
            scanGeneration: scanGeneration
        )
    }

    /// Convenience plan builder from `CleanFileEntry` selections (`isSelected == true` only, frozen immediately).
    public func prepareExecutionPlan(
        from entries: [CleanFileEntry],
        source: CleanPlanSource = .systemCaches,
        homeDirectory customHome: String? = nil
    ) -> CleanExecutionPlan {
        let candidates = entries
            .filter(\.isSelected)
            .map {
                CleanExecutionCandidate(
                    path: $0.path,
                    category: $0.category,
                    sizeBytes: $0.sizeBytes,
                    scannedIdentity: $0.identitySnapshot
                )
            }
        return prepareExecutionPlan(candidates: candidates, source: source, homeDirectory: customHome)
    }

    /// Convenience plan builder from `InstallerEntry` selections (`isSelected == true`).
    /// When `excluding overlapIndex` is provided (`R4-02`), installers already staged in Caches are
    /// excluded consistently from both the Installers staging bar net bytes and `readyItems`.
    public func prepareExecutionPlan(
        from installers: [InstallerEntry],
        excluding overlapIndex: StorageDeduplicationIndex? = nil,
        homeDirectory customHome: String? = nil
    ) -> CleanExecutionPlan {
        let effectiveHome = customHome ?? homeDirectory
        var unresolvedBlocked: [PreCommitBlockedItem] = []
        var candidates: [CleanExecutionCandidate] = []

        for item in installers where item.isSelected {
            if let resolved = item.resolvedPath, !resolved.isEmpty {
                let std = PathSafetyGuard.expandAndStandardize(resolved, homeDirectory: effectiveHome)
                if let overlapIndex,
                   overlapIndex.contains(path: resolved, identity: item.identitySnapshot, homeDirectory: effectiveHome)
                {
                    unresolvedBlocked.append(
                        PreCommitBlockedItem(
                            path: resolved,
                            standardizedPath: std,
                            reason: .duplicate(canonicalPath: std)
                        )
                    )
                    continue
                }
                candidates.append(
                    CleanExecutionCandidate(
                        path: resolved,
                        category: item.sourceLabel,
                        sizeBytes: item.sizeBytes,
                        scannedIdentity: item.identitySnapshot
                    )
                )
            } else {
                unresolvedBlocked.append(
                    PreCommitBlockedItem(
                        path: item.fileName,
                        standardizedPath: "",
                        reason: .notFound
                    )
                )
            }
        }

        let basePlan = prepareExecutionPlan(
            candidates: candidates,
            source: .installers,
            homeDirectory: effectiveHome
        )
        if unresolvedBlocked.isEmpty {
            return basePlan
        }
        return CleanExecutionPlan(
            id: basePlan.id,
            source: .installers,
            createdAt: basePlan.createdAt,
            readyItems: basePlan.readyItems,
            blockedItems: unresolvedBlocked + basePlan.blockedItems,
            frozenWhitelistPatterns: basePlan.frozenWhitelistPatterns,
            whitelistLoadError: basePlan.whitelistLoadError,
            scanGeneration: basePlan.scanGeneration
        )
    }

    /// Convenience plan builder from `PurgeArtifactEntry` selections (`isSelected == true`).
    public func prepareExecutionPlan(
        from artifacts: [PurgeArtifactEntry],
        homeDirectory customHome: String? = nil
    ) -> CleanExecutionPlan {
        let candidates = artifacts
            .filter(\.isSelected)
            .map {
                CleanExecutionCandidate(
                    path: $0.path,
                    category: $0.projectName,
                    sizeBytes: $0.sizeBytes,
                    scannedIdentity: $0.identitySnapshot
                )
            }
        return prepareExecutionPlan(candidates: candidates, source: .buildArtifacts, homeDirectory: customHome)
    }

    /// Commits a frozen `CleanExecutionPlan` to Trash.
    /// Re-loads `cleanProtection` whitelist right before execution (Fail-Closed if unreadable) and verifies
    /// each `CleanPlannedItem.frozenIdentity` against the live filesystem object so same-path replacements,
    /// items already moved to Trash, or newly whitelisted items are deterministically blocked.
    /// Preserves 100% of per-item outcomes and partial failure reasons (`TrashBatchExecutionReport`).
    public func commitExecutionPlan(
        _ plan: CleanExecutionPlan,
        expectedScanGeneration: UInt64? = nil,
        homeDirectory customHome: String? = nil,
        trashExecutor: PathSafetyGuard.TrashExecutor = PathSafetyGuard.systemTrashExecutor
    ) -> TrashBatchExecutionReport {
        let effectiveHome = customHome ?? homeDirectory

        // R3-17: Block commit immediately when a generation-bound plan (e.g. Disk Map) is stale.
        if let expectedScanGeneration, !plan.isGenerationCurrent(expectedScanGeneration) {
            let planGen = plan.scanGeneration.map(String.init) ?? "none"
            let outcomes = plan.readyItems.map {
                SafeTrashOutcome.failed(
                    path: $0.standardizedPath,
                    detail: "Disk Map scan generation expired (plan gen \(planGen) != current gen \(expectedScanGeneration)). Rescan before moving to Trash."
                )
            }
            return TrashBatchExecutionReport(
                outcomes: outcomes,
                preBlockedItems: plan.blockedItems,
                freedBytes: 0
            )
        }

        if let planError = plan.whitelistLoadError {
            let outcomes = plan.readyItems.map {
                SafeTrashOutcome.whitelistUnavailable(
                    path: $0.standardizedPath,
                    detail: planError.errorDescription ?? "Clean protection whitelist unreadable."
                )
            }
            return TrashBatchExecutionReport(
                outcomes: outcomes,
                preBlockedItems: plan.blockedItems,
                freedBytes: 0
            )
        }

        let liveWhitelistOutcome = whitelistService.loadCleanProtectionOutcome()
        let liveEffectivePatterns = (try? whitelistService.effectiveCleanProtectionPatterns(from: liveWhitelistOutcome)) ?? []
        let mergedWhitelist = Array(
            Set(plan.frozenWhitelistPatterns + liveEffectivePatterns)
        )

        var outcomes: [SafeTrashOutcome] = []
        outcomes.reserveCapacity(plan.readyItems.count)
        var freedBytes: Int64 = 0

        for item in plan.readyItems {
            if Task.isCancelled {
                break
            }
            let outcome = PathSafetyGuard.safeTrashItemDetailed(
                at: item.standardizedPath,
                whitelist: mergedWhitelist,
                whitelistOutcome: liveWhitelistOutcome,
                expectedIdentity: item.frozenIdentity,
                homeDirectory: effectiveHome,
                trashExecutor: trashExecutor
            )
            outcomes.append(outcome)
            if outcome.didMoveToTrash {
                freedBytes += item.sizeBytes
            }
        }

        return TrashBatchExecutionReport(
            outcomes: outcomes,
            preBlockedItems: plan.blockedItems,
            freedBytes: freedBytes
        )
    }

    /// Safely moves checked file entries to Trash via immutable plan preparation + commit, preserving all failure reasons.
    public func trashSelectedFiles(
        _ entries: [CleanFileEntry],
        homeDirectory customHome: String? = nil,
        trashExecutor: PathSafetyGuard.TrashExecutor = PathSafetyGuard.systemTrashExecutor
    ) -> (trashedCount: Int, freedBytes: Int64, errors: [String]) {
        let plan = prepareExecutionPlan(from: entries, source: .systemCaches, homeDirectory: customHome)
        let report = commitExecutionPlan(plan, homeDirectory: customHome, trashExecutor: trashExecutor)
        return (report.trashedCount, report.freedBytes, report.failureReasons)
    }

    /// Executes full `mo clean` (only invoked after explicit user confirmation!).
    /// Fails closed on any non-zero exit code (`R3-06`).
    public func executeFullMoleClean(onLine: (@Sendable (String) -> Void)? = nil) async throws -> CLIExecutionResult {
        let liveWhitelist = whitelistService.loadCleanProtectionOutcome()
        if case .failed(_, let error) = liveWhitelist {
            throw error
        }
        let res = try await cli.run(arguments: ["clean"], timeout: 300, allowNonZeroExit: false, onLine: onLine)
        guard res.exitCode == 0 else {
            throw MoleCLIError.executionFailed(exitCode: res.exitCode, message: res.combinedOutput)
        }
        return res
    }

    /// Scans configured project roots from `~/.config/mole/purge_paths` (via `WhitelistService.loadProjectScanRoots`)
    /// for idle build artifact directories (`node_modules`, `.build`, `DerivedData`, `target`, etc.) >= 1 MB.
    public func scanConfiguredProjectArtifacts() -> [PurgeArtifactEntry] {
        scanConfiguredProjectArtifactsDetailed().entries
    }

    /// Detailed build-artifact scan that explicitly reports directory enumeration errors instead of swallowing them (`R3-19`).
    public func scanConfiguredProjectArtifactsDetailed() -> (entries: [PurgeArtifactEntry], readErrors: [String]) {
        let roots = whitelistService
            .loadProjectScanRoots(includeDefaultFallback: true)
            .map(\.resolvedPath)

        let targetArtifactNames: Set<String> = [
            "node_modules", ".build", "target", "DerivedData", "dist", "build", ".next", ".nuxt", ".venv", "__pycache__"
        ]
        let fm = FileManager.default
        var results: [PurgeArtifactEntry] = []
        var readErrors: [String] = []

        for root in roots {
            var isRootDir: ObjCBool = false
            guard fm.fileExists(atPath: root, isDirectory: &isRootDir), isRootDir.boolValue else { continue }
            let projects: [String]
            do {
                projects = try fm.contentsOfDirectory(atPath: root)
            } catch {
                readErrors.append("\(root): \(error.localizedDescription)")
                continue
            }
            for project in projects where !project.hasPrefix(".") {
                let projectPath = (root as NSString).appendingPathComponent(project)
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: projectPath, isDirectory: &isDir), isDir.boolValue else { continue }
                let children: [String]
                do {
                    children = try fm.contentsOfDirectory(atPath: projectPath)
                } catch {
                    readErrors.append("\(projectPath): \(error.localizedDescription)")
                    continue
                }
                for child in children where targetArtifactNames.contains(child) {
                    let artifactPath = (projectPath as NSString).appendingPathComponent(child)
                    var childIsDir: ObjCBool = false
                    guard fm.fileExists(atPath: artifactPath, isDirectory: &childIsDir), childIsDir.boolValue else { continue }
                    let size = DiskAnalyzerService.directorySize(at: artifactPath)
                    if size >= 1_000_000 { // >= 1 MB
                        results.append(
                            PurgeArtifactEntry(
                                projectName: project,
                                artifactName: child,
                                path: artifactPath,
                                sizeBytes: size,
                                identitySnapshot: FileIdentitySnapshot.capture(at: artifactPath, homeDirectory: homeDirectory),
                                isSelected: false
                            )
                        )
                    }
                }
            }
        }
        return (results.sorted { $0.sizeBytes > $1.sizeBytes }, readErrors)
    }

    // MARK: - Strict clean-list.txt Content & Timestamp Binding (R3-06)

    private static func verifyCleanListContentBinding(
        _ content: String,
        preliminaryScan: CleanScanResult,
        scanStart: Date,
        scanEnd: Date
    ) -> Bool {
        let lines = content.components(separatedBy: .newlines)
        let firstNonEmpty = lines.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }?.trimmingCharacters(in: .whitespaces) ?? ""

        // R3-06: Strictly REQUIRE Mole's timestamped preview header (`# Mole Cleanup Preview - YYYY-MM-DD HH:MM:SS`).
        // Never allow missing or unparseable headers to pass via category overlap fallback!
        let headerPrefix = "# Mole Cleanup Preview - "
        guard firstNonEmpty.hasPrefix(headerPrefix) else {
            return false
        }
        let rawDate = String(firstNonEmpty.dropFirst(headerPrefix.count)).trimmingCharacters(in: .whitespaces)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        guard let headerDate = formatter.date(from: rawDate) else {
            return false
        }
        let lowerBound = scanStart.addingTimeInterval(-2.0)
        let upperBound = scanEnd.addingTimeInterval(2.0)
        guard headerDate >= lowerBound && headerDate <= upperBound else {
            return false
        }

        // Cross-check sections strictly: every detail section in clean-list.txt must belong to stdout categories.
        let listSections = Set(
            lines.compactMap { rawLine -> String? in
                let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                guard trimmed.hasPrefix("=== ") && trimmed.hasSuffix(" ===") else { return nil }
                let start = trimmed.index(trimmed.startIndex, offsetBy: 4)
                let end = trimmed.index(trimmed.endIndex, offsetBy: -4)
                return String(trimmed[start..<end]).trimmingCharacters(in: .whitespaces)
            }
        )
        let stdoutSections = Set(preliminaryScan.categories.map(\.name))
        if !listSections.isEmpty {
            guard !stdoutSections.isEmpty, listSections.isSubset(of: stdoutSections) else {
                return false
            }
        }
        return true
    }
}

private struct PreviewListMetadata: Equatable {
    let deviceID: Int32
    let inode: UInt64
    let byteSize: Int64
    let mtimeSec: Int
    let mtimeNsec: Int

    var modificationDate: Date {
        Date(timeIntervalSince1970: TimeInterval(mtimeSec) + TimeInterval(mtimeNsec) / 1_000_000_000.0)
    }

    static func capture(atPath path: String) -> PreviewListMetadata? {
        var st = stat()
        guard stat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else {
            return nil
        }
        return PreviewListMetadata(
            deviceID: st.st_dev,
            inode: st.st_ino,
            byteSize: Int64(st.st_size),
            mtimeSec: st.st_mtimespec.tv_sec,
            mtimeNsec: st.st_mtimespec.tv_nsec
        )
    }
}
