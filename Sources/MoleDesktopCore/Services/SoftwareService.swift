import Darwin
import Foundation
import CoreServices

public final class SoftwareService: Sendable {
    private let cli: MoleCLI
    private let whitelistService: WhitelistService
    private let runningAppInspector: any RunningApplicationInspecting
    private let homeDirectory: String

    public init(
        cli: MoleCLI = .shared,
        whitelistService: WhitelistService = WhitelistService(),
        runningAppInspector: any RunningApplicationInspecting = WorkspaceRunningApplicationInspector(),
        homeDirectory: String = NSHomeDirectory()
    ) {
        self.cli = cli
        self.whitelistService = whitelistService
        self.runningAppInspector = runningAppInspector
        self.homeDirectory = homeDirectory
    }

    /// Lists installed apps from `/Applications` and `~/Applications` and enriches metadata with `mo uninstall --list`.
    public func loadInstalledApps(
        searchDirectories: [String]? = nil,
        includeMoleCLIEnrichment: Bool = true
    ) async -> [InstalledApp] {
        await loadInstalledAppsDetailed(
            searchDirectories: searchDirectories,
            includeMoleCLIEnrichment: includeMoleCLIEnrichment
        ).apps
    }

    /// Detailed installed-app loader that explicitly surfaces directory read failures instead of swallowing them (`R3-19`).
    public func loadInstalledAppsDetailed(
        searchDirectories: [String]? = nil,
        includeMoleCLIEnrichment: Bool = true
    ) async -> (apps: [InstalledApp], readErrors: [String]) {
        let dirs = searchDirectories ?? ["/Applications", "\(homeDirectory)/Applications"]
        let fm = FileManager.default

        var byPath: [String: InstalledApp] = [:]
        var readErrors: [String] = []

        for dir in dirs {
            let items: [String]
            do {
                items = try fm.contentsOfDirectory(atPath: dir)
            } catch let error as NSError {
                if !Self.isFileNotFoundError(error) {
                    readErrors.append("\(dir): \(error.localizedDescription)")
                }
                continue
            }
            for item in items where item.hasSuffix(".app") {
                let fullPath = (dir as NSString).appendingPathComponent(item)
                let url = URL(fileURLWithPath: fullPath)
                let bundle = Bundle(url: url)
                let displayName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                let bundleID = bundle?.bundleIdentifier ?? ""
                let version = (bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
                    ?? (bundle?.object(forInfoDictionaryKey: "CFBundleVersion") as? String)

                byPath[fullPath] = InstalledApp(
                    name: displayName,
                    bundleID: bundleID,
                    path: fullPath,
                    version: version,
                    source: "App",
                    uninstallName: displayName,
                    bundleSizeBytes: 0,
                    lastUsedDate: Self.readLastUsedDate(at: url)
                )
            }
        }

        if includeMoleCLIEnrichment,
           let res = try? await cli.run(arguments: ["uninstall", "--list"], timeout: 30, allowNonZeroExit: false),
           res.exitCode == 0
        {
            let cliEntries = MoleOutputParser.parseUninstallList(res.stdout)
            for entry in cliEntries {
                let parsedSize = entry.size.flatMap(ByteFormatting.parseHumanSize) ?? 0
                if var existing = byPath[entry.path] {
                    existing = InstalledApp(
                        name: existing.name,
                        bundleID: existing.bundleID.isEmpty ? (entry.bundleID ?? "") : existing.bundleID,
                        path: existing.path,
                        version: existing.version,
                        source: entry.source ?? existing.source,
                        uninstallName: entry.uninstallName ?? existing.uninstallName,
                        bundleSizeBytes: parsedSize > 0 ? parsedSize : existing.bundleSizeBytes,
                        lastUsedDate: existing.lastUsedDate
                    )
                    byPath[entry.path] = existing
                } else if fm.fileExists(atPath: entry.path),
                          (entry.path.hasPrefix("/Applications/") || entry.path.hasPrefix("\(homeDirectory)/Applications/"))
                {
                    byPath[entry.path] = InstalledApp(
                        name: entry.name,
                        bundleID: entry.bundleID ?? "",
                        path: entry.path,
                        version: nil,
                        source: entry.source ?? "App",
                        uninstallName: entry.uninstallName ?? entry.name,
                        bundleSizeBytes: parsedSize,
                        lastUsedDate: Self.readLastUsedDate(at: URL(fileURLWithPath: entry.path))
                    )
                }
            }
        }

        let appsNeedingSize = byPath.values.filter { $0.bundleSizeBytes == 0 }
        let computedSizes: [(String, Int64)] = await withTaskGroup(of: (String, Int64).self) { group in
            for app in appsNeedingSize {
                group.addTask {
                    (app.path, DiskAnalyzerService.directorySize(at: app.path))
                }
            }
            var out: [(String, Int64)] = []
            for await pair in group { out.append(pair) }
            return out
        }
        for (path, size) in computedSizes {
            byPath[path]?.bundleSizeBytes = size
        }

        let sortedApps = byPath.values.sorted { lhs, rhs in
            if lhs.bundleSizeBytes != rhs.bundleSizeBytes {
                return lhs.bundleSizeBytes > rhs.bundleSizeBytes
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        return (sortedApps, readErrors)
    }

    // MARK: - Conservative Exact vs Shared vs Heuristic Leftover Discovery (R3-05)

    /// Discovers the `.app` bundle plus associated `~/Library` paths with strict ownership attribution (`R3-05`).
    /// - Only `.exact` matches (the `.app` bundle itself, exact Bundle ID directories/plists/savedStates, or
    ///   strict full-component directory matches for distinctive app names) are checked by default (`isSelected = true`).
    /// - `.sharedOrGroup` (`Group Containers`) and `.heuristic` (dot-delimited sub-identifiers, delimited name prefixes,
    ///   or unverified `mo uninstall --dry-run` paths) are returned **unchecked by default (`isSelected = false`)**.
    /// - Arbitrary unanchored substring matches are strictly forbidden.
    public func discoverLeftovers(
        for app: InstalledApp,
        libraryRoot: String? = nil,
        includeMoleDryRun: Bool = true
    ) async -> [AppLeftover] {
        await discoverLeftoversDetailed(
            for: app,
            libraryRoot: libraryRoot,
            includeMoleDryRun: includeMoleDryRun
        ).leftovers
    }

    public func discoverLeftoversDetailed(
        for app: InstalledApp,
        libraryRoot: String? = nil,
        includeMoleDryRun: Bool = true
    ) async -> (leftovers: [AppLeftover], readErrors: [String]) {
        let effectiveLibraryRoot = libraryRoot ?? "\(homeDirectory)/Library"
        var foundByPath: [String: AppLeftover] = [:]
        var readErrors: [String] = []

        let stdAppPath = PathSafetyGuard.expandAndStandardize(app.path, homeDirectory: homeDirectory)
        let bundleSize = app.bundleSizeBytes > 0 ? app.bundleSizeBytes : DiskAnalyzerService.directorySize(at: stdAppPath)
        foundByPath[stdAppPath] = AppLeftover(
            path: app.path,
            kind: .appBundle,
            sizeBytes: bundleSize,
            isFromMoleDryRun: false,
            confidence: .exact,
            matchReason: "Primary application bundle",
            identitySnapshot: FileIdentitySnapshot.capture(at: stdAppPath, homeDirectory: homeDirectory),
            isSelected: true
        )

        let criteria = LeftoverMatchCriteria(app: app)
        let libraryBuckets: [(subpath: String, kind: LeftoverKind)] = [
            ("Caches", .caches),
            ("Preferences", .preferences),
            ("Application Support", .applicationSupport),
            ("Containers", .containers),
            ("Group Containers", .groupContainers),
            ("Saved Application State", .savedState),
            ("Logs", .logs),
            ("WebKit", .webKit),
            ("HTTPStorages", .webKit),
            ("LaunchAgents", .launchAgents)
        ]

        let fm = FileManager.default
        for bucket in libraryBuckets {
            let dir = (effectiveLibraryRoot as NSString).appendingPathComponent(bucket.subpath)
            let items: [String]
            do {
                items = try fm.contentsOfDirectory(atPath: dir)
            } catch let error as NSError {
                if !Self.isFileNotFoundError(error) {
                    readErrors.append("\(dir): \(error.localizedDescription)")
                }
                continue
            }
            for item in items {
                guard let evaluation = evaluateLeftoverMatch(
                    itemName: item,
                    bucketKind: bucket.kind,
                    criteria: criteria
                ) else {
                    continue
                }
                let fullPath = (dir as NSString).appendingPathComponent(item)
                let stdFullPath = PathSafetyGuard.expandAndStandardize(fullPath, homeDirectory: homeDirectory)
                if foundByPath[stdFullPath] == nil {
                    let sz = DiskAnalyzerService.directorySize(at: stdFullPath)
                    foundByPath[stdFullPath] = AppLeftover(
                        path: fullPath,
                        kind: bucket.kind,
                        sizeBytes: sz,
                        isFromMoleDryRun: false,
                        confidence: evaluation.confidence,
                        matchReason: evaluation.reason,
                        identitySnapshot: FileIdentitySnapshot.capture(at: stdFullPath, homeDirectory: homeDirectory),
                        isSelected: evaluation.confidence.defaultSelected
                    )
                }
            }
        }

        if includeMoleDryRun, cli.locateBinary() != nil {
            if let res = try? await cli.run(arguments: ["uninstall", "--dry-run", app.path], timeout: 25, allowNonZeroExit: false),
               res.exitCode == 0
            {
                let cliPaths = MoleOutputParser.parseUninstallDryRun(res.stdout)
                for rawPath in cliPaths where fm.fileExists(atPath: rawPath) {
                    let stdPath = PathSafetyGuard.expandAndStandardize(rawPath, homeDirectory: homeDirectory)
                    guard foundByPath[stdPath] == nil else { continue }
                    let kind = classifyPath(stdPath)
                    let itemName = URL(fileURLWithPath: stdPath).lastPathComponent
                    let reevaluated = evaluateLeftoverMatch(itemName: itemName, bucketKind: kind, criteria: criteria)
                    // Never trust unanchored CLI dry-run paths as exact auto-selected deletions unless verified by strict rules
                    let confidence = reevaluated?.confidence ?? .heuristic
                    let reason = reevaluated?.reason ?? "Suggested by Mole CLI dry-run (requires manual verification)"
                    let sz = DiskAnalyzerService.directorySize(at: stdPath)
                    foundByPath[stdPath] = AppLeftover(
                        path: rawPath,
                        kind: kind,
                        sizeBytes: sz,
                        isFromMoleDryRun: true,
                        confidence: confidence,
                        matchReason: reason,
                        identitySnapshot: FileIdentitySnapshot.capture(at: stdPath, homeDirectory: homeDirectory),
                        isSelected: confidence.defaultSelected
                    )
                }
            }
        }

        let sortedLeftovers = foundByPath.values.sorted { lhs, rhs in
            if lhs.kind == .appBundle && rhs.kind != .appBundle { return true }
            if rhs.kind == .appBundle && lhs.kind != .appBundle { return false }
            if lhs.confidence != rhs.confidence { return lhs.confidence < rhs.confidence }
            return lhs.sizeBytes > rhs.sizeBytes
        }
        return (sortedLeftovers, readErrors)
    }

    // MARK: - Running Application Detection & Immutable UninstallExecutionPlan (R3-03, R3-05, R3-09)

    /// Detects currently running instances of `app` via `NSWorkspace.shared.runningApplications`,
    /// matching by exact Bundle ID, standardized `.app` bundle URL, or executable URL inside the `.app` bundle (`R3-09`).
    public func detectRunningInstances(of app: InstalledApp) -> [RunningAppDescriptor] {
        let targetBundleID = app.bundleID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let stdAppPath = PathSafetyGuard.expandAndStandardize(app.path, homeDirectory: homeDirectory)

        return runningAppInspector.runningApplications().filter { running in
            if !targetBundleID.isEmpty,
               running.bundleID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == targetBundleID
            {
                return true
            }
            if let bundleURL = running.bundleURL {
                let runningBundlePath = bundleURL.standardizedFileURL.path
                if !stdAppPath.isEmpty && runningBundlePath == stdAppPath {
                    return true
                }
            }
            if let execURL = running.executableURL {
                let runningExecPath = execURL.standardizedFileURL.path
                if !stdAppPath.isEmpty && runningExecPath.hasPrefix(stdAppPath + "/") {
                    return true
                }
            }
            return false
        }
    }

    /// Freezes an immutable `UninstallExecutionPlan` using the dedicated **Uninstall Protection Whitelist** (`R3-03`),
    /// active running-application checks (`R3-09`), and frozen `FileIdentitySnapshot` verification (`R3-02`).
    public func prepareUninstallPlan(
        for app: InstalledApp,
        leftovers: [AppLeftover],
        homeDirectory customHome: String? = nil
    ) -> UninstallExecutionPlan {
        let effectiveHome = customHome ?? homeDirectory
        let selected = leftovers.filter(\.isSelected)
        let running = detectRunningInstances(of: app)
        let whitelistOutcome = whitelistService.loadUninstallProtectionOutcome()

        var commitBlockReasons: [UninstallCommitBlockReason] = []
        if !running.isEmpty {
            commitBlockReasons.append(.appCurrentlyRunning(instances: running))
        }

        if case .failed(_, let error) = whitelistOutcome {
            let detail = error.errorDescription ?? "Uninstall protection whitelist unreadable."
            commitBlockReasons.append(.whitelistUnavailable(detail: detail))
            let blockedAll = selected.map {
                PreCommitBlockedItem(
                    path: $0.path,
                    standardizedPath: PathSafetyGuard.expandAndStandardize($0.path, homeDirectory: effectiveHome),
                    reason: .whitelistUnavailable(detail: detail)
                )
            }
            return UninstallExecutionPlan(
                app: app,
                readyItems: [],
                blockedItems: blockedAll,
                runningInstances: running,
                frozenUninstallWhitelist: [],
                commitBlockReasons: commitBlockReasons
            )
        }

        let patterns = (try? whitelistOutcome.patternsOrThrow()) ?? []
        var expectedIdentities: [String: FileIdentitySnapshot] = [:]
        var leftoverByStdPath: [String: AppLeftover] = [:]

        for item in selected {
            let std = PathSafetyGuard.expandAndStandardize(item.path, homeDirectory: effectiveHome)
            if leftoverByStdPath[std] == nil {
                leftoverByStdPath[std] = item
            }
            if let scanned = item.identitySnapshot {
                expectedIdentities[std] = scanned
            }
        }

        let report = PathSafetyGuard.revalidateBeforeCommit(
            paths: selected.map(\.path),
            whitelist: patterns,
            whitelistOutcome: whitelistOutcome,
            expectedIdentities: expectedIdentities,
            requireExpectedIdentity: true,
            homeDirectory: effectiveHome
        )

        var readyItems: [UninstallPlannedItem] = []
        var blockedItems = report.blockedItems
        for readyStd in report.readyPaths {
            guard let leftover = leftoverByStdPath[readyStd] else { continue }
            // R3-02: Strictly forbid lazy FileIdentitySnapshot.capture fallback for nil scan snapshots
            guard let frozen = expectedIdentities[readyStd] else {
                blockedItems.append(
                    PreCommitBlockedItem(
                        path: leftover.path,
                        standardizedPath: readyStd,
                        reason: .missingScanIdentity
                    )
                )
                continue
            }
            readyItems.append(
                UninstallPlannedItem(
                    leftover: leftover,
                    standardizedPath: readyStd,
                    frozenIdentity: frozen
                )
            )
        }

        if readyItems.isEmpty {
            commitBlockReasons.append(.noItemsSelected)
        }

        return UninstallExecutionPlan(
            app: app,
            readyItems: readyItems,
            blockedItems: blockedItems,
            runningInstances: running,
            frozenUninstallWhitelist: patterns,
            commitBlockReasons: commitBlockReasons
        )
    }

    /// Commits a frozen `UninstallExecutionPlan` after performing an instant pre-commit running-app recheck
    /// and Fail-Closed reload of `uninstallProtection` rules (`R3-03`, `R3-05`, `R3-08`, `R3-09`).
    public func commitUninstallPlan(
        _ plan: UninstallExecutionPlan,
        homeDirectory customHome: String? = nil,
        trashExecutor: PathSafetyGuard.TrashExecutor = PathSafetyGuard.systemTrashExecutor
    ) -> UninstallExecutionReceipt {
        let effectiveHome = customHome ?? homeDirectory
        let liveRunning = detectRunningInstances(of: plan.app)
        let liveWhitelistOutcome = whitelistService.loadUninstallProtectionOutcome()

        var preflightBlocks: [UninstallCommitBlockReason] = []
        if !liveRunning.isEmpty {
            preflightBlocks.append(.appCurrentlyRunning(instances: liveRunning))
        }
        if case .failed(_, let error) = liveWhitelistOutcome {
            preflightBlocks.append(
                .whitelistUnavailable(detail: error.errorDescription ?? "Uninstall protection whitelist unreadable.")
            )
        }
        if plan.readyItems.isEmpty {
            preflightBlocks.append(.noItemsSelected)
        }

        if !preflightBlocks.isEmpty {
            let abortedOutcomes: [SafeTrashOutcome] = plan.readyItems.map { item in
                if case .failed(_, let error) = liveWhitelistOutcome {
                    return .whitelistUnavailable(
                        path: item.standardizedPath,
                        detail: error.errorDescription ?? "Uninstall protection whitelist unreadable."
                    )
                }
                let reason = preflightBlocks.map(\.userFacingExplanation).joined(separator: " ")
                return .failed(path: item.standardizedPath, detail: reason)
            }
            return UninstallExecutionReceipt(
                plan: plan,
                runningInstancesAtCommit: liveRunning,
                batchReport: TrashBatchExecutionReport(
                    outcomes: abortedOutcomes,
                    preBlockedItems: plan.blockedItems,
                    freedBytes: 0
                ),
                blockedByCommitPreflight: preflightBlocks
            )
        }

        let mergedWhitelist = Array(
            Set(plan.frozenUninstallWhitelist + ((try? liveWhitelistOutcome.patternsOrThrow()) ?? []))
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
                freedBytes += item.leftover.sizeBytes
            }
        }

        return UninstallExecutionReceipt(
            plan: plan,
            runningInstancesAtCommit: liveRunning,
            batchReport: TrashBatchExecutionReport(
                outcomes: outcomes,
                preBlockedItems: plan.blockedItems,
                freedBytes: freedBytes
            ),
            blockedByCommitPreflight: []
        )
    }

    /// Commits a frozen `UninstallExecutionPlan` using a single-prompt macOS administrator-elevated
    /// move-to-Trash batch after re-running live running-app and Fail-Closed whitelist preflight checks.
    public func commitUninstallPlanWithAdministratorPrivileges(
        _ plan: UninstallExecutionPlan,
        homeDirectory customHome: String? = nil,
        elevatedBatchExecutor: ([(path: String, expectedIdentity: FileIdentitySnapshot?)], [String], WhitelistLoadOutcome?, String) -> [SafeTrashOutcome] = PathSafetyGuard.trashItemsWithAdministratorPrivileges
    ) -> UninstallExecutionReceipt {
        let effectiveHome = customHome ?? homeDirectory
        let liveRunning = detectRunningInstances(of: plan.app)
        let liveWhitelistOutcome = whitelistService.loadUninstallProtectionOutcome()

        var preflightBlocks: [UninstallCommitBlockReason] = []
        if !liveRunning.isEmpty {
            preflightBlocks.append(.appCurrentlyRunning(instances: liveRunning))
        }
        if case .failed(_, let error) = liveWhitelistOutcome {
            preflightBlocks.append(
                .whitelistUnavailable(detail: error.errorDescription ?? "Uninstall protection whitelist unreadable.")
            )
        }
        if plan.readyItems.isEmpty {
            preflightBlocks.append(.noItemsSelected)
        }

        if !preflightBlocks.isEmpty {
            let abortedOutcomes: [SafeTrashOutcome] = plan.readyItems.map { item in
                if case .failed(_, let error) = liveWhitelistOutcome {
                    return .whitelistUnavailable(
                        path: item.standardizedPath,
                        detail: error.errorDescription ?? "Uninstall protection whitelist unreadable."
                    )
                }
                let reason = preflightBlocks.map(\.userFacingExplanation).joined(separator: " ")
                return .failed(path: item.standardizedPath, detail: reason)
            }
            return UninstallExecutionReceipt(
                plan: plan,
                runningInstancesAtCommit: liveRunning,
                batchReport: TrashBatchExecutionReport(
                    outcomes: abortedOutcomes,
                    preBlockedItems: plan.blockedItems,
                    freedBytes: 0
                ),
                blockedByCommitPreflight: preflightBlocks
            )
        }

        let mergedWhitelist = Array(
            Set(plan.frozenUninstallWhitelist + ((try? liveWhitelistOutcome.patternsOrThrow()) ?? []))
        )
        let batchInputs = plan.readyItems.map { (path: $0.standardizedPath, expectedIdentity: Optional($0.frozenIdentity)) }
        let outcomes = elevatedBatchExecutor(batchInputs, mergedWhitelist, liveWhitelistOutcome, effectiveHome)

        let bytesByPath = Dictionary(uniqueKeysWithValues: plan.readyItems.map { ($0.standardizedPath, $0.leftover.sizeBytes) })
        let freedBytes = outcomes.reduce(Int64(0)) { sum, outcome in
            outcome.didMoveToTrash ? sum + (bytesByPath[outcome.path] ?? 0) : sum
        }

        return UninstallExecutionReceipt(
            plan: plan,
            runningInstancesAtCommit: liveRunning,
            batchReport: TrashBatchExecutionReport(
                outcomes: outcomes,
                preBlockedItems: plan.blockedItems,
                freedBytes: freedBytes
            ),
            blockedByCommitPreflight: []
        )
    }

    // MARK: - Read-Only LaunchAgents Plist Inspection (R3-21)

    /// Scans user-level and local LaunchAgents plists (read-only), strictly distinguishing `.verified`,
    /// `.missing` (executable absent or `Program`/`ProgramArguments[0]` missing/empty), and `.unreadable`
    /// (corrupt/unparseable plist or permission error) so `binaryExists` is NEVER falsely `true` (`R3-21`).
    public func loadLaunchAgents(
        directories: [(path: String, scope: String)]? = nil
    ) -> [LaunchAgentEntry] {
        loadLaunchAgentsDetailed(directories: directories).agents
    }

    public func loadLaunchAgentsDetailed(
        directories: [(path: String, scope: String)]? = nil
    ) -> (agents: [LaunchAgentEntry], readErrors: [String]) {
        let dirs = directories ?? [
            ("\(homeDirectory)/Library/LaunchAgents", "User"),
            ("/Library/LaunchAgents", "System (Local)")
        ]
        let fm = FileManager.default
        var results: [LaunchAgentEntry] = []
        var readErrors: [String] = []

        for (dir, scope) in dirs {
            let files: [String]
            do {
                files = try fm.contentsOfDirectory(atPath: dir)
            } catch let error as NSError {
                if !Self.isFileNotFoundError(error) {
                    readErrors.append("\(dir): \(error.localizedDescription)")
                }
                continue
            }
            for file in files where file.hasSuffix(".plist") {
                let fullPath = (dir as NSString).appendingPathComponent(file)
                let fallbackLabel = (file as NSString).deletingPathExtension

                let data: Data
                do {
                    data = try Data(contentsOf: URL(fileURLWithPath: fullPath))
                } catch {
                    results.append(
                        LaunchAgentEntry(
                            label: fallbackLabel,
                            plistPath: fullPath,
                            scope: scope,
                            program: nil,
                            runAtLoad: false,
                            keepAlive: false,
                            isDisabled: false,
                            binaryStatus: .unreadable,
                            statusDetail: "Cannot read plist file: \(error.localizedDescription)"
                        )
                    )
                    continue
                }

                guard let rawPlist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
                      let dict = rawPlist as? [String: Any]
                else {
                    results.append(
                        LaunchAgentEntry(
                            label: fallbackLabel,
                            plistPath: fullPath,
                            scope: scope,
                            program: nil,
                            runAtLoad: false,
                            keepAlive: false,
                            isDisabled: false,
                            binaryStatus: .unreadable,
                            statusDetail: "Malformed or non-dictionary property list."
                        )
                    )
                    continue
                }

                let rawLabel = (dict["Label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let label = (rawLabel?.isEmpty == false) ? rawLabel! : fallbackLabel
                let runAtLoad = (dict["RunAtLoad"] as? Bool) ?? false
                let keepAlive: Bool = {
                    if let flag = dict["KeepAlive"] as? Bool { return flag }
                    if let dictKeepAlive = dict["KeepAlive"] as? [String: Any] { return !dictKeepAlive.isEmpty }
                    return false
                }()
                let disabled = (dict["Disabled"] as? Bool) ?? false

                let resolvedProgram = extractProgramPath(from: dict)
                guard let programPath = resolvedProgram else {
                    results.append(
                        LaunchAgentEntry(
                            label: label,
                            plistPath: fullPath,
                            scope: scope,
                            program: nil,
                            runAtLoad: runAtLoad,
                            keepAlive: keepAlive,
                            isDisabled: disabled,
                            binaryStatus: .missing,
                            statusDetail: "Plist does not specify a valid Program or ProgramArguments[0] executable."
                        )
                    )
                    continue
                }

                // R3-21: Reject relative paths as unresolvable `.unknown` and verify executable bit (`isExecutableFile`).
                let binaryStatus: LaunchAgentBinaryStatus
                let detail: String?

                if !programPath.hasPrefix("/") && !programPath.hasPrefix("~") {
                    binaryStatus = .unknown
                    detail = "Relative executable path (\(programPath)) cannot be verified without launchd PATH resolution."
                } else {
                    let expandedProgram = PathSafetyGuard.expandAndStandardize(programPath, homeDirectory: homeDirectory)
                    var isDir: ObjCBool = false
                    let fileExists = fm.fileExists(atPath: expandedProgram, isDirectory: &isDir)

                    if !fileExists {
                        if Darwin.access(expandedProgram, F_OK) != 0 && (errno == EACCES || errno == EPERM) {
                            binaryStatus = .unknown
                            detail = "Insufficient permissions to inspect target executable at \(expandedProgram)."
                        } else {
                            binaryStatus = .missing
                            detail = "Target executable not found at \(expandedProgram)."
                        }
                    } else if isDir.boolValue {
                        binaryStatus = .missing
                        detail = "Referenced Program path is a directory, not an executable binary."
                    } else if fm.isExecutableFile(atPath: expandedProgram) {
                        binaryStatus = .verified
                        detail = nil
                    } else if Darwin.access(expandedProgram, X_OK) != 0 && errno == EACCES {
                        // Distinguish non-executable file (no +x bits) vs inaccessible parent/file permissions
                        var st = stat()
                        if stat(expandedProgram, &st) == 0 && (st.st_mode & (S_IXUSR | S_IXGRP | S_IXOTH)) == 0 {
                            binaryStatus = .notExecutable
                            detail = "Target file exists at \(expandedProgram) but lacks executable permissions (+x)."
                        } else {
                            binaryStatus = .unknown
                            detail = "Target executable permissions could not be verified at \(expandedProgram)."
                        }
                    } else {
                        binaryStatus = .notExecutable
                        detail = "Target file exists at \(expandedProgram) but is not executable."
                    }
                }

                results.append(
                    LaunchAgentEntry(
                        label: label,
                        plistPath: fullPath,
                        scope: scope,
                        program: programPath,
                        runAtLoad: runAtLoad,
                        keepAlive: keepAlive,
                        isDisabled: disabled,
                        binaryStatus: binaryStatus,
                        statusDetail: detail
                    )
                )
            }
        }

        let sortedAgents = results.sorted { lhs, rhs in
            if lhs.scope != rhs.scope { return lhs.scope < rhs.scope }
            return lhs.label.localizedCaseInsensitiveCompare(rhs.label) == .orderedAscending
        }
        return (sortedAgents, readErrors)
    }

    public func trashItems(
        _ items: [AppLeftover],
        homeDirectory customHome: String? = nil,
        trashExecutor: PathSafetyGuard.TrashExecutor = PathSafetyGuard.systemTrashExecutor
    ) -> (trashed: Int, freedBytes: Int64, errors: [String]) {
        let effectiveHome = customHome ?? homeDirectory
        let whitelistOutcome = whitelistService.loadUninstallProtectionOutcome()
        let patterns = (try? whitelistOutcome.patternsOrThrow()) ?? []

        var trashed = 0
        var freed: Int64 = 0
        var errors: [String] = []

        for item in items where item.isSelected {
            let outcome = PathSafetyGuard.safeTrashItemDetailed(
                at: item.path,
                whitelist: patterns,
                whitelistOutcome: whitelistOutcome,
                expectedIdentity: item.identitySnapshot,
                homeDirectory: effectiveHome,
                trashExecutor: trashExecutor
            )
            if outcome.didMoveToTrash {
                trashed += 1
                freed += item.sizeBytes
            } else {
                errors.append("\(item.fileName): \(outcome.userFacingMessage)")
            }
        }
        return (trashed, freed, errors)
    }

    // MARK: - Private Conservative Matching Helpers

    private struct LeftoverMatchCriteria {
        let validBundleID: String?
        let exactNameTokens: [String]
        let distinctivePrefixTokens: [String]

        init(app: InstalledApp) {
            let trimmedBundleID = app.bundleID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let bundleComponents = trimmedBundleID.split(separator: ".")
            if trimmedBundleID.count >= 6 && bundleComponents.count >= 2 {
                self.validBundleID = trimmedBundleID
            } else {
                self.validBundleID = nil
            }

            let bundleStem = URL(fileURLWithPath: app.path).deletingPathExtension().lastPathComponent
            var exactNames: [String] = []
            var prefixNames: [String] = []

            for raw in [app.name, bundleStem] {
                let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard cleaned.count >= 4, !Self.isGenericAppToken(cleaned) else { continue }
                if !exactNames.contains(cleaned) {
                    exactNames.append(cleaned)
                }
                if cleaned.count >= 6, !prefixNames.contains(cleaned) {
                    prefixNames.append(cleaned)
                }
                let compact = cleaned.replacingOccurrences(of: " ", with: "")
                if compact.count >= 6, compact != cleaned, !Self.isGenericAppToken(compact), !prefixNames.contains(compact) {
                    prefixNames.append(compact)
                }
            }

            self.exactNameTokens = exactNames
            self.distinctivePrefixTokens = prefixNames
        }

        private static let genericTokens: Set<String> = [
            "app", "apps", "mac", "macos", "pro", "mail", "notes", "music", "photos", "books",
            "home", "news", "time", "state", "ice", "code", "arc", "bear", "dock", "finder",
            "preview", "terminal", "files", "file", "data", "sync", "cloud", "drive", "studio",
            "player", "browser", "client", "helper", "agent", "server", "desktop", "system",
            "tools", "tool", "utility", "utilities", "updater", "launcher", "monitor", "editor"
        ]

        private static func isGenericAppToken(_ token: String) -> Bool {
            genericTokens.contains(token)
        }
    }

    private struct LeftoverMatchEvaluation {
        let confidence: LeftoverMatchConfidence
        let reason: String
    }

    private func evaluateLeftoverMatch(
        itemName: String,
        bucketKind: LeftoverKind,
        criteria: LeftoverMatchCriteria
    ) -> LeftoverMatchEvaluation? {
        let lower = itemName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return nil }

        // 1. Bundle-ID based evaluation (highest precision, strictly dot-boundary anchored)
        if let bundleID = criteria.validBundleID {
            if bucketKind == .groupContainers {
                if lower == bundleID
                    || lower == "group.\(bundleID)"
                    || lower.hasPrefix("group.\(bundleID).")
                    || Self.hasAppleTeamIDPrefix(lower, followedBy: bundleID)
                    || Self.hasAppleTeamIDPrefix(lower, followedBy: "group.\(bundleID)")
                {
                    return LeftoverMatchEvaluation(
                        confidence: .sharedOrGroup,
                        reason: "Shared Group Container matching \(bundleID)"
                    )
                }
                return nil
            }

            switch bucketKind {
            case .preferences:
                if lower == "\(bundleID).plist" {
                    return LeftoverMatchEvaluation(confidence: .exact, reason: "Exact Bundle ID preference plist")
                }
                if lower.hasPrefix("\(bundleID).") && lower.hasSuffix(".plist") {
                    return LeftoverMatchEvaluation(
                        confidence: .heuristic,
                        reason: "Sub-identifier preference plist (\(bundleID).*)"
                    )
                }
            case .savedState:
                if lower == "\(bundleID).savedstate" {
                    return LeftoverMatchEvaluation(confidence: .exact, reason: "Exact Bundle ID saved state")
                }
            case .launchAgents:
                if lower == "\(bundleID).plist" {
                    return LeftoverMatchEvaluation(
                        confidence: .heuristic,
                        reason: "LaunchAgent matching Bundle ID (review before removing background helper)"
                    )
                }
                if lower.hasPrefix("\(bundleID).") && lower.hasSuffix(".plist") {
                    return LeftoverMatchEvaluation(
                        confidence: .heuristic,
                        reason: "Helper LaunchAgent sub-identifier (\(bundleID).*)"
                    )
                }
            case .webKit:
                if lower == bundleID || lower == "\(bundleID).binarycookies" {
                    return LeftoverMatchEvaluation(confidence: .exact, reason: "Exact Bundle ID web storage")
                }
                if lower.hasPrefix("\(bundleID).") {
                    return LeftoverMatchEvaluation(confidence: .heuristic, reason: "Sub-identifier web storage")
                }
            default:
                if lower == bundleID {
                    return LeftoverMatchEvaluation(confidence: .exact, reason: "Exact Bundle ID directory")
                }
                if lower.hasPrefix("\(bundleID).") {
                    return LeftoverMatchEvaluation(
                        confidence: .heuristic,
                        reason: "Helper directory sharing Bundle ID prefix (\(bundleID).*)"
                    )
                }
            }
        }

        // 2. Anchored App Name matching (strictly disabled in Group Containers, Containers, Preferences, Saved State, and LaunchAgents!)
        let allowsExactNameDirectory: Bool
        switch bucketKind {
        case .applicationSupport, .caches, .logs, .webKit:
            allowsExactNameDirectory = true
        case .appBundle, .preferences, .containers, .groupContainers, .savedState, .launchAgents, .other:
            allowsExactNameDirectory = false
        }

        guard allowsExactNameDirectory else { return nil }

        // R3-05: Name-only matches without verified Bundle ID ownership MUST NEVER be auto-selected (.exact);
        // downgrade to `.heuristic` (unchecked by default) so same-name apps with different Bundle IDs cannot collide.
        for exactToken in criteria.exactNameTokens where lower == exactToken {
            return LeftoverMatchEvaluation(
                confidence: .heuristic,
                reason: "App name match (\(itemName)) without verified Bundle ID — unchecked by default"
            )
        }

        // 3. Delimiter-anchored heuristic prefix match (only for distinctive >= 6-char tokens, NEVER auto-selected!)
        for prefixToken in criteria.distinctivePrefixTokens {
            if lower.hasPrefix("\(prefixToken).")
                || lower.hasPrefix("\(prefixToken)-")
                || lower.hasPrefix("\(prefixToken)_")
            {
                return LeftoverMatchEvaluation(
                    confidence: .heuristic,
                    reason: "Heuristic name-prefix match (\(itemName)) — unchecked by default"
                )
            }
        }

        return nil
    }

    private static func hasAppleTeamIDPrefix(_ candidate: String, followedBy expectedSuffix: String) -> Bool {
        guard let dotIdx = candidate.firstIndex(of: ".") else { return false }
        let teamPrefix = candidate[..<dotIdx]
        guard teamPrefix.count == 10,
              teamPrefix.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) })
        else {
            return false
        }
        let remainder = String(candidate[candidate.index(after: dotIdx)...])
        return remainder == expectedSuffix || remainder.hasPrefix("\(expectedSuffix).")
    }

    private func extractProgramPath(from plist: [String: Any]) -> String? {
        if let rawProgram = plist["Program"] {
            guard let progStr = rawProgram as? String else { return nil }
            let trimmed = progStr.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        if let rawArgs = plist["ProgramArguments"] {
            guard let argsArray = rawArgs as? [Any],
                  let firstArg = argsArray.first as? String
            else {
                return nil
            }
            let trimmed = firstArg.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return nil
    }

    private static func isFileNotFoundError(_ error: NSError) -> Bool {
        if error.domain == NSCocoaErrorDomain && (
            error.code == NSFileReadNoSuchFileError || error.code == NSFileNoSuchFileError
        ) {
            return true
        }
        if error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT) {
            return true
        }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            return isFileNotFoundError(underlying)
        }
        return false
    }

    private static func readLastUsedDate(at url: URL) -> Date? {
        if let mdItem = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL),
           let rawDate = MDItemCopyAttribute(mdItem, "kMDItemLastUsedDate" as CFString) as? Date {
            return rawDate
        }
        if let values = try? url.resourceValues(forKeys: [.contentAccessDateKey]),
           let accessDate = values.contentAccessDate {
            return accessDate
        }
        return nil
    }

    private func classifyPath(_ path: String) -> LeftoverKind {
        if path.hasSuffix(".app") { return .appBundle }
        if path.contains("/Library/Caches/") || path.contains("/var/folders/") { return .caches }
        if path.contains("/Library/Preferences/") { return .preferences }
        if path.contains("/Library/Application Support/") { return .applicationSupport }
        if path.contains("/Library/Group Containers/") { return .groupContainers }
        if path.contains("/Library/Containers/") { return .containers }
        if path.contains("/Library/Saved Application State/") { return .savedState }
        if path.contains("/Library/Logs/") { return .logs }
        if path.contains("/Library/WebKit/") || path.contains("/Library/HTTPStorages/") { return .webKit }
        if path.contains("/Library/LaunchAgents/") { return .launchAgents }
        return .other
    }
}
