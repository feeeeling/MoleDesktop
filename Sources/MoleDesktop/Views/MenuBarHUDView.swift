import SwiftUI
import AppKit
import MoleDesktopCore

/// Isolated 1-second countdown leaf view for Keep Screen On inside Menu Bar HUD.
/// Prevents 1Hz timer ticks from redrawing the parent HUD popover.
struct KeepAwakeCountdownLeaf: View {
    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    let keepAwake: KeepAwakeStore

    var body: some View {
        let suppressMotion = reduceMotion || isOffscreenCapture
        let label: String = {
            if !keepAwake.isActive {
                return l10n.tr("已关闭", "Off")
            }
            if keepAwake.remainingText.isEmpty {
                return l10n.tr("不限时 · ∞", "On · ∞")
            }
            return l10n.tr("剩余 \(keepAwake.remainingText)", "\(keepAwake.remainingText) left")
        }()

        Text(label)
            .font(.system(size: 10.8, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(keepAwake.isActive ? theme.warningInk : theme.inkTertiary)
            .contentTransition(.numericText())
            .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: label)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 2.5)
            .frame(minWidth: 76, alignment: .center)
            .background(keepAwake.isActive ? theme.warningSoft : theme.inset, in: Capsule(style: .continuous))
            .animation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion), value: keepAwake.isActive)
            .accessibilityLabel(label)
    }
}

/// Pure SwiftUI root entry point for the v1.2.0 All-in-One Floating Control Center.
/// Compatible with both live AppKit `HUDPopoverPanelController` hosting and offscreen 2× capture rendering.
struct MenuBarHUDView: View {
    let state: AppState
    let previewDetailPage: HUDDetailPage?
    private let presentation: HUDPanelPresentationState?
    private let lifecycleManagedExternally: Bool

    init(
        state: AppState,
        previewDetailPage: HUDDetailPage? = nil
    ) {
        self.state = state
        self.previewDetailPage = previewDetailPage
        self.presentation = nil
        self.lifecycleManagedExternally = false
    }

    init(
        state: AppState,
        previewDetailPage: HUDDetailPage? = nil,
        presentation: HUDPanelPresentationState?,
        lifecycleManagedExternally: Bool
    ) {
        self.state = state
        self.previewDetailPage = previewDetailPage
        self.presentation = presentation
        self.lifecycleManagedExternally = lifecycleManagedExternally
    }

    var body: some View {
        MenuBarHUDShell(
            state: state,
            previewDetailPage: previewDetailPage,
            presentation: presentation,
            lifecycleManagedExternally: lifecycleManagedExternally
        )
        .meridianRootTheme(themeStore: state.theme, l10n: state.l10n)
    }
}

// MARK: - Floating Control Center Shell

private struct MenuBarHUDShell: View {
    let state: AppState
    let previewDetailPage: HUDDetailPage?
    let presentation: HUDPanelPresentationState?
    let lifecycleManagedExternally: Bool

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Environment(\.hudPanelSideBySideEdge) private var sideBySideEdge
    @Environment(\.hudCanFitSideBySide) private var canFitSideBySide
    @Environment(\.hudMaxPanelHeight) private var maxPanelHeight
    @Environment(\.hudDismissAction) private var dismissHUD

    @State private var localPresented = true
    @State private var isManualRefreshing = false
    @State private var refreshSpinTurns: Double = 0

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var prefs: HUDPreferencesStore { state.hudPreferences }
    private var snap: SystemStatusSnapshot { state.telemetry.snapshot }

    private var effectiveDetailPage: HUDDetailPage? {
        if let previewDetailPage {
            return previewDetailPage
        }
        if lifecycleManagedExternally, let presentation {
            return presentation.presentedDetailPage
        }
        return state.hudTelemetry.activeDetailPage
    }

    private var shouldUseSideBySide: Bool {
        guard effectiveDetailPage != nil else { return false }
        guard prefs.sideBySideDetailsEnabled else { return false }
        return isOffscreenCapture || canFitSideBySide
    }

    private var detailRevealOpacity: Double {
        if suppressMotion || !lifecycleManagedExternally {
            return 1.0
        }
        return (presentation?.isDetailRevealed ?? true) ? 1.0 : 0.0
    }

    private var effectivePresented: Bool {
        if suppressMotion { return true }
        return presentation?.isPresented ?? localPresented
    }

    private var resolvedMaxHeight: CGFloat {
        if isOffscreenCapture {
            return max(HUDLayoutMetrics.minPanelHeight, maxPanelHeight)
        }
        return min(HUDLayoutMetrics.maxPanelHeightCap, max(HUDLayoutMetrics.minPanelHeight, maxPanelHeight))
    }

    private var usesLiquidGlassSurface: Bool {
        prefs.materialStyle == .liquidGlass && !reduceTransparency
    }

    private var glassPalette: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: usesLiquidGlassSurface)
    }

    var body: some View {
        let totalWidth: CGFloat = shouldUseSideBySide
            ? HUDLayoutMetrics.sideBySideTotalWidth
            : HUDLayoutMetrics.primaryColumnWidth
        let panelRadius = HUDLayoutMetrics.panelCornerRadius(for: prefs.materialStyle)
        let shellAlignment: Alignment = (shouldUseSideBySide && sideBySideEdge == .leading)
            ? .topTrailing
            : .topLeading

        HStack(alignment: .top, spacing: 0) {
            if let page = effectiveDetailPage, shouldUseSideBySide, sideBySideEdge == .leading {
                sideBySideDetailSlot(for: page, edge: .leading)
                HairlineDivider(.vertical)
                    .opacity(detailRevealOpacity)
            }

            primaryColumn
                .layoutPriority(1)

            if let page = effectiveDetailPage, shouldUseSideBySide, sideBySideEdge == .trailing {
                HairlineDivider(.vertical)
                    .opacity(detailRevealOpacity)
                sideBySideDetailSlot(for: page, edge: .trailing)
            }
        }
        .frame(
            width: lifecycleManagedExternally ? nil : totalWidth,
            alignment: shellAlignment
        )
        .frame(
            maxWidth: lifecycleManagedExternally ? .infinity : nil,
            maxHeight: resolvedMaxHeight,
            alignment: shellAlignment
        )
        .environment(\.hudPanelMaterialStyle, prefs.materialStyle)
        .environment(\.hudUsesLiquidGlassSurface, usesLiquidGlassSurface)
        .hudPanelTypography(bold: prefs.boldPanelText)
        .hudContainerSurface(
            material: prefs.materialStyle,
            cornerRadius: panelRadius
        )
        .hudOpenPresentation(
            style: prefs.openAnimationStyle,
            isPresented: effectivePresented
        )
        .animation(
            lifecycleManagedExternally ? nil : WorkbenchMotion.inspectorToggle(reduceMotion: suppressMotion),
            value: effectiveDetailPage
        )
        .animation(
            lifecycleManagedExternally ? nil : WorkbenchMotion.inspectorToggle(reduceMotion: suppressMotion),
            value: shouldUseSideBySide
        )
        .onAppear {
            guard !isOffscreenCapture else { return }
            if !lifecycleManagedExternally {
                if !suppressMotion && prefs.openAnimationStyle != .none {
                    localPresented = false
                    Task { @MainActor in
                        localPresented = true
                    }
                }
                state.hudTelemetry.registerForegroundConsumer("menubar-hud")
                Task { @MainActor in
                    await state.systemControls.refreshAll()
                }
                Task { @MainActor in
                    await state.thermalFan.refreshNow()
                }
            }
        }
        .onDisappear {
            guard !isOffscreenCapture, !lifecycleManagedExternally else { return }
            state.hudTelemetry.unregisterForegroundConsumer("menubar-hud")
        }
    }

    // MARK: - Primary 372pt Column (Pinned Header + Scrollable Modules / Inline Drawer + Pinned Footer)

    private var primaryColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let page = effectiveDetailPage, !shouldUseSideBySide {
                detailPane(for: page, mode: .inlineDrawer)
                    .frame(maxHeight: .infinity, alignment: .top)
            } else {
                topStatusHeader
                HairlineDivider()
                moduleScrollBody
            }

            HairlineDivider()
            bottomActionBar
        }
        .frame(width: HUDLayoutMetrics.primaryColumnWidth, alignment: .topLeading)
    }

    // MARK: - Pinned Top Status Header

    private var topStatusHeader: some View {
        let dotColor: Color = snap.healthScore >= 80
            ? theme.successFill.opacity(0.82)
            : (snap.healthScore >= 65 ? theme.warningFill : theme.dangerFill)
        let statusTextColor: Color = snap.healthScore >= 80
            ? glassPalette.bareGlassSecondaryInk
            : (snap.healthScore >= 65 ? theme.warningInk : theme.dangerInk)
        let statusWord = snap.healthScore >= 80
            ? l10n.tr("运行良好", "Healthy")
            : (snap.healthScore >= 65 ? l10n.tr("建议清理", "Attention") : l10n.tr("空间紧张", "Low"))
        let isSettingsOpen = effectiveDetailPage == .hudSettings

        return HStack(spacing: 10) {
            HealthMeridianGauge(score: snap.healthScore, size: 36, strokeWidth: 3.3)

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 7) {
                    Text("Mole")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(theme.inkPrimary)

                    HUDQuietStatusLabel(
                        text: statusWord,
                        dotColor: dotColor,
                        textColor: statusTextColor,
                        fontSize: 10.4
                    )

                    if state.keepAwake.isAnyAwakeActive {
                        Image(systemName: state.keepAwake.isActive ? "sun.max.fill" : "cup.and.saucer.fill")
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundStyle(theme.warningInk)
                            .help(
                                state.keepAwake.isActive
                                    ? l10n.tr("屏幕常亮已开启", "Keep Screen On Active")
                                    : l10n.tr("系统唤醒已开启", "Keep System Awake Active")
                            )
                    }
                }

                Text(hardwarePowerSubtitle)
                    .font(.system(size: 10.4, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(glassPalette.bareGlassSecondaryInk)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            HStack(spacing: 5) {
                Button {
                    state.hudTelemetry.toggleDetailPage(.hudSettings)
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11.2, weight: .medium))
                }
                .buttonStyle(PrismIconButtonStyle(size: 26, cornerRadius: 7.5, isActive: isSettingsOpen))
                .help(l10n.tr("面板外观与模块配置", "HUD Appearance & Modules"))
                .accessibilityLabel(l10n.tr("面板外观与模块配置", "HUD Appearance & Modules"))

                Button {
                    triggerManualRefresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                        .rotationEffect(.degrees(suppressMotion ? 0 : refreshSpinTurns * 360))
                        .animation(
                            suppressMotion ? nil : .easeInOut(duration: 0.55),
                            value: refreshSpinTurns
                        )
                }
                .buttonStyle(PrismIconButtonStyle(size: 26, cornerRadius: 7.5, isActive: isManualRefreshing))
                .disabled(isManualRefreshing)
                .help(l10n.tr("立即刷新全部传感器与控制项", "Refresh All Sensors Now"))
                .accessibilityLabel(L10n.refresh(l10n.resolved))
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
    }

    private var hardwarePowerSubtitle: String {
        let modelText: String = {
            if snap.hardware.cpuModel.isEmpty {
                return snap.host.isEmpty ? "Mac" : snap.host
            }
            let localized = L10n.cpuModel(snap.hardware.cpuModel, l10n.resolved)
            if let parenIdx = localized.firstIndex(of: "("), localized.count > 22 {
                let compact = localized[..<parenIdx].trimmingCharacters(in: .whitespacesAndNewlines)
                if !compact.isEmpty { return compact }
            }
            return localized
        }()
        let watts = state.thermalFan.snapshot.systemPowerWatts ?? state.systemControls.power.systemPowerInWatts
        if let watts, watts > 0.1 {
            return String(format: "%@ · %.1fW", modelText, watts)
        }
        return modelText
    }

    // MARK: - Dynamic Module Stack (ScrollView)

    private var moduleScrollBody: some View {
        let visible = prefs.visibleModules

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                if visible.isEmpty {
                    emptyModulesPlaceholder
                } else {
                    ForEach(visible, id: \.self) { moduleID in
                        moduleCardView(for: moduleID)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func moduleCardView(for moduleID: HUDModuleID) -> some View {
        switch moduleID {
        case .hardwareMetrics:
            HUDHardwareMetricsModuleCard(state: state)
        case .thermalAndFan:
            HUDThermalAndFanModuleCard(state: state)
        case .moleQuickClean:
            HUDMoleQuickCleanModuleCard(state: state)
        case .quickActions:
            HUDQuickActionsModuleCard(state: state)
        case .audioControl:
            HUDAudioModuleCard(state: state)
        case .networkAndBluetooth:
            HUDNetworkBluetoothModuleCard(state: state)
        case .powerAndBattery:
            HUDPowerBatteryModuleCard(state: state)
        }
    }

    private var emptyModulesPlaceholder: some View {
        PrismCard(padding: 14, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(spacing: 8) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(theme.inkTertiary)
                Text(l10n.tr("当前未启用任何控制模块", "No HUD modules enabled"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.inkPrimary)
                Text(l10n.tr("点击下方按钮自定义悬浮控制中心卡片与排序。", "Customize which telemetry and control cards appear here."))
                    .workbenchCaption(tint: theme.inkSecondary)
                    .multilineTextAlignment(.center)
                Button {
                    state.hudTelemetry.selectDetailPage(.hudSettings)
                } label: {
                    Text(l10n.tr("配置面板模块", "Configure Modules"))
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(PrismSoftPillButtonStyle(tone: .primary, horizontalPadding: 11, verticalPadding: 5))
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Secondary Detail Host

    /// Clipped side-by-side container whose inner `HUDDetailHostView` stays at its fixed 344pt layout
    /// while smoothly unveiling as the host `NSPanel` animates from 372pt <-> 717pt (zero reflow/jump).
    @ViewBuilder
    private func sideBySideDetailSlot(for page: HUDDetailPage, edge: HUDDetailPlacementEdge) -> some View {
        let content = HUDDetailHostView(
            state: state,
            page: page,
            mode: .sideBySide,
            onClose: {
                state.hudTelemetry.selectDetailPage(nil)
            }
        )
        .opacity(detailRevealOpacity)

        if lifecycleManagedExternally {
            content
                .frame(
                    minWidth: 0,
                    maxWidth: HUDLayoutMetrics.detailColumnWidth,
                    alignment: edge == .leading ? .trailing : .leading
                )
                .clipped()
        } else {
            content
        }
    }

    private func detailPane(for page: HUDDetailPage, mode: HUDDetailPresentationMode) -> some View {
        HUDDetailHostView(
            state: state,
            page: page,
            mode: mode,
            onClose: {
                state.hudTelemetry.selectDetailPage(nil)
            }
        )
        .transition(suppressMotion ? .identity : .opacity)
    }

    // MARK: - Pinned Bottom Action Bar

    private var bottomActionBar: some View {
        VStack(spacing: 6.5) {
            Button {
                openWorkbench()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "macwindow")
                        .font(.system(size: 11.2, weight: .medium))
                        .foregroundStyle(theme.inkSecondary)
                    Text(l10n.tr("打开主工作台", "Open MoleDesktop"))
                        .font(.system(size: 11.8, weight: .medium))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(
                HUDGlassActionButtonStyle(
                    emphasis: .neutral,
                    cornerRadius: 9,
                    horizontalPadding: 12,
                    height: 30
                )
            )

            HStack(spacing: 8) {
                Button {
                    openWorkbenchSettings()
                } label: {
                    HStack(spacing: 5) {
                        Text(l10n.tr("偏好设置", "Preferences"))
                            .workbenchCaption(
                                weight: .medium,
                                tint: glassPalette.bareGlassSecondaryInk
                            )
                        KeycapHint("⌘,")
                    }
                }
                .buttonStyle(HUDFooterActionButtonStyle(isDestructive: false))

                Spacer(minLength: 4)

                Button {
                    dismissHUD?()
                    NSApplication.shared.terminate(nil)
                } label: {
                    HStack(spacing: 5) {
                        Text(l10n.tr("退出 Mole", "Quit Mole"))
                            .font(.system(size: 11, weight: .medium))
                        KeycapHint("⌘Q")
                    }
                }
                .buttonStyle(HUDFooterActionButtonStyle(isDestructive: true))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    // MARK: - Actions

    private func openWorkbench() {
        dismissHUD?()
        if state.navigation.openMainWindowHandler != nil {
            state.openMainWindow()
        } else {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "main")
        }
    }

    private func openWorkbenchSettings() {
        dismissHUD?()
        state.openSettings()
        if state.navigation.openMainWindowHandler == nil {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "main")
        }
    }

    private func triggerManualRefresh() {
        guard !isManualRefreshing else { return }
        isManualRefreshing = true
        if !suppressMotion {
            refreshSpinTurns += 1
        }
        Task { @MainActor in
            async let tick: Void = state.hudTelemetry.sampleTick()
            async let controls: Void = state.systemControls.refreshAll()
            async let thermal: Void = state.thermalFan.refreshNow()
            async let status: Void = state.telemetry.refreshNow()
            _ = await (tick, controls, thermal, status)
            isManualRefreshing = false
        }
    }
}

// MARK: - Footer Tactile Button Style

private struct HUDFooterActionButtonStyle: ButtonStyle {
    let isDestructive: Bool

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, isDestructive: isDestructive)
    }

    private struct BodyView: View {
        let configuration: Configuration
        let isDestructive: Bool

        @Environment(\.meridianTheme) private var theme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
        @State private var isHovered = false

        var body: some View {
            let suppressMotion = reduceMotion || isOffscreenCapture
            let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
            let pressed = configuration.isPressed

            configuration.label
                .foregroundStyle(isDestructive && (isHovered || pressed) ? theme.dangerInk : theme.inkSecondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 3.5)
                .background {
                    if pressed {
                        shape.fill(
                            isDestructive
                                ? theme.dangerSoft
                                : theme.inkPrimary.opacity(theme.isDark ? 0.11 : 0.075)
                        )
                    } else if isHovered {
                        shape.fill(
                            isDestructive
                                ? theme.dangerSoft.opacity(0.72)
                                : theme.hoverFill
                        )
                    }
                }
                .contentShape(shape)
                .scaleEffect(pressed && !suppressMotion ? 0.97 : 1.0)
                .animation(WorkbenchMotion.press(reduceMotion: suppressMotion), value: pressed)
                .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: suppressMotion), value: isHovered)
                .onHover { entering in
                    isHovered = entering
                }
        }
    }
}
