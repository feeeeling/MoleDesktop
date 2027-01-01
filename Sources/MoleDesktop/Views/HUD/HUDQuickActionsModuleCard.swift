import AppKit
import SwiftUI
import MoleDesktopCore

// MARK: - Isolated 1-Second Countdown Leaf Views (Zero Parent Grid Redraws)

private struct HUDKeepScreenAwakeCountdownLeaf: View {
    let keepAwake: KeepAwakeStore
    let isCompact: Bool

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    var body: some View {
        let suppressMotion = reduceMotion || isOffscreenCapture
        let text: String = {
            if !keepAwake.isActive {
                return isCompact ? "" : l10n.tr("右键定时", "Right-click")
            }
            if keepAwake.remainingText.isEmpty {
                return l10n.tr("已开启 · ∞", "On · ∞")
            }
            return keepAwake.remainingText
        }()

        if !text.isEmpty {
            Text(text)
                .font(.system(size: 9.2, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(keepAwake.isActive ? theme.primaryInk : theme.inkTertiary)
                .contentTransition(.numericText())
                .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: text)
                .lineLimit(1)
        }
    }
}

private struct HUDKeepSystemAwakeCountdownLeaf: View {
    let keepAwake: KeepAwakeStore
    let isCompact: Bool

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    var body: some View {
        let suppressMotion = reduceMotion || isOffscreenCapture
        let text: String = {
            if !keepAwake.isSystemAwakeActive {
                return isCompact ? "" : l10n.tr("右键定时", "Right-click")
            }
            if keepAwake.systemAwakeRemainingText.isEmpty {
                return l10n.tr("已开启 · ∞", "On · ∞")
            }
            return keepAwake.systemAwakeRemainingText
        }()

        if !text.isEmpty {
            Text(text)
                .font(.system(size: 9.2, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(keepAwake.isSystemAwakeActive ? theme.primaryInk : theme.inkTertiary)
                .contentTransition(.numericText())
                .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: text)
                .lineLimit(1)
        }
    }
}

// MARK: - HUD Customizable Quick Actions Grid Card

/// Status-Trio-inspired customizable tactile quick action grid supporting 2/3/4 columns,
/// compact/standard/loose tile heights, dual independent Keep-Awake duration context menus
/// with isolated 1s countdown leaf views, Dark Mode light/dark/auto menu, and Clean Keyboard
/// Accessibility permission guidance.
struct HUDQuickActionsModuleCard: View {
    let state: AppState

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Environment(\.hudDismissAction) private var dismissHUD

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var prefs: HUDPreferencesStore { state.hudPreferences }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }

    var body: some View {
        let actions = prefs.visibleQuickActions
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 7),
            count: min(4, max(2, prefs.quickActionColumns))
        )
        let tileHeight = CGFloat(prefs.quickActionTileHeight.pointHeight)

        VStack(alignment: .leading, spacing: 7) {
            if actions.isEmpty {
                PrismCard(padding: 10, cornerRadius: MeridianMetrics.cardRadius) {
                    HStack(spacing: 8) {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.inkTertiary)
                        Text(l10n.tr("快捷操作已全部隐藏", "All quick actions hidden"))
                            .workbenchCaption()
                        Spacer()
                        Button(l10n.tr("配置", "Configure")) {
                            withAnimation(WorkbenchMotion.panelSpring(reduceMotion: suppressMotion)) {
                                state.hudTelemetry.selectDetailPage(.hudSettings)
                            }
                        }
                        .buttonStyle(HUDGlassPillButtonStyle(emphasis: .neutral, horizontalPadding: 8, verticalPadding: 3))
                        .font(.system(size: 10.2, weight: .medium))
                    }
                    .padding(.vertical, 2)
                }
            } else {
                LazyVGrid(columns: columns, spacing: 7) {
                    ForEach(actions) { action in
                        quickActionTile(for: action, height: tileHeight)
                    }
                }
            }

            if state.cleanKeyboardNeedsAccessibilityPrompt {
                accessibilityGuidanceBanner
            }

            if let feedback = state.systemControls.lastActionFeedback {
                quickActionFeedbackBanner(message: feedback.message, isError: feedback.isError)
            }
        }
    }

    @ViewBuilder
    private func quickActionTile(for action: HUDQuickActionID, height: CGFloat) -> some View {
        let isCompact = prefs.quickActionTileHeight == .compact

        switch action {
        case .keepScreenAwake:
            HUDQuickActionTileButton(
                title: action.title(l10n.resolved),
                systemImage: action.systemImage,
                isActive: state.keepAwake.isActive,
                height: height,
                isCompact: isCompact,
                action: {
                    withAnimation(WorkbenchMotion.press(reduceMotion: suppressMotion)) {
                        state.keepAwake.toggle()
                    }
                },
                subtitle: {
                    HUDKeepScreenAwakeCountdownLeaf(keepAwake: state.keepAwake, isCompact: isCompact)
                }
            )
            .contextMenu {
                Text(l10n.tr("屏幕常亮持续时间", "Keep Screen On Duration"))
                Divider()
                ForEach(KeepAwakePreset.allCases) { preset in
                    Button {
                        state.keepAwake.enable(preset: preset)
                    } label: {
                        let isCurrent = state.keepAwake.isActive && state.keepAwake.activePreset == preset
                        Label(
                            preset.localizedTitle(l10n.resolved),
                            systemImage: isCurrent ? "checkmark" : "clock"
                        )
                    }
                }
                if state.keepAwake.isActive {
                    Divider()
                    Button(l10n.tr("立即关闭", "Turn Off"), role: .destructive) {
                        state.keepAwake.disable()
                    }
                }
            }

        case .keepSystemAwake:
            HUDQuickActionTileButton(
                title: action.title(l10n.resolved),
                systemImage: action.systemImage,
                isActive: state.keepAwake.isSystemAwakeActive,
                height: height,
                isCompact: isCompact,
                action: {
                    withAnimation(WorkbenchMotion.press(reduceMotion: suppressMotion)) {
                        state.keepAwake.toggleSystemAwake()
                    }
                },
                subtitle: {
                    HUDKeepSystemAwakeCountdownLeaf(keepAwake: state.keepAwake, isCompact: isCompact)
                }
            )
            .contextMenu {
                Text(l10n.tr("系统唤醒持续时间", "Keep System Awake Duration"))
                Divider()
                ForEach(KeepAwakePreset.allCases) { preset in
                    Button {
                        state.keepAwake.enableSystemAwake(preset: preset)
                    } label: {
                        let isCurrent = state.keepAwake.isSystemAwakeActive && state.keepAwake.systemAwakePreset == preset
                        Label(
                            preset.localizedTitle(l10n.resolved),
                            systemImage: isCurrent ? "checkmark" : "clock"
                        )
                    }
                }
                if state.keepAwake.isSystemAwakeActive {
                    Divider()
                    Button(l10n.tr("立即关闭", "Turn Off"), role: .destructive) {
                        state.keepAwake.disableSystemAwake()
                    }
                }
            }

        case .cleanScreen:
            let isActive = state.activeCleanInputMode == .cleanScreen
            HUDQuickActionTileButton(
                title: action.title(l10n.resolved),
                systemImage: action.systemImage,
                isActive: isActive,
                height: height,
                isCompact: isCompact,
                action: { state.startCleanScreen() },
                subtitle: {
                    if !isCompact {
                        Text(l10n.tr("黑屏锁键", "Dim & Lock"))
                            .font(.system(size: 9.2, weight: .regular))
                            .foregroundStyle(isActive ? theme.primaryInk : theme.inkTertiary)
                            .lineLimit(1)
                    }
                }
            )

        case .cleanKeyboard:
            let isActive: Bool = {
                if case .cleanKeyboard = state.activeCleanInputMode { return true }
                return false
            }()
            HUDQuickActionTileButton(
                title: action.title(l10n.resolved),
                systemImage: action.systemImage,
                isActive: isActive,
                height: height,
                isCompact: isCompact,
                action: { _ = state.startCleanKeyboard() },
                subtitle: {
                    if !isCompact {
                        Text(l10n.tr("长按 Esc 解锁", "Hold Esc"))
                            .font(.system(size: 9.2, weight: .regular))
                            .foregroundStyle(isActive ? theme.primaryInk : theme.inkTertiary)
                            .lineLimit(1)
                    }
                }
            )

        case .darkMode:
            let isDark = state.systemControls.isSystemDarkMode
            let isAuto = state.systemControls.isSystemAppearanceAuto
            HUDQuickActionTileButton(
                title: action.title(l10n.resolved),
                systemImage: isDark ? "moon.stars.fill" : "sun.min.fill",
                isActive: isDark,
                height: height,
                isCompact: isCompact,
                action: {
                    Task { await state.systemControls.toggleDarkMode() }
                },
                subtitle: {
                    if !isCompact {
                        Text(
                            isAuto
                                ? l10n.tr("自动", "Auto")
                                : (isDark ? l10n.tr("深色", "Dark") : l10n.tr("浅色", "Light"))
                        )
                        .font(.system(size: 9.2, weight: .regular))
                        .foregroundStyle(isDark ? theme.primaryInk : theme.inkTertiary)
                        .lineLimit(1)
                    }
                }
            )
            .contextMenu {
                Button {
                    Task { await state.systemControls.setDarkMode(.light) }
                } label: {
                    Label(
                        l10n.tr("浅色外观", "Light"),
                        systemImage: !isDark && !isAuto ? "checkmark" : "sun.max"
                    )
                }
                Button {
                    Task { await state.systemControls.setDarkMode(.dark) }
                } label: {
                    Label(
                        l10n.tr("深色外观", "Dark"),
                        systemImage: isDark && !isAuto ? "checkmark" : "moon.fill"
                    )
                }
                Button {
                    Task { await state.systemControls.setDarkMode(.auto) }
                } label: {
                    Label(
                        l10n.tr("自动切换", "Automatic"),
                        systemImage: isAuto ? "checkmark" : "circle.lefthalf.filled"
                    )
                }
            }

        case .lockScreen:
            HUDQuickActionTileButton(
                title: action.title(l10n.resolved),
                systemImage: action.systemImage,
                isActive: false,
                height: height,
                isCompact: isCompact,
                action: {
                    Task { await state.systemControls.lockScreen() }
                },
                subtitle: { EmptyView() }
            )

        case .screenSaver:
            HUDQuickActionTileButton(
                title: action.title(l10n.resolved),
                systemImage: action.systemImage,
                isActive: false,
                height: height,
                isCompact: isCompact,
                action: {
                    Task { await state.systemControls.startScreenSaver() }
                },
                subtitle: { EmptyView() }
            )

        case .nightShift:
            let enabled = state.systemControls.nightShift.isEnabled
            HUDQuickActionTileButton(
                title: action.title(l10n.resolved),
                systemImage: action.systemImage,
                isActive: enabled,
                height: height,
                isCompact: isCompact,
                action: {
                    Task { await state.systemControls.toggleNightShift() }
                },
                subtitle: {
                    if !isCompact {
                        Text(enabled ? l10n.tr("已开启", "On") : l10n.tr("已关闭", "Off"))
                            .font(.system(size: 9.2, weight: .regular))
                            .foregroundStyle(enabled ? theme.primaryInk : theme.inkTertiary)
                            .lineLimit(1)
                    }
                }
            )

        case .lowPowerMode:
            let enabled = state.systemControls.isLowPowerMode
            HUDQuickActionTileButton(
                title: action.title(l10n.resolved),
                systemImage: action.systemImage,
                isActive: enabled,
                height: height,
                isCompact: isCompact,
                action: {
                    state.systemControls.openBatterySettings()
                    state.systemControls.lastActionFeedback = (
                        l10n.tr("已打开系统电池设置以切换低电量模式。", "Opened Battery Settings to toggle Low Power Mode."),
                        false
                    )
                },
                subtitle: {
                    if !isCompact {
                        Text(enabled ? l10n.tr("已开启", "On") : l10n.tr("系统设置", "Settings"))
                            .font(.system(size: 9.2, weight: .regular))
                            .foregroundStyle(enabled ? theme.primaryInk : theme.inkTertiary)
                            .lineLimit(1)
                    }
                }
            )

        case .openWorkbench:
            HUDQuickActionTileButton(
                title: action.title(l10n.resolved),
                systemImage: action.systemImage,
                isActive: false,
                height: height,
                isCompact: isCompact,
                action: {
                    dismissHUD?()
                    state.openMainWindow()
                    openWindow(id: "main")
                },
                subtitle: { EmptyView() }
            )
        }
    }

    private var accessibilityGuidanceBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "hand.raised.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.warningInk)
                Text(
                    l10n.tr(
                        "清洁键盘需要「辅助功能」权限以安全拦截按键输入，授权后即可一键开启。",
                        "Clean Keyboard needs Accessibility permission to safely lock key input while wiping."
                    )
                )
                .font(.system(size: 10.2, weight: .medium))
                .foregroundStyle(theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 6) {
                Button(l10n.tr("打开辅助功能设置", "Open Accessibility Settings")) {
                    state.systemControls.openAccessibilitySettings()
                }
                .buttonStyle(HUDGlassPillButtonStyle(emphasis: .subtleCaution, horizontalPadding: 8, verticalPadding: 3))
                .font(.system(size: 10, weight: .medium))

                Spacer()

                Button(l10n.tr("知道了", "Dismiss")) {
                    withAnimation(WorkbenchMotion.disclosure(opening: false, reduceMotion: suppressMotion)) {
                        state.cleanKeyboardNeedsAccessibilityPrompt = false
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.2, weight: .medium))
                .foregroundStyle(theme.inkTertiary)
            }
        }
        .padding(9)
        .background(glass.cardFill, in: RoundedRectangle(cornerRadius: MeridianMetrics.blockRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: MeridianMetrics.blockRadius, style: .continuous)
                .strokeBorder(theme.warningInk.opacity(theme.isDark ? 0.26 : 0.22), lineWidth: 0.65)
        )
        .transition(.opacity)
    }

    private func quickActionFeedbackBanner(message: String, isError: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(isError ? theme.dangerInk : theme.primaryInk)
            Text(message)
                .font(.system(size: 10.2, weight: .medium))
                .foregroundStyle(isError ? theme.dangerInk : theme.inkSecondary)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button {
                withAnimation(WorkbenchMotion.hover(entering: false, reduceMotion: suppressMotion)) {
                    state.systemControls.lastActionFeedback = nil
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(theme.inkTertiary)
                    .padding(3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.close(l10n.resolved))
        }
        .padding(.horizontal, 8.5)
        .padding(.vertical, 6)
        .background(
            (isError ? theme.dangerSoft : glass.wellFill),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .transition(.opacity)
    }
}

// MARK: - Tactile Quick Action Grid Tile

private struct HUDQuickActionTileButton<Subtitle: View>: View {
    let title: String
    let systemImage: String
    let isActive: Bool
    let height: CGFloat
    let isCompact: Bool
    let action: () -> Void
    @ViewBuilder let subtitle: () -> Subtitle

    @Environment(\.meridianTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var isHovered = false

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }

    var body: some View {
        Button(action: action) {
            VStack(spacing: isCompact ? 3 : 3.5) {
                Image(systemName: systemImage)
                    .font(.system(size: isCompact ? 12.5 : 13.5, weight: .medium))
                    .foregroundStyle(isActive ? theme.primaryInk : (isHovered ? theme.inkPrimary : theme.inkPrimary.opacity(0.84)))

                Text(title)
                    .font(.system(size: isCompact ? 10 : 10.5, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(theme.inkPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                if !isCompact {
                    subtitle()
                }
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .frame(height: height)
        }
        .buttonStyle(HUDQuickTileStyle(isActive: isActive, isHovered: $isHovered, suppressMotion: suppressMotion))
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

private struct HUDQuickTileStyle: ButtonStyle {
    let isActive: Bool
    @Binding var isHovered: Bool
    let suppressMotion: Bool

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let pressed = configuration.isPressed
        let glass = HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)

        configuration.label
            .background {
                ZStack {
                    shape.fill(
                        isActive
                            ? theme.primaryFill.opacity(theme.isDark ? 0.20 : 0.13)
                            : glass.cardFill
                    )
                    if pressed {
                        shape.fill(Color.black.opacity(theme.isDark ? 0.12 : 0.06))
                    } else if isHovered {
                        shape.fill(theme.hoverFill)
                    }
                }
            }
            .overlay {
                if isActive {
                    shape.strokeBorder(
                        theme.primaryFill.opacity(isHovered ? 0.52 : 0.36),
                        lineWidth: contrast == .increased ? 1.0 : 0.75
                    )
                } else if hudUsesLiquidGlass && contrast != .increased {
                    shape.strokeBorder(glass.cardBorderGradient, lineWidth: 0.5)
                } else {
                    shape.strokeBorder(
                        contrast == .increased ? theme.controlBorder : (isHovered ? theme.controlBorder.opacity(0.45) : theme.cardOpticalStroke),
                        lineWidth: contrast == .increased ? 1.0 : 0.65
                    )
                }
            }
            .contentShape(shape)
            .scaleEffect(pressed && !suppressMotion ? 0.965 : 1.0)
            .animation(WorkbenchMotion.press(reduceMotion: suppressMotion), value: pressed)
            .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: suppressMotion), value: isHovered)
            .animation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion), value: isActive)
            .onHover { isHovered = $0 }
            .onDisappear { isHovered = false }
    }
}
