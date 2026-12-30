import AppKit
import Darwin
import Foundation

public enum OptimizeOutcome: String, Sendable, Equatable {
    case wouldApply = "Would Apply"
    case applied = "Applied"
    case healthy = "Healthy"
    case skipped = "Skipped"
    case attention = "Needs Attention"
    case unavailable = "Unavailable"
    case failed = "Failed"
}

/// Structured benefit classification for maintenance tasks (`R3-01` & `R2-02`/`R1-06`).
/// Eliminates brittle regex scraping of prose descriptions to determine reclaimable bytes.
public enum OptimizeBenefitKind: Sendable, Equatable {
    case cacheRebuild(estimatedBytes: Int64?)
    case reclaimableStorage(estimatedBytes: Int64?)
    case databaseCompaction(estimatedBytes: Int64?)
    case configurationRepair
    case systemHealthCheck

    public var estimatedBytes: Int64? {
        switch self {
        case .cacheRebuild(let bytes),
             .reclaimableStorage(let bytes),
             .databaseCompaction(let bytes):
            return bytes
        case .configurationRepair, .systemHealthCheck:
            return nil
        }
    }
}

/// Truthful capability declaration for the underlying maintenance execution engine (`R3-01`).
/// Upstream `mo optimize` CLI v1.78.0 accepts ONLY `--dry-run`, `--whitelist`, `--debug`, and `--help`
/// (rejecting any ad-hoc per-task subset CLI flag with exit code 1) and runs all tasks not excluded
/// in `~/.config/mole/whitelist_optimize`.
public enum OptimizeExecutionScopeCapability: String, Sendable, Equatable {
    /// CLI runs the full batch of non-whitelisted tasks; ad-hoc UI checkbox deselections cannot be
    /// passed as ephemeral CLI arguments without persisting to `whitelist_optimize`.
    case cliBatchAllNonWhitelisted = "cli_batch_all_non_whitelisted"
    /// Custom or future execution adapter capable of executing an explicit subset of `actionID`s.
    case explicitTaskSubsetSupported = "explicit_task_subset_supported"

    public var supportsEphemeralTaskSubset: Bool {
        self == .explicitTaskSubsetSupported
    }
}

/// Canonical Mole CLI maintenance task catalog (`lib/optimize/catalog.sh`).
public enum OptimizeTaskCatalog {
    public struct Specification: Sendable, Equatable {
        public let actionID: String
        public let title: String
        public let whitelistName: String
        public let requiresClosedDatabaseApps: Bool
        public let defaultBenefitKind: OptimizeBenefitKind
    }

    public static let specifications: [Specification] = [
        Specification(actionID: "cache_refresh", title: "Finder Cache Refresh", whitelistName: "Finder Cache Refresh", requiresClosedDatabaseApps: false, defaultBenefitKind: .cacheRebuild(estimatedBytes: nil)),
        Specification(actionID: "saved_state_cleanup", title: "App State Cleanup", whitelistName: "App State Cleanup", requiresClosedDatabaseApps: false, defaultBenefitKind: .reclaimableStorage(estimatedBytes: nil)),
        Specification(actionID: "fix_broken_configs", title: "Broken Config Repair", whitelistName: "Broken Config Repair", requiresClosedDatabaseApps: false, defaultBenefitKind: .configurationRepair),
        Specification(actionID: "network_optimization", title: "Network Cache Refresh", whitelistName: "Network Cache Refresh", requiresClosedDatabaseApps: false, defaultBenefitKind: .cacheRebuild(estimatedBytes: nil)),
        Specification(actionID: "sqlite_vacuum", title: "Database Optimization", whitelistName: "Database Optimization", requiresClosedDatabaseApps: true, defaultBenefitKind: .databaseCompaction(estimatedBytes: nil)),
        Specification(actionID: "prevent_network_dsstore", title: "Prevent Finder .DS_Store", whitelistName: "Prevent Finder .DS_Store", requiresClosedDatabaseApps: false, defaultBenefitKind: .configurationRepair),
        Specification(actionID: "legacy_overrides_audit", title: "Legacy Overrides", whitelistName: "Legacy Overrides", requiresClosedDatabaseApps: false, defaultBenefitKind: .configurationRepair),
        Specification(actionID: "network_stack_optimize", title: "Network Stack Refresh", whitelistName: "Network Stack Refresh", requiresClosedDatabaseApps: false, defaultBenefitKind: .systemHealthCheck),
        Specification(actionID: "disk_permissions_repair", title: "Permission Repair", whitelistName: "Permission Repair", requiresClosedDatabaseApps: false, defaultBenefitKind: .configurationRepair),
        Specification(actionID: "spotlight_index_optimize", title: "Spotlight Optimization", whitelistName: "Spotlight Optimization", requiresClosedDatabaseApps: false, defaultBenefitKind: .systemHealthCheck),
        Specification(actionID: "spotlight_orphan_rules_cleanup", title: "Spotlight Orphan Rules", whitelistName: "Spotlight Orphan Rules", requiresClosedDatabaseApps: false, defaultBenefitKind: .configurationRepair),
        Specification(actionID: "periodic_maintenance", title: "Periodic Maintenance", whitelistName: "Periodic Maintenance", requiresClosedDatabaseApps: false, defaultBenefitKind: .systemHealthCheck),
        Specification(actionID: "shared_file_list_repair", title: "Shared File Lists", whitelistName: "Shared File Lists", requiresClosedDatabaseApps: false, defaultBenefitKind: .configurationRepair),
        Specification(actionID: "disk_verify", title: "Disk Health", whitelistName: "Disk Health", requiresClosedDatabaseApps: false, defaultBenefitKind: .systemHealthCheck),
        Specification(actionID: "login_items_audit", title: "Login Items", whitelistName: "Login Items Audit", requiresClosedDatabaseApps: false, defaultBenefitKind: .systemHealthCheck),
        Specification(actionID: "quarantine_cleanup", title: "Quarantine Database Cleanup", whitelistName: "Quarantine Database Cleanup", requiresClosedDatabaseApps: false, defaultBenefitKind: .databaseCompaction(estimatedBytes: nil)),
        Specification(actionID: "launch_agents_cleanup", title: "Launch Agents Cleanup", whitelistName: "Launch Agents Cleanup", requiresClosedDatabaseApps: false, defaultBenefitKind: .systemHealthCheck),
        Specification(actionID: "notification_cleanup", title: "Notifications", whitelistName: "Notifications", requiresClosedDatabaseApps: false, defaultBenefitKind: .reclaimableStorage(estimatedBytes: nil)),
        Specification(actionID: "coreduet_cleanup", title: "Usage Data", whitelistName: "Usage Data", requiresClosedDatabaseApps: false, defaultBenefitKind: .reclaimableStorage(estimatedBytes: nil))
    ]

    public static func specification(forTitle title: String) -> Specification? {
        let normalized = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = specifications.first(where: {
            $0.title.caseInsensitiveCompare(normalized) == .orderedSame
                || $0.actionID.caseInsensitiveCompare(normalized) == .orderedSame
                || $0.whitelistName.caseInsensitiveCompare(normalized) == .orderedSame
        }) {
            return exact
        }
        let lower = normalized.lowercased()
        if lower.contains("sqlite") || lower.contains("database optimization") || (lower.contains("vacuum") && lower.contains("database")) {
            return specifications.first(where: { $0.actionID == "sqlite_vacuum" })
        }
        if lower.contains("quicklook") || lower.contains("finder cache") {
            return specifications.first(where: { $0.actionID == "cache_refresh" })
        }
        if lower.contains("dns") || lower.contains("network cache") {
            return specifications.first(where: { $0.actionID == "network_optimization" })
        }
        if lower.contains("saved") && lower.contains("state") {
            return specifications.first(where: { $0.actionID == "saved_state_cleanup" })
        }
        return nil
    }

    public static func canonicalActionID(forTitle title: String) -> String {
        if let spec = specification(forTitle: title) {
            return spec.actionID
        }
        let slug = title
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "_")
        return slug.isEmpty ? "custom_task" : slug
    }

    /// Exact engine-compatible optimize whitelist matching (`lib/manage/whitelist.sh:363-378` & `lib/optimize/tasks.sh:2360-2367`).
    /// Matches ONLY canonical action IDs (plus legacy `"system_maintenance"` for `"network_optimization"`),
    /// never fuzzy/lowercased display titles or unrelated diagnostic filesystem paths.
    public static func isActionWhitelisted(_ actionID: String, whitelist: [String]) -> Bool {
        let exactSet = Set(whitelist.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        if exactSet.contains(actionID) {
            return true
        }
        if actionID == "network_optimization" && exactSet.contains("system_maintenance") {
            return true
        }
        return false
    }
}

/// Snapshot of a running macOS application process inspected via `NSWorkspace.shared.runningApplications`.
public struct RunningAppDescriptor: Identifiable, Sendable, Equatable, Hashable {
    public var id: String { "\(bundleID.isEmpty ? displayName : bundleID)::\(processIdentifier)" }
    public let bundleID: String
    public let displayName: String
    public let processIdentifier: pid_t
    public let bundleURL: URL?
    public let executableURL: URL?

    public init(
        bundleID: String,
        displayName: String,
        processIdentifier: pid_t = 0,
        bundleURL: URL? = nil,
        executableURL: URL? = nil
    ) {
        self.bundleID = bundleID
        self.displayName = displayName
        self.processIdentifier = processIdentifier
        self.bundleURL = bundleURL
        self.executableURL = executableURL
    }
}

/// Protocol abstracting live `NSWorkspace.shared.runningApplications` inspection for deterministic unit testing (`R3-09` & `R3-10`).
public protocol RunningApplicationInspecting: Sendable {
    func runningApplications() -> [RunningAppDescriptor]
}

/// Production `NSWorkspace.shared.runningApplications` inspector.
public struct WorkspaceRunningApplicationInspector: RunningApplicationInspecting {
    public init() {}

    public func runningApplications() -> [RunningAppDescriptor] {
        NSWorkspace.shared.runningApplications
            .filter { !$0.isTerminated }
            .map { app in
                RunningAppDescriptor(
                    bundleID: app.bundleIdentifier ?? "",
                    displayName: app.localizedName
                        ?? app.bundleURL?.deletingPathExtension().lastPathComponent
                        ?? app.bundleIdentifier
                        ?? "Unknown App",
                    processIdentifier: app.processIdentifier,
                    bundleURL: app.bundleURL,
                    executableURL: app.executableURL
                )
            }
    }
}

/// Bundle-ID catalog aligned strictly with Mole CLI 1.78.0 `opt_sqlite_vacuum` (`lib/optimize/tasks.sh:557,590-595`).
/// Engine only vacuums Mail, Safari, and Messages databases and checks `pgrep -x` on those exact apps (`R3-10`).
public enum OptimizeDatabaseAppCatalog {
    public static let monitoredBundleIDsToDisplayNames: [String: String] = [
        "com.apple.mail": "Mail",
        "com.apple.safari": "Safari",
        "com.apple.mobilesms": "Messages"
    ]

    public static let monitoredProcessNamesToBundleIDs: [String: String] = [
        "mail": "com.apple.mail",
        "safari": "com.apple.safari",
        "messages": "com.apple.mobilesms"
    ]

    public static func matchingBlockingApps(from running: [RunningAppDescriptor]) -> [RunningAppDescriptor] {
        var seenBundleIDs = Set<String>()
        var matches: [RunningAppDescriptor] = []
        for app in running {
            let lower = app.bundleID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let resolvedBundleID: String
            let canonicalName: String
            if !lower.isEmpty, let name = monitoredBundleIDsToDisplayNames[lower] {
                resolvedBundleID = lower
                canonicalName = name
            } else if let mappedID = monitoredProcessNamesToBundleIDs[app.displayName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()],
                      let name = monitoredBundleIDsToDisplayNames[mappedID]
            {
                resolvedBundleID = mappedID
                canonicalName = name
            } else {
                continue
            }
            guard seenBundleIDs.insert(resolvedBundleID).inserted else { continue }
            matches.append(
                RunningAppDescriptor(
                    bundleID: app.bundleID.isEmpty ? resolvedBundleID : app.bundleID,
                    displayName: app.displayName.isEmpty ? canonicalName : app.displayName,
                    processIdentifier: app.processIdentifier,
                    bundleURL: app.bundleURL,
                    executableURL: app.executableURL
                )
            )
        }
        return matches.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }
}

public struct OptimizeTaskItem: Identifiable, Sendable, Equatable {
    public let id: String
    public let actionID: String
    public let title: String
    public let description: String
    public let messages: [String]
    public let outcome: OptimizeOutcome
    public let estimatedBytes: Int64?
    public let benefitKind: OptimizeBenefitKind
    public let requiresClosedDatabaseApps: Bool

    public init(
        title: String,
        description: String,
        messages: [String],
        outcome: OptimizeOutcome,
        actionID: String? = nil,
        estimatedBytes: Int64? = nil,
        benefitKind: OptimizeBenefitKind? = nil,
        requiresClosedDatabaseApps: Bool? = nil
    ) {
        let spec = OptimizeTaskCatalog.specification(forTitle: actionID ?? title)
        let resolvedActionID = actionID ?? spec?.actionID ?? OptimizeTaskCatalog.canonicalActionID(forTitle: title)
        let resolvedRequiresClosedApps = requiresClosedDatabaseApps ?? spec?.requiresClosedDatabaseApps ?? false
        let resolvedEstimated = estimatedBytes ?? benefitKind?.estimatedBytes

        let resolvedBenefit: OptimizeBenefitKind
        if let benefitKind {
            resolvedBenefit = benefitKind
        } else if let spec {
            switch spec.defaultBenefitKind {
            case .cacheRebuild:
                resolvedBenefit = .cacheRebuild(estimatedBytes: resolvedEstimated)
            case .reclaimableStorage:
                resolvedBenefit = .reclaimableStorage(estimatedBytes: resolvedEstimated)
            case .databaseCompaction:
                resolvedBenefit = .databaseCompaction(estimatedBytes: resolvedEstimated)
            case .configurationRepair:
                resolvedBenefit = .configurationRepair
            case .systemHealthCheck:
                resolvedBenefit = .systemHealthCheck
            }
        } else if let resolvedEstimated {
            resolvedBenefit = .reclaimableStorage(estimatedBytes: resolvedEstimated)
        } else {
            resolvedBenefit = .systemHealthCheck
        }

        self.id = title
        self.actionID = resolvedActionID
        self.title = title
        self.description = description
        self.messages = messages
        self.outcome = outcome
        self.estimatedBytes = resolvedEstimated
        self.benefitKind = resolvedBenefit
        self.requiresClosedDatabaseApps = resolvedRequiresClosedApps
    }

    public var reclaimableBytes: Int64 {
        max(0, estimatedBytes ?? 0)
    }
}

public struct OptimizeScanResult: Sendable, Equatable {
    public var systemLine: String?
    public var diagnosisLine: String?
    public var tasks: [OptimizeTaskItem]
    public var summaryHeadline: String
    public var summaryDetail: String
    public var wouldApplyCount: Int
    public var executionScopeCapability: OptimizeExecutionScopeCapability
    public var isDryRun: Bool
    public var rawOutput: String
    public var scannedAt: Date

    public init(
        systemLine: String? = nil,
        diagnosisLine: String? = nil,
        tasks: [OptimizeTaskItem] = [],
        summaryHeadline: String = "",
        summaryDetail: String = "",
        wouldApplyCount: Int = 0,
        executionScopeCapability: OptimizeExecutionScopeCapability = .cliBatchAllNonWhitelisted,
        isDryRun: Bool = true,
        rawOutput: String = "",
        scannedAt: Date = Date()
    ) {
        self.systemLine = systemLine
        self.diagnosisLine = diagnosisLine
        self.tasks = tasks
        self.summaryHeadline = summaryHeadline
        self.summaryDetail = summaryDetail
        self.wouldApplyCount = wouldApplyCount
        self.executionScopeCapability = executionScopeCapability
        self.isDryRun = isDryRun
        self.rawOutput = rawOutput
        self.scannedAt = scannedAt
    }

    /// Structured total estimated bytes across actionable tasks (`outcome == .wouldApply || .applied`).
    public var totalEstimatedReclaimableBytes: Int64 {
        tasks
            .filter { $0.outcome == .wouldApply || $0.outcome == .applied }
            .reduce(Int64(0)) { $0 + $1.reclaimableBytes }
    }

    public var hasFailedTasks: Bool {
        tasks.contains { $0.outcome == .failed }
    }
}

// MARK: - Immutable Maintenance Execution Plan, Preflight Recheck & Receipt (R3-01 & R3-10)

public enum MaintenanceCommitBlockReason: Sendable, Equatable {
    case noActionableTasks
    case cliBatchCannotExcludeTasks(excludedActionIDs: [String])
    case blockedByRunningDatabaseApps(apps: [RunningAppDescriptor])
    case staleDryRunScopeChanged(actionIDs: [String])
    case whitelistUnavailable(detail: String)
    case whitelistChangedSincePlan

    public var userFacingExplanation: String {
        switch self {
        case .noActionableTasks:
            return "No actionable maintenance tasks are ready to apply."
        case .cliBatchCannotExcludeTasks(let ids):
            return "Mole CLI executes all non-whitelisted maintenance tasks as a single batch and cannot exclude ad-hoc deselected tasks (\(ids.joined(separator: ", "))). Add persistent exclusions to Maintenance Protection Whitelist first or run the full ready batch."
        case .blockedByRunningDatabaseApps(let apps):
            let names = apps.map(\.displayName).joined(separator: ", ")
            return "Close active database applications before running SQLite maintenance: \(names)."
        case .staleDryRunScopeChanged(let ids):
            return "Execution scope changed since preview (\(ids.joined(separator: ", ")) may now run after apps closed). Re-run Maintenance Preview before confirming."
        case .whitelistUnavailable(let detail):
            return "Maintenance protection whitelist could not be safely read: \(detail)"
        case .whitelistChangedSincePlan:
            return "Maintenance protection rules changed after preview; re-verify the plan before applying."
        }
    }
}

public struct MaintenanceExecutionPlan: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let createdAt: Date
    public let scopeCapability: OptimizeExecutionScopeCapability
    public let readyTasks: [OptimizeTaskItem]
    public let excludedTasks: [OptimizeTaskItem]
    public let blockedTasks: [OptimizeTaskItem]
    public let nonActionableTasks: [OptimizeTaskItem]
    public let blockingDatabaseApps: [RunningAppDescriptor]
    public let frozenOptimizeWhitelist: [String]
    public let readyEstimatedBytes: Int64
    public let deferredEstimatedBytes: Int64
    public let commitBlockReasons: [MaintenanceCommitBlockReason]

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        scopeCapability: OptimizeExecutionScopeCapability,
        readyTasks: [OptimizeTaskItem],
        excludedTasks: [OptimizeTaskItem],
        blockedTasks: [OptimizeTaskItem],
        nonActionableTasks: [OptimizeTaskItem],
        blockingDatabaseApps: [RunningAppDescriptor],
        frozenOptimizeWhitelist: [String],
        commitBlockReasons: [MaintenanceCommitBlockReason]
    ) {
        self.id = id
        self.createdAt = createdAt
        self.scopeCapability = scopeCapability
        self.readyTasks = readyTasks
        self.excludedTasks = excludedTasks
        self.blockedTasks = blockedTasks
        self.nonActionableTasks = nonActionableTasks
        self.blockingDatabaseApps = blockingDatabaseApps
        self.frozenOptimizeWhitelist = frozenOptimizeWhitelist
        self.readyEstimatedBytes = readyTasks.reduce(Int64(0)) { $0 + $1.reclaimableBytes }
        self.deferredEstimatedBytes = blockedTasks.reduce(Int64(0)) { $0 + $1.reclaimableBytes }
        self.commitBlockReasons = commitBlockReasons
    }

    public var canCommit: Bool {
        !readyTasks.isEmpty && commitBlockReasons.isEmpty
    }
}

public struct MaintenancePreflightRecheckResult: Sendable, Equatable {
    public let planID: UUID
    public let checkedAt: Date
    public let currentRunningDatabaseApps: [RunningAppDescriptor]
    public let newlyLaunchedDatabaseApps: [RunningAppDescriptor]
    public let whitelistOutcome: WhitelistLoadOutcome
    public let blockReasons: [MaintenanceCommitBlockReason]

    public init(
        planID: UUID,
        checkedAt: Date = Date(),
        currentRunningDatabaseApps: [RunningAppDescriptor],
        newlyLaunchedDatabaseApps: [RunningAppDescriptor],
        whitelistOutcome: WhitelistLoadOutcome,
        blockReasons: [MaintenanceCommitBlockReason]
    ) {
        self.planID = planID
        self.checkedAt = checkedAt
        self.currentRunningDatabaseApps = currentRunningDatabaseApps
        self.newlyLaunchedDatabaseApps = newlyLaunchedDatabaseApps
        self.whitelistOutcome = whitelistOutcome
        self.blockReasons = blockReasons
    }

    public var canProceed: Bool {
        blockReasons.isEmpty
    }
}

public enum OptimizeExecutionError: LocalizedError, Sendable, Equatable {
    case planBlocked(reasons: [MaintenanceCommitBlockReason])

    public var errorDescription: String? {
        switch self {
        case .planBlocked(let reasons):
            return reasons.map(\.userFacingExplanation).joined(separator: " ")
        }
    }
}

public struct MaintenanceExecutionReceipt: Sendable, Equatable {
    public let plan: MaintenanceExecutionPlan
    public let preflight: MaintenancePreflightRecheckResult
    public let scanResult: OptimizeScanResult
    public let appliedTasks: [OptimizeTaskItem]
    public let skippedTasks: [OptimizeTaskItem]
    public let unavailableTasks: [OptimizeTaskItem]
    public let attentionTasks: [OptimizeTaskItem]
    public let failedTasks: [OptimizeTaskItem]

    public init(
        plan: MaintenanceExecutionPlan,
        preflight: MaintenancePreflightRecheckResult,
        scanResult: OptimizeScanResult
    ) {
        self.plan = plan
        self.preflight = preflight
        self.scanResult = scanResult
        self.appliedTasks = scanResult.tasks.filter { $0.outcome == .applied }
        self.skippedTasks = scanResult.tasks.filter { $0.outcome == .skipped }
        self.unavailableTasks = scanResult.tasks.filter { $0.outcome == .unavailable }
        self.attentionTasks = scanResult.tasks.filter { $0.outcome == .attention }
        self.failedTasks = scanResult.tasks.filter { $0.outcome == .failed }
    }

    /// Canonical action IDs present in frozen `plan.readyTasks` that did not report `.applied` (`R3-06`).
    public var missingPlannedActionIDs: [String] {
        let appliedIDs = Set(appliedTasks.map(\.actionID))
        return plan.readyTasks
            .map(\.actionID)
            .filter { !appliedIDs.contains($0) }
    }

    /// Canonical action IDs that reported `.applied` despite not being in frozen `plan.readyTasks` (`R3-06`).
    public var unexpectedAppliedActionIDs: [String] {
        let plannedIDs = Set(plan.readyTasks.map(\.actionID))
        return appliedTasks
            .map(\.actionID)
            .filter { !plannedIDs.contains($0) }
    }

    /// True ONLY when `plan.readyTasks` is non-empty and matches the exact applied action ID set (`R3-06`).
    public var matchesFrozenPlanScope: Bool {
        let plannedIDs = Set(plan.readyTasks.map(\.actionID))
        let appliedIDs = Set(appliedTasks.map(\.actionID))
        return !plannedIDs.isEmpty && plannedIDs == appliedIDs
    }

    /// Strict completion contract (`R3-06`): zero parsed tasks, all-skipped/unavailable runs,
    /// unrecognized output, or any drift from the frozen `readyTasks` set MUST NEVER report green success.
    public var completedWithoutFailures: Bool {
        !scanResult.tasks.isEmpty
            && !appliedTasks.isEmpty
            && failedTasks.isEmpty
            && attentionTasks.isEmpty
            && matchesFrozenPlanScope
    }

    public var abnormalRunExplanation: String? {
        if scanResult.tasks.isEmpty {
            return "Maintenance command exited without reporting any recognizable task results."
        }
        if !failedTasks.isEmpty || !attentionTasks.isEmpty {
            return nil
        }
        if appliedTasks.isEmpty {
            if !skippedTasks.isEmpty || !unavailableTasks.isEmpty {
                return "No maintenance tasks were applied (\(skippedTasks.count) skipped, \(unavailableTasks.count) unavailable)."
            }
            return "No maintenance tasks reported an applied change."
        }
        if !matchesFrozenPlanScope {
            var details: [String] = []
            if plan.readyTasks.isEmpty {
                details.append("no ready tasks were confirmed in the frozen plan")
            }
            if !missingPlannedActionIDs.isEmpty {
                details.append("planned tasks not applied: \(missingPlannedActionIDs.joined(separator: ", "))")
            }
            if !unexpectedAppliedActionIDs.isEmpty {
                details.append("unplanned tasks applied: \(unexpectedAppliedActionIDs.joined(separator: ", "))")
            }
            return "Maintenance execution receipt did not match the confirmed plan (\(details.joined(separator: "; ")))."
        }
        return nil
    }
}
