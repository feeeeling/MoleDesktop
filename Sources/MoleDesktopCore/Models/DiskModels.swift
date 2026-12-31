import Foundation

/// Explicit filesystem read status for an analyzed Disk Map node (`R3-17`).
/// Distinguishes a genuinely empty directory (`readState == .readable && children.isEmpty && itemCount == 0`)
/// from permission-denied (`chmod 000` / TCC blocked) or partially unreadable directory trees.
public enum DiskNodeReadState: Sendable, Equatable {
    case readable
    case permissionDenied(detail: String)
    case partiallyReadable(unreadableCount: Int, sampleError: String)
    case readFailed(detail: String)

    public var isReadableWithoutErrors: Bool {
        self == .readable
    }

    public var errorSummary: String? {
        switch self {
        case .readable:
            return nil
        case .permissionDenied(let detail):
            return "Permission denied: \(detail)"
        case .partiallyReadable(let count, let sample):
            let noun = count == 1 ? "subdirectory" : "subdirectories"
            return "\(count) \(noun) could not be read: \(sample)"
        case .readFailed(let detail):
            return "Read failed: \(detail)"
        }
    }
}

public struct DiskNode: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let path: String
    public let sizeBytes: Int64
    public let isDirectory: Bool
    public let itemCount: Int
    public let children: [DiskNode]
    public let readState: DiskNodeReadState
    public let identitySnapshot: FileIdentitySnapshot?
    public let scanGeneration: UInt64?

    public init(
        name: String,
        path: String,
        sizeBytes: Int64,
        isDirectory: Bool,
        itemCount: Int = 1,
        children: [DiskNode] = [],
        readState: DiskNodeReadState = .readable,
        identitySnapshot: FileIdentitySnapshot? = nil,
        scanGeneration: UInt64? = nil
    ) {
        self.id = path
        self.name = name
        self.path = path
        self.sizeBytes = sizeBytes
        self.isDirectory = isDirectory
        self.itemCount = itemCount
        self.children = children
        self.readState = readState
        self.identitySnapshot = identitySnapshot
        self.scanGeneration = scanGeneration
    }

    public var isUnreadable: Bool {
        switch readState {
        case .permissionDenied, .readFailed:
            return true
        case .readable, .partiallyReadable:
            return false
        }
    }

    public var isPartiallyReadable: Bool {
        if case .partiallyReadable = readState {
            return true
        }
        return false
    }

    /// True ONLY when this node is a directory that was read cleanly with 0 entries (never true for permission errors).
    public var isTrulyEmptyDirectory: Bool {
        isDirectory && readState == .readable && children.isEmpty && sizeBytes == 0 && itemCount == 0
    }

    public func fraction(of total: Int64) -> Double {
        guard total > 0 else { return 0 }
        return min(1.0, max(0.0, Double(sizeBytes) / Double(total)))
    }
}

public struct DiskScanProgress: Sendable, Equatable {
    public var scannedFiles: Int
    public var scannedBytes: Int64
    public var currentSubdirectory: String
    public var generation: UInt64
    public var rootPath: String
    public var unreadableDirectories: Int
    public var isCancelled: Bool

    public init(
        scannedFiles: Int = 0,
        scannedBytes: Int64 = 0,
        currentSubdirectory: String = "",
        generation: UInt64 = 0,
        rootPath: String = "",
        unreadableDirectories: Int = 0,
        isCancelled: Bool = false
    ) {
        self.scannedFiles = scannedFiles
        self.scannedBytes = scannedBytes
        self.currentSubdirectory = currentSubdirectory
        self.generation = generation
        self.rootPath = rootPath
        self.unreadableDirectories = unreadableDirectories
        self.isCancelled = isCancelled
    }

    /// Verifies that this progress event belongs to the active scan `expectedGeneration` and has not been cancelled (`R3-17`).
    public func isValid(
        forGeneration expectedGeneration: UInt64,
        expectedRootPath: String? = nil
    ) -> Bool {
        guard !isCancelled, generation == expectedGeneration else {
            return false
        }
        if let expectedRootPath {
            let lhs = URL(fileURLWithPath: rootPath).standardizedFileURL.path
            let rhs = URL(fileURLWithPath: expectedRootPath).standardizedFileURL.path
            return lhs == rhs
        }
        return true
    }
}

public struct MoleAnalyzeJSON: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable {
        public let scanStatus: String?
        public let name: String
        public let path: String
        public let size: Int64
        public let isDir: Bool

        enum CodingKeys: String, CodingKey {
            case scanStatus = "scan_status"
            case name, path, size
            case isDir = "is_dir"
        }
    }

    public let scanStatus: String?
    public let path: String
    public let overview: Bool?
    public let entries: [Entry]
    public let totalSize: Int64
    public let totalFiles: Int
    public let durationMs: Int?

    enum CodingKeys: String, CodingKey {
        case scanStatus = "scan_status"
        case path, overview, entries
        case totalSize = "total_size"
        case totalFiles = "total_files"
        case durationMs = "duration_ms"
    }
}

public struct MoleEnvironmentInfo: Sendable, Equatable {
    public var cliPath: String?
    public var version: String
    public var macOSVersion: String
    public var architecture: String
    public var sipStatus: String
    public var installMethod: String
    public var isAvailable: Bool
    public var rawVersionOutput: String
    public var engineSource: MoleEngineSource

    public init(
        cliPath: String? = nil,
        version: String = "Not Installed",
        macOSVersion: String = "",
        architecture: String = "",
        sipStatus: String = "Unknown",
        installMethod: String = "Unknown",
        isAvailable: Bool = false,
        rawVersionOutput: String = "",
        engineSource: MoleEngineSource = .unavailable
    ) {
        self.cliPath = cliPath
        self.version = version
        self.macOSVersion = macOSVersion
        self.architecture = architecture
        self.sipStatus = sipStatus
        self.installMethod = installMethod
        self.isAvailable = isAvailable
        self.rawVersionOutput = rawVersionOutput
        self.engineSource = engineSource
    }
}

public struct WhitelistEntry: Identifiable, Sendable, Equatable {
    public let id: String
    public let pattern: String

    public init(pattern: String) {
        self.id = pattern
        self.pattern = pattern
    }
}

public struct MoleHistorySnapshot: Codable, Sendable, Equatable {
    public struct Logs: Codable, Sendable, Equatable {
        public let operations: String?
        public let deletions: String?
    }

    public struct Session: Codable, Sendable, Equatable, Identifiable {
        public var id: String { "\(timestamp ?? "")-\(command ?? "")-\(summary ?? "")" }
        public let timestamp: String?
        public let command: String?
        public let summary: String?
    }

    public let logs: Logs?
    public let limit: Int?
    public let sessions: [Session]?
}
