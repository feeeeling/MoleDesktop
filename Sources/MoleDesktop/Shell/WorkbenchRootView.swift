import SwiftUI
import MoleDesktopCore

/// MoleDesktop v2.0「Meridian × Prism」de-sidebarred studio workbench root shell:
/// - Seamless 52pt floating-capsule top bar (`⌘1`–`⌘5`) blended directly into `theme.page` (zero hard full-width divider)
/// - Native AppKit `WindowTrafficLightAligner` optically centering traffic lights on `y = 26pt`
/// - Direction-aware micro-slide stage transitions (`⌘1`–`⌘5`) & depth transitions for embedded Settings (`⌘,` / `⌘6`)
/// - Responsive `< 1040pt` compact layout & spring-animated `⌘K` frosted Command Palette overlay
/// - Real-time multi-theme + bilingual root bridge (`MeridianRootThemeBridge`)
struct WorkbenchRootView: View {
    let state: AppState
    var isOffscreenCapture: Bool = false

    @Environment(\.openWindow) private var openWindow

    var body: some View {
        MeridianShellBody(state: state, isOffscreenCapture: isOffscreenCapture)
            .meridianRootTheme(themeStore: state.theme, l10n: state.l10n)
            .environment(\.meridianIsOffscreenCapture, isOffscreenCapture)
            .onAppear {
                state.navigation.openMainWindowHandler = { [openWindow] in openWindow(id: "main") }
                state.navigation.openSettingsHandler = { [openWindow] in openWindow(id: "main") }
            }
    }
}

private struct MeridianShellBody: View {
    let state: AppState
    let isOffscreenCapture: Bool

    @Environment(\.meridianTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var trafficLightTrailingInset: CGFloat?
    @State private var trafficLightCenterYFromTop: CGFloat?

    private var stageTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        switch state.navigation.stageTransitionKind {
        case .forward:
            return .asymmetric(
                insertion: .offset(x: 14).combined(with: .opacity),
                removal: .offset(x: -14).combined(with: .opacity)
            )
        case .backward:
            return .asymmetric(
                insertion: .offset(x: -14).combined(with: .opacity),
                removal: .offset(x: 14).combined(with: .opacity)
            )
        case .settingsDepth:
            return .scale(scale: 0.985, anchor: .center).combined(with: .opacity)
        }
    }

    private var palettePanelTransition: AnyTransition {
        reduceMotion
            ? .opacity
            : .scale(scale: 0.965, anchor: .top)
                .combined(with: .offset(y: -14))
                .combined(with: .opacity)
    }

    var body: some View {
        @Bindable var nav = state.navigation
        let stageID = nav.currentStageID
        let isPaletteVisible = nav.isCommandPalettePresented && !nav.isModalSheetPresented

        GeometryReader { proxy in
            let isCompactViewport = proxy.size.width < 1040

            VStack(spacing: 0) {
                MeridianTopBarView(
                    state: state,
                    showTrafficLightPlaceholder: isOffscreenCapture,
                    isCompact: isCompactViewport,
                    trafficLightTrailingInset: trafficLightTrailingInset,
                    trafficLightCenterYFromTop: trafficLightCenterYFromTop
                )

                ZStack {
                    mainStage
                        .id(stageID)
                        .transition(stageTransition)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(theme.page)
                .clipped()
                .animation(WorkbenchMotion.stageTransition(reduceMotion: reduceMotion), value: stageID)
            }
            .background(theme.page)
            .background {
                if !isOffscreenCapture {
                    WindowTrafficLightAligner(topBarHeight: MeridianMetrics.topBarHeight) { measuredTrailing, measuredCenterY in
                        trafficLightTrailingInset = measuredTrailing
                        trafficLightCenterYFromTop = measuredCenterY
                    }
                    .frame(width: 0, height: 0)
                }
            }
            .onAppear { nav.updateViewportCompact(isCompactViewport) }
            .onChange(of: isCompactViewport) { _, newValue in nav.updateViewportCompact(newValue) }
        }
        .ignoresSafeArea(.container, edges: .top)
        .onKeyPress(.escape) {
            if nav.isSettingsPresented && !nav.isCommandPalettePresented && !nav.isModalSheetPresented {
                withAnimation(WorkbenchMotion.stageTransition(reduceMotion: reduceMotion)) {
                    nav.closeSettings()
                }
                return .handled
            }
            return .ignored
        }
        .overlay {
            ZStack(alignment: .top) {
                if isPaletteVisible {
                    Color.black.opacity(theme.isDark ? 0.50 : 0.24)
                        .ignoresSafeArea()
                        .transition(.opacity)
                        .onTapGesture {
                            withAnimation(WorkbenchMotion.panelSpring(reduceMotion: reduceMotion)) {
                                nav.dismissCommandPalette(restoreFocus: true)
                            }
                        }
                        .zIndex(0)

                    CommandPaletteOverlay(state: state, showsBackdrop: false)
                        .transition(palettePanelTransition)
                        .zIndex(1)
                }
            }
            .animation(
                WorkbenchMotion.panelSpring(reduceMotion: reduceMotion),
                value: isPaletteVisible
            )
        }
    }

    @ViewBuilder
    private var mainStage: some View {
        if state.navigation.isSettingsPresented {
            SettingsView(state: state)
        } else {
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
}
