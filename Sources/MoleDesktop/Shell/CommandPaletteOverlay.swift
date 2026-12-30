import AppKit
import SwiftUI
import MoleDesktopCore

/// Keyboard-first macOS `⌘K` command palette covering all 4 domains, sub-tabs,
/// safe pre-scans, Keep Screen On presets, Clean Screen, Inspector toggle, and Settings.
struct CommandPaletteOverlay: View {
    let state: AppState

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var isQueryFocused: Bool
    @State private var query = ""
    @State private var highlightedIndex = 0
    @State private var hoveredID: String?

    private struct PaletteCommand: Identifiable {
        let id, title, subtitle, systemImage, keywords: String
        let shortcut: String?
        let perform: () -> Void
    }

    private var allCommands: [PaletteCommand] {
        let nav = state.navigation
        return [
            // All 6 top-level global-shortcut destinations pinned at the top (visible above fold without scrolling)
            .init(id: "d.home", title: "Go to Home", subtitle: "System health, compute & processes", systemImage: WorkbenchDomain.home.systemImage, keywords: "status dashboard telemetry", shortcut: "⌘1") { nav.apply(route: .home) },
            .init(id: "s.caches", title: "Storage · Caches", subtitle: "Application caches, logs & path inspector", systemImage: StorageWorkspaceTab.caches.systemImage, keywords: "clean cache logs", shortcut: "⌘2") { nav.apply(route: .storage(.caches)) },
            .init(id: "sw.apps", title: "Software · Applications", subtitle: "Apps, leftover breakdown & safe uninstall", systemImage: SoftwareWorkspaceTab.applications.systemImage, keywords: "uninstall apps leftovers", shortcut: "⌘3") { nav.apply(route: .software(.applications)) },
            .init(id: "d.maint", title: "Go to Maintenance", subtitle: "Read-only diagnosis & system optimization", systemImage: WorkbenchDomain.maintenance.systemImage, keywords: "optimize maintenance sqlite", shortcut: "⌘4") { nav.apply(route: .maintenance) },
            .init(id: "s.map", title: "Storage · Disk Map", subtitle: "Treemap, directory ranking & folder inspector", systemImage: StorageWorkspaceTab.diskMap.systemImage, keywords: "analyze disk space treemap", shortcut: "⌘5") { nav.apply(route: .storage(.diskMap)) },
            .init(id: "a.set", title: "Open Settings…", subtitle: "General, Menu Bar, Protection & Scan Locations", systemImage: "gearshape", keywords: "preferences settings whitelist purge paths", shortcut: "⌘,") { state.openSettings() },
            // Secondary sub-workspaces & workspace actions
            .init(id: "s.inst", title: "Storage · Installers", subtitle: "Downloaded DMG, PKG & archives", systemImage: StorageWorkspaceTab.installers.systemImage, keywords: "dmg pkg installer", shortcut: nil) { nav.apply(route: .storage(.installers)) },
            .init(id: "s.art", title: "Storage · Build Artifacts", subtitle: "Project build folders across scan roots", systemImage: StorageWorkspaceTab.buildArtifacts.systemImage, keywords: "purge node_modules deriveddata build", shortcut: nil) { nav.apply(route: .storage(.buildArtifacts)) },
            .init(id: "sw.la", title: "Software · Launch Agents", subtitle: "User & global startup items and orphan alerts", systemImage: SoftwareWorkspaceTab.launchItems.systemImage, keywords: "launchd startup agents orphan", shortcut: nil) { nav.apply(route: .software(.launchItems)) },
            .init(id: "sc.caches", title: "Run Safe Cache Preview Scan", subtitle: "Preview reclaimable caches without deleting", systemImage: "magnifyingglass", keywords: "dry run scan clean", shortcut: nil) { nav.apply(route: .storage(.caches)); state.storage.scanCleanDryRun() },
            .init(id: "sc.maint", title: "Run Maintenance Diagnosis", subtitle: "Inspect safe system maintenance tasks", systemImage: "stethoscope", keywords: "optimize preview scan", shortcut: nil) { nav.apply(route: .maintenance); state.softwareMaintenance.scanOptimizeDryRun() },
            .init(id: "aw.tog", title: state.keepAwake.isActive ? "Keep Screen On: Turn Off" : "Keep Screen On: Indefinite", subtitle: "Toggle display sleep lock", systemImage: "sun.max", keywords: "caffeine awake display sleep", shortcut: nil) { state.keepAwake.toggle() },
            .init(id: "aw.30", title: "Keep Screen On · 30 Minutes", subtitle: "Timed display sleep lock", systemImage: "timer", keywords: "awake 30m preset", shortcut: nil) { state.keepAwake.enable(preset: .minutes30) },
            .init(id: "aw.60", title: "Keep Screen On · 1 Hour", subtitle: "Timed display sleep lock", systemImage: "timer", keywords: "awake 1h 60m preset", shortcut: nil) { state.keepAwake.enable(preset: .hour1) },
            .init(id: "aw.120", title: "Keep Screen On · 2 Hours", subtitle: "Timed display sleep lock", systemImage: "timer", keywords: "awake 2h 120m preset", shortcut: nil) { state.keepAwake.enable(preset: .hour2) },
            .init(id: "t.clean", title: "Launch Clean Screen", subtitle: "Black out displays for wiping (Hold Esc 1.5s)", systemImage: "sparkles.rectangle.stack", keywords: "wipe keyboard lock screen", shortcut: nil) { state.startCleanScreen() },
            .init(id: "v.insp", title: nav.effectiveInspectorPresented ? "Hide Inspector" : "Show Inspector", subtitle: nav.hasCollapsibleInspector ? "Toggle right-hand details inspector" : "Available in Storage Caches, Disk Map & Applications", systemImage: "sidebar.right", keywords: "panel details inspector", shortcut: "⌘⌥I") { nav.toggleInspector() }
        ]
    }

    private var filteredCommands: [PaletteCommand] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return allCommands }
        return allCommands.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || $0.subtitle.localizedCaseInsensitiveContains(trimmed)
                || $0.keywords.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        let isDark = colorScheme == .dark
        ZStack(alignment: .top) {
            Color.black.opacity(isDark ? 0.50 : 0.24)
                .ignoresSafeArea()
                .onTapGesture { dismiss() }

            VStack(spacing: 0) {
                searchHeader
                HairlineDivider()
                commandList
            }
            .frame(maxWidth: 540)
            .background(WorkbenchPalette.surface, in: RoundedRectangle(cornerRadius: WorkbenchMetrics.windowRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: WorkbenchMetrics.windowRadius, style: .continuous)
                    .strokeBorder(WorkbenchPalette.outline, lineWidth: 1.0 / max(displayScale, 1.0))
            )
            .shadow(color: Color.black.opacity(isDark ? 0.48 : 0.22), radius: 28, y: 14)
            .padding(.top, 52)
            .padding(.horizontal, 24)
        }
        .onAppear {
            state.navigation.capturePaletteFocusIfNeeded()
            highlightedIndex = 0
            isQueryFocused = true
        }
        .onChange(of: query) { _, _ in highlightedIndex = 0 }
        .onKeyPress(.upArrow) { moveSelection(delta: -1); return .handled }
        .onKeyPress(.downArrow) { moveSelection(delta: 1); return .handled }
        .onKeyPress(.return) { executeHighlighted(); return .handled }
        .onKeyPress(.escape) { dismiss(); return .handled }
    }

    private var searchHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(WorkbenchPalette.muted)
            TextField("Jump to workspace, scan, or utility…", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .foregroundStyle(WorkbenchPalette.ink)
                .padding(.leading, 4)
                .focused($isQueryFocused)
                .onSubmit { executeHighlighted() }
            KeycapHint("Esc")
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
    }

    private var commandList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    if filteredCommands.isEmpty {
                        Text("No matching commands")
                            .workbenchCaption()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    } else {
                        ForEach(Array(filteredCommands.enumerated()), id: \.element.id) { index, cmd in
                            commandRow(cmd, isHighlighted: index == highlightedIndex)
                                .id(cmd.id)
                                .onTapGesture { run(cmd) }
                        }
                    }
                }
                .padding(6)
            }
            .frame(maxHeight: 416)
            .onChange(of: highlightedIndex) { _, newIndex in
                if filteredCommands.indices.contains(newIndex) {
                    proxy.scrollTo(filteredCommands[newIndex].id, anchor: .center)
                }
            }
        }
    }

    private func commandRow(_ cmd: PaletteCommand, isHighlighted: Bool) -> some View {
        let isHovered = hoveredID == cmd.id
        let shape = RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
        return HStack(spacing: 10) {
            Image(systemName: cmd.systemImage)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isHighlighted ? WorkbenchPalette.accent : WorkbenchPalette.secondary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(cmd.title).workbenchBody(weight: .medium)
                Text(cmd.subtitle).workbenchCaption().lineLimit(1)
            }
            Spacer(minLength: 8)
            if let shortcut = cmd.shortcut { KeycapHint(shortcut) }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isHighlighted ? WorkbenchPalette.selection : (isHovered ? WorkbenchPalette.inset : .clear), in: shape)
        .contentShape(Rectangle())
        .onHover { entering in
            withAnimation(WorkbenchMotion.hover(entering: entering, reduceMotion: reduceMotion)) {
                hoveredID = entering ? cmd.id : (hoveredID == cmd.id ? nil : hoveredID)
            }
        }
    }

    private func moveSelection(delta: Int) {
        let count = filteredCommands.count
        guard count > 0 else { return }
        highlightedIndex = (highlightedIndex + delta + count) % count
    }

    private func executeHighlighted() {
        guard filteredCommands.indices.contains(highlightedIndex) else { return }
        run(filteredCommands[highlightedIndex])
    }

    private func run(_ command: PaletteCommand) {
        // R3-15: Restore focus across all close paths (backdrop tap, Esc, and command execution)
        // when remaining in the host window; opening Settings/Clean Screen shifts keyWindow safely.
        dismiss(restoreFocus: true)
        command.perform()
    }

    private func dismiss(restoreFocus: Bool = true) {
        state.navigation.dismissCommandPalette(restoreFocus: restoreFocus)
    }
}
