import Foundation

// MARK: - Legacy Navigation Model (Retained for Phase 0–5 View Compatibility)

public enum NavigationItem: String, CaseIterable, Identifiable, Sendable {
    case status
    case clean
    case software
    case optimize
    case analyze
    case settings

    public var id: String { rawValue }

    public static var primaryItems: [NavigationItem] {
        [.status, .clean, .software, .optimize, .analyze]
    }

    public var title: String {
        switch self {
        case .status: return "Status"
        case .clean: return "Clean"
        case .software: return "Software"
        case .optimize: return "Optimize"
        case .analyze: return "Analyze"
        case .settings: return "Settings"
        }
    }

    public var subtitle: String {
        switch self {
        case .status: return "System health & live telemetry"
        case .clean: return "Caches, logs, installers & artifacts"
        case .software: return "Applications, leftovers & launch agents"
        case .optimize: return "Safe maintenance & cache refresh"
        case .analyze: return "Visual disk space breakdown"
        case .settings: return "CLI environment, whitelist & HUD"
        }
    }

    public var systemImage: String {
        switch self {
        case .status: return "waveform.path.ecg"
        case .clean: return "sparkles"
        case .software: return "square.grid.2x2"
        case .optimize: return "slider.horizontal.3"
        case .analyze: return "chart.pie"
        case .settings: return "gearshape"
        }
    }
}

public enum MenuBarMetricStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case diskFree = "diskFree"
    case cpuAndMemory = "cpuAndMemory"
    case compactAll = "compactAll"
    case iconOnly = "iconOnly"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .diskFree: return "Disk Free (e.g. 52 GB)"
        case .cpuAndMemory: return "CPU & Memory (e.g. 8% · 72%)"
        case .compactAll: return "Compact All (CPU · RAM · Free)"
        case .iconOnly: return "Icon Only"
        }
    }
}

// MARK: - Scheme D ("Mole Workbench — Quiet Precision") Navigation Domain Models

/// Primary 4-domain navigation rail for Scheme D1 (`Home`, `Storage`, `Software`, `Maintenance`).
public enum WorkbenchDomain: String, CaseIterable, Identifiable, Sendable {
    case home
    case storage
    case software
    case maintenance

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .home: return "Home"
        case .storage: return "Storage"
        case .software: return "Software"
        case .maintenance: return "Maintenance"
        }
    }

    public var subtitle: String {
        switch self {
        case .home:
            return "Health, storage overview, compute & active processes"
        case .storage:
            return "Caches, installers, build artifacts & visual disk map"
        case .software:
            return "Applications, leftover breakdown & launch items"
        case .maintenance:
            return "Read-only diagnosis, safe maintenance & diagnostic log"
        }
    }

    public var systemImage: String {
        switch self {
        case .home: return "gauge.with.dots.needle.bottom.50percent"
        case .storage: return "internaldrive"
        case .software: return "square.grid.2x2"
        case .maintenance: return "wrench.and.screwdriver"
        }
    }

    public var shortcutKey: Character {
        switch self {
        case .home: return "1"
        case .storage: return "2"
        case .software: return "3"
        case .maintenance: return "4"
        }
    }

    public var shortcutDisplay: String {
        "⌘\(shortcutKey)"
    }
}

/// Sub-workspaces under the unified `Storage` domain in Scheme D1.
public enum StorageWorkspaceTab: String, CaseIterable, Identifiable, Sendable {
    case caches
    case installers
    case buildArtifacts
    case diskMap

    public var id: String { rawValue }

    public init(cleanTab: CleanTab) {
        switch cleanTab {
        case .caches:
            self = .caches
        case .installers:
            self = .installers
        case .artifacts:
            self = .buildArtifacts
        }
    }

    public var legacyCleanTab: CleanTab? {
        switch self {
        case .caches:
            return .caches
        case .installers:
            return .installers
        case .buildArtifacts:
            return .artifacts
        case .diskMap:
            return nil
        }
    }

    public var title: String {
        switch self {
        case .caches: return "Caches"
        case .installers: return "Installers"
        case .buildArtifacts: return "Build Artifacts"
        case .diskMap: return "Disk Map"
        }
    }

    public var subtitle: String {
        switch self {
        case .caches:
            return "Application caches, logs & path-level safety inspector"
        case .installers:
            return "Downloaded DMG, PKG & installer archives"
        case .buildArtifacts:
            return "Idle project build directories across configured scan roots"
        case .diskMap:
            return "Treemap, Donut & directory drill-down inspector"
        }
    }

    public var systemImage: String {
        switch self {
        case .caches: return "sparkles"
        case .installers: return "shippingbox"
        case .buildArtifacts: return "hammer"
        case .diskMap: return "chart.pie"
        }
    }

    public var directShortcutDisplay: String? {
        switch self {
        case .caches: return "⌘2"
        case .diskMap: return "⌘5"
        case .installers, .buildArtifacts: return nil
        }
    }
}

/// Sub-workspaces under the `Software` domain in Scheme D1.
public enum SoftwareWorkspaceTab: String, CaseIterable, Identifiable, Sendable {
    case applications
    case launchItems

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .applications: return "Applications"
        case .launchItems: return "Launch Agents"
        }
    }

    public var subtitle: String {
        switch self {
        case .applications:
            return "App bundles, associated leftovers & residual ratios"
        case .launchItems:
            return "User & global LaunchAgents, status & orphan diagnostics"
        }
    }

    public var systemImage: String {
        switch self {
        case .applications: return "app.badge.checkmark"
        case .launchItems: return "bolt.horizontal.circle"
        }
    }
}

/// Unified route target for Scheme D1 supporting both primary task domains and legacy muscle-memory shortcuts
/// (`⌘1 → Home`, `⌘2 → Storage(Caches)`, `⌘3 → Software(Applications)`, `⌘4 → Maintenance`,
/// `⌘5 → Storage(DiskMap)`, `⌘6 / ⌘, → Settings`).
public enum WorkbenchRoute: Sendable, Equatable {
    case home
    case storage(StorageWorkspaceTab = .caches)
    case software(SoftwareWorkspaceTab = .applications)
    case maintenance
    case settings

    public var domain: WorkbenchDomain? {
        switch self {
        case .home:
            return .home
        case .storage:
            return .storage
        case .software:
            return .software
        case .maintenance:
            return .maintenance
        case .settings:
            return nil
        }
    }

    public var storageTab: StorageWorkspaceTab? {
        if case .storage(let tab) = self {
            return tab
        }
        return nil
    }

    public var softwareTab: SoftwareWorkspaceTab? {
        if case .software(let tab) = self {
            return tab
        }
        return nil
    }

    public var isSettings: Bool {
        self == .settings
    }

    public var legacyNavigationItem: NavigationItem {
        switch self {
        case .home:
            return .status
        case .storage(let tab):
            return tab == .diskMap ? .analyze : .clean
        case .software:
            return .software
        case .maintenance:
            return .optimize
        case .settings:
            return .settings
        }
    }

    /// Canonical Command-key mappings preserving legacy `⌘1`–`⌘6` and macOS `⌘,` muscle memory.
    public static let allCommandShortcuts: [(shortcut: String, key: Character, route: WorkbenchRoute)] = [
        ("⌘1", "1", .home),
        ("⌘2", "2", .storage(.caches)),
        ("⌘3", "3", .software(.applications)),
        ("⌘4", "4", .maintenance),
        ("⌘5", "5", .storage(.diskMap)),
        ("⌘6", "6", .settings),
        ("⌘,", ",", .settings)
    ]

    /// Maps a Command-modified key character (`"1"`...`"6"`, `","`) to its Scheme D `WorkbenchRoute`.
    /// Explicitly returns `nil` for `"n"` / `"N"` (`⌘N` disabled per P0-10) and unrecognized keys.
    public static func route(forCommandKey key: Character) -> WorkbenchRoute? {
        switch key {
        case "1":
            return .home
        case "2":
            return .storage(.caches)
        case "3":
            return .software(.applications)
        case "4":
            return .maintenance
        case "5":
            return .storage(.diskMap)
        case "6", ",":
            return .settings
        default:
            return nil
        }
    }

    /// Maps shortcut strings such as `"⌘1"`, `"cmd+5"`, `"⌘,"`, `"6"`, or `","` to a `WorkbenchRoute`.
    public static func route(forShortcut shortcut: String) -> WorkbenchRoute? {
        let normalized = shortcut
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "command+", with: "")
            .replacingOccurrences(of: "cmd+", with: "")
            .replacingOccurrences(of: "⌘", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard normalized.count == 1, let ch = normalized.first else {
            return nil
        }
        return route(forCommandKey: ch)
    }

    /// Default entry route when clicking one of the 4 primary `WorkbenchDomain` rail items.
    public static func route(for domain: WorkbenchDomain) -> WorkbenchRoute {
        switch domain {
        case .home:
            return .home
        case .storage:
            return .storage(.caches)
        case .software:
            return .software(.applications)
        case .maintenance:
            return .maintenance
        }
    }

    /// Converts a legacy `NavigationItem` (and active `CleanTab`) into its Scheme D `WorkbenchRoute`.
    public static func route(fromLegacy item: NavigationItem, cleanTab: CleanTab = .caches) -> WorkbenchRoute {
        switch item {
        case .status:
            return .home
        case .clean:
            return .storage(StorageWorkspaceTab(cleanTab: cleanTab))
        case .software:
            return .software(.applications)
        case .optimize:
            return .maintenance
        case .analyze:
            return .storage(.diskMap)
        case .settings:
            return .settings
        }
    }
}
