import Darwin
import Foundation

/// Distinguishes protection whitelists across isolated execution domains:
/// - `cleanProtection`: shields paths from cache, installer, build-artifact, and Disk Map cleanup (`~/.config/mole/whitelist`)
/// - `optimizeProtection`: excludes maintenance tasks/paths from `mo optimize` (`~/.config/mole/whitelist_optimize`)
/// - `uninstallProtection`: shields application bundles & Library data from Software Uninstall (`~/.config/mole/whitelist_uninstall`)
/// Strictly separated from project artifact scan roots (`~/.config/mole/purge_paths`, which expand scan coverage).
public enum WhitelistCategory: String, CaseIterable, Identifiable, Sendable, Equatable {
    case cleanProtection = "clean"
    case optimizeProtection = "optimize"
    case uninstallProtection = "uninstall"

    public var id: String { rawValue }

    public init(legacyKind: WhitelistKind) {
        switch legacyKind {
        case .clean:
            self = .cleanProtection
        case .optimize:
            self = .optimizeProtection
        }
    }

    public var legacyKind: WhitelistKind {
        switch self {
        case .cleanProtection, .uninstallProtection:
            return .clean
        case .optimizeProtection:
            return .optimize
        }
    }

    public var fileName: String {
        switch self {
        case .cleanProtection:
            return "whitelist"
        case .optimizeProtection:
            return "whitelist_optimize"
        case .uninstallProtection:
            return "whitelist_uninstall"
        }
    }

    public var title: String {
        switch self {
        case .cleanProtection:
            return "Clean Protection Whitelist"
        case .optimizeProtection:
            return "Maintenance Protection Whitelist"
        case .uninstallProtection:
            return "Software Uninstall Protection Whitelist"
        }
    }

    public var protectionExplanation: String {
        switch self {
        case .cleanProtection:
            return "Paths and wildcard patterns listed here are shielded from cache cleanup and deep clean operations (~/.config/mole/whitelist)."
        case .optimizeProtection:
            return "System maintenance rules and items listed here are excluded from optimization and cache rebuild tasks (~/.config/mole/whitelist_optimize)."
        case .uninstallProtection:
            return "Application bundles and Library data listed here are shielded from Software Uninstall and leftover removal (~/.config/mole/whitelist_uninstall), isolated from cache cleanup rules."
        }
    }

    fileprivate var fileHeader: String {
        switch self {
        case .cleanProtection:
            return """
            # Mole Whitelist - Protected paths won't be deleted
            # mole_whitelist_format=2
            # Saved selections replace optional defaults; built-in safety protections still apply.
            # Managed via MoleDesktop / mo clean --whitelist
            """
        case .optimizeProtection:
            return """
            # Mole Optimization Whitelist - These checks will be skipped during optimization
            # Managed via MoleDesktop / mo optimize --whitelist
            """
        case .uninstallProtection:
            return """
            # Mole Uninstall Protection Whitelist - Protected apps and Library data won't be removed
            # Managed via MoleDesktop Software Protection
            """
        }
    }
}

/// Structured error explaining why a protection whitelist file could not be safely read.
/// All destructive commit pipelines treat any `WhitelistLoadError` as Fail-Closed (blocking execution).
public enum WhitelistLoadError: LocalizedError, Sendable, Equatable {
    case permissionDenied(path: String, detail: String)
    case corruptedContent(path: String, detail: String)
    case invalidFileType(path: String, detail: String)
    case ioFailure(path: String, detail: String)

    public var filePath: String {
        switch self {
        case .permissionDenied(let path, _),
             .corruptedContent(let path, _),
             .invalidFileType(let path, _),
             .ioFailure(let path, _):
            return path
        }
    }

    public var errorDescription: String? {
        switch self {
        case .permissionDenied(let path, let detail):
            return "Cannot read protection whitelist due to insufficient permissions (\(path)): \(detail)"
        case .corruptedContent(let path, let detail):
            return "Protection whitelist file is corrupted (\(path)): \(detail)"
        case .invalidFileType(let path, let detail):
            return "Protection whitelist path is not a valid regular file (\(path)): \(detail)"
        case .ioFailure(let path, let detail):
            return "Failed to read protection whitelist (\(path)): \(detail)"
        }
    }
}

/// Explicit Fail-Closed outcome for reading a protection whitelist file on disk.
/// Distinguishes a genuinely unconfigured file (`ENOENT`) from permission/corruption/I/O failures.
public enum WhitelistLoadOutcome: Sendable, Equatable {
    case unconfigured(filePath: String)
    case loaded(filePath: String, patterns: [String], modificationDate: Date?)
    case failed(filePath: String, error: WhitelistLoadError)

    public var filePath: String {
        switch self {
        case .unconfigured(let filePath),
             .loaded(let filePath, _, _),
             .failed(let filePath, _):
            return filePath
        }
    }

    /// True only when the file was verified readable (or genuinely absent / unconfigured).
    /// False when reading failed — callers MUST block destructive operations (Fail-Closed).
    public var isSafeToProceed: Bool {
        switch self {
        case .unconfigured, .loaded:
            return true
        case .failed:
            return false
        }
    }

    public var failureError: WhitelistLoadError? {
        if case .failed(_, let error) = self {
            return error
        }
        return nil
    }

    public var modificationDate: Date? {
        if case .loaded(_, _, let date) = self {
            return date
        }
        return nil
    }

    /// Returns verified patterns when safe, or throws `WhitelistLoadError` when unreadable/corrupted.
    public func patternsOrThrow() throws -> [String] {
        switch self {
        case .unconfigured:
            return []
        case .loaded(_, let patterns, _):
            return patterns
        case .failed(_, let error):
            throw error
        }
    }
}

/// A concrete protection rule shielding matching paths or maintenance items from modification.
public struct ProtectionRule: Identifiable, Sendable, Equatable {
    public let id: String
    public let pattern: String
    public let category: WhitelistCategory

    public init(pattern: String, category: WhitelistCategory) {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        self.id = "\(category.rawValue)::\(trimmed)"
        self.pattern = trimmed
        self.category = category
    }

    public func expandedPattern(homeDirectory: String = NSHomeDirectory()) -> String {
        PathSafetyGuard.expandTildePreservingWildcards(pattern, homeDirectory: homeDirectory)
    }
}

/// A directory root scanned for developer build artifacts (`node_modules`, `.build`, `DerivedData`, `target`, etc.).
/// Stored in `~/.config/mole/purge_paths`. Adding a directory here expands scan scope—it is NOT a protection rule.
public struct ProjectScanRoot: Identifiable, Sendable, Equatable {
    public static let scopeExplanation =
        "Directories listed in ~/.config/mole/purge_paths define where Mole scans for build artifacts (such as node_modules, .build, target, and DerivedData). Adding a folder here expands scan coverage and does not protect it from cleanup."

    public let id: String
    public let rawPath: String
    public let resolvedPath: String
    public let isDefaultFallback: Bool

    public init(
        rawPath: String,
        homeDirectory: String = NSHomeDirectory(),
        isDefaultFallback: Bool = false
    ) {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = PathSafetyGuard.expandAndStandardize(trimmed, homeDirectory: homeDirectory)
        self.id = resolved.isEmpty ? trimmed : resolved
        self.rawPath = trimmed
        self.resolvedPath = resolved
        self.isDefaultFallback = isDefaultFallback
    }
}

/// Legacy enum retained for 100% source compatibility with existing Phase 0–5 views.
public enum WhitelistKind: String, CaseIterable, Identifiable, Sendable {
    case clean = "Clean Whitelist"
    case optimize = "Optimize Whitelist"

    public var id: String { rawValue }
}

public final class WhitelistService: Sendable {
    public static let cleanProtectionExplanation = WhitelistCategory.cleanProtection.protectionExplanation
    public static let optimizeProtectionExplanation = WhitelistCategory.optimizeProtection.protectionExplanation
    public static let uninstallProtectionExplanation = WhitelistCategory.uninstallProtection.protectionExplanation
    public static let projectScanRootsExplanation = ProjectScanRoot.scopeExplanation

    /// Sentinels matching Mole CLI 1.78.0 (`lib/core/base.sh:198-206`).
    public static let finderMetadataSentinel = "FINDER_METADATA"
    public static let dsStoreSentinel = "DS_STORE"
    public static let cleanFormatPrefix = "# mole_whitelist_format="
    public static let cleanFormatVersion = 2

    /// Convenience defaults matching Mole CLI 1.78.0 `DEFAULT_WHITELIST_PATTERNS` (`lib/core/base.sh:223-245`).
    /// Active when `~/.config/mole/whitelist` does not exist yet, and seeded on first desktop write so
    /// creating the file for the first time never silently drops Mole CLI's built-in defaults (`R3-03`).
    public static let defaultCleanWhitelistPatterns: [String] = [
        "$HOME/Library/Caches/ms-playwright",
        "$HOME/Library/Caches/camoufox*",
        "$HOME/Library/Caches/Cypress*",
        "$HOME/.gradle/caches/*",
        "$HOME/.gradle/daemon/*",
        "$HOME/.ollama/models/*",
        "$HOME/Library/Caches/com.nssurge.surge-mac/*",
        "$HOME/Library/Application Support/com.nssurge.surge-mac/*",
        "$HOME/Library/Caches/org.R-project.R/R/renv/*",
        "$HOME/Library/Caches/JetBrains*",
        "$HOME/Library/Caches/com.jetbrains.toolbox*",
        "$HOME/Library/Caches/tealdeer/tldr-pages",
        "$HOME/Library/Caches/tlrc",
        "$HOME/Library/Application Support/JetBrains*",
        "$HOME/Library/Caches/com.apple.finder",
        "$HOME/Library/Mobile Documents*",
        finderMetadataSentinel,
        dsStoreSentinel
    ]

    /// Mandatory hard-safety rules matching Mole CLI 1.78.0 `SAFETY_WHITELIST_PATTERNS` (`lib/core/base.sh:257-298`).
    /// Always merged into the effective clean protection set regardless of custom user file contents.
    public static let safetyCleanWhitelistPatterns: [String] = [
        "$HOME/Library/Caches/com.apple.FontRegistry*",
        "$HOME/Library/Caches/com.apple.spotlight*",
        "$HOME/Library/Caches/com.apple.Spotlight*",
        "$HOME/Library/Caches/CloudKit*",
        "$HOME/Library/Caches/kitty",
        "$HOME/Library/Caches/pypoetry/virtualenvs*",
        "$HOME/Library/Caches/org.R-project.R/R/renv/*",
        "$HOME/Library/Caches/pnpm/dlx*",
        "$HOME/Library/Caches/pdm/packages*",
        "$HOME/Library/Caches/pdm/plugins*",
        "$HOME/Library/Caches/llama.cpp",
        "$HOME/Library/Caches/Buzz"
    ]

    private static let purgePathsHeader = """
    # Mole Purge Paths - Directories scanned for project build artifacts
    # Note: These are project scan roots, NOT protection whitelist entries
    # Managed via MoleDesktop / mo purge --paths
    """

    private let configDirectory: String
    private let homeDirectory: String

    public init(
        configDirectory: String = "\(NSHomeDirectory())/.config/mole",
        homeDirectory: String = NSHomeDirectory()
    ) {
        self.configDirectory = configDirectory
        self.homeDirectory = homeDirectory
    }

    // MARK: - Canonical Config File Paths

    public var cleanProtectionFilePath: String {
        "\(configDirectory)/\(WhitelistCategory.cleanProtection.fileName)"
    }

    public var optimizeProtectionFilePath: String {
        "\(configDirectory)/\(WhitelistCategory.optimizeProtection.fileName)"
    }

    public var uninstallProtectionFilePath: String {
        "\(configDirectory)/\(WhitelistCategory.uninstallProtection.fileName)"
    }

    public var projectScanRootsFilePath: String {
        "\(configDirectory)/purge_paths"
    }

    public func protectionFilePath(for category: WhitelistCategory) -> String {
        "\(configDirectory)/\(category.fileName)"
    }

    public func protectionExplanation(for category: WhitelistCategory) -> String {
        category.protectionExplanation
    }

    // MARK: - Fail-Closed Outcome & Strict Throwing Loaders (R3-03)

    public func loadProtectionOutcome(for category: WhitelistCategory) -> WhitelistLoadOutcome {
        inspectAndReadConfigLines(atPath: protectionFilePath(for: category))
    }

    public func loadCleanProtectionOutcome() -> WhitelistLoadOutcome {
        loadProtectionOutcome(for: .cleanProtection)
    }

    /// Computes the exact effective clean protection rule set matching Mole CLI 1.78.0 (`lib/core/base.sh:563-671`):
    /// - `.unconfigured` -> `defaultCleanWhitelistPatterns` + `safetyCleanWhitelistPatterns`
    /// - `.loaded` -> saved file patterns (+ pre-format-2 metadata migration) + `safetyCleanWhitelistPatterns`
    /// - `.failed` -> throws `WhitelistLoadError` (Fail-Closed!)
    public func effectiveCleanProtectionPatterns(from outcome: WhitelistLoadOutcome) throws -> [String] {
        switch outcome {
        case .failed(_, let error):
            throw error
        case .unconfigured:
            return Self.deduplicatePreservingOrder(Self.defaultCleanWhitelistPatterns + Self.safetyCleanWhitelistPatterns)
        case .loaded(let path, let patterns, _):
            var effective = patterns
            let formatVersion = Self.detectCleanFormatVersion(atPath: path)
            if formatVersion < Self.cleanFormatVersion {
                effective.append(Self.finderMetadataSentinel)
                effective.append(Self.dsStoreSentinel)
            }
            effective.append(contentsOf: Self.safetyCleanWhitelistPatterns)
            return Self.deduplicatePreservingOrder(effective)
        }
    }

    public func loadEffectiveCleanProtectionPatternsStrict() throws -> [String] {
        try effectiveCleanProtectionPatterns(from: loadCleanProtectionOutcome())
    }

    public func loadOptimizeProtectionOutcome() -> WhitelistLoadOutcome {
        loadProtectionOutcome(for: .optimizeProtection)
    }

    public func loadUninstallProtectionOutcome() -> WhitelistLoadOutcome {
        loadProtectionOutcome(for: .uninstallProtection)
    }

    public func loadProtectionPathsStrict(for category: WhitelistCategory) throws -> [String] {
        try loadProtectionOutcome(for: category).patternsOrThrow()
    }

    public func loadProtectionRulesStrict(for category: WhitelistCategory) throws -> [ProtectionRule] {
        try loadProtectionPathsStrict(for: category).map { ProtectionRule(pattern: $0, category: category) }
    }

    public func loadCleanProtectionPathsStrict() throws -> [String] {
        try loadProtectionPathsStrict(for: .cleanProtection)
    }

    public func loadOptimizeProtectionPathsStrict() throws -> [String] {
        try loadProtectionPathsStrict(for: .optimizeProtection)
    }

    public func loadUninstallProtectionPathsStrict() throws -> [String] {
        try loadProtectionPathsStrict(for: .uninstallProtection)
    }

    // MARK: - Clean Protection Whitelist (~/.config/mole/whitelist)

    public func loadCleanProtectionPaths() -> [String] {
        loadProtectionPaths(for: .cleanProtection)
    }

    public func loadCleanProtectionRules() -> [ProtectionRule] {
        loadProtectionRules(for: .cleanProtection)
    }

    public func saveCleanProtectionPaths(_ paths: [String]) throws {
        try saveProtectionPaths(paths, for: .cleanProtection)
    }

    public func addCleanProtectionPath(_ path: String) throws {
        try addProtectionPath(path, for: .cleanProtection)
    }

    public func removeCleanProtectionPath(_ path: String) throws {
        try removeProtectionPath(path, for: .cleanProtection)
    }

    // MARK: - Maintenance / Optimize Protection Whitelist (~/.config/mole/whitelist_optimize)

    public func loadOptimizeProtectionPaths() -> [String] {
        loadProtectionPaths(for: .optimizeProtection)
    }

    public func loadOptimizeProtectionRules() -> [ProtectionRule] {
        loadProtectionRules(for: .optimizeProtection)
    }

    public func saveOptimizeProtectionPaths(_ paths: [String]) throws {
        try saveProtectionPaths(paths, for: .optimizeProtection)
    }

    public func addOptimizeProtectionPath(_ path: String) throws {
        try addProtectionPath(path, for: .optimizeProtection)
    }

    public func removeOptimizeProtectionPath(_ path: String) throws {
        try removeProtectionPath(path, for: .optimizeProtection)
    }

    // MARK: - Software Uninstall Protection Whitelist (~/.config/mole/whitelist_uninstall)

    public func loadUninstallProtectionPaths() -> [String] {
        loadProtectionPaths(for: .uninstallProtection)
    }

    public func loadUninstallProtectionRules() -> [ProtectionRule] {
        loadProtectionRules(for: .uninstallProtection)
    }

    public func saveUninstallProtectionPaths(_ paths: [String]) throws {
        try saveProtectionPaths(paths, for: .uninstallProtection)
    }

    public func addUninstallProtectionPath(_ path: String) throws {
        try addProtectionPath(path, for: .uninstallProtection)
    }

    public func removeUninstallProtectionPath(_ path: String) throws {
        try removeProtectionPath(path, for: .uninstallProtection)
    }

    // MARK: - Generic Category-Based Protection Rules

    /// Non-throwing display convenience for read-only UI lists.
    /// Destructive pre-commit validation and execution MUST use `loadProtectionOutcome(for:)` or `loadProtectionPathsStrict(for:)`.
    public func loadProtectionPaths(for category: WhitelistCategory) -> [String] {
        (try? loadProtectionPathsStrict(for: category)) ?? []
    }

    public func loadProtectionRules(for category: WhitelistCategory) -> [ProtectionRule] {
        loadProtectionPaths(for: category).map { ProtectionRule(pattern: $0, category: category) }
    }

    public func saveProtectionPaths(_ paths: [String], for category: WhitelistCategory) throws {
        var finalPaths = paths
        let targetPath = protectionFilePath(for: category)
        // R3-03: Upgrading an existing pre-format-2 clean whitelist file to format 2 MUST inherit
        // base.sh's implicit FINDER_METADATA & DS_STORE protections so they are never silently dropped.
        if category == .cleanProtection,
           FileManager.default.fileExists(atPath: targetPath),
           Self.detectCleanFormatVersion(atPath: targetPath) < Self.cleanFormatVersion
        {
            finalPaths = Self.migrateLegacyCleanPatternsIfNeeded(finalPaths, atPath: targetPath)
        }
        try writeProtectionPaths(finalPaths, for: category)
    }

    private func writeProtectionPaths(_ paths: [String], for category: WhitelistCategory) throws {
        try writeConfigLines(
            paths,
            header: category.fileHeader,
            toFile: protectionFilePath(for: category)
        )
    }

    public func addProtectionPath(_ path: String, for category: WhitelistCategory) throws {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return }
        // Fail-closed on write: refuse to overwrite an unreadable or corrupted whitelist file.
        let outcome = loadProtectionOutcome(for: category)
        var existing: [String]
        switch outcome {
        case .failed(_, let error):
            throw error
        case .unconfigured:
            // R3-03: Creating ~/.config/mole/whitelist for the first time causes Mole CLI to replace
            // DEFAULT_WHITELIST_PATTERNS with the file contents. Seed built-in defaults so first write
            // never silently strips Mole's default protections.
            if category == .cleanProtection {
                existing = Self.defaultCleanWhitelistPatterns
            } else {
                existing = []
            }
        case .loaded(let filePath, let patterns, _):
            // R3-03: Legacy pre-format-2 clean whitelist files implicitly protected FINDER_METADATA & DS_STORE
            // in base.sh:465-471. Inherit them explicitly before upgrading the header to format 2!
            if category == .cleanProtection {
                existing = Self.migrateLegacyCleanPatternsIfNeeded(patterns, atPath: filePath)
            } else {
                existing = patterns
            }
        }
        let targetExpanded = PathSafetyGuard.expandTildePreservingWildcards(trimmed, homeDirectory: homeDirectory)
        let alreadyExists = existing.contains { rule in
            rule == trimmed || PathSafetyGuard.expandTildePreservingWildcards(rule, homeDirectory: homeDirectory) == targetExpanded
        }
        guard !alreadyExists else {
            // Still ensure file is persisted if previously unconfigured with a default entry explicitly requested
            if case .unconfigured = outcome {
                try writeProtectionPaths(existing, for: category)
            }
            return
        }
        existing.append(trimmed)
        try writeProtectionPaths(existing, for: category)
    }

    public func removeProtectionPath(_ path: String, for category: WhitelistCategory) throws {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        // Fail-closed on write: refuse to overwrite an unreadable or corrupted whitelist file.
        let outcome = loadProtectionOutcome(for: category)
        let existing: [String]
        switch outcome {
        case .failed(_, let error):
            throw error
        case .unconfigured:
            return
        case .loaded(let filePath, let patterns, _):
            // R3-03: Inherit implicit legacy FINDER_METADATA & DS_STORE protections before applying the
            // user's explicit removal and upgrading to format 2.
            if category == .cleanProtection {
                existing = Self.migrateLegacyCleanPatternsIfNeeded(patterns, atPath: filePath)
            } else {
                existing = patterns
            }
        }
        let updated = existing.filter { $0 != trimmed }
        try writeProtectionPaths(updated, for: category)
    }

    // MARK: - Project Build Artifact Scan Roots (~/.config/mole/purge_paths)

    public static func defaultProjectScanRootPaths(homeDirectory: String = NSHomeDirectory()) -> [String] {
        let homeStd = URL(fileURLWithPath: homeDirectory).standardizedFileURL.path
        return [
            "\(homeStd)/Projects",
            "\(homeStd)/Developer",
            "\(homeStd)/Code"
        ]
    }

    public func loadConfiguredProjectScanRootsOutcome() -> WhitelistLoadOutcome {
        inspectAndReadConfigLines(atPath: projectScanRootsFilePath)
    }

    public func loadConfiguredProjectScanRootPathsStrict() throws -> [String] {
        try loadConfiguredProjectScanRootsOutcome().patternsOrThrow()
    }

    /// Returns only the explicitly configured lines in `~/.config/mole/purge_paths` (empty when unconfigured).
    public func loadConfiguredProjectScanRootPaths() -> [String] {
        (try? loadConfiguredProjectScanRootPathsStrict()) ?? []
    }

    /// Loads project artifact scan roots from `~/.config/mole/purge_paths`.
    /// When `includeDefaultFallback` is `true` and no custom roots are configured, returns Mole's default scan roots marked `isDefaultFallback = true`.
    public func loadProjectScanRoots(includeDefaultFallback: Bool = true) -> [ProjectScanRoot] {
        let configured = loadConfiguredProjectScanRootPaths()
        if !configured.isEmpty {
            var seen = Set<String>()
            var roots: [ProjectScanRoot] = []
            for raw in configured {
                let root = ProjectScanRoot(rawPath: raw, homeDirectory: homeDirectory, isDefaultFallback: false)
                guard !root.resolvedPath.isEmpty, seen.insert(root.resolvedPath).inserted else { continue }
                roots.append(root)
            }
            if !roots.isEmpty {
                return roots
            }
        }
        guard includeDefaultFallback else { return [] }
        return Self.defaultProjectScanRootPaths(homeDirectory: homeDirectory).map {
            ProjectScanRoot(rawPath: $0, homeDirectory: homeDirectory, isDefaultFallback: true)
        }
    }

    public func saveProjectScanRoots(_ roots: [String]) throws {
        var seenResolved = Set<String>()
        var normalizedLines: [String] = []
        for raw in roots {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            let resolved = PathSafetyGuard.expandAndStandardize(trimmed, homeDirectory: homeDirectory)
            guard !resolved.isEmpty, seenResolved.insert(resolved).inserted else { continue }
            normalizedLines.append(trimmed)
        }
        try writeConfigLines(
            normalizedLines,
            header: Self.purgePathsHeader,
            toFile: projectScanRootsFilePath
        )
    }

    public func addProjectScanRoot(_ rootPath: String) throws {
        let trimmed = rootPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return }
        let candidateResolved = PathSafetyGuard.expandAndStandardize(trimmed, homeDirectory: homeDirectory)
        guard !candidateResolved.isEmpty else { return }

        var existing = try loadConfiguredProjectScanRootPathsStrict()
        let alreadyExists = existing.contains {
            PathSafetyGuard.expandAndStandardize($0, homeDirectory: homeDirectory) == candidateResolved
        }
        guard !alreadyExists else { return }
        existing.append(trimmed)
        try saveProjectScanRoots(existing)
    }

    public func removeProjectScanRoot(_ rootPath: String) throws {
        let trimmed = rootPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetResolved = PathSafetyGuard.expandAndStandardize(trimmed, homeDirectory: homeDirectory)
        let existing = try loadConfiguredProjectScanRootPathsStrict()
        let updated = existing.filter { raw in
            raw != trimmed && PathSafetyGuard.expandAndStandardize(raw, homeDirectory: homeDirectory) != targetResolved
        }
        try saveProjectScanRoots(updated)
    }

    // MARK: - Legacy API Compatibility (Delegates to WhitelistCategory)

    public func filePath(for kind: WhitelistKind) -> String {
        protectionFilePath(for: WhitelistCategory(legacyKind: kind))
    }

    public func loadEntries(kind: WhitelistKind) -> [WhitelistEntry] {
        loadProtectionPaths(for: WhitelistCategory(legacyKind: kind))
            .map { WhitelistEntry(pattern: $0) }
    }

    public func addPattern(_ pattern: String, kind: WhitelistKind) throws {
        try addProtectionPath(pattern, for: WhitelistCategory(legacyKind: kind))
    }

    public func removePattern(_ pattern: String, kind: WhitelistKind) throws {
        try removeProtectionPath(pattern, for: WhitelistCategory(legacyKind: kind))
    }

    public func savePatterns(_ patterns: [String], kind: WhitelistKind) throws {
        try saveProtectionPaths(patterns, for: WhitelistCategory(legacyKind: kind))
    }

    // MARK: - Private Fail-Closed File I/O

    private func inspectAndReadConfigLines(atPath path: String) -> WhitelistLoadOutcome {
        var linkStat = stat()
        if lstat(path, &linkStat) != 0 {
            let err = errno
            if err == ENOENT {
                return .unconfigured(filePath: path)
            }
            let message = String(cString: strerror(err))
            if err == EACCES || err == EPERM {
                return .failed(filePath: path, error: .permissionDenied(path: path, detail: message))
            }
            return .failed(filePath: path, error: .ioFailure(path: path, detail: message))
        }

        var targetStat = linkStat
        if (linkStat.st_mode & S_IFMT) == S_IFLNK {
            if stat(path, &targetStat) != 0 {
                let err = errno
                let message = String(cString: strerror(err))
                if err == EACCES || err == EPERM {
                    return .failed(filePath: path, error: .permissionDenied(path: path, detail: message))
                }
                return .failed(
                    filePath: path,
                    error: .invalidFileType(path: path, detail: "Broken or unresolvable symbolic link (\(message)).")
                )
            }
        }

        guard (targetStat.st_mode & S_IFMT) == S_IFREG else {
            return .failed(
                filePath: path,
                error: .invalidFileType(path: path, detail: "Expected regular file, found directory or special file.")
            )
        }

        let data: Data
        do {
            data = try Data(contentsOf: URL(fileURLWithPath: path))
        } catch let error as NSError {
            if Self.isPermissionNSError(error) {
                return .failed(filePath: path, error: .permissionDenied(path: path, detail: error.localizedDescription))
            }
            return .failed(filePath: path, error: .ioFailure(path: path, detail: error.localizedDescription))
        }

        if data.contains(0x00) {
            return .failed(
                filePath: path,
                error: .corruptedContent(path: path, detail: "Binary NUL byte detected in text configuration.")
            )
        }

        guard let content = String(data: data, encoding: .utf8) else {
            return .failed(
                filePath: path,
                error: .corruptedContent(path: path, detail: "File is not valid UTF-8 text.")
            )
        }

        let modDate = Date(
            timeIntervalSince1970: TimeInterval(targetStat.st_mtimespec.tv_sec)
                + TimeInterval(targetStat.st_mtimespec.tv_nsec) / 1_000_000_000.0
        )

        let patterns = content
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }

        return .loaded(filePath: path, patterns: patterns, modificationDate: modDate)
    }

    private func writeConfigLines(_ lines: [String], header: String, toFile targetPath: String) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: configDirectory) {
            try fm.createDirectory(atPath: configDirectory, withIntermediateDirectories: true)
        }
        let cleaned = lines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        let unique = Array(NSOrderedSet(array: cleaned)) as? [String] ?? []
        let body = unique.joined(separator: "\n")
        let full = body.isEmpty ? header + "\n" : header + "\n" + body + "\n"
        try full.write(toFile: targetPath, atomically: true, encoding: .utf8)
    }

    private static func deduplicatePreservingOrder(_ patterns: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for pattern in patterns {
            let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            out.append(trimmed)
        }
        return out
    }

    private static func migrateLegacyCleanPatternsIfNeeded(_ patterns: [String], atPath path: String) -> [String] {
        guard detectCleanFormatVersion(atPath: path) < cleanFormatVersion else {
            return patterns
        }
        return deduplicatePreservingOrder(patterns + [finderMetadataSentinel, dsStoreSentinel])
    }

    private static func detectCleanFormatVersion(atPath path: String) -> Int {
        guard let content = try? String(contentsOfFile: path, encoding: .utf8) else { return 0 }
        for rawLine in content.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix(cleanFormatPrefix) {
                let value = trimmed.dropFirst(cleanFormatPrefix.count).trimmingCharacters(in: .whitespaces)
                if let version = Int(value) {
                    return version
                }
            }
        }
        return 0
    }

    private static func isPermissionNSError(_ error: NSError) -> Bool {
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
            return isPermissionNSError(underlying)
        }
        return false
    }
}
