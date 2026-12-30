import Darwin
import Foundation

public final class DiskAnalyzerService: Sendable {
    private let cli: MoleCLI

    public init(cli: MoleCLI = .shared) {
        self.cli = cli
    }

    /// Scans `rootPath` via `mo analyze --json <path>` and returns a `DiskNode` sorted by size descending.
    public func scanDirectoryWithMoleJSON(
        at rootPath: String,
        generation: UInt64 = 0,
        timeout: TimeInterval = 120
    ) async throws -> DiskNode {
        let rootURL = URL(fileURLWithPath: rootPath).standardizedFileURL
        guard FileManager.default.fileExists(atPath: rootURL.path) else {
            throw NSError(
                domain: "MoleDesktop.DiskAnalyzer",
                code: 404,
                userInfo: [NSLocalizedDescriptionKey: "Directory not found: \(rootPath)"]
            )
        }

        let res = try await cli.run(arguments: ["analyze", "--json", rootURL.path], timeout: timeout, allowNonZeroExit: false)
        guard res.exitCode == 0 else {
            throw MoleCLIError.executionFailed(exitCode: res.exitCode, message: res.combinedOutput)
        }

        let report = try MoleOutputParser.parseAnalyzeJSON(res.stdout)
        return Self.diskNode(from: report, generation: generation)
    }

    /// Converts a parsed `MoleAnalyzeJSON` payload into a `DiskNode` sorted by size descending.
    public static func diskNode(from report: MoleAnalyzeJSON, generation: UInt64? = nil) -> DiskNode {
        let rootURL = URL(fileURLWithPath: report.path).standardizedFileURL
        let children = report.entries
            .map { entry in
                DiskNode(
                    name: entry.name,
                    path: entry.path,
                    sizeBytes: entry.size,
                    isDirectory: entry.isDir,
                    itemCount: entry.isDir && entry.size == 0 ? 0 : 1,
                    children: [],
                    readState: mapScanStatus(entry.scanStatus),
                    identitySnapshot: FileIdentitySnapshot.capture(at: entry.path),
                    scanGeneration: generation
                )
            }
            .sorted { $0.sizeBytes > $1.sizeBytes }

        let totalSize = report.totalSize > 0
            ? report.totalSize
            : children.reduce(Int64(0)) { $0 + $1.sizeBytes }

        return DiskNode(
            name: rootURL.lastPathComponent.isEmpty ? rootURL.path : rootURL.lastPathComponent,
            path: rootURL.path,
            sizeBytes: totalSize,
            isDirectory: true,
            itemCount: report.totalFiles,
            children: children,
            readState: mapScanStatus(report.scanStatus),
            identitySnapshot: FileIdentitySnapshot.capture(at: rootURL.path),
            scanGeneration: generation
        )
    }

    /// Concurrently scans `rootPath` using Swift structured concurrency (`TaskGroup`),
    /// explicitly distinguishing readable empty directories (`0` items, `.readable`) from permission-denied
    /// or partially unreadable directories (`R3-17`), stamping `generation` on progress and nodes, and never following symlinks.
    public func scanDirectory(
        at rootPath: String,
        maxDepthForTree: Int = 3,
        generation: UInt64 = 0,
        onProgress: (@Sendable (DiskScanProgress) -> Void)? = nil
    ) async throws -> DiskNode {
        try await scanDirectory(
            at: rootPath,
            maxDepthForTree: maxDepthForTree,
            generation: generation,
            cancellationCheck: { false },
            onProgress: onProgress
        )
    }

    public func scanDirectory(
        at rootPath: String,
        maxDepthForTree: Int = 3,
        generation: UInt64 = 0,
        cancellationCheck isCancelled: @escaping @Sendable () -> Bool,
        onProgress: (@Sendable (DiskScanProgress) -> Void)? = nil
    ) async throws -> DiskNode {
        let rootURL = URL(fileURLWithPath: rootPath).standardizedFileURL
        var rootStat = stat()
        guard lstat(rootURL.path, &rootStat) == 0 else {
            let err = errno
            if err == EACCES || err == EPERM {
                return DiskNode(
                    name: rootURL.lastPathComponent.isEmpty ? rootURL.path : rootURL.lastPathComponent,
                    path: rootURL.path,
                    sizeBytes: 0,
                    isDirectory: true,
                    itemCount: 0,
                    children: [],
                    readState: .permissionDenied(detail: String(cString: strerror(err))),
                    identitySnapshot: nil,
                    scanGeneration: generation
                )
            }
            throw NSError(
                domain: "MoleDesktop.DiskAnalyzer",
                code: 404,
                userInfo: [NSLocalizedDescriptionKey: "Directory not found: \(rootPath)"]
            )
        }

        if Task.isCancelled || isCancelled() {
            throw CancellationError()
        }

        let rootIdentity = FileIdentitySnapshot.capture(at: rootURL.path)
        let fm = FileManager.default
        let keys: [URLResourceKey] = [
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .isPackageKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .fileSizeKey
        ]

        let topContents: [URL]
        do {
            topContents = try fm.contentsOfDirectory(
                at: rootURL,
                includingPropertiesForKeys: keys,
                options: [.skipsSubdirectoryDescendants]
            )
        } catch let error as NSError {
            let readState = Self.classifyReadError(error)
            return DiskNode(
                name: rootURL.lastPathComponent.isEmpty ? rootURL.path : rootURL.lastPathComponent,
                path: rootURL.path,
                sizeBytes: 0,
                isDirectory: true,
                itemCount: 0,
                children: [],
                readState: readState,
                identitySnapshot: rootIdentity,
                scanGeneration: generation
            )
        }

        let counter = ProgressCounter(generation: generation, rootPath: rootURL.path, isCancelled: isCancelled)

        let children: [DiskNode] = await withTaskGroup(of: DiskNode?.self) { group in
            for itemURL in topContents {
                group.addTask {
                    if Task.isCancelled || isCancelled() { return nil }
                    return self.scanNode(
                        url: itemURL,
                        remainingTreeDepth: max(0, maxDepthForTree - 1),
                        generation: generation,
                        isCancelled: isCancelled,
                        counter: counter,
                        onProgress: onProgress
                    )
                }
            }

            var collected: [DiskNode] = []
            for await child in group {
                if let child {
                    collected.append(child)
                }
            }
            return collected.sorted { lhs, rhs in
                if lhs.sizeBytes != rhs.sizeBytes {
                    return lhs.sizeBytes > rhs.sizeBytes
                }
                if lhs.isUnreadable != rhs.isUnreadable {
                    return lhs.isUnreadable
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        }

        if Task.isCancelled || isCancelled() {
            throw CancellationError()
        }

        let totalSize = children.reduce(Int64(0)) { $0 + $1.sizeBytes }
        let totalItems = children.reduce(0) { $0 + $1.itemCount }
        let rootReadState = Self.aggregateChildReadStates(children)

        return DiskNode(
            name: rootURL.lastPathComponent.isEmpty ? rootURL.path : rootURL.lastPathComponent,
            path: rootURL.path,
            sizeBytes: totalSize,
            isDirectory: true,
            itemCount: totalItems,
            children: children,
            readState: rootReadState,
            identitySnapshot: rootIdentity,
            scanGeneration: generation
        )
    }

    private func scanNode(
        url: URL,
        remainingTreeDepth: Int,
        generation: UInt64,
        isCancelled: (@Sendable () -> Bool)?,
        counter: ProgressCounter,
        onProgress: (@Sendable (DiskScanProgress) -> Void)?
    ) -> DiskNode? {
        if Task.isCancelled || (isCancelled?() == true) { return nil }

        let identity = FileIdentitySnapshot.capture(at: url.path)

        // Never follow symlinks to avoid cycles, redirected targets, or double-counting
        if identity?.isSymbolicLink == true {
            return DiskNode(
                name: url.lastPathComponent,
                path: url.path,
                sizeBytes: max(0, identity?.byteSize ?? 0),
                isDirectory: false,
                itemCount: 1,
                children: [],
                readState: .readable,
                identitySnapshot: identity,
                scanGeneration: generation
            )
        }

        let keys: Set<URLResourceKey> = [
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .isPackageKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .fileSizeKey
        ]

        let values: URLResourceValues
        do {
            values = try url.resourceValues(forKeys: keys)
        } catch let error as NSError {
            let isDirFallback = identity?.isDirectory ?? false
            if isDirFallback {
                counter.recordUnreadable(onProgress: onProgress)
            }
            return DiskNode(
                name: url.lastPathComponent,
                path: url.path,
                sizeBytes: 0,
                isDirectory: isDirFallback,
                itemCount: 0,
                children: [],
                readState: Self.classifyReadError(error),
                identitySnapshot: identity,
                scanGeneration: generation
            )
        }

        if values.isSymbolicLink == true {
            let size = Int64(values.fileSize ?? 0)
            return DiskNode(
                name: url.lastPathComponent,
                path: url.path,
                sizeBytes: size,
                isDirectory: false,
                itemCount: 1,
                children: [],
                readState: .readable,
                identitySnapshot: identity,
                scanGeneration: generation
            )
        }

        let isDir = values.isDirectory == true
        let isPackage = values.isPackage == true

        if !isDir {
            let size = Self.fileSize(from: values)
            counter.record(files: 1, bytes: size, path: url.deletingLastPathComponent().lastPathComponent, onProgress: onProgress)
            return DiskNode(
                name: url.lastPathComponent,
                path: url.path,
                sizeBytes: size,
                isDirectory: false,
                itemCount: 1,
                children: [],
                readState: .readable,
                identitySnapshot: identity,
                scanGeneration: generation
            )
        }

        if isPackage || remainingTreeDepth <= 0 {
            let summary = Self.sumDirectorySizeDetailed(
                at: url,
                isCancelled: isCancelled,
                counter: counter,
                onProgress: onProgress
            )
            return DiskNode(
                name: url.lastPathComponent,
                path: url.path,
                sizeBytes: summary.bytes,
                isDirectory: !isPackage,
                itemCount: isPackage ? max(1, summary.files) : summary.files,
                children: [],
                readState: summary.readState,
                identitySnapshot: identity,
                scanGeneration: generation
            )
        }

        let fm = FileManager.default
        let contents: [URL]
        do {
            contents = try fm.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: Array(keys),
                options: []
            )
        } catch let error as NSError {
            counter.recordUnreadable(onProgress: onProgress)
            return DiskNode(
                name: url.lastPathComponent,
                path: url.path,
                sizeBytes: 0,
                isDirectory: true,
                itemCount: 0,
                children: [],
                readState: Self.classifyReadError(error),
                identitySnapshot: identity,
                scanGeneration: generation
            )
        }

        var childNodes: [DiskNode] = []
        childNodes.reserveCapacity(contents.count)
        var totalSize: Int64 = 0
        var totalCount = 0

        for childURL in contents {
            if Task.isCancelled || (isCancelled?() == true) { return nil }
            if let child = scanNode(
                url: childURL,
                remainingTreeDepth: remainingTreeDepth - 1,
                generation: generation,
                isCancelled: isCancelled,
                counter: counter,
                onProgress: onProgress
            ) {
                childNodes.append(child)
                totalSize += child.sizeBytes
                totalCount += child.itemCount
            }
        }

        childNodes.sort { lhs, rhs in
            if lhs.sizeBytes != rhs.sizeBytes {
                return lhs.sizeBytes > rhs.sizeBytes
            }
            if lhs.isUnreadable != rhs.isUnreadable {
                return lhs.isUnreadable
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        let aggregatedState = Self.aggregateChildReadStates(childNodes)
        return DiskNode(
            name: url.lastPathComponent,
            path: url.path,
            sizeBytes: totalSize,
            isDirectory: true,
            itemCount: totalCount,
            children: childNodes,
            readState: aggregatedState,
            identitySnapshot: identity,
            scanGeneration: generation
        )
    }

    public static func directorySize(at path: String) -> Int64 {
        let url = URL(fileURLWithPath: path)
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return 0 }
        if (st.st_mode & S_IFMT) == S_IFLNK {
            return Int64(st.st_size)
        }
        if (st.st_mode & S_IFMT) != S_IFDIR {
            let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
            let vals = try? url.resourceValues(forKeys: keys)
            return vals.map(fileSize(from:)) ?? Int64(st.st_size)
        }
        return sumDirectorySizeDetailed(at: url, isCancelled: nil, counter: nil, onProgress: nil).bytes
    }

    // MARK: - Scheme D3 Protection Guidance & Safe Trash Revalidation

    public func inspectProtection(
        for node: DiskNode,
        whitelist: [String] = [],
        homeDirectory: String = NSHomeDirectory()
    ) -> ProtectedPathGuidance {
        PathSafetyGuard.inspectProtection(for: node.path, whitelist: whitelist, homeDirectory: homeDirectory)
    }

    public func revalidateNodesBeforeCommit(
        _ nodes: [DiskNode],
        whitelist: [String] = [],
        whitelistOutcome: WhitelistLoadOutcome? = nil,
        homeDirectory: String = NSHomeDirectory()
    ) -> PreCommitValidationReport {
        var expectedIdentities: [String: FileIdentitySnapshot] = [:]
        for node in nodes {
            if let snapshot = node.identitySnapshot {
                let std = PathSafetyGuard.expandAndStandardize(node.path, homeDirectory: homeDirectory)
                expectedIdentities[std] = snapshot
            }
        }
        return PathSafetyGuard.revalidateBeforeCommit(
            paths: nodes.map(\.path),
            whitelist: whitelist,
            whitelistOutcome: whitelistOutcome,
            expectedIdentities: expectedIdentities,
            homeDirectory: homeDirectory
        )
    }

    public func trashAnalyzedNode(
        _ node: DiskNode,
        whitelist: [String] = [],
        whitelistOutcome: WhitelistLoadOutcome? = nil,
        homeDirectory: String = NSHomeDirectory(),
        trashExecutor: PathSafetyGuard.TrashExecutor = PathSafetyGuard.systemTrashExecutor
    ) -> SafeTrashOutcome {
        PathSafetyGuard.safeTrashItemDetailed(
            at: node.path,
            whitelist: whitelist,
            whitelistOutcome: whitelistOutcome,
            expectedIdentity: node.identitySnapshot,
            homeDirectory: homeDirectory,
            trashExecutor: trashExecutor
        )
    }

    public func trashAnalyzedNodes(
        _ nodes: [DiskNode],
        whitelist: [String] = [],
        whitelistOutcome: WhitelistLoadOutcome? = nil,
        homeDirectory: String = NSHomeDirectory(),
        trashExecutor: PathSafetyGuard.TrashExecutor = PathSafetyGuard.systemTrashExecutor
    ) -> [SafeTrashOutcome] {
        let report = revalidateNodesBeforeCommit(
            nodes,
            whitelist: whitelist,
            whitelistOutcome: whitelistOutcome,
            homeDirectory: homeDirectory
        )
        var blockedByRawAndIndex: [Int: SafeTrashOutcome] = [:]
        let readyQueue = Set(report.readyPaths)
        var trashedAlready = Set<String>()

        for (index, node) in nodes.enumerated() {
            let std = PathSafetyGuard.expandAndStandardize(node.path, homeDirectory: homeDirectory)
            if readyQueue.contains(std) && !trashedAlready.contains(std) {
                trashedAlready.insert(std)
                continue
            }
            if let blocked = report.blockedItems.first(where: { $0.path == node.path && $0.standardizedPath == std }) {
                switch blocked.reason {
                case .protected(let reason):
                    blockedByRawAndIndex[index] = .protected(path: std.isEmpty ? node.path : std, reason: reason)
                case .whitelisted:
                    blockedByRawAndIndex[index] = .whitelisted(path: std)
                case .whitelistUnavailable(let detail):
                    blockedByRawAndIndex[index] = .whitelistUnavailable(path: std.isEmpty ? node.path : std, detail: detail)
                case .alreadyInTrash:
                    blockedByRawAndIndex[index] = .alreadyInTrash(path: std.isEmpty ? node.path : std)
                case .missingScanIdentity:
                    blockedByRawAndIndex[index] = .failed(path: std.isEmpty ? node.path : std, detail: blocked.reason.userFacingExplanation)
                case .identityChanged(let detail):
                    blockedByRawAndIndex[index] = .identityChanged(path: std, detail: detail)
                case .notFound:
                    blockedByRawAndIndex[index] = .notFound(path: std)
                case .permissionDenied(let detail):
                    blockedByRawAndIndex[index] = .permissionDenied(path: std, detail: detail)
                case .duplicate(let canonicalPath):
                    blockedByRawAndIndex[index] = .failed(path: std, detail: "Duplicate path already queued: \(canonicalPath)")
                case .ancestorAlreadyQueued(let ancestorPath):
                    blockedByRawAndIndex[index] = .failed(path: std, detail: "Parent directory already queued: \(ancestorPath)")
                }
            }
        }

        var outcomes: [SafeTrashOutcome] = []
        outcomes.reserveCapacity(nodes.count)
        for (index, node) in nodes.enumerated() {
            if let blockedOutcome = blockedByRawAndIndex[index] {
                outcomes.append(blockedOutcome)
            } else {
                outcomes.append(
                    PathSafetyGuard.safeTrashItemDetailed(
                        at: node.path,
                        whitelist: whitelist,
                        whitelistOutcome: whitelistOutcome,
                        expectedIdentity: node.identitySnapshot,
                        homeDirectory: homeDirectory,
                        trashExecutor: trashExecutor
                    )
                )
            }
        }
        return outcomes
    }

    // MARK: - Internal Directory Summation & Error Classification

    private struct DirectorySummation {
        let bytes: Int64
        let files: Int
        let readState: DiskNodeReadState
    }

    private static func sumDirectorySizeDetailed(
        at url: URL,
        isCancelled: (@Sendable () -> Bool)?,
        counter: ProgressCounter?,
        onProgress: (@Sendable (DiskScanProgress) -> Void)?
    ) -> DirectorySummation {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .fileSizeKey
        ]

        // Explicitly probe top-level directory access so permission-denied leaf directories never silently appear empty
        do {
            _ = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsSubdirectoryDescendants])
        } catch let error as NSError {
            counter?.recordUnreadable(onProgress: onProgress)
            return DirectorySummation(bytes: 0, files: 0, readState: classifyReadError(error))
        }

        var nestedErrorCount = 0
        var firstNestedError = ""

        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, error in
                nestedErrorCount += 1
                if firstNestedError.isEmpty {
                    firstNestedError = error.localizedDescription
                }
                return true
            }
        ) else {
            return DirectorySummation(
                bytes: 0,
                files: 0,
                readState: .readFailed(detail: "Unable to create directory enumerator for \(url.path).")
            )
        }

        var totalBytes: Int64 = 0
        var totalFiles = 0
        var batchBytes: Int64 = 0
        let label = url.lastPathComponent

        for case let fileURL as URL in enumerator {
            if Task.isCancelled || (isCancelled?() == true) { break }
            guard let vals = try? fileURL.resourceValues(forKeys: Set(keys)) else { continue }
            if vals.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }
            if vals.isDirectory == true { continue }
            let sz = fileSize(from: vals)
            totalBytes += sz
            batchBytes += sz
            totalFiles += 1
            if totalFiles % 250 == 0 {
                counter?.record(files: 250, bytes: batchBytes, path: label, onProgress: onProgress)
                batchBytes = 0
            }
        }
        let remainder = totalFiles % 250
        if remainder > 0 {
            counter?.record(files: remainder, bytes: batchBytes, path: label, onProgress: onProgress)
        }

        let readState: DiskNodeReadState
        if nestedErrorCount > 0 {
            for _ in 0..<nestedErrorCount {
                counter?.recordUnreadable(onProgress: nil)
            }
            readState = .partiallyReadable(unreadableCount: nestedErrorCount, sampleError: firstNestedError)
        } else {
            readState = .readable
        }

        return DirectorySummation(bytes: totalBytes, files: totalFiles, readState: readState)
    }

    private static func classifyReadError(_ error: NSError) -> DiskNodeReadState {
        if isPermissionError(error) {
            return .permissionDenied(detail: error.localizedDescription)
        }
        return .readFailed(detail: error.localizedDescription)
    }

    private static func isPermissionError(_ error: NSError) -> Bool {
        if error.domain == NSCocoaErrorDomain && (
            error.code == NSFileReadNoPermissionError
            || error.code == NSFileWriteNoPermissionError
        ) {
            return true
        }
        if error.domain == NSPOSIXErrorDomain && (
            error.code == Int(EACCES)
            || error.code == Int(EPERM)
        ) {
            return true
        }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            return isPermissionError(underlying)
        }
        return false
    }

    private static func aggregateChildReadStates(_ children: [DiskNode]) -> DiskNodeReadState {
        var unreadableCount = 0
        var sampleError = ""

        for child in children {
            switch child.readState {
            case .readable:
                continue
            case .permissionDenied(let detail), .readFailed(let detail):
                unreadableCount += 1
                if sampleError.isEmpty {
                    sampleError = "\(child.name): \(detail)"
                }
            case .partiallyReadable(let nestedCount, let nestedSample):
                unreadableCount += max(1, nestedCount)
                if sampleError.isEmpty {
                    sampleError = "\(child.name): \(nestedSample)"
                }
            }
        }

        if unreadableCount > 0 {
            return .partiallyReadable(unreadableCount: unreadableCount, sampleError: sampleError)
        }
        return .readable
    }

    private static func mapScanStatus(_ rawStatus: String?) -> DiskNodeReadState {
        guard let status = rawStatus?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !status.isEmpty
        else {
            return .readable
        }
        if status.contains("permission") || status.contains("denied") || status == "unauthorized" {
            return .permissionDenied(detail: "Access denied reported by analyzer (\(rawStatus ?? status)).")
        }
        if status.contains("partial") {
            return .partiallyReadable(unreadableCount: 1, sampleError: "Partial read reported by analyzer (\(rawStatus ?? status)).")
        }
        if status.contains("error") || status.contains("fail") {
            return .readFailed(detail: "Read error reported by analyzer (\(rawStatus ?? status)).")
        }
        return .readable
    }

    private static func fileSize(from values: URLResourceValues) -> Int64 {
        if let allocated = values.totalFileAllocatedSize {
            return Int64(allocated)
        }
        if let allocated = values.fileAllocatedSize {
            return Int64(allocated)
        }
        return Int64(values.fileSize ?? 0)
    }
}

private final class ProgressCounter: @unchecked Sendable {
    private let lock = NSLock()
    private let generation: UInt64
    private let rootPath: String
    private let isCancelledCheck: (@Sendable () -> Bool)?
    private var files = 0
    private var bytes: Int64 = 0
    private var unreadableDirs = 0
    private var lastEmit = Date.distantPast

    init(generation: UInt64, rootPath: String, isCancelled: (@Sendable () -> Bool)?) {
        self.generation = generation
        self.rootPath = rootPath
        self.isCancelledCheck = isCancelled
    }

    func recordUnreadable(onProgress: (@Sendable (DiskScanProgress) -> Void)?) {
        lock.lock()
        unreadableDirs += 1
        let cancelled = Task.isCancelled || (isCancelledCheck?() == true)
        let snapshot = DiskScanProgress(
            scannedFiles: files,
            scannedBytes: bytes,
            currentSubdirectory: "",
            generation: generation,
            rootPath: rootPath,
            unreadableDirectories: unreadableDirs,
            isCancelled: cancelled
        )
        lock.unlock()
        if !cancelled, let onProgress {
            onProgress(snapshot)
        }
    }

    func record(files addFiles: Int, bytes addBytes: Int64, path: String, onProgress: (@Sendable (DiskScanProgress) -> Void)?) {
        guard let onProgress else { return }
        let cancelled = Task.isCancelled || (isCancelledCheck?() == true)
        guard !cancelled else { return }

        lock.lock()
        files += addFiles
        bytes += addBytes
        let now = Date()
        let shouldEmit = now.timeIntervalSince(lastEmit) >= 0.12
        let snapshot: DiskScanProgress?
        if shouldEmit {
            lastEmit = now
            snapshot = DiskScanProgress(
                scannedFiles: files,
                scannedBytes: bytes,
                currentSubdirectory: path,
                generation: generation,
                rootPath: rootPath,
                unreadableDirectories: unreadableDirs,
                isCancelled: false
            )
        } else {
            snapshot = nil
        }
        lock.unlock()
        if let snapshot {
            onProgress(snapshot)
        }
    }
}
