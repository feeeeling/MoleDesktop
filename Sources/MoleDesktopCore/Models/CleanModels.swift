import Foundation

public enum CleanTab: String, CaseIterable, Identifiable, Sendable {
    case caches = "System & Caches"
    case installers = "Installers"
    case artifacts = "Project Artifacts"

    public var id: String { rawValue }
}

public enum CleanItemKind: String, Sendable, Equatable {
    case cleanable
    case informational
    case nothingToClean
}

public struct CleanSummaryItem: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let title: String
    public let detail: String
    public let estimatedBytes: Int64
    public let itemCount: Int?
    public let kind: CleanItemKind
    public let samplePath: String?

    public init(
        id: UUID = UUID(),
        title: String,
        detail: String,
        estimatedBytes: Int64 = 0,
        itemCount: Int? = nil,
        kind: CleanItemKind = .cleanable,
        samplePath: String? = nil
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.estimatedBytes = estimatedBytes
        self.itemCount = itemCount
        self.kind = kind
        self.samplePath = samplePath
    }
}

public struct CleanFileEntry: Identifiable, Sendable, Equatable {
    public let id: String
    public let category: String
    public let path: String
    public let sizeBytes: Int64
    public let sizeDisplay: String
    public let coveredByAncestorPath: String?
    public let identitySnapshot: FileIdentitySnapshot?
    public var isSelected: Bool

    public init(
        category: String,
        path: String,
        sizeBytes: Int64,
        sizeDisplay: String,
        coveredByAncestorPath: String? = nil,
        identitySnapshot: FileIdentitySnapshot? = nil,
        isSelected: Bool = true
    ) {
        self.id = "\(category)::\(path)"
        self.category = category
        self.path = path
        self.sizeBytes = sizeBytes
        self.sizeDisplay = sizeDisplay
        self.coveredByAncestorPath = coveredByAncestorPath
        self.identitySnapshot = identitySnapshot
        self.isSelected = isSelected
    }

    public var fileName: String {
        URL(fileURLWithPath: path).lastPathComponent
    }
}

/// Physical-identity & ancestor-containment byte deduplication index (`R4-02`).
/// Prevents `counted under` children, ancestor/descendant overlaps, or identical `(st_dev, st_ino)` objects
/// spanning Caches & Installers from being double-counted in staged totals.
public struct StorageDeduplicationIndex: Sendable, Equatable {
    public let standardizedPaths: Set<String>
    public let identityKeys: Set<FileIdentityKey>

    public init(standardizedPaths: Set<String> = [], identityKeys: Set<FileIdentityKey> = []) {
        self.standardizedPaths = standardizedPaths
        self.identityKeys = identityKeys
    }

    public static func deduplicatedByteTotal(
        for entries: [CleanFileEntry],
        excluding existingIndex: StorageDeduplicationIndex = StorageDeduplicationIndex(),
        homeDirectory: String = NSHomeDirectory()
    ) -> Int64 {
        let stdPairs: [(entry: CleanFileEntry, stdPath: String)] = entries.map {
            ($0, PathSafetyGuard.expandAndStandardize($0.path, homeDirectory: homeDirectory))
        }
        let allStdPaths = Set(stdPairs.map(\.stdPath)).union(existingIndex.standardizedPaths)

        var seenPaths = existingIndex.standardizedPaths
        var seenIdentities = existingIndex.identityKeys
        var total: Int64 = 0

        // Sort shorter paths first so ancestors are counted before descendants
        let ordered = stdPairs.sorted { lhs, rhs in
            if lhs.stdPath.count != rhs.stdPath.count { return lhs.stdPath.count < rhs.stdPath.count }
            return lhs.entry.sizeBytes > rhs.entry.sizeBytes
        }

        for (entry, stdPath) in ordered {
            if let coveredBy = entry.coveredByAncestorPath, !coveredBy.isEmpty {
                let coveredStd = PathSafetyGuard.expandAndStandardize(coveredBy, homeDirectory: homeDirectory)
                if allStdPaths.contains(coveredStd) {
                    continue
                }
            }
            if isDescendant(stdPath, ofAnyIn: allStdPaths) {
                continue
            }
            guard seenPaths.insert(stdPath).inserted else { continue }
            if let key = entry.identitySnapshot?.identityKey {
                guard seenIdentities.insert(key).inserted else { continue }
            }
            total += max(0, entry.sizeBytes)
        }
        return total
    }

    public static func buildIndex(
        from entries: [CleanFileEntry],
        homeDirectory: String = NSHomeDirectory()
    ) -> StorageDeduplicationIndex {
        var paths = Set<String>()
        var keys = Set<FileIdentityKey>()
        for entry in entries {
            paths.insert(PathSafetyGuard.expandAndStandardize(entry.path, homeDirectory: homeDirectory))
            if let key = entry.identitySnapshot?.identityKey {
                keys.insert(key)
            }
        }
        return StorageDeduplicationIndex(standardizedPaths: paths, identityKeys: keys)
    }

    public static func deduplicatedByteTotal(
        for installers: [InstallerEntry],
        excluding existingIndex: StorageDeduplicationIndex = StorageDeduplicationIndex(),
        homeDirectory: String = NSHomeDirectory()
    ) -> Int64 {
        var seenPaths = existingIndex.standardizedPaths
        var seenIdentities = existingIndex.identityKeys
        var total: Int64 = 0

        for item in installers {
            if let resolved = item.resolvedPath, !resolved.isEmpty {
                let std = PathSafetyGuard.expandAndStandardize(resolved, homeDirectory: homeDirectory)
                if isDescendant(std, ofAnyIn: seenPaths) || !seenPaths.insert(std).inserted {
                    continue
                }
            }
            if let key = item.identitySnapshot?.identityKey {
                guard seenIdentities.insert(key).inserted else { continue }
            }
            total += max(0, item.sizeBytes)
        }
        return total
    }

    public func contains(path: String?, identity: FileIdentitySnapshot?, homeDirectory: String = NSHomeDirectory()) -> Bool {
        if let key = identity?.identityKey, identityKeys.contains(key) {
            return true
        }
        if let path, !path.isEmpty {
            let std = PathSafetyGuard.expandAndStandardize(path, homeDirectory: homeDirectory)
            if standardizedPaths.contains(std) || Self.isDescendant(std, ofAnyIn: standardizedPaths) {
                return true
            }
        }
        return false
    }

    private static func isDescendant(_ path: String, ofAnyIn candidates: Set<String>) -> Bool {
        var current = path
        while let slash = current.lastIndex(of: "/"), slash > current.startIndex {
            current = String(current[..<slash])
            if candidates.contains(current) {
                return true
            }
        }
        return false
    }
}

public struct CleanCategory: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public var summaryItems: [CleanSummaryItem]
    public var files: [CleanFileEntry]

    public init(
        name: String,
        summaryItems: [CleanSummaryItem] = [],
        files: [CleanFileEntry] = []
    ) {
        self.id = name
        self.name = name
        self.summaryItems = summaryItems
        self.files = files
    }

    public var totalFileBytes: Int64 {
        StorageDeduplicationIndex.deduplicatedByteTotal(for: files)
    }

    public var selectedFileBytes: Int64 {
        StorageDeduplicationIndex.deduplicatedByteTotal(for: files.filter(\.isSelected))
    }

    public var selectedFileCount: Int {
        files.filter(\.isSelected).count
    }

    public var summaryEstimatedBytes: Int64 {
        summaryItems
            .filter { $0.kind == .cleanable }
            .reduce(0) { $0 + $1.estimatedBytes }
    }

    /// Unified category size display:
    /// When exact expandable `files` are present, always report their deduplicated total so the parent
    /// category row matches its expanded path list and remaining reclaimable total.
    /// Fall back to CLI `summaryEstimatedBytes` only when no per-path detail list is attached.
    public var displayEstimatedBytes: Int64 {
        if !files.isEmpty {
            return totalFileBytes
        }
        return summaryEstimatedBytes
    }

    public var hasCleanableContent: Bool {
        !files.isEmpty || summaryItems.contains(where: { $0.kind == .cleanable })
    }
}

public struct CleanScanResult: Sendable, Equatable {
    public var categories: [CleanCategory]
    public var potentialSpaceText: String
    public var potentialSpaceBytes: Int64
    public var totalItemCount: Int
    public var detailListPath: String?
    public var staleDetailListRejected: Bool
    public var skippedNote: String?
    public var systemCachesNeedSudo: Bool
    public var whitelistSummary: String?
    public var rawOutput: String
    public var scannedAt: Date

    public init(
        categories: [CleanCategory] = [],
        potentialSpaceText: String = "0 B",
        potentialSpaceBytes: Int64 = 0,
        totalItemCount: Int = 0,
        detailListPath: String? = nil,
        staleDetailListRejected: Bool = false,
        skippedNote: String? = nil,
        systemCachesNeedSudo: Bool = false,
        whitelistSummary: String? = nil,
        rawOutput: String = "",
        scannedAt: Date = Date()
    ) {
        self.categories = categories
        self.potentialSpaceText = potentialSpaceText
        self.potentialSpaceBytes = potentialSpaceBytes
        self.totalItemCount = totalItemCount
        self.detailListPath = detailListPath
        self.staleDetailListRejected = staleDetailListRejected
        self.skippedNote = skippedNote
        self.systemCachesNeedSudo = systemCachesNeedSudo
        self.whitelistSummary = whitelistSummary
        self.rawOutput = rawOutput
        self.scannedAt = scannedAt
    }

    public var allSelectedFiles: [CleanFileEntry] {
        categories.flatMap { $0.files.filter(\.isSelected) }
    }

    public var selectedTotalBytes: Int64 {
        StorageDeduplicationIndex.deduplicatedByteTotal(for: allSelectedFiles)
    }

    /// Returns an updated scan snapshot with successfully trashed paths pruned and category/overall
    /// byte totals recomputed consistently so parent rows never linger with stale pre-clean estimates.
    public func removingTrashedPaths(
        _ trashedPaths: Set<String>,
        homeDirectory: String = NSHomeDirectory()
    ) -> CleanScanResult {
        guard !trashedPaths.isEmpty else { return self }
        let normalizedTrashed = Set(
            trashedPaths.map { PathSafetyGuard.expandAndStandardize($0, homeDirectory: homeDirectory) }
        )

        var updated = self
        var newCategories: [CleanCategory] = []
        newCategories.reserveCapacity(categories.count)

        for var category in categories {
            let hadFiles = !category.files.isEmpty
            if hadFiles {
                let remaining = category.files.filter { entry in
                    let std = PathSafetyGuard.expandAndStandardize(entry.path, homeDirectory: homeDirectory)
                    return !normalizedTrashed.contains(std)
                }
                if remaining.count != category.files.count {
                    category.files = remaining
                    if remaining.isEmpty {
                        // All cleanable paths in this category were trashed; clear stale cleanable summary estimates.
                        category.summaryItems = category.summaryItems.filter { $0.kind != .cleanable }
                    }
                }
            }
            newCategories.append(category)
        }

        updated.categories = newCategories
        let recomputedBytes = newCategories.reduce(Int64(0)) { $0 + $1.displayEstimatedBytes }
        let allRemainingFiles = newCategories.flatMap(\.files)
        updated.potentialSpaceBytes = recomputedBytes
        updated.potentialSpaceText = ByteFormatting.format(recomputedBytes)
        if !allRemainingFiles.isEmpty || categories.contains(where: { !$0.files.isEmpty }) {
            updated.totalItemCount = allRemainingFiles.count
        }
        return updated
    }
}

public struct InstallerEntry: Identifiable, Sendable, Equatable {
    public let id: String
    public let fileName: String
    public let sourceLabel: String
    public let resolvedPath: String?
    public let sizeDisplay: String
    public let sizeBytes: Int64
    public let identitySnapshot: FileIdentitySnapshot?
    public var isSelected: Bool

    public init(
        fileName: String,
        sourceLabel: String,
        resolvedPath: String?,
        sizeDisplay: String,
        sizeBytes: Int64,
        identitySnapshot: FileIdentitySnapshot? = nil,
        isSelected: Bool = false
    ) {
        self.id = resolvedPath ?? "\(sourceLabel)/\(fileName)"
        self.fileName = fileName
        self.sourceLabel = sourceLabel
        self.resolvedPath = resolvedPath
        self.sizeDisplay = sizeDisplay
        self.sizeBytes = sizeBytes
        self.identitySnapshot = identitySnapshot
        self.isSelected = isSelected
    }
}

public struct PurgeArtifactEntry: Identifiable, Sendable, Equatable {
    public let id: String
    public let projectName: String
    public let artifactName: String
    public let path: String
    public let sizeBytes: Int64
    public let identitySnapshot: FileIdentitySnapshot?
    public var isSelected: Bool

    public init(
        projectName: String,
        artifactName: String,
        path: String,
        sizeBytes: Int64,
        identitySnapshot: FileIdentitySnapshot? = nil,
        isSelected: Bool = false
    ) {
        self.id = path
        self.projectName = projectName
        self.artifactName = artifactName
        self.path = path
        self.sizeBytes = sizeBytes
        self.identitySnapshot = identitySnapshot
        self.isSelected = isSelected
    }
}

// MARK: - Immutable CleanExecutionPlan (R3-04)

public enum CleanPlanSource: String, Sendable, Equatable {
    case systemCaches = "System & Caches"
    case installers = "Installers"
    case buildArtifacts = "Project Artifacts"
    case diskMap = "Disk Map"
}

/// Candidate input normalized across Caches, Installers, Build Artifacts, and Disk Map for plan freezing.
public struct CleanExecutionCandidate: Sendable, Equatable {
    public let path: String
    public let category: String
    public let sizeBytes: Int64
    public let scannedIdentity: FileIdentitySnapshot?

    public init(
        path: String,
        category: String,
        sizeBytes: Int64,
        scannedIdentity: FileIdentitySnapshot? = nil
    ) {
        self.path = path
        self.category = category
        self.sizeBytes = sizeBytes
        self.scannedIdentity = scannedIdentity
    }
}

/// An approved item frozen inside an immutable `CleanExecutionPlan` with its physical `FileIdentitySnapshot`.
public struct CleanPlannedItem: Identifiable, Sendable, Equatable {
    public var id: String { standardizedPath }
    public let originalPath: String
    public let standardizedPath: String
    public let category: String
    public let sizeBytes: Int64
    public let frozenIdentity: FileIdentitySnapshot

    public init(
        originalPath: String,
        standardizedPath: String,
        category: String,
        sizeBytes: Int64,
        frozenIdentity: FileIdentitySnapshot
    ) {
        self.originalPath = originalPath
        self.standardizedPath = standardizedPath
        self.category = category
        self.sizeBytes = sizeBytes
        self.frozenIdentity = frozenIdentity
    }

    public var fileName: String {
        URL(fileURLWithPath: standardizedPath).lastPathComponent
    }
}

/// Strictly immutable execution snapshot binding Preview -> Confirmation Sheet -> Commit -> Receipt (`R3-04`).
/// Once created, mutations to UI selection sets or previously blocked items reappearing on disk
/// CANNOT alter or expand `readyItems`. Final commit revalidation can only shrink or block items whose
/// identity or protection rules changed since plan creation.
public struct CleanExecutionPlan: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let source: CleanPlanSource
    public let createdAt: Date
    public let readyItems: [CleanPlannedItem]
    public let readyBytes: Int64
    public let blockedItems: [PreCommitBlockedItem]
    public let frozenWhitelistPatterns: [String]
    public let whitelistLoadError: WhitelistLoadError?
    /// Scan generation captured when freezing Disk Map plans so stale generations are blocked at commit (`R3-17`).
    public let scanGeneration: UInt64?

    public init(
        id: UUID = UUID(),
        source: CleanPlanSource,
        createdAt: Date = Date(),
        readyItems: [CleanPlannedItem],
        blockedItems: [PreCommitBlockedItem],
        frozenWhitelistPatterns: [String],
        whitelistLoadError: WhitelistLoadError? = nil,
        scanGeneration: UInt64? = nil
    ) {
        self.id = id
        self.source = source
        self.createdAt = createdAt
        self.readyItems = readyItems
        self.readyBytes = readyItems.reduce(Int64(0)) { $0 + max(0, $1.sizeBytes) }
        self.blockedItems = blockedItems
        self.frozenWhitelistPatterns = frozenWhitelistPatterns
        self.whitelistLoadError = whitelistLoadError
        self.scanGeneration = scanGeneration
    }

    public func isGenerationCurrent(_ currentGeneration: UInt64) -> Bool {
        guard let scanGeneration else { return true }
        return scanGeneration == currentGeneration
    }

    public var readyCount: Int {
        readyItems.count
    }

    public var readyPaths: [String] {
        readyItems.map(\.standardizedPath)
    }

    public var canCommit: Bool {
        whitelistLoadError == nil && !readyItems.isEmpty
    }
}
