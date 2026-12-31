import AppKit
import Foundation
import Observation
import MoleDesktopCore

/// Explicit domain load-state matrix distinguishing idle, loading, loaded, genuine empty,
/// partial read, failure, and cancelled states (R3-19).
enum WorkbenchLoadState: Equatable, Sendable {
    case idle
    case loading
    case loaded
    case empty
    case partial(detail: String)
    case failed(message: String)
    case cancelled

    var isLoading: Bool {
        self == .loading
    }

    var errorMessage: String? {
        if case .failed(let message) = self { return message }
        return nil
    }
}

/// Structured user-facing feedback banner replacing silent error/nil swallowing across workspaces.
/// Preserves ALL partial failure / blocked reasons in `details` for expandable post-execution receipts (R3-08).
struct WorkbenchFeedbackBanner: Equatable, Sendable {
    enum Tone: Sendable, Equatable {
        case info
        case success
        case warning
        case error
    }

    let message: String
    let detail: String?
    let details: [String]
    let tone: Tone

    init(
        _ message: String,
        detail: String? = nil,
        details: [String] = [],
        tone: Tone = .info
    ) {
        self.message = message
        self.detail = detail ?? details.first
        self.details = details.isEmpty ? (detail.map { [$0] } ?? []) : details
        self.tone = tone
    }

    var isError: Bool {
        tone == .error || tone == .warning
    }
}

/// Owns navigation domain, sub-tab selection, inspector visibility, command palette,
/// modal exclusivity, and context-gated search focus (`R3-15`, `R3-16`).
/// Completely decoupled from 5s telemetry ticks and 1s keep-awake countdowns.
@Observable
@MainActor
final class WorkbenchNavigationStore {
    enum StageTransitionKind: Equatable, Sendable {
        case forward
        case backward
        case settingsDepth
    }

    var selectedDomain: WorkbenchDomain = .home
    var storageTab: StorageWorkspaceTab = .caches
    var softwareTab: SoftwareWorkspaceTab = .applications
    var isSettingsPresented: Bool = false
    var stageTransitionKind: StageTransitionKind = .forward
    var isInspectorPresented: Bool = true
    var isCompactViewport: Bool = false
    var isUserPinnedInspector: Bool = false
    var isCommandPalettePresented: Bool = false
    var isModalSheetPresented: Bool = false
    var isMainWindowKey: Bool = true
    var searchFocusTrigger: Int = 0

    /// Captured key window & first responder before opening `⌘K` Palette so every close path restores focus (`R3-15`).
    @ObservationIgnored var palettePreviousFirstResponder: NSResponder?
    @ObservationIgnored weak var paletteHostWindow: NSWindow?
    @ObservationIgnored private var windowKeyObservers: [NSObjectProtocol] = []

    init() {
        installKeyWindowObservers()
    }

    deinit {
        for observer in windowKeyObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    static func isPrimaryWorkbenchWindow(_ window: NSWindow?) -> Bool {
        guard let win = window else { return false }
        return win.canBecomeMain
            && win.level == .normal
            && !(win is NSPanel)
            && (win.identifier?.rawValue == "main" || win.title == "Mole Workbench" || win.title == "MoleDesktop")
    }

    var isMainWorkbenchWindowKey: Bool {
        Self.isPrimaryWorkbenchWindow(NSApp.keyWindow)
    }

    /// True whenever a modal sheet, AppKit modal window, or Command Palette gates conflicting workspace shortcuts (`R3-15`).
    var areWorkspaceShortcutsBlocked: Bool {
        isModalSheetPresented || isCommandPalettePresented || NSApp.modalWindow != nil
    }

    private func installKeyWindowObservers() {
        let center = NotificationCenter.default
        let update: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor in
                self?.refreshKeyWindowState()
            }
        }
        windowKeyObservers = [
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main, using: update),
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main, using: update),
            center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main, using: update)
        ]
        refreshKeyWindowState()
    }

    func refreshKeyWindowState() {
        isMainWindowKey = Self.isPrimaryWorkbenchWindow(NSApp.keyWindow)
    }

    /// Effective inspector visibility honoring automatic `< 1040pt` collapse unless user explicitly pinned it.
    var effectiveInspectorPresented: Bool {
        hasCollapsibleInspector && isInspectorPresented && (!isCompactViewport || isUserPinnedInspector)
    }

    var hasCollapsibleInspector: Bool {
        guard !isSettingsPresented else { return false }
        return (selectedDomain == .storage && (storageTab == .caches || storageTab == .diskMap))
            || (selectedDomain == .software && softwareTab == .applications)
    }

    /// Context gate for `⌘F` (R3-15): only enabled on views that expose an explicit filter input.
    var canSearchCurrentWorkspace: Bool {
        guard !isSettingsPresented else { return false }
        switch selectedDomain {
        case .storage:
            return storageTab == .caches
        case .software:
            return softwareTab == .applications || softwareTab == .launchItems
        case .home, .maintenance:
            return false
        }
    }

    /// Optional hook wired by the root scene to ensure the main window is visible when routing to Settings.
    @ObservationIgnored var openSettingsHandler: (() -> Void)?

    /// Wired by the root scene / HUD to summon or recreate the single-instance `Window(id: "main")` (R3-16).
    @ObservationIgnored var openMainWindowHandler: (() -> Void)?

    var activeRoute: WorkbenchRoute {
        if isSettingsPresented {
            return .settings
        }
        switch selectedDomain {
        case .home:
            return .home
        case .storage:
            return .storage(storageTab)
        case .software:
            return .software(softwareTab)
        case .maintenance:
            return .maintenance
        }
    }

    var currentStageIndex: Int? {
        guard !isSettingsPresented else { return nil }
        switch selectedDomain {
        case .home:
            return 1
        case .storage:
            return storageTab == .diskMap ? 3 : 2
        case .software:
            return 4
        case .maintenance:
            return 5
        }
    }

    var currentStageID: String {
        if isSettingsPresented { return "settings" }
        switch selectedDomain {
        case .home:
            return "overview"
        case .storage:
            return storageTab == .diskMap ? "disk" : "clean"
        case .software:
            return "apps"
        case .maintenance:
            return "care"
        }
    }

    private func updateTransitionDirection(toNextIndex nextIndex: Int?, wasSettings: Bool, nowSettings: Bool) {
        if wasSettings != nowSettings {
            stageTransitionKind = .settingsDepth
        } else if let prev = currentStageIndex, let next = nextIndex, prev != next {
            stageTransitionKind = next > prev ? .forward : .backward
        }
    }

    func apply(route: WorkbenchRoute) {
        let wasSettings = isSettingsPresented
        switch route {
        case .home:
            updateTransitionDirection(toNextIndex: 1, wasSettings: wasSettings, nowSettings: false)
            isSettingsPresented = false
            selectedDomain = .home
        case .storage(let tab):
            let nextIdx = (tab == .diskMap) ? 3 : 2
            updateTransitionDirection(toNextIndex: nextIdx, wasSettings: wasSettings, nowSettings: false)
            isSettingsPresented = false
            selectedDomain = .storage
            storageTab = tab
        case .software(let tab):
            updateTransitionDirection(toNextIndex: 4, wasSettings: wasSettings, nowSettings: false)
            isSettingsPresented = false
            selectedDomain = .software
            softwareTab = tab
        case .maintenance:
            updateTransitionDirection(toNextIndex: 5, wasSettings: wasSettings, nowSettings: false)
            isSettingsPresented = false
            selectedDomain = .maintenance
        case .settings:
            openSettings()
        }
    }

    func selectDomain(_ domain: WorkbenchDomain) {
        let nextIdx: Int = {
            switch domain {
            case .home: return 1
            case .storage: return storageTab == .diskMap ? 3 : 2
            case .software: return 4
            case .maintenance: return 5
            }
        }()
        updateTransitionDirection(toNextIndex: nextIdx, wasSettings: isSettingsPresented, nowSettings: false)
        isSettingsPresented = false
        selectedDomain = domain
    }

    func openSettings() {
        updateTransitionDirection(toNextIndex: nil, wasSettings: isSettingsPresented, nowSettings: true)
        isSettingsPresented = true
        openSettingsHandler?()
    }

    func closeSettings() {
        updateTransitionDirection(toNextIndex: currentStageIndex, wasSettings: isSettingsPresented, nowSettings: false)
        isSettingsPresented = false
    }

    func toggleSettings() {
        if isSettingsPresented {
            closeSettings()
        } else {
            openSettings()
        }
    }

    func toggleInspector() {
        guard hasCollapsibleInspector else { return }
        if effectiveInspectorPresented {
            isInspectorPresented = false
            isUserPinnedInspector = false
        } else {
            isInspectorPresented = true
            if isCompactViewport { isUserPinnedInspector = true }
        }
    }

    func updateViewportCompact(_ compact: Bool) {
        guard isCompactViewport != compact else { return }
        isCompactViewport = compact
        if !compact {
            isUserPinnedInspector = false
        }
    }

    func setModalSheetPresented(_ presented: Bool) {
        isModalSheetPresented = presented
        if presented && isCommandPalettePresented {
            dismissCommandPalette(restoreFocus: false)
        }
    }

    func capturePaletteFocusIfNeeded() {
        guard palettePreviousFirstResponder == nil, let keyWindow = NSApp.keyWindow else { return }
        paletteHostWindow = keyWindow
        palettePreviousFirstResponder = keyWindow.firstResponder
    }

    func openCommandPalette() {
        guard !isModalSheetPresented, !isCommandPalettePresented, NSApp.modalWindow == nil else { return }
        paletteHostWindow = NSApp.keyWindow
        palettePreviousFirstResponder = NSApp.keyWindow?.firstResponder
        isCommandPalettePresented = true
    }

    func toggleCommandPalette() {
        guard !isModalSheetPresented, NSApp.modalWindow == nil else { return }
        if isCommandPalettePresented {
            dismissCommandPalette(restoreFocus: true)
        } else {
            openCommandPalette()
        }
    }

    func dismissCommandPalette(restoreFocus: Bool = true) {
        guard isCommandPalettePresented else { return }
        let windowToRestore = paletteHostWindow ?? NSApp.keyWindow
        let responderToRestore = restoreFocus ? palettePreviousFirstResponder : nil
        palettePreviousFirstResponder = nil
        paletteHostWindow = nil
        isCommandPalettePresented = false
        if let responderToRestore, let windowToRestore {
            DispatchQueue.main.async {
                guard windowToRestore.isVisible, NSApp.keyWindow === windowToRestore else { return }
                _ = windowToRestore.makeFirstResponder(responderToRestore)
            }
        }
    }

    func triggerSearchFocus() {
        guard canSearchCurrentWorkspace, !areWorkspaceShortcutsBlocked, isMainWorkbenchWindowKey else { return }
        searchFocusTrigger &+= 1
    }

    // MARK: - Legacy Phase 0–5 Compatibility Bridges

    var legacySelectedItem: NavigationItem {
        get { activeRoute.legacyNavigationItem }
        set {
            if newValue == .settings {
                openSettings()
            } else {
                apply(route: WorkbenchRoute.route(fromLegacy: newValue, cleanTab: legacyCleanTab))
            }
        }
    }

    var legacyCleanTab: CleanTab {
        get { storageTab.legacyCleanTab ?? .caches }
        set { storageTab = StorageWorkspaceTab(cleanTab: newValue) }
    }

    var legacySoftwareTab: SoftwareTab {
        get { softwareTab == .launchItems ? .launchAgents : .applications }
        set { softwareTab = (newValue == .launchAgents) ? .launchItems : .applications }
    }
}
