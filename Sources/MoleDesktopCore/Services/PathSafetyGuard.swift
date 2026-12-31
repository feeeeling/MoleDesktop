import AppKit
import Darwin
import Foundation

/// POSIX filesystem object classification captured without following symlinks (`lstat`).
public enum FileObjectKind: String, Sendable, Equatable, Hashable {
    case regularFile
    case directory
    case symbolicLink
    case other
}

/// Device + inode key uniquely identifying a physical filesystem object on a mounted volume.
public struct FileIdentityKey: Sendable, Equatable, Hashable {
    public let deviceID: Int32
    public let inode: UInt64

    public init(deviceID: Int32, inode: UInt64) {
        self.deviceID = deviceID
        self.inode = inode
    }
}

/// Frozen snapshot of a filesystem object's physical identity captured during scan or plan creation (`R3-02`).
/// Combines `lstat` (`st_dev`, `st_ino`, `isSymbolicLink`), canonical parent `realpath`, and `URLResourceValues`
/// (`volumeUUIDString` + `fileResourceIdentifier` hash) so same-path file replacement or parent symlink redirection
/// is deterministically detected and blocked before commit.
public struct FileIdentitySnapshot: Sendable, Equatable, Hashable {
    public let standardizedPath: String
    public let resolvedParentPath: String
    public let deviceID: Int32
    public let inode: UInt64
    public let objectKind: FileObjectKind
    public let byteSize: Int64
    public let volumeUUID: String?
    public let fileResourceDigest: String?

    public init(
        standardizedPath: String,
        resolvedParentPath: String,
        deviceID: Int32,
        inode: UInt64,
        objectKind: FileObjectKind,
        byteSize: Int64,
        volumeUUID: String? = nil,
        fileResourceDigest: String? = nil
    ) {
        self.standardizedPath = standardizedPath
        self.resolvedParentPath = resolvedParentPath
        self.deviceID = deviceID
        self.inode = inode
        self.objectKind = objectKind
        self.byteSize = byteSize
        self.volumeUUID = volumeUUID
        self.fileResourceDigest = fileResourceDigest
    }

    public var isSymbolicLink: Bool {
        objectKind == .symbolicLink
    }

    public var isDirectory: Bool {
        objectKind == .directory
    }

    public var identityKey: FileIdentityKey {
        FileIdentityKey(deviceID: deviceID, inode: inode)
    }

    /// Captures the non-following identity of `rawPath` on disk, returning `nil` if the item does not exist.
    public static func capture(
        at rawPath: String,
        homeDirectory: String = NSHomeDirectory()
    ) -> FileIdentitySnapshot? {
        let standardized = PathSafetyGuard.expandAndStandardize(rawPath, homeDirectory: homeDirectory)
        guard !standardized.isEmpty else { return nil }

        var st = stat()
        guard lstat(standardized, &st) == 0 else {
            return nil
        }

        let kind: FileObjectKind
        switch st.st_mode & S_IFMT {
        case S_IFREG:
            kind = .regularFile
        case S_IFDIR:
            kind = .directory
        case S_IFLNK:
            kind = .symbolicLink
        default:
            kind = .other
        }

        let parentPath = (standardized as NSString).deletingLastPathComponent
        let resolvedParent = Self.resolveRealPath(parentPath) ?? parentPath

        var volumeUUID: String? = nil
        var resourceDigest: String? = nil
        // For non-symlinks, also capture URLResourceValues (volumeIdentifier/UUID & fileResourceIdentifier).
        // For symlinks, avoid following target URL resource values so dangling/redirecting links never spoof target IDs.
        if kind != .symbolicLink {
            let url = URL(fileURLWithPath: standardized)
            let keys: Set<URLResourceKey> = [.volumeUUIDStringKey, .volumeIdentifierKey, .fileResourceIdentifierKey]
            if let values = try? url.resourceValues(forKeys: keys) {
                volumeUUID = values.volumeUUIDString ?? values.volumeIdentifier.map { String(describing: $0) }
                if let resID = values.fileResourceIdentifier {
                    resourceDigest = "\(st.st_dev):\(st.st_ino):\(resID.hash)"
                }
            }
        } else if !resolvedParent.isEmpty {
            let parentURL = URL(fileURLWithPath: resolvedParent)
            if let values = try? parentURL.resourceValues(forKeys: [.volumeUUIDStringKey, .volumeIdentifierKey]) {
                volumeUUID = values.volumeUUIDString ?? values.volumeIdentifier.map { String(describing: $0) }
            }
        }

        return FileIdentitySnapshot(
            standardizedPath: standardized,
            resolvedParentPath: resolvedParent,
            deviceID: st.st_dev,
            inode: st.st_ino,
            objectKind: kind,
            byteSize: Int64(st.st_size),
            volumeUUID: volumeUUID,
            fileResourceDigest: resourceDigest
        )
    }

    /// Compares this frozen identity against another snapshot captured later at the same path.
    /// Returns `nil` when physical identity matches, or a human-readable mismatch reason when replaced or redirected.
    public func mismatchReason(comparedTo current: FileIdentitySnapshot) -> String? {
        if resolvedParentPath != current.resolvedParentPath {
            return "Parent directory changed from \(resolvedParentPath) to \(current.resolvedParentPath)."
        }
        if deviceID != current.deviceID {
            return "Volume device identifier changed (\(deviceID) -> \(current.deviceID))."
        }
        if let expectedVol = volumeUUID, let actualVol = current.volumeUUID, expectedVol != actualVol {
            return "Volume identifier changed (\(expectedVol) -> \(actualVol))."
        }
        if inode != current.inode {
            return "Filesystem inode changed (\(inode) -> \(current.inode)); item at path was replaced."
        }
        if objectKind != current.objectKind {
            return "Filesystem object type changed (\(objectKind.rawValue) -> \(current.objectKind.rawValue))."
        }
        return nil
    }

    private static func resolveRealPath(_ path: String) -> String? {
        guard !path.isEmpty else { return nil }
        guard let cPtr = Darwin.realpath(path, nil) else { return nil }
        defer { free(cPtr) }
        return String(cString: cPtr)
    }
}

/// Exhaustive outcome for moving a single filesystem item to Trash.
/// Eliminates silent `nil` swallowing when an item no longer exists, changed identity, is already in Trash,
/// or is blocked by protection/whitelist rules.
public enum SafeTrashOutcome: Sendable, Equatable {
    case trashed(originalPath: String, trashURL: URL?)
    case alreadyInTrash(path: String)
    case identityChanged(path: String, detail: String)
    case whitelistUnavailable(path: String, detail: String)
    case notFound(path: String)
    case protected(path: String, reason: String)
    case whitelisted(path: String)
    case permissionDenied(path: String, detail: String)
    case failed(path: String, detail: String)

    public var didMoveToTrash: Bool {
        if case .trashed(_, let trashURL) = self {
            return trashURL != nil
        }
        return false
    }

    public var path: String {
        switch self {
        case .trashed(let originalPath, _):
            return originalPath
        case .alreadyInTrash(let path),
             .identityChanged(let path, _),
             .whitelistUnavailable(let path, _),
             .notFound(let path),
             .protected(let path, _),
             .whitelisted(let path),
             .permissionDenied(let path, _),
             .failed(let path, _):
            return path
        }
    }

    public var userFacingMessage: String {
        switch self {
        case .trashed(let originalPath, _):
            return "Moved \(URL(fileURLWithPath: originalPath).lastPathComponent) to Trash."
        case .alreadyInTrash(let path):
            return "Item is already inside Trash: \(path)"
        case .identityChanged(let path, let detail):
            return "Blocked because file at \(URL(fileURLWithPath: path).lastPathComponent) changed since preview: \(detail)"
        case .whitelistUnavailable(_, let detail):
            return "Blocked because protection whitelist could not be verified: \(detail)"
        case .notFound(let path):
            return "Item no longer exists on disk: \(path)"
        case .protected(_, let reason):
            return reason
        case .whitelisted(let path):
            return "Skipped protected whitelist entry: \(path)"
        case .permissionDenied(_, let detail):
            return "Permission denied while moving item to Trash: \(detail)"
        case .failed(_, let detail):
            return "Could not move item to Trash: \(detail)"
        }
    }
}

/// Complete batch execution receipt preserving every per-item outcome and ALL partial failure reasons (`R3-08`).
public struct TrashBatchExecutionReport: Sendable, Equatable {
    public let outcomes: [SafeTrashOutcome]
    public let preBlockedItems: [PreCommitBlockedItem]
    public let trashedCount: Int
    public let freedBytes: Int64
    public let failureReasons: [String]
    public let executedAt: Date

    public init(
        outcomes: [SafeTrashOutcome],
        preBlockedItems: [PreCommitBlockedItem] = [],
        freedBytes: Int64,
        executedAt: Date = Date()
    ) {
        self.outcomes = outcomes
        self.preBlockedItems = preBlockedItems
        self.trashedCount = outcomes.filter(\.didMoveToTrash).count
        self.freedBytes = freedBytes
        let executionFailures = outcomes
            .filter { !$0.didMoveToTrash }
            .map(\.userFacingMessage)
        let blockReasons = preBlockedItems.map {
            "\(URL(fileURLWithPath: $0.path).lastPathComponent): \($0.reason.userFacingExplanation)"
        }
        self.failureReasons = blockReasons + executionFailures
        self.executedAt = executedAt
    }

    public var hasFailuresOrBlocks: Bool {
        !failureReasons.isEmpty
    }
}

/// Classification of protected macOS or user directories for Scheme D3 Inspector guidance.
public enum ProtectedPathKind: String, Sendable, Equatable {
    case invalidPath
    case alreadyInTrash
    case whitelistedRule
    case filesystemRoot
    case macOSSystem
    case applicationsRoot
    case libraryRoot
    case containerRoot
    case personalFolderRoot
    case securityCredentials
}

/// Structured user-facing metadata explaining why a directory is protected and what safe actions remain available (Scheme D3).
public struct ProtectedPathGuidance: Sendable, Equatable {
    public let path: String
    public let isProtected: Bool
    public let kind: ProtectedPathKind?
    public let title: String
    public let reason: String
    public let suggestedNextStep: String
    public let canTrash: Bool
    public let canDrillDown: Bool
    public let canRevealInFinder: Bool

    public init(
        path: String,
        isProtected: Bool,
        kind: ProtectedPathKind?,
        title: String,
        reason: String,
        suggestedNextStep: String,
        canTrash: Bool,
        canDrillDown: Bool,
        canRevealInFinder: Bool
    ) {
        self.path = path
        self.isProtected = isProtected
        self.kind = kind
        self.title = title
        self.reason = reason
        self.suggestedNextStep = suggestedNextStep
        self.canTrash = canTrash
        self.canDrillDown = canDrillDown
        self.canRevealInFinder = canRevealInFinder
    }
}

/// Reason an item was intercepted during pre-commit revalidation.
public enum PreCommitBlockReason: Sendable, Equatable {
    case protected(reason: String)
    case whitelisted(matchedPattern: String)
    case whitelistUnavailable(detail: String)
    case alreadyInTrash
    case missingScanIdentity
    case identityChanged(detail: String)
    case notFound
    case permissionDenied(detail: String)
    case duplicate(canonicalPath: String)
    case ancestorAlreadyQueued(ancestorPath: String)

    public var userFacingExplanation: String {
        switch self {
        case .protected(let reason):
            return reason
        case .whitelisted(let matchedPattern):
            return "Protected by whitelist rule: \(matchedPattern)"
        case .whitelistUnavailable(let detail):
            return "Protection whitelist could not be safely read: \(detail)"
        case .alreadyInTrash:
            return "Item is already located inside macOS Trash."
        case .missingScanIdentity:
            return "Item has no verified scan identity snapshot; rescan before moving to Trash."
        case .identityChanged(let detail):
            return "Item changed on disk after preview: \(detail)"
        case .notFound:
            return "File or folder no longer exists on disk."
        case .permissionDenied(let detail):
            return detail
        case .duplicate(let canonicalPath):
            return "Duplicate selection already queued: \(canonicalPath)"
        case .ancestorAlreadyQueued(let ancestorPath):
            return "Parent folder is already queued for Trash: \(ancestorPath)"
        }
    }
}

/// An intercepted path and its structured block reason produced by pre-commit revalidation.
public struct PreCommitBlockedItem: Identifiable, Sendable, Equatable {
    public var id: String { "\(path)::\(standardizedPath)" }
    public let path: String
    public let standardizedPath: String
    public let reason: PreCommitBlockReason

    public init(path: String, standardizedPath: String, reason: PreCommitBlockReason) {
        self.path = path
        self.standardizedPath = standardizedPath
        self.reason = reason
    }
}

/// Partitioned pre-commit verification report separating actionable paths (with frozen identities) from intercepted paths.
public struct PreCommitValidationReport: Sendable, Equatable {
    public let readyPaths: [String]
    public let readyIdentities: [String: FileIdentitySnapshot]
    public let blockedItems: [PreCommitBlockedItem]
    public let validatedAt: Date

    public init(
        readyPaths: [String],
        readyIdentities: [String: FileIdentitySnapshot] = [:],
        blockedItems: [PreCommitBlockedItem],
        validatedAt: Date = Date()
    ) {
        self.readyPaths = readyPaths
        self.readyIdentities = readyIdentities
        self.blockedItems = blockedItems
        self.validatedAt = validatedAt
    }

    public var hasBlockedItems: Bool {
        !blockedItems.isEmpty
    }

    public var isCleanToCommit: Bool {
        !readyPaths.isEmpty && blockedItems.isEmpty
    }
}

public enum PathSafetyGuard {
    public typealias TrashExecutor = @Sendable (URL) throws -> URL?

    public static let systemTrashExecutor: TrashExecutor = { url in
        var resultingURL: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
        return resultingURL as URL?
    }

    /// Composes a direct Trash executor with a permission-denied fallback executor.
    /// Non-permission errors (e.g. read-only volume, missing item) propagate immediately without invoking the fallback.
    public static func resilientTrashExecutor(
        directExecutor: @escaping TrashExecutor = systemTrashExecutor,
        fallbackExecutor: @escaping TrashExecutor
    ) -> TrashExecutor {
        return { url in
            do {
                return try directExecutor(url)
            } catch {
                let nsError = error as NSError
                guard isPermissionError(nsError) else {
                    throw error
                }
                return try fallbackExecutor(url)
            }
        }
    }

    /// Interactive production Trash executor:
    /// 1) Fast direct `FileManager.trashItem` (zero prompt)
    /// 2) On permission denied (e.g. macOS TCC App Management or `root:wheel` `.app` bundles),
    ///    delegates to Finder (`NSWorkspace.recycle` then Finder AppleEvent) so Finder's own
    ///    App Management privileges and native Touch ID/password elevation handle the move to Trash.
    public static let interactiveTrashExecutor: TrashExecutor = resilientTrashExecutor(
        directExecutor: systemTrashExecutor,
        fallbackExecutor: finderTrashExecutor
    )

    /// Delegates moving a non-symlink path to Trash via Finder (`NSWorkspace.recycle` first,
    /// falling back to Finder AppleScript `delete`). Never resolves symlinks via `as alias`.
    public static let finderTrashExecutor: TrashExecutor = { url in
        let standardized = url.standardizedFileURL.path
        if let snap = FileIdentitySnapshot.capture(at: standardized), snap.isSymbolicLink {
            throw NSError(
                domain: NSCocoaErrorDomain,
                code: NSFileWriteNoPermissionError,
                userInfo: [NSLocalizedDescriptionKey: "Refusing Finder alias resolution for symbolic link: \(standardized)"]
            )
        }

        // Stage 2a: NSWorkspace.recycle (uses Finder's FileOperation XPC without needing AppleEvents)
        if let recycledURL = try? recycleViaWorkspace(url: url),
           !itemExistsOnDisk(atPath: standardized)
        {
            return recycledURL
        }

        // Stage 2b: Finder AppleScript delete (passes path via argv — immune to injection)
        return try trashViaFinderAppleScript(url: url)
    }

    /// Executes a single-prompt administrator-elevated move-to-user-Trash batch for items that
    /// already passed Fail-Closed whitelist, protection boundary, and TOCTOU identity checks.
    /// Moves items into the invoking user's `~/.Trash` (never `rm -rf`) so deletion remains recoverable.
    public static func trashItemsWithAdministratorPrivileges(
        items: [(path: String, expectedIdentity: FileIdentitySnapshot?)],
        whitelist: [String] = [],
        whitelistOutcome: WhitelistLoadOutcome? = nil,
        homeDirectory: String = NSHomeDirectory()
    ) -> [SafeTrashOutcome] {
        guard !items.isEmpty else { return [] }

        if let outcome = whitelistOutcome, case .failed(_, let error) = outcome {
            let detail = error.errorDescription ?? "Protection whitelist unreadable."
            return items.map {
                .whitelistUnavailable(path: expandAndStandardize($0.path, homeDirectory: homeDirectory), detail: detail)
            }
        }

        let effectiveWhitelist: [String]
        if let outcome = whitelistOutcome, let patterns = try? outcome.patternsOrThrow() {
            effectiveWhitelist = whitelist.isEmpty ? patterns : Array(Set(whitelist + patterns))
        } else {
            effectiveWhitelist = whitelist
        }

        var results = Array<SafeTrashOutcome?>(repeating: nil, count: items.count)
        var verifiedBatch: [(index: Int, path: String, snapshot: FileIdentitySnapshot)] = []

        for (idx, item) in items.enumerated() {
            let standardized = expandAndStandardize(item.path, homeDirectory: homeDirectory)
            if isInTrash(item.path, homeDirectory: homeDirectory) {
                results[idx] = .alreadyInTrash(path: standardized.isEmpty ? item.path : standardized)
                continue
            }
            let guidance = inspectProtection(for: item.path, homeDirectory: homeDirectory)
            if guidance.isProtected {
                results[idx] = .protected(path: standardized.isEmpty ? item.path : standardized, reason: guidance.reason)
                continue
            }
            if matchingWhitelistPattern(for: standardized, whitelist: effectiveWhitelist, homeDirectory: homeDirectory) != nil {
                results[idx] = .whitelisted(path: standardized)
                continue
            }
            guard let currentSnapshot = FileIdentitySnapshot.capture(at: standardized, homeDirectory: homeDirectory) else {
                results[idx] = .notFound(path: standardized)
                continue
            }
            if let expected = item.expectedIdentity, let mismatch = expected.mismatchReason(comparedTo: currentSnapshot) {
                results[idx] = .identityChanged(path: standardized, detail: mismatch)
                continue
            }
            verifiedBatch.append((idx, standardized, currentSnapshot))
        }

        guard !verifiedBatch.isEmpty else {
            return results.compactMap { $0 }
        }

        let homeStd = URL(fileURLWithPath: homeDirectory).standardizedFileURL.path
        let trashDir = "\(homeStd)/.Trash"
        let uid = getuid()
        let gid = getgid()

        var scriptLines: [String] = [
            "set -u",
            "TRASH=\(shellSingleQuote(trashDir))",
            "/bin/mkdir -p \"$TRASH\""
        ]

        for entry in verifiedBatch {
            let srcQuoted = shellSingleQuote(entry.path)
            scriptLines.append("""
            SRC=\(srcQuoted)
            BASE=$(/usr/bin/basename "$SRC")
            DEST="$TRASH/$BASE"
            if [ -e "$DEST" ] || [ -L "$DEST" ]; then
              DEST="$TRASH/${BASE}.$(/bin/date +%H%M%S).$$.\(entry.index)"
            fi
            if ERR=$(/bin/mv -f -- "$SRC" "$DEST" 2>&1); then
              /usr/sbin/chown -h \(uid):\(gid) "$DEST" 2>/dev/null || true
              printf '%s\\tOK\\t%s\\n' "\(entry.index)" "$DEST"
            else
              CLEAN_ERR=$(printf '%s' "$ERR" | /usr/bin/tr '\\n\\t' '  ')
              printf '%s\\tERR\\t%s\\n' "\(entry.index)" "$CLEAN_ERR"
            fi
            """)
        }

        let shellCommand = scriptLines.joined(separator: "\n")
        let appleScript = """
        on run argv
            set shellCmd to item 1 of argv
            do shell script shellCmd with administrator privileges
        end run
        """

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", appleScript, "--", shellCommand]
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            for entry in verifiedBatch {
                results[entry.index] = .failed(path: entry.path, detail: error.localizedDescription)
            }
            return results.compactMap { $0 }
        }

        let stdout = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let stderr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""

        if proc.terminationStatus != 0 {
            let trimmedErr = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            let isCanceled = trimmedErr.contains("(-128)") || trimmedErr.localizedCaseInsensitiveContains("User canceled")
            let isPerm = !isCanceled && (
                trimmedErr.localizedCaseInsensitiveContains("Operation not permitted")
                || trimmedErr.localizedCaseInsensitiveContains("Permission denied")
                || trimmedErr.contains("(-1743)")
            )
            let detail = isCanceled
                ? "Administrator authentication was cancelled."
                : (trimmedErr.isEmpty ? "Administrator Trash operation exited with status \(proc.terminationStatus)." : trimmedErr)
            for entry in verifiedBatch {
                results[entry.index] = isPerm
                    ? .permissionDenied(path: entry.path, detail: detail)
                    : .failed(path: entry.path, detail: detail)
            }
            return results.compactMap { $0 }
        }

        var parsedByIndex: [Int: (ok: Bool, payload: String)] = [:]
        for line in stdout.components(separatedBy: .newlines) where !line.isEmpty {
            let parts = line.components(separatedBy: "\t")
            guard parts.count >= 3, let idx = Int(parts[0]) else { continue }
            let ok = parts[1] == "OK"
            let payload = parts.dropFirst(2).joined(separator: "\t")
            parsedByIndex[idx] = (ok, payload)
        }

        for entry in verifiedBatch {
            guard let parsed = parsedByIndex[entry.index] else {
                results[entry.index] = .failed(path: entry.path, detail: "Administrator Trash did not report an outcome for this path.")
                continue
            }
            if parsed.ok {
                if let after = FileIdentitySnapshot.capture(at: entry.path, homeDirectory: homeDirectory),
                   after.identityKey == entry.snapshot.identityKey
                {
                    results[entry.index] = .failed(path: entry.path, detail: "Item remained at original path after administrator Trash move.")
                } else {
                    results[entry.index] = .trashed(originalPath: entry.path, trashURL: URL(fileURLWithPath: parsed.payload))
                }
            } else {
                let errText = parsed.payload.isEmpty ? "Permission denied." : parsed.payload
                let lower = errText.lowercased()
                if lower.contains("operation not permitted") || lower.contains("permission denied") {
                    results[entry.index] = .permissionDenied(path: entry.path, detail: errText)
                } else {
                    results[entry.index] = .failed(path: entry.path, detail: errText)
                }
            }
        }

        return results.compactMap { $0 }
    }

    private static let immutableSystemExactPaths: Set<String> = [
        "/System",
        "/usr",
        "/bin",
        "/sbin",
        "/etc",
        "/private/etc",
        "/dev"
    ]

    private static let immutableSystemPrefixes: [String] = [
        "/System/",
        "/usr/",
        "/bin/",
        "/sbin/",
        "/Library/Apple/",
        "/System/Applications/"
    ]

    private static let containerRootExactPaths: Set<String> = [
        "/Users",
        "/Volumes",
        "/opt",
        "/var",
        "/private",
        "/private/var"
    ]

    // MARK: - Path Normalization & Trash Detection Helpers

    /// Expands `~`, `$HOME`, and `${HOME}` consistently with Mole CLI `lib/core/base.sh:593-595`.
    public static func expandHomeVariables(
        _ raw: String,
        homeDirectory: String = NSHomeDirectory()
    ) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let homeStd = URL(fileURLWithPath: homeDirectory).standardizedFileURL.path
        var expanded = trimmed
        if expanded == "~" {
            expanded = homeStd
        } else if expanded.hasPrefix("~/") {
            expanded = homeStd + "/" + String(expanded.dropFirst(2))
        } else if expanded.hasPrefix("~") {
            expanded = (expanded as NSString).expandingTildeInPath
        }
        expanded = expanded.replacingOccurrences(of: "${HOME}", with: homeStd)
        expanded = expanded.replacingOccurrences(of: "$HOME", with: homeStd)
        return expanded
    }

    public static func expandAndStandardize(
        _ rawPath: String,
        homeDirectory: String = NSHomeDirectory()
    ) -> String {
        let expanded = expandHomeVariables(rawPath, homeDirectory: homeDirectory)
        guard !expanded.isEmpty else { return "" }
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }

    public static func expandTildePreservingWildcards(
        _ rawPattern: String,
        homeDirectory: String = NSHomeDirectory()
    ) -> String {
        let expanded = expandHomeVariables(rawPattern, homeDirectory: homeDirectory)
        guard !expanded.isEmpty else { return "" }
        if containsWildcard(expanded) {
            return expanded
        }
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }

    /// Explicitly detects whether `rawPath` is `.Trash` / `.Trashes` or already resides inside a Trash folder (`R3-02`).
    public static func isInTrash(
        _ rawPath: String,
        homeDirectory: String = NSHomeDirectory()
    ) -> Bool {
        let standardized = expandAndStandardize(rawPath, homeDirectory: homeDirectory)
        guard !standardized.isEmpty else { return false }

        let homeStd = URL(fileURLWithPath: homeDirectory).standardizedFileURL.path
        let userTrash = "\(homeStd)/.Trash"
        if standardized == userTrash || standardized.hasPrefix(userTrash + "/") {
            return true
        }

        let components = URL(fileURLWithPath: standardized).pathComponents
        if components.contains(".Trash") || components.contains(".Trashes") {
            return true
        }

        // Also check canonical realpath of parent directory in case a symlink points into .Trash
        let parentPath = (standardized as NSString).deletingLastPathComponent
        if !parentPath.isEmpty, let cPtr = Darwin.realpath(parentPath, nil) {
            defer { free(cPtr) }
            let realParent = String(cString: cPtr)
            let realComponents = URL(fileURLWithPath: realParent).pathComponents
            if realComponents.contains(".Trash") || realComponents.contains(".Trashes") {
                return true
            }
        }
        return false
    }

    // MARK: - Protected Path Inspection (Scheme D3)

    public static func inspectProtection(
        for path: String,
        whitelist: [String] = [],
        homeDirectory: String = NSHomeDirectory()
    ) -> ProtectedPathGuidance {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ProtectedPathGuidance(
                path: "",
                isProtected: true,
                kind: .invalidPath,
                title: "Invalid Path",
                reason: "An empty path cannot be moved to Trash.",
                suggestedNextStep: "Select a valid file or folder to inspect.",
                canTrash: false,
                canDrillDown: false,
                canRevealInFinder: false
            )
        }

        let standardized = expandAndStandardize(trimmed, homeDirectory: homeDirectory)
        let homeStd = URL(fileURLWithPath: homeDirectory).standardizedFileURL.path

        if isInTrash(standardized, homeDirectory: homeDirectory) {
            return ProtectedPathGuidance(
                path: standardized,
                isProtected: true,
                kind: .alreadyInTrash,
                title: "Already in Trash",
                reason: "This item is already inside macOS Trash.",
                suggestedNextStep: "Manage or empty items directly from the macOS Trash in Finder.",
                canTrash: false,
                canDrillDown: false,
                canRevealInFinder: true
            )
        }

        if standardized == "/" {
            return ProtectedPathGuidance(
                path: standardized,
                isProtected: true,
                kind: .filesystemRoot,
                title: "Protected Startup Volume",
                reason: "The startup volume root cannot be moved to Trash.",
                suggestedNextStep: "Drill down into Users or Applications to inspect disk usage.",
                canTrash: false,
                canDrillDown: true,
                canRevealInFinder: true
            )
        }

        if immutableSystemExactPaths.contains(standardized)
            || immutableSystemPrefixes.contains(where: { standardized.hasPrefix($0) })
        {
            return ProtectedPathGuidance(
                path: standardized,
                isProtected: true,
                kind: .macOSSystem,
                title: "Protected macOS System Directory",
                reason: "macOS system directories and core Unix binaries are required by the operating system and cannot be removed.",
                suggestedNextStep: "Return to your home folder or Storage workspace to inspect user-managed space.",
                canTrash: false,
                canDrillDown: false,
                canRevealInFinder: standardized != "/dev"
            )
        }

        if standardized == "/Applications" || standardized == "\(homeStd)/Applications" {
            return ProtectedPathGuidance(
                path: standardized,
                isProtected: true,
                kind: .applicationsRoot,
                title: "Protected Applications Folder",
                reason: "The Applications directory cannot be moved to Trash as a whole.",
                suggestedNextStep: "Drill down to inspect individual app bundles, or open Software workspace to review app leftovers.",
                canTrash: false,
                canDrillDown: true,
                canRevealInFinder: true
            )
        }

        if standardized == "/Library" || standardized == "\(homeStd)/Library" {
            return ProtectedPathGuidance(
                path: standardized,
                isProtected: true,
                kind: .libraryRoot,
                title: "Protected Library Directory",
                reason: "Library stores essential application support files, preferences, keychains, and system data, so it cannot be trashed as a whole.",
                suggestedNextStep: "Drill down into Caches, Logs, Containers, or Developer inside Library to inspect cleanable subdirectories.",
                canTrash: false,
                canDrillDown: true,
                canRevealInFinder: true
            )
        }

        let sshRoot = "\(homeStd)/.ssh"
        let gnupgRoot = "\(homeStd)/.gnupg"
        if standardized == sshRoot
            || standardized.hasPrefix(sshRoot + "/")
            || standardized == gnupgRoot
            || standardized.hasPrefix(gnupgRoot + "/")
        {
            return ProtectedPathGuidance(
                path: standardized,
                isProtected: true,
                kind: .securityCredentials,
                title: "Protected Security Credentials",
                reason: "SSH and GPG credential directories are locked to prevent accidental loss of authentication keys.",
                suggestedNextStep: "Reveal in Finder or manage keys manually if you intentionally need to rotate credentials.",
                canTrash: false,
                canDrillDown: false,
                canRevealInFinder: true
            )
        }

        if standardized == homeStd || containerRootExactPaths.contains(standardized) {
            return ProtectedPathGuidance(
                path: standardized,
                isProtected: true,
                kind: .containerRoot,
                title: "Protected Home or System Container",
                reason: "Top-level home, volume, and runtime container folders cannot be moved to Trash.",
                suggestedNextStep: "Drill down into subdirectories to review specific folders or files.",
                canTrash: false,
                canDrillDown: true,
                canRevealInFinder: true
            )
        }

        let personalFolders: Set<String> = [
            "\(homeStd)/Desktop",
            "\(homeStd)/Documents",
            "\(homeStd)/Downloads",
            "\(homeStd)/Pictures",
            "\(homeStd)/Movies",
            "\(homeStd)/Music"
        ]
        if personalFolders.contains(standardized) {
            return ProtectedPathGuidance(
                path: standardized,
                isProtected: true,
                kind: .personalFolderRoot,
                title: "Protected Personal Folder",
                reason: "Your primary personal folder cannot be moved to Trash as a whole.",
                suggestedNextStep: "Drill down into this folder to inspect and select specific large files or installers.",
                canTrash: false,
                canDrillDown: true,
                canRevealInFinder: true
            )
        }

        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: standardized, isDirectory: &isDir)
        let isPackage = (try? URL(fileURLWithPath: standardized).resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false

        if !whitelist.isEmpty,
           let matchedRule = matchingWhitelistPattern(for: standardized, whitelist: whitelist, homeDirectory: homeDirectory)
        {
            return ProtectedPathGuidance(
                path: standardized,
                isProtected: true,
                kind: .whitelistedRule,
                title: "Protected by Whitelist Rule",
                reason: "Shielded by active protection rule: \(matchedRule)",
                suggestedNextStep: "Drill down to inspect contents, or adjust rules in Settings > Protection Rules if intentional.",
                canTrash: false,
                canDrillDown: exists && isDir.boolValue && !isPackage,
                canRevealInFinder: true
            )
        }

        return ProtectedPathGuidance(
            path: standardized,
            isProtected: false,
            kind: nil,
            title: "Eligible for Trash",
            reason: "This path is outside protected system and top-level personal folder boundaries.",
            suggestedNextStep: "Verify item details and move to Trash when ready.",
            canTrash: true,
            canDrillDown: exists && isDir.boolValue && !isPackage,
            canRevealInFinder: true
        )
    }

    public static func isProtected(_ path: String, homeDirectory: String = NSHomeDirectory()) -> Bool {
        inspectProtection(for: path, homeDirectory: homeDirectory).isProtected
    }

    // MARK: - Whitelist Pattern Matching

    /// Returns the first matching whitelist rule pattern if `path` is protected by `whitelist` (exact, ancestor/descendant, or glob).
    public static func matchingWhitelistPattern(
        for path: String,
        whitelist: [String],
        homeDirectory: String = NSHomeDirectory()
    ) -> String? {
        let standardized = expandAndStandardize(path, homeDirectory: homeDirectory)
        guard !standardized.isEmpty else { return nil }

        let lastName = URL(fileURLWithPath: standardized).lastPathComponent
        let homeStd = URL(fileURLWithPath: homeDirectory).standardizedFileURL.path

        for rawRule in whitelist {
            let trimmedRule = rawRule.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedRule.isEmpty, !trimmedRule.hasPrefix("#") else { continue }

            // Handle Mole CLI format-2 metadata sentinels (`lib/core/base.sh:198-206`)
            if trimmedRule == WhitelistService.dsStoreSentinel {
                if lastName == ".DS_Store" { return trimmedRule }
                continue
            }
            if trimmedRule == WhitelistService.finderMetadataSentinel {
                if lastName.hasPrefix("._") { return trimmedRule }
                continue
            }

            // Apply legacy normalization matching `lib/core/base.sh:628-634`
            var normalizedRule = expandHomeVariables(trimmedRule, homeDirectory: homeDirectory)
            if normalizedRule == "\(homeStd)/Library/Caches/ms-playwright*" {
                normalizedRule = "\(homeStd)/Library/Caches/ms-playwright"
            } else if normalizedRule == "\(homeStd)/Library/Developer/Xcode/iOS DeviceSupport/*/Symbols/System/Library/Caches/*" {
                normalizedRule = "\(homeStd)/Library/Developer/Xcode/* DeviceSupport/*/Symbols/System/Library/Caches/*"
            }

            if containsWildcard(normalizedRule) {
                let expandedGlob = expandTildePreservingWildcards(normalizedRule, homeDirectory: homeDirectory)
                if fnmatch(expandedGlob, standardized, 0) == 0 {
                    return trimmedRule
                }
                // Also protect parent directory if it encloses a scoped wildcard rule (e.g. ~/Library/Caches/com.jetbrains.*)
                if let wildcardIndex = expandedGlob.firstIndex(where: { $0 == "*" || $0 == "?" || $0 == "[" }) {
                    let staticPrefix = String(expandedGlob[..<wildcardIndex])
                    if staticPrefix.hasPrefix(standardized + "/") {
                        return trimmedRule
                    }
                }
            } else {
                let ruleStd = expandAndStandardize(normalizedRule, homeDirectory: homeDirectory)
                guard !ruleStd.isEmpty else { continue }
                if standardized == ruleStd
                    || standardized.hasPrefix(ruleStd + "/")
                    || ruleStd.hasPrefix(standardized + "/")
                {
                    return trimmedRule
                }
            }
        }
        return nil
    }

    public static func isWhitelisted(
        _ path: String,
        whitelist: [String],
        homeDirectory: String = NSHomeDirectory()
    ) -> Bool {
        matchingWhitelistPattern(for: path, whitelist: whitelist, homeDirectory: homeDirectory) != nil
    }

    // MARK: - Pre-Commit Per-Item Revalidation (with Fail-Closed Whitelist + Frozen Identity Verification)

    /// Revalidates every candidate path immediately prior to execution against:
    /// - Fail-closed `WhitelistLoadOutcome` (when supplied),
    /// - `.alreadyInTrash` check,
    /// - `PathSafetyGuard` protected boundaries,
    /// - active whitelist rules,
    /// - existence on disk & frozen `FileIdentitySnapshot` comparison (`expectedIdentities`),
    /// - parent write permissions,
    /// - canonical path & physical `(st_dev, st_ino)` identity deduplication, and
    /// - parent/child overlap.
    public static func revalidateBeforeCommit(
        paths: [String],
        whitelist: [String] = [],
        whitelistOutcome: WhitelistLoadOutcome? = nil,
        expectedIdentities: [String: FileIdentitySnapshot] = [:],
        requireExpectedIdentity: Bool = false,
        homeDirectory: String = NSHomeDirectory()
    ) -> PreCommitValidationReport {
        // R3-03 Fail-Closed: if the protection whitelist failed to load, block every single candidate!
        if let outcome = whitelistOutcome, case .failed(_, let error) = outcome {
            let detail = error.errorDescription ?? "Protection whitelist unreadable."
            let blockedAll = paths.map { rawPath in
                PreCommitBlockedItem(
                    path: rawPath,
                    standardizedPath: expandAndStandardize(rawPath, homeDirectory: homeDirectory),
                    reason: .whitelistUnavailable(detail: detail)
                )
            }
            return PreCommitValidationReport(
                readyPaths: [],
                readyIdentities: [:],
                blockedItems: blockedAll
            )
        }

        let effectiveWhitelist: [String]
        if let outcome = whitelistOutcome, let patterns = try? outcome.patternsOrThrow() {
            effectiveWhitelist = whitelist.isEmpty ? patterns : Array(Set(whitelist + patterns))
        } else {
            effectiveWhitelist = whitelist
        }

        var readyPaths: [String] = []
        var readyIdentities: [String: FileIdentitySnapshot] = [:]
        var readySet = Set<String>()
        var seenIdentityKeys: [FileIdentityKey: String] = [:]
        var blockedItems: [PreCommitBlockedItem] = []

        struct Candidate {
            let raw: String
            let standardized: String
            let snapshot: FileIdentitySnapshot
        }
        var preliminaryValid: [Candidate] = []

        for rawPath in paths {
            let standardized = expandAndStandardize(rawPath, homeDirectory: homeDirectory)

            // R3-02: Explicit .alreadyInTrash check BEFORE generic protection classification
            if isInTrash(rawPath, homeDirectory: homeDirectory) {
                blockedItems.append(
                    PreCommitBlockedItem(
                        path: rawPath,
                        standardizedPath: standardized,
                        reason: .alreadyInTrash
                    )
                )
                continue
            }

            let guidance = inspectProtection(for: rawPath, homeDirectory: homeDirectory)
            if guidance.isProtected {
                blockedItems.append(
                    PreCommitBlockedItem(
                        path: rawPath,
                        standardizedPath: standardized,
                        reason: .protected(reason: guidance.reason)
                    )
                )
                continue
            }

            if let matchedRule = matchingWhitelistPattern(
                for: standardized,
                whitelist: effectiveWhitelist,
                homeDirectory: homeDirectory
            ) {
                blockedItems.append(
                    PreCommitBlockedItem(
                        path: rawPath,
                        standardizedPath: standardized,
                        reason: .whitelisted(matchedPattern: matchedRule)
                    )
                )
                continue
            }

            // R3-02: For production scan pipelines, NEVER lazily capture missing scan identities
            let expectedIdentity = expectedIdentities[standardized] ?? expectedIdentities[rawPath]
            if requireExpectedIdentity && expectedIdentity == nil {
                blockedItems.append(
                    PreCommitBlockedItem(
                        path: rawPath,
                        standardizedPath: standardized,
                        reason: .missingScanIdentity
                    )
                )
                continue
            }

            guard let currentSnapshot = FileIdentitySnapshot.capture(at: standardized, homeDirectory: homeDirectory) else {
                blockedItems.append(
                    PreCommitBlockedItem(
                        path: rawPath,
                        standardizedPath: standardized,
                        reason: .notFound
                    )
                )
                continue
            }

            // R3-02: Compare against frozen FileIdentitySnapshot when available
            if let expected = expectedIdentity,
               let mismatch = expected.mismatchReason(comparedTo: currentSnapshot)
            {
                blockedItems.append(
                    PreCommitBlockedItem(
                        path: rawPath,
                        standardizedPath: standardized,
                        reason: .identityChanged(detail: mismatch)
                    )
                )
                continue
            }

            let parentPath = (standardized as NSString).deletingLastPathComponent
            if !parentPath.isEmpty,
               FileManager.default.fileExists(atPath: parentPath),
               !FileManager.default.isWritableFile(atPath: parentPath)
            {
                blockedItems.append(
                    PreCommitBlockedItem(
                        path: rawPath,
                        standardizedPath: standardized,
                        reason: .permissionDenied(detail: "No write permission on parent directory: \(parentPath)")
                    )
                )
                continue
            }

            if !readySet.insert(standardized).inserted {
                blockedItems.append(
                    PreCommitBlockedItem(
                        path: rawPath,
                        standardizedPath: standardized,
                        reason: .duplicate(canonicalPath: standardized)
                    )
                )
                continue
            }

            if let existingCanonical = seenIdentityKeys[currentSnapshot.identityKey] {
                blockedItems.append(
                    PreCommitBlockedItem(
                        path: rawPath,
                        standardizedPath: standardized,
                        reason: .duplicate(canonicalPath: existingCanonical)
                    )
                )
                continue
            }
            seenIdentityKeys[currentSnapshot.identityKey] = standardized

            preliminaryValid.append(Candidate(raw: rawPath, standardized: standardized, snapshot: currentSnapshot))
        }

        // Second pass: block redundant descendant paths when an ancestor directory is also queued.
        for candidate in preliminaryValid {
            if let ancestor = preliminaryValid.first(where: {
                $0.standardized != candidate.standardized
                    && candidate.standardized.hasPrefix($0.standardized + "/")
            }) {
                blockedItems.append(
                    PreCommitBlockedItem(
                        path: candidate.raw,
                        standardizedPath: candidate.standardized,
                        reason: .ancestorAlreadyQueued(ancestorPath: ancestor.standardized)
                    )
                )
            } else {
                readyPaths.append(candidate.standardized)
                readyIdentities[candidate.standardized] = candidate.snapshot
            }
        }

        return PreCommitValidationReport(
            readyPaths: readyPaths,
            readyIdentities: readyIdentities,
            blockedItems: blockedItems
        )
    }

    /// Alias matching acceptance criterion naming (`revalidatePathsBeforeCommit`).
    public static func revalidatePathsBeforeCommit(
        _ paths: [String],
        whitelist: [String] = [],
        whitelistOutcome: WhitelistLoadOutcome? = nil,
        expectedIdentities: [String: FileIdentitySnapshot] = [:],
        requireExpectedIdentity: Bool = false,
        homeDirectory: String = NSHomeDirectory()
    ) -> PreCommitValidationReport {
        revalidateBeforeCommit(
            paths: paths,
            whitelist: whitelist,
            whitelistOutcome: whitelistOutcome,
            expectedIdentities: expectedIdentities,
            requireExpectedIdentity: requireExpectedIdentity,
            homeDirectory: homeDirectory
        )
    }

    // MARK: - Strongly-Typed Trash Execution (R3-02 & R3-08)

    /// Moves a single item to Trash after verifying fail-closed whitelist status, `.alreadyInTrash`,
    /// protection boundaries, whitelist rules, existence, and optional frozen `FileIdentitySnapshot`.
    /// Strictly refuses to report `.trashed` if `trashExecutor` returns `nil` or fails to remove the source item.
    public static func safeTrashItemDetailed(
        at path: String,
        whitelist: [String] = [],
        whitelistOutcome: WhitelistLoadOutcome? = nil,
        expectedIdentity: FileIdentitySnapshot? = nil,
        homeDirectory: String = NSHomeDirectory(),
        trashExecutor: TrashExecutor = systemTrashExecutor
    ) -> SafeTrashOutcome {
        let standardized = expandAndStandardize(path, homeDirectory: homeDirectory)

        if let outcome = whitelistOutcome, case .failed(_, let error) = outcome {
            return .whitelistUnavailable(
                path: standardized.isEmpty ? path : standardized,
                detail: error.errorDescription ?? "Protection whitelist unreadable."
            )
        }

        let effectiveWhitelist: [String]
        if let outcome = whitelistOutcome, let patterns = try? outcome.patternsOrThrow() {
            effectiveWhitelist = whitelist.isEmpty ? patterns : Array(Set(whitelist + patterns))
        } else {
            effectiveWhitelist = whitelist
        }

        if isInTrash(path, homeDirectory: homeDirectory) {
            return .alreadyInTrash(path: standardized.isEmpty ? path : standardized)
        }

        let guidance = inspectProtection(for: path, homeDirectory: homeDirectory)
        if guidance.isProtected {
            return .protected(
                path: standardized.isEmpty ? path : standardized,
                reason: guidance.reason
            )
        }

        if matchingWhitelistPattern(for: standardized, whitelist: effectiveWhitelist, homeDirectory: homeDirectory) != nil {
            return .whitelisted(path: standardized)
        }

        guard let currentSnapshot = FileIdentitySnapshot.capture(at: standardized, homeDirectory: homeDirectory) else {
            return .notFound(path: standardized)
        }

        if let expectedIdentity, let mismatch = expectedIdentity.mismatchReason(comparedTo: currentSnapshot) {
            return .identityChanged(path: standardized, detail: mismatch)
        }

        let url = URL(fileURLWithPath: standardized)
        do {
            guard let verifiedTrashURL = try trashExecutor(url) else {
                return .failed(
                    path: standardized,
                    detail: "Trash operation did not return a verified Trash destination URL."
                )
            }
            // Verify source item no longer occupies original path with the same identity
            if let afterSnapshot = FileIdentitySnapshot.capture(at: standardized, homeDirectory: homeDirectory),
               afterSnapshot.identityKey == currentSnapshot.identityKey
            {
                return .failed(
                    path: standardized,
                    detail: "Item remained at original path after Trash operation."
                )
            }
            return .trashed(originalPath: standardized, trashURL: verifiedTrashURL)
        } catch {
            return classifyTrashError(error, path: standardized)
        }
    }

    public static func safeTrashItemDetailed(
        at path: String,
        protectionRules: [ProtectionRule],
        whitelistOutcome: WhitelistLoadOutcome? = nil,
        expectedIdentity: FileIdentitySnapshot? = nil,
        homeDirectory: String = NSHomeDirectory(),
        trashExecutor: TrashExecutor = systemTrashExecutor
    ) -> SafeTrashOutcome {
        safeTrashItemDetailed(
            at: path,
            whitelist: protectionRules.map(\.pattern),
            whitelistOutcome: whitelistOutcome,
            expectedIdentity: expectedIdentity,
            homeDirectory: homeDirectory,
            trashExecutor: trashExecutor
        )
    }

    // MARK: - Legacy API Compatibility

    public static func safeTrashItem(at path: String, homeDirectory: String = NSHomeDirectory()) throws -> URL? {
        if isInTrash(path, homeDirectory: homeDirectory) {
            throw PathSafetyError.alreadyInTrash(path)
        }
        guard !isProtected(path, homeDirectory: homeDirectory) else {
            throw PathSafetyError.protectedPath(path)
        }
        let standardized = expandAndStandardize(path, homeDirectory: homeDirectory)
        guard itemExistsOnDisk(atPath: standardized) else {
            return nil
        }
        let url = URL(fileURLWithPath: standardized)
        var resultingURL: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
        guard let verifiedURL = resultingURL as URL? else {
            throw PathSafetyError.unverifiedTrashDestination(standardized)
        }
        return verifiedURL
    }

    // MARK: - Internal Helpers

    private static func recycleViaWorkspace(url: URL) throws -> URL? {
        final class RecycleBox: @unchecked Sendable {
            var trashedURL: URL?
            var error: Error?
        }
        let box = RecycleBox()
        let sem = DispatchSemaphore(value: 0)
        NSWorkspace.shared.recycle([url]) { newURLs, error in
            box.trashedURL = newURLs[url] ?? newURLs.values.first
            box.error = error
            sem.signal()
        }
        let waitResult = sem.wait(timeout: .now() + 20)
        if waitResult == .timedOut {
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(ETIMEDOUT),
                userInfo: [NSLocalizedDescriptionKey: "Finder recycle request timed out."]
            )
        }
        if let err = box.error {
            throw err
        }
        return box.trashedURL
    }

    private static func trashViaFinderAppleScript(url: URL) throws -> URL? {
        let standardized = url.standardizedFileURL.path
        let script = """
        on run argv
            set targetPath to item 1 of argv
            set targetFile to POSIX file targetPath as alias
            tell application "Finder"
                set trashedItem to delete targetFile
                try
                    return POSIX path of (trashedItem as alias)
                on error
                    return ""
                end try
            end tell
        end run
        """

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script, "--", standardized]
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        try proc.run()
        proc.waitUntilExit()

        let stdout = (String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let stderr = (String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if proc.terminationStatus != 0 {
            if stderr.contains("(-128)") || stderr.localizedCaseInsensitiveContains("User canceled") {
                throw NSError(
                    domain: NSCocoaErrorDomain,
                    code: NSUserCancelledError,
                    userInfo: [NSLocalizedDescriptionKey: "Finder authentication was cancelled."]
                )
            }
            if stderr.contains("(-1743)")
                || stderr.contains("(-10004)")
                || stderr.localizedCaseInsensitiveContains("not authorized")
                || stderr.localizedCaseInsensitiveContains("permission")
                || stderr.localizedCaseInsensitiveContains("privilege")
                || stderr.localizedCaseInsensitiveContains("not permitted")
            {
                throw NSError(
                    domain: NSCocoaErrorDomain,
                    code: NSFileWriteNoPermissionError,
                    userInfo: [NSLocalizedDescriptionKey: stderr.isEmpty ? "Finder permission denied." : stderr]
                )
            }
            throw NSError(
                domain: NSCocoaErrorDomain,
                code: NSFileWriteUnknownError,
                userInfo: [NSLocalizedDescriptionKey: stderr.isEmpty ? "Finder failed to move item to Trash." : stderr]
            )
        }

        if !stdout.isEmpty {
            return URL(fileURLWithPath: stdout)
        }
        if !itemExistsOnDisk(atPath: standardized) {
            let fallbackTrash = URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent(".Trash")
                .appendingPathComponent(url.lastPathComponent)
            return fallbackTrash
        }
        return nil
    }

    private static func shellSingleQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func containsWildcard(_ pattern: String) -> Bool {
        pattern.contains("*") || pattern.contains("?") || pattern.contains("[")
    }

    private static func itemExistsOnDisk(atPath path: String) -> Bool {
        guard !path.isEmpty else { return false }
        var statBuf = stat()
        return lstat(path, &statBuf) == 0
    }

    private static func classifyTrashError(_ error: Error, path: String) -> SafeTrashOutcome {
        let nsError = error as NSError
        if isPermissionError(nsError) {
            return .permissionDenied(path: path, detail: nsError.localizedDescription)
        }
        if isNotFoundError(nsError) {
            return .notFound(path: path)
        }
        return .failed(path: path, detail: nsError.localizedDescription)
    }

    private static func isPermissionError(_ error: NSError) -> Bool {
        if error.domain == NSCocoaErrorDomain && (
            error.code == NSFileWriteNoPermissionError
            || error.code == NSFileReadNoPermissionError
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

    private static func isNotFoundError(_ error: NSError) -> Bool {
        if error.domain == NSCocoaErrorDomain && (
            error.code == NSFileNoSuchFileError
            || error.code == NSFileReadNoSuchFileError
        ) {
            return true
        }
        if error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT) {
            return true
        }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            return isNotFoundError(underlying)
        }
        return false
    }
}

public enum PathSafetyError: LocalizedError, Sendable {
    case protectedPath(String)
    case alreadyInTrash(String)
    case unverifiedTrashDestination(String)

    public var errorDescription: String? {
        switch self {
        case .protectedPath(let path):
            return "Skipped protected system path: \(path)"
        case .alreadyInTrash(let path):
            return "Item is already inside Trash: \(path)"
        case .unverifiedTrashDestination(let path):
            return "Trash operation did not return a verified Trash destination URL for: \(path)"
        }
    }
}
