import Foundation

public enum SoftwareTab: String, CaseIterable, Identifiable, Sendable {
    case applications = "Applications"
    case launchAgents = "Launch Agents"

    public var id: String { rawValue }
}

public enum LeftoverKind: String, CaseIterable, Identifiable, Sendable, Hashable {
    case appBundle = "Application Bundle"
    case caches = "Caches"
    case preferences = "Preferences"
    case applicationSupport = "Application Support"
    case containers = "Containers"
    case groupContainers = "Group Containers"
    case savedState = "Saved State"
    case logs = "Logs"
    case webKit = "WebKit & HTTP Storage"
    case launchAgents = "Launch Agents"
    case other = "Other Data"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .appBundle: return "app.badge"
        case .caches: return "archivebox"
        case .preferences: return "slider.horizontal.below.rectangle"
        case .applicationSupport: return "folder"
        case .containers, .groupContainers: return "shippingbox"
        case .savedState: return "clock.arrow.circlepath"
        case .logs: return "doc.text"
        case .webKit: return "globe"
        case .launchAgents: return "bolt.horizontal"
        case .other: return "doc"
        }
    }
}

/// Ownership attribution confidence for discovered application leftovers (`R3-05`).
/// Only `.exact` matches are selected by default; `.sharedOrGroup` and `.heuristic` items
/// remain unchecked by default so shared vendor containers or name-prefix neighbors are never auto-deleted.
public enum LeftoverMatchConfidence: String, CaseIterable, Sendable, Equatable, Comparable {
    case exact = "exact"
    case sharedOrGroup = "shared"
    case heuristic = "heuristic"

    private var sortRank: Int {
        switch self {
        case .exact: return 0
        case .sharedOrGroup: return 1
        case .heuristic: return 2
        }
    }

    public static func < (lhs: LeftoverMatchConfidence, rhs: LeftoverMatchConfidence) -> Bool {
        lhs.sortRank < rhs.sortRank
    }

    public var defaultSelected: Bool {
        self == .exact
    }
}

public struct AppLeftover: Identifiable, Sendable, Equatable {
    public let id: String
    public let path: String
    public let kind: LeftoverKind
    public let sizeBytes: Int64
    public let isFromMoleDryRun: Bool
    public let confidence: LeftoverMatchConfidence
    public let matchReason: String
    public let identitySnapshot: FileIdentitySnapshot?
    public var isSelected: Bool

    public init(
        path: String,
        kind: LeftoverKind,
        sizeBytes: Int64,
        isFromMoleDryRun: Bool = false,
        confidence: LeftoverMatchConfidence = .exact,
        matchReason: String = "",
        identitySnapshot: FileIdentitySnapshot? = nil,
        isSelected: Bool? = nil
    ) {
        self.id = path
        self.path = path
        self.kind = kind
        self.sizeBytes = sizeBytes
        self.isFromMoleDryRun = isFromMoleDryRun
        self.confidence = confidence
        self.matchReason = matchReason
        self.identitySnapshot = identitySnapshot
        self.isSelected = isSelected ?? confidence.defaultSelected
    }

    public var fileName: String {
        URL(fileURLWithPath: path).lastPathComponent
    }
}

public struct InstalledApp: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let bundleID: String
    public let path: String
    public let version: String?
    public let source: String
    public let uninstallName: String
    public var bundleSizeBytes: Int64
    public var lastUsedDate: Date?

    public init(
        name: String,
        bundleID: String,
        path: String,
        version: String? = nil,
        source: String = "App",
        uninstallName: String? = nil,
        bundleSizeBytes: Int64 = 0,
        lastUsedDate: Date? = nil
    ) {
        self.id = path
        self.name = name
        self.bundleID = bundleID
        self.path = path
        self.version = version
        self.source = source
        self.uninstallName = uninstallName ?? name
        self.bundleSizeBytes = bundleSizeBytes
        self.lastUsedDate = lastUsedDate
    }
}

public struct MoleUninstallListEntry: Codable, Sendable, Equatable {
    public let name: String
    public let bundleID: String?
    public let source: String?
    public let uninstallName: String?
    public let path: String
    public let size: String?

    enum CodingKeys: String, CodingKey {
        case name
        case bundleID = "bundle_id"
        case source
        case uninstallName = "uninstall_name"
        case path
        case size
    }
}

// MARK: - LaunchAgent Verification Status (R3-21)

/// Explicit verification state of a LaunchAgent plist and its referenced target executable (`R3-21`).
/// Prevents unreadable plists or plists missing `Program` / `ProgramArguments[0]` from ever reporting `binaryExists == true`.
public enum LaunchAgentBinaryStatus: String, Sendable, Equatable {
    case verified = "Verified"
    case missing = "Missing"
    case notExecutable = "Not Executable"
    case unknown = "Unknown"
    case unreadable = "Unreadable"
}

public struct LaunchAgentEntry: Identifiable, Sendable, Equatable {
    public let id: String
    public let label: String
    public let plistPath: String
    public let scope: String
    public let program: String?
    public let runAtLoad: Bool
    public let keepAlive: Bool
    public let isDisabled: Bool
    public let binaryStatus: LaunchAgentBinaryStatus
    public let statusDetail: String?

    public var binaryExists: Bool {
        binaryStatus == .verified
    }

    public init(
        label: String,
        plistPath: String,
        scope: String,
        program: String?,
        runAtLoad: Bool,
        keepAlive: Bool,
        isDisabled: Bool,
        binaryStatus: LaunchAgentBinaryStatus,
        statusDetail: String? = nil
    ) {
        self.id = plistPath
        self.label = label
        self.plistPath = plistPath
        self.scope = scope
        self.program = program
        self.runAtLoad = runAtLoad
        self.keepAlive = keepAlive
        self.isDisabled = isDisabled
        self.binaryStatus = binaryStatus
        self.statusDetail = statusDetail
    }

    /// Backward-compatible initializer mapping `binaryExists` boolean when constructing synthetic entries.
    public init(
        label: String,
        plistPath: String,
        scope: String,
        program: String?,
        runAtLoad: Bool,
        keepAlive: Bool,
        isDisabled: Bool,
        binaryExists: Bool
    ) {
        self.init(
            label: label,
            plistPath: plistPath,
            scope: scope,
            program: program,
            runAtLoad: runAtLoad,
            keepAlive: keepAlive,
            isDisabled: isDisabled,
            binaryStatus: binaryExists ? .verified : .missing,
            statusDetail: binaryExists ? nil : "Target executable not found on disk."
        )
    }
}

// MARK: - Immutable UninstallExecutionPlan & Running-App Safety Contract (R3-05 & R3-09)

public enum UninstallCommitBlockReason: Sendable, Equatable {
    case noItemsSelected
    case appCurrentlyRunning(instances: [RunningAppDescriptor])
    case whitelistUnavailable(detail: String)

    public var userFacingExplanation: String {
        switch self {
        case .noItemsSelected:
            return "No application or leftover items are ready to move to Trash."
        case .appCurrentlyRunning(let instances):
            let names = instances.map(\.displayName).joined(separator: ", ")
            return "Quit \(names) before removing its application bundle or Library files so running processes do not rewrite corrupt state."
        case .whitelistUnavailable(let detail):
            return "Software uninstall protection rules could not be safely read: \(detail)"
        }
    }
}

public struct UninstallPlannedItem: Identifiable, Sendable, Equatable {
    public var id: String { standardizedPath }
    public let leftover: AppLeftover
    public let standardizedPath: String
    public let frozenIdentity: FileIdentitySnapshot

    public init(
        leftover: AppLeftover,
        standardizedPath: String,
        frozenIdentity: FileIdentitySnapshot
    ) {
        self.leftover = leftover
        self.standardizedPath = standardizedPath
        self.frozenIdentity = frozenIdentity
    }
}

public struct UninstallExecutionPlan: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let createdAt: Date
    public let app: InstalledApp
    public let includesAppBundle: Bool
    public let readyItems: [UninstallPlannedItem]
    public let readyBytes: Int64
    public let blockedItems: [PreCommitBlockedItem]
    public let runningInstances: [RunningAppDescriptor]
    public let frozenUninstallWhitelist: [String]
    public let commitBlockReasons: [UninstallCommitBlockReason]

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        app: InstalledApp,
        readyItems: [UninstallPlannedItem],
        blockedItems: [PreCommitBlockedItem],
        runningInstances: [RunningAppDescriptor],
        frozenUninstallWhitelist: [String],
        commitBlockReasons: [UninstallCommitBlockReason]
    ) {
        self.id = id
        self.createdAt = createdAt
        self.app = app
        self.includesAppBundle = readyItems.contains { $0.leftover.kind == .appBundle }
        self.readyItems = readyItems
        self.readyBytes = readyItems.reduce(Int64(0)) { $0 + max(0, $1.leftover.sizeBytes) }
        self.blockedItems = blockedItems
        self.runningInstances = runningInstances
        self.frozenUninstallWhitelist = frozenUninstallWhitelist
        self.commitBlockReasons = commitBlockReasons
    }

    public var includesNonExactMatches: Bool {
        readyItems.contains { $0.leftover.confidence != .exact }
    }

    public var canCommit: Bool {
        !readyItems.isEmpty && commitBlockReasons.isEmpty
    }
}

public struct UninstallExecutionReceipt: Sendable, Equatable {
    public let plan: UninstallExecutionPlan
    public let runningInstancesAtCommit: [RunningAppDescriptor]
    public let batchReport: TrashBatchExecutionReport
    public let blockedByCommitPreflight: [UninstallCommitBlockReason]

    public init(
        plan: UninstallExecutionPlan,
        runningInstancesAtCommit: [RunningAppDescriptor],
        batchReport: TrashBatchExecutionReport,
        blockedByCommitPreflight: [UninstallCommitBlockReason] = []
    ) {
        self.plan = plan
        self.runningInstancesAtCommit = runningInstancesAtCommit
        self.batchReport = batchReport
        self.blockedByCommitPreflight = blockedByCommitPreflight
    }

    public var didAbortBeforeTrash: Bool {
        !blockedByCommitPreflight.isEmpty
    }
}
