import SwiftUI
import MoleDesktopCore

/// Scheme D unified workbench root shell: 84pt compact rail + 1px hairline + main stage
/// + responsive `980×640` collapse + `⌘K` palette overlay.
/// Single toolbar action source: child views render `WorkbenchGlobalToolbarCluster` so
/// no duplicate macOS titlebar `.toolbar` buttons ever appear alongside workspace headers (`R3-16`).
struct WorkbenchRootView: View {
    let state: AppState

    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var nav = state.navigation

        GeometryReader { proxy in
            let isCompactViewport = proxy.size.width < 1040
            // §3.3 two-stage degradation: keep full 84pt rail at 980×640 while Inspector is collapsed;
            // only narrow rail to 56pt icon-only if user opens Inspector in a narrow window (< 1020pt) or extreme width (< 860pt).
            let isRailCompact = (proxy.size.width < 1020 && nav.hasCollapsibleInspector && nav.effectiveInspectorPresented)
                || proxy.size.width < 860

            HStack(spacing: 0) {
                CompactRailView(
                    navigation: state.navigation,
                    keepAwake: state.keepAwake,
                    isEngineReady: state.softwareMaintenance.environmentInfo.isAvailable,
                    engineVersion: state.softwareMaintenance.environmentInfo.version,
                    isCompact: isRailCompact,
                    onOpenSettings: { state.openSettings() }
                )

                HairlineDivider(.vertical)

                mainStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(WorkbenchPalette.canvas)
            }
            .onAppear { nav.updateViewportCompact(isCompactViewport) }
            .onChange(of: isCompactViewport) { _, newValue in nav.updateViewportCompact(newValue) }
        }
        .overlay {
            if nav.isCommandPalettePresented && !nav.isModalSheetPresented {
                CommandPaletteOverlay(state: state).transition(.opacity)
            }
        }
        .onAppear {
            state.navigation.openSettingsHandler = { [openSettings] in openSettings() }
            state.navigation.openMainWindowHandler = { [openWindow] in openWindow(id: "main") }
        }
    }

    @ViewBuilder
    private var mainStage: some View {
        switch state.navigation.selectedDomain {
        case .home:
            StatusView(state: state)
        case .storage:
            if state.navigation.storageTab == .diskMap {
                AnalyzeView(state: state)
            } else {
                CleanView(state: state)
            }
        case .software:
            SoftwareView(state: state)
        case .maintenance:
            OptimizeView(state: state)
        }
    }
}
