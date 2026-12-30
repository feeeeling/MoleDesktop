import Foundation

public final class OptimizeService: Sendable {
    private let cli: MoleCLI
    private let whitelistService: WhitelistService
    private let runningAppInspector: any RunningApplicationInspecting
    private let homeDirectory: String
    public let executionScopeCapability: OptimizeExecutionScopeCapability

    public init(
        cli: MoleCLI = .shared,
        whitelistService: WhitelistService = WhitelistService(),
        runningAppInspector: any RunningApplicationInspecting = WorkspaceRunningApplicationInspector(),
        homeDirectory: String = NSHomeDirectory(),
        executionScopeCapability: OptimizeExecutionScopeCapability = .cliBatchAllNonWhitelisted
    ) {
        self.cli = cli
        self.whitelistService = whitelistService
        self.runningAppInspector = runningAppInspector
        self.homeDirectory = homeDirectory
        self.executionScopeCapability = executionScopeCapability
    }

    /// Runs `mo optimize --dry-run`, blocks non-zero exit codes (`R3-06`), and populates structured
    /// `estimatedBytes` from real filesystem targets without scraping prose descriptions (`R3-01` & `R2-02`).
    public func runDryRun(onLine: (@Sendable (String) -> Void)? = nil) async throws -> OptimizeScanResult {
        let res = try await cli.run(arguments: ["optimize", "--dry-run"], timeout: 120, allowNonZeroExit: false, onLine: onLine)
        guard res.exitCode == 0 else {
            throw MoleCLIError.executionFailed(exitCode: res.exitCode, message: res.combinedOutput)
        }
        var parsed = MoleOutputParser.parseOptimizeOutput(res.stdout, isDryRun: true)
        parsed.executionScopeCapability = executionScopeCapability
        parsed.tasks = enrichStructuredBenefitEstimates(for: parsed.tasks)
        return parsed
    }

    /// Detects active browser, messaging, and mail applications holding SQLite locks via `NSWorkspace.shared.runningApplications` (`R3-01` & `R3-10`).
    public func detectRunningDatabaseApps() -> [RunningAppDescriptor] {
        OptimizeDatabaseAppCatalog.matchingBlockingApps(from: runningAppInspector.runningApplications())
    }

    /// Builds an immutable `MaintenanceExecutionPlan` binding Preview -> Confirm -> Execute -> Receipt (`R3-01`).
    /// - Enforces Fail-Closed reading of `~/.config/mole/whitelist_optimize` (`R3-03`).
    /// - Truthfully reflects `mo optimize` batch execution semantics: if `executionScopeCapability == .cliBatchAllNonWhitelisted`
    ///   and the caller attempts to exclude individual `wouldApply` tasks without persisting them to `whitelist_optimize`,
    ///   the plan explicitly blocks silent full-batch execution with `.cliBatchCannotExcludeTasks`.
    /// - Blocks execution when `readyTasks` is empty (`.noActionableTasks`) or when SQLite tasks are blocked by running database apps.
    public func prepareExecutionPlan(
        from scanResult: OptimizeScanResult,
        excludedTaskIDs: Set<String> = []
    ) -> MaintenanceExecutionPlan {
        let whitelistOutcome = whitelistService.loadOptimizeProtectionOutcome()
        var blockReasons: [MaintenanceCommitBlockReason] = []
        let frozenWhitelist: [String]

        switch whitelistOutcome {
        case .unconfigured:
            frozenWhitelist = []
        case .loaded(_, let patterns, _):
            frozenWhitelist = patterns
        case .failed(_, let error):
            frozenWhitelist = []
            blockReasons.append(
                .whitelistUnavailable(detail: error.errorDescription ?? "Maintenance protection whitelist unreadable.")
            )
        }

        let runningDBApps = detectRunningDatabaseApps()

        var readyTasks: [OptimizeTaskItem] = []
        var excludedTasks: [OptimizeTaskItem] = []
        var blockedTasks: [OptimizeTaskItem] = []
        var nonActionableTasks: [OptimizeTaskItem] = []
        var scopeDriftedActionIDs: [String] = []

        for task in scanResult.tasks {
            // R3-01: Match maintenance whitelist strictly by canonical Mole engine action ID
            // (matching lib/manage/whitelist.sh:363-378 & lib/optimize/tasks.sh:2360-2367).
            let isWhitelisted = OptimizeTaskCatalog.isActionWhitelisted(task.actionID, whitelist: frozenWhitelist)

            if isWhitelisted {
                nonActionableTasks.append(task)
                continue
            }

            if task.requiresClosedDatabaseApps {
                let dryRunBlockedByApps = task.outcome == .attention
                    || task.messages.contains(where: { $0.lowercased().contains("close these apps") })

                if !runningDBApps.isEmpty && (task.outcome == .wouldApply || dryRunBlockedByApps) {
                    blockedTasks.append(task)
                    continue
                }

                // R3-01: If dry-run marked SQLite as attention/skipped due to running apps, and those apps have
                // since closed, real `mo optimize` WILL now execute `sqlite_vacuum` outside the confirmed ready set!
                // Never drop it into `nonActionableTasks` — block commit until a fresh dry-run confirms exact scope.
                if runningDBApps.isEmpty && dryRunBlockedByApps {
                    blockedTasks.append(task)
                    scopeDriftedActionIDs.append(task.actionID)
                    continue
                }
            }

            guard task.outcome == .wouldApply else {
                nonActionableTasks.append(task)
                continue
            }

            if excludedTaskIDs.contains(task.id) || excludedTaskIDs.contains(task.actionID) {
                excludedTasks.append(task)
            } else {
                readyTasks.append(task)
            }
        }

        if readyTasks.isEmpty {
            blockReasons.append(.noActionableTasks)
        }

        if !scopeDriftedActionIDs.isEmpty && executionScopeCapability == .cliBatchAllNonWhitelisted {
            blockReasons.append(.staleDryRunScopeChanged(actionIDs: scopeDriftedActionIDs))
        }

        if executionScopeCapability == .cliBatchAllNonWhitelisted {
            if !excludedTasks.isEmpty {
                blockReasons.append(.cliBatchCannotExcludeTasks(excludedActionIDs: excludedTasks.map(\.actionID)))
            }
            if !blockedTasks.isEmpty && !runningDBApps.isEmpty {
                blockReasons.append(.blockedByRunningDatabaseApps(apps: runningDBApps))
            }
        }

        return MaintenanceExecutionPlan(
            scopeCapability: executionScopeCapability,
            readyTasks: readyTasks,
            excludedTasks: excludedTasks,
            blockedTasks: blockedTasks,
            nonActionableTasks: nonActionableTasks,
            blockingDatabaseApps: runningDBApps,
            frozenOptimizeWhitelist: frozenWhitelist,
            commitBlockReasons: blockReasons
        )
    }

    /// Instant pre-commit secondary recheck (`R3-01` & `R3-10`) executed right before launching `mo optimize`.
    /// Catches database/browser apps opened while the confirmation sheet was visible and verifies whitelist integrity.
    public func recheckBeforeExecute(plan: MaintenanceExecutionPlan) -> MaintenancePreflightRecheckResult {
        let liveRunningApps = detectRunningDatabaseApps()
        let initialIDs = Set(plan.blockingDatabaseApps.map { $0.bundleID.lowercased() })
        let newlyLaunched = liveRunningApps.filter { !initialIDs.contains($0.bundleID.lowercased()) }

        let whitelistOutcome = whitelistService.loadOptimizeProtectionOutcome()
        var reasons = plan.commitBlockReasons

        switch whitelistOutcome {
        case .failed(_, let error):
            let reason = MaintenanceCommitBlockReason.whitelistUnavailable(
                detail: error.errorDescription ?? "Maintenance protection whitelist unreadable."
            )
            if !reasons.contains(reason) {
                reasons.append(reason)
            }
        case .unconfigured, .loaded:
            let livePatterns = (try? whitelistOutcome.patternsOrThrow()) ?? []
            if Set(livePatterns) != Set(plan.frozenOptimizeWhitelist) {
                if !reasons.contains(.whitelistChangedSincePlan) {
                    reasons.append(.whitelistChangedSincePlan)
                }
            }
        }

        // R3-10: Only block on running database apps when the plan actually intends to execute a database task
        // (do not block an unrelated batch if sqlite_vacuum was already healthy/whitelisted).
        let planTouchesDatabaseTask = plan.readyTasks.contains(where: \.requiresClosedDatabaseApps)
            || plan.blockedTasks.contains(where: \.requiresClosedDatabaseApps)

        if !liveRunningApps.isEmpty && planTouchesDatabaseTask {
            // Replace any stale running-app block reason with the fresh live running app snapshot
            reasons.removeAll {
                if case .blockedByRunningDatabaseApps = $0 { return true }
                return false
            }
            reasons.append(.blockedByRunningDatabaseApps(apps: liveRunningApps))
        }

        return MaintenancePreflightRecheckResult(
            planID: plan.id,
            currentRunningDatabaseApps: liveRunningApps,
            newlyLaunchedDatabaseApps: newlyLaunched,
            whitelistOutcome: whitelistOutcome,
            blockReasons: reasons
        )
    }

    /// Explicitly persists task action IDs to `~/.config/mole/whitelist_optimize` so `mo optimize` batch CLI
    /// deterministically skips those tasks across dry-run and real execution (`R3-01`).
    public func persistTaskExclusionsToOptimizeWhitelist(_ actionIDs: [String]) throws {
        for actionID in actionIDs {
            try whitelistService.addOptimizeProtectionPath(actionID)
        }
    }

    /// Executes an approved, unblocked `MaintenanceExecutionPlan` after performing an instant pre-commit recheck (`R3-01`, `R3-06`, `R3-10`).
    public func execute(
        plan: MaintenanceExecutionPlan,
        onLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> MaintenanceExecutionReceipt {
        let preflight = recheckBeforeExecute(plan: plan)
        guard plan.canCommit && preflight.canProceed else {
            let combined = preflight.blockReasons.isEmpty ? plan.commitBlockReasons : preflight.blockReasons
            throw OptimizeExecutionError.planBlocked(
                reasons: combined.isEmpty ? [.noActionableTasks] : combined
            )
        }

        let scanResult = try await runOptimize(onLine: onLine)
        return MaintenanceExecutionReceipt(
            plan: plan,
            preflight: preflight,
            scanResult: scanResult
        )
    }

    /// Executes real `mo optimize` — fails closed if `whitelist_optimize` is unreadable or if CLI returns non-zero `exitCode` (`R3-03`, `R3-06`).
    public func runOptimize(onLine: (@Sendable (String) -> Void)? = nil) async throws -> OptimizeScanResult {
        let whitelistOutcome = whitelistService.loadOptimizeProtectionOutcome()
        if case .failed(_, let error) = whitelistOutcome {
            throw error
        }
        let res = try await cli.run(arguments: ["optimize"], timeout: 180, allowNonZeroExit: false, onLine: onLine)
        guard res.exitCode == 0 else {
            throw MoleCLIError.executionFailed(exitCode: res.exitCode, message: res.combinedOutput)
        }
        var parsed = MoleOutputParser.parseOptimizeOutput(res.stdout, isDryRun: false)
        parsed.executionScopeCapability = executionScopeCapability
        return parsed
    }

    public func loadHistoryThrowing(limit: Int = 20) async throws -> MoleHistorySnapshot {
        let res = try await cli.run(arguments: ["history", "--json", "--limit", "\(limit)"], timeout: 20, allowNonZeroExit: false)
        let cleaned = MoleOutputParser.stripANSI(res.stdout)
        guard let start = cleaned.firstIndex(of: "{"),
              let end = cleaned.lastIndex(of: "}"),
              start <= end,
              let data = String(cleaned[start...end]).data(using: .utf8)
        else {
            throw MoleCLIError.executionFailed(exitCode: -1, message: "Invalid JSON from mo history --json")
        }
        return try JSONDecoder().decode(MoleHistorySnapshot.self, from: data)
    }

    public func loadHistory(limit: Int = 20) async -> MoleHistorySnapshot? {
        try? await loadHistoryThrowing(limit: limit)
    }

    // MARK: - Structured Filesystem Benefit Estimation (Zero Prose Regex Scraping)

    private func enrichStructuredBenefitEstimates(for tasks: [OptimizeTaskItem]) -> [OptimizeTaskItem] {
        let fm = FileManager.default
        return tasks.map { task in
            if task.estimatedBytes != nil {
                return task
            }
            guard task.outcome == .wouldApply || task.outcome == .attention else {
                return task
            }

            let measured: Int64?
            switch task.actionID {
            case "cache_refresh":
                let targets = [
                    "\(homeDirectory)/Library/Caches/com.apple.QuickLook.thumbnailcache",
                    "\(homeDirectory)/Library/Caches/com.apple.iconservices.store",
                    "\(homeDirectory)/Library/Caches/com.apple.iconservices"
                ]
                let sum = targets.reduce(Int64(0)) { acc, path in
                    fm.fileExists(atPath: path) ? acc + DiskAnalyzerService.directorySize(at: path) : acc
                }
                measured = sum > 0 ? sum : nil

            case "saved_state_cleanup":
                let dir = "\(homeDirectory)/Library/Saved Application State"
                let cutoff = Date().addingTimeInterval(-30 * 86_400)
                var sum: Int64 = 0
                if let items = try? fm.contentsOfDirectory(atPath: dir) {
                    for item in items where item.hasSuffix(".savedState") {
                        let full = (dir as NSString).appendingPathComponent(item)
                        if let attrs = try? fm.attributesOfItem(atPath: full),
                           let mtime = attrs[.modificationDate] as? Date,
                           mtime < cutoff
                        {
                            sum += DiskAnalyzerService.directorySize(at: full)
                        }
                    }
                }
                measured = sum > 0 ? sum : nil

            case "quarantine_cleanup":
                // R2-02: Quarantine cleanup deletes SQLite rows rather than removing the file itself;
                // leave unmeasured unless CLI explicitly reports reclaimed bytes.
                measured = nil

            case "sqlite_vacuum":
                // R2-02: Align strictly with engine `lib/optimize/tasks.sh:590-646`:
                // exclude -wal/-shm files, skip DBs > 100 MB, and estimate ONLY actual freelist pages
                // (freelist_count * page_size) when freelist >= 5% of total pages; otherwise unmeasured.
                measured = Self.measureReclaimableSQLiteFreelistBytes(homeDirectory: homeDirectory)

            default:
                measured = nil
            }

            guard let measured else { return task }
            return OptimizeTaskItem(
                title: task.title,
                description: task.description,
                messages: task.messages,
                outcome: task.outcome,
                actionID: task.actionID,
                estimatedBytes: measured,
                requiresClosedDatabaseApps: task.requiresClosedDatabaseApps
            )
        }
    }

    /// Read-only freelist estimation matching `lib/optimize/tasks.sh:590-646` (`Mail`, `Messages`, `Safari` DBs only,
    /// excluding `-wal`/`-shm`, max 100 MB per DB, minimum 5% freelist ratio). Returns `nil` when unmeasurable.
    private static func measureReclaimableSQLiteFreelistBytes(homeDirectory: String) -> Int64? {
        let fm = FileManager.default
        let maxDBSize: Int64 = 100 * 1024 * 1024
        var candidateDBs: [String] = [
            "\(homeDirectory)/Library/Messages/chat.db",
            "\(homeDirectory)/Library/Safari/History.db",
            "\(homeDirectory)/Library/Safari/TopSites.db"
        ]

        // Discover Mail Envelope Index files under ~/Library/Mail/V*/MailData/Envelope Index*
        let mailRoot = "\(homeDirectory)/Library/Mail"
        if let versions = try? fm.contentsOfDirectory(atPath: mailRoot) {
            for version in versions where version.hasPrefix("V") {
                let mailDataDir = "\(mailRoot)/\(version)/MailData"
                if let entries = try? fm.contentsOfDirectory(atPath: mailDataDir) {
                    for entry in entries where entry.hasPrefix("Envelope Index") && !entry.hasSuffix("-wal") && !entry.hasSuffix("-shm") {
                        candidateDBs.append("\(mailDataDir)/\(entry)")
                    }
                }
            }
        }

        var reclaimableSum: Int64 = 0
        for dbPath in candidateDBs {
            guard !dbPath.hasSuffix("-wal"), !dbPath.hasSuffix("-shm") else { continue }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: dbPath, isDirectory: &isDir), !isDir.boolValue else { continue }
            guard let attrs = try? fm.attributesOfItem(atPath: dbPath),
                  let fileSize = (attrs[.size] as? NSNumber)?.int64Value,
                  fileSize > 0, fileSize <= maxDBSize
            else { continue }

            if let freelistBytes = readOnlySQLiteFreelistBytes(atPath: dbPath) {
                reclaimableSum += freelistBytes
            }
        }
        return reclaimableSum > 0 ? reclaimableSum : nil
    }

    private static func readOnlySQLiteFreelistBytes(atPath path: String) -> Int64? {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/sqlite3") else { return nil }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        proc.arguments = ["-readonly", path, "PRAGMA page_size; PRAGMA page_count; PRAGMA freelist_count;"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        proc.standardInput = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            return nil
        }
        guard proc.terminationStatus == 0 else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let output = String(data: data, encoding: .utf8) else { return nil }
        let numbers = output
            .components(separatedBy: .newlines)
            .compactMap { Int64($0.trimmingCharacters(in: .whitespaces)) }
        guard numbers.count >= 3 else { return nil }
        let pageSize = numbers[0]
        let pageCount = numbers[1]
        let freelistCount = numbers[2]
        guard pageSize > 0, pageCount > 0, freelistCount > 0 else { return nil }
        guard freelistCount * 100 >= pageCount * 5 else { return nil }
        return freelistCount * pageSize
    }
}
