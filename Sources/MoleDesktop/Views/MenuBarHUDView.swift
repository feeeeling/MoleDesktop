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

/// 320pt Meridian × Prism Menu Bar HUD popover synced live with ThemeStore & LocalizationStore.
struct MenuBarHUDView: View {
    let state: AppState

    var body: some View {
        MenuBarHUDBody(state: state)
            .meridianRootTheme(themeStore: state.theme, l10n: state.l10n)
    }
}

private struct MenuBarHUDBody: View {
    let state: AppState

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    @Namespace private var keepAwakeNamespace
    @State private var hoveredKeepAwakePreset: KeepAwakePreset?
    @State private var isKeepAwakeHeaderHovered = false
    @State private var isQuickCleanHovered = false
    @State private var isCleanScreenHovered = false

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var snap: SystemStatusSnapshot { state.telemetry.snapshot }
    private var keepAwake: KeepAwakeStore { state.keepAwake }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerBar
            triadMetricsSection
            quickJumpCleanBar
            keepScreenOnSection
            cleanScreenRow
            HairlineDivider()
            bottomActionBar
        }
        .padding(14)
        .frame(width: 320)
        .background(theme.page)
    }

    private var headerBar: some View {
        let tone: WorkbenchStatusTone = snap.healthScore >= 80 ? .healthy : (snap.healthScore >= 65 ? .caution : .danger)
        let statusWord = snap.healthScore >= 80
            ? l10n.tr("运行良好", "Healthy")
            : (snap.healthScore >= 65 ? l10n.tr("建议清理", "Attention") : l10n.tr("空间紧张", "Low"))

        return HStack(spacing: 10) {
            HealthMeridianGauge(score: snap.healthScore, size: 46, strokeWidth: 4.5)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Mole")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(theme.inkPrimary)
                    SemanticStatusPill(statusWord, systemImage: "checkmark.circle.fill", tone: tone)
                }
                Text(
                    snap.hardware.cpuModel.isEmpty
                        ? snap.host
                        : L10n.cpuModel(snap.hardware.cpuModel, l10n.resolved)
                )
                    .font(.system(size: 10.2, weight: .medium))
                    .foregroundStyle(theme.inkTertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
    }

    private var triadMetricsSection: some View {
        PrismCard(padding: 11, cornerRadius: 12) {
            VStack(spacing: 8) {
                triadRuler(
                    title: l10n.tr("处理器 CPU", "CPU"),
                    readout: String(format: "%.1f%%", snap.cpu.usage),
                    used: Int64(min(1000, max(0, snap.cpu.usage * 10))),
                    total: 1000,
                    tint: snap.cpu.usage >= 85 ? theme.warningFill : theme.primaryFill
                )
                triadRuler(
                    title: l10n.tr("统一内存", "Memory"),
                    readout: "\(ByteFormatting.format(snap.memory.used)) / \(ByteFormatting.format(snap.memory.total))",
                    used: snap.memory.used,
                    total: max(1, snap.memory.total),
                    tint: snap.memory.usedPercent >= 85 ? theme.warningFill : theme.series2
                )
                if let disk = snap.primaryDisk {
                    triadRuler(
                        title: l10n.tr("磁盘可用 \(ByteFormatting.format(disk.free))", "Disk · \(ByteFormatting.format(disk.free)) free"),
                        readout: String(format: "%.0f%%", disk.usedPercent),
                        used: disk.used,
                        total: max(1, disk.total),
                        tint: disk.usedPercent >= 88 ? theme.warningFill : theme.inkSecondary.opacity(0.65)
                    )
                }
            }
        }
    }

    private func triadRuler(title: String, readout: String, used: Int64, total: Int64, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(title)
                    .workbenchCaption(weight: .medium, tint: theme.inkSecondary)
                    .contentTransition(.numericText())
                    .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: title)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(readout)
                    .workbenchCaption(weight: .semibold, tint: theme.inkPrimary)
                    .contentTransition(.numericText())
                    .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: readout)
                    .fixedSize()
            }
            .frame(height: 15)
            SegmentedCapacityBar(
                totalBytes: total,
                segments: [CapacitySegment(id: title, label: title, bytes: used, tint: tint)],
                height: 5.5
            )
        }
    }

    private var quickJumpCleanBar: some View {
        let reclaimable = state.storage.cleanResult?.potentialSpaceBytes ?? 0
        return Button {
            state.navigation.apply(route: .storage(.caches))
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "main")
            if state.storage.cleanResult == nil { state.storage.scanCleanDryRun() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.primaryInk)
                Text(
                    reclaimable > 0
                        ? l10n.tr("快速清理 · 可回收 \(ByteFormatting.format(reclaimable))", "Quick Clean · \(ByteFormatting.format(reclaimable)) cleanable")
                        : l10n.tr("快速扫描 · 预检可清理缓存", "Quick Scan · Preview Caches")
                )
                .font(.system(size: 11.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(theme.inkPrimary)
                .contentTransition(.numericText())
                .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: reclaimable)
                .lineLimit(1)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(theme.primaryInk)
                    .offset(
                        x: isQuickCleanHovered && !suppressMotion ? 2 : 0,
                        y: isQuickCleanHovered && !suppressMotion ? -1.5 : 0
                    )
                    .animation(WorkbenchMotion.hover(entering: isQuickCleanHovered, reduceMotion: suppressMotion), value: isQuickCleanHovered)
            }
        }
        .buttonStyle(HUDQuickCleanButtonStyle(isHovered: $isQuickCleanHovered))
    }

    private var keepScreenOnSection: some View {
        let trackShape = Capsule(style: .continuous)

        return PrismCard(padding: 11, cornerRadius: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
                        keepAwake.toggle()
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: keepAwake.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(
                                keepAwake.isActive
                                    ? theme.warningInk
                                    : (isKeepAwakeHeaderHovered ? theme.inkPrimary : theme.inkSecondary)
                            )
                        Text(l10n.tr("屏幕常亮", "Keep Screen On"))
                            .workbenchBody(weight: .semibold)
                        Spacer()
                        KeepAwakeCountdownLeaf(keepAwake: keepAwake)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { entering in
                    withAnimation(WorkbenchMotion.hover(entering: entering, reduceMotion: suppressMotion)) {
                        isKeepAwakeHeaderHovered = entering
                    }
                }

                HStack(spacing: 3) {
                    ForEach(KeepAwakePreset.allCases) { preset in
                        let selected = keepAwake.isActive && keepAwake.activePreset == preset
                        let hovered = hoveredKeepAwakePreset == preset
                        let pill = Capsule(style: .continuous)
                        let labelText = presetLabel(preset)

                        Button {
                            withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
                                if selected {
                                    keepAwake.disable()
                                } else {
                                    keepAwake.enable(preset: preset)
                                }
                            }
                        } label: {
                            ZStack {
                                if selected {
                                    pill
                                        .fill(theme.primaryFill)
                                        .matchedGeometryEffect(id: "hudKeepAwakePreset", in: keepAwakeNamespace)
                                } else if hovered {
                                    pill
                                        .fill(theme.hoverFill)
                                }

                                ZStack {
                                    Text(labelText)
                                        .font(.system(size: 10.8, weight: .semibold))
                                        .monospacedDigit()
                                        .lineLimit(1)
                                        .hidden()
                                        .accessibilityHidden(true)
                                    Text(labelText)
                                        .font(.system(size: 10.8, weight: selected ? .semibold : .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(
                                            selected
                                                ? theme.onPrimaryFill
                                                : (hovered ? theme.inkPrimary : theme.inkSecondary)
                                        )
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4.5)
                            }
                            .contentShape(pill)
                        }
                        .buttonStyle(HUDCapsuleSegmentButtonStyle())
                        .onHover { entering in
                            withAnimation(WorkbenchMotion.hover(entering: entering, reduceMotion: suppressMotion)) {
                                if entering {
                                    hoveredKeepAwakePreset = preset
                                } else if hoveredKeepAwakePreset == preset {
                                    hoveredKeepAwakePreset = nil
                                }
                            }
                        }
                    }
                }
                .padding(3)
                .background(theme.block, in: trackShape)
                .overlay(trackShape.strokeBorder(theme.cardOpticalStroke, lineWidth: 0.75))
                .animation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion), value: keepAwake.activePreset)
                .animation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion), value: keepAwake.isActive)

                if let error = keepAwake.lastError {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(theme.dangerInk)
                        Text(error)
                            .workbenchCaption(tint: theme.dangerInk)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Button(L10n.retry(l10n.resolved)) { keepAwake.retryLastRequestedPreset() }
                            .buttonStyle(PrismSoftPillButtonStyle(tone: .danger, horizontalPadding: 7, verticalPadding: 2.5))
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .padding(7)
                    .background(theme.dangerSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            }
        }
    }

    private func presetLabel(_ preset: KeepAwakePreset) -> String {
        switch preset {
        case .indefinite: return l10n.tr("不限时", "∞")
        case .minutes30: return l10n.tr("30 分钟", "30m")
        case .hour1: return l10n.tr("1 小时", "1h")
        case .hour2: return l10n.tr("2 小时", "2h")
        }
    }

    private var cleanScreenRow: some View {
        Button { state.startCleanScreen() } label: {
            HStack(spacing: 9) {
                PrismGlyphBadge("sparkles.rectangle.stack", tone: .settings, size: 26, iconSize: 12)
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(l10n.tr("清洁屏幕模式", "Clean Screen"))
                        .font(.system(size: 11.8, weight: .semibold))
                        .foregroundStyle(theme.inkPrimary)
                        .lineLimit(1)
                    Text(l10n.tr("黑屏并锁定键盘，长按 Esc 1.5 秒解锁", "Dim displays & lock keys (Hold Esc 1.5s)"))
                        .workbenchCaption()
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isCleanScreenHovered ? theme.inkPrimary : theme.inkTertiary)
                    .offset(x: isCleanScreenHovered && !suppressMotion ? 2.5 : 0)
                    .animation(WorkbenchMotion.hover(entering: isCleanScreenHovered, reduceMotion: suppressMotion), value: isCleanScreenHovered)
            }
        }
        .buttonStyle(HUDCleanScreenCardButtonStyle(isHovered: $isCleanScreenHovered))
    }

    private var bottomActionBar: some View {
        VStack(spacing: 8) {
            Button {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            } label: {
                Text(l10n.tr("打开主工作台", "Open MoleDesktop"))
                    .font(.system(size: 12.2, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(
                PrismPrimaryButtonStyle(
                    tone: .safeTrash,
                    cornerRadius: 9,
                    horizontalPadding: 12,
                    height: 32
                )
            )

            HStack {
                Button {
                    state.openSettings()
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                } label: {
                    HStack(spacing: 5) {
                        Text(L10n.settingsEllipsis(l10n.resolved))
                            .workbenchCaption(weight: .medium, tint: theme.inkSecondary)
                        KeycapHint("⌘,")
                    }
                }
                .buttonStyle(HUDFooterActionButtonStyle(isDestructive: false))

                Spacer()

                Button { NSApplication.shared.terminate(nil) } label: {
                    HStack(spacing: 5) {
                        Text(l10n.tr("退出 Mole", "Quit Mole"))
                            .workbenchCaption(weight: .medium, tint: theme.dangerInk)
                        KeycapHint("⌘Q")
                    }
                }
                .buttonStyle(HUDFooterActionButtonStyle(isDestructive: true))
            }
        }
    }
}

// MARK: - HUD Tactile Button Styles

private struct HUDQuickCleanButtonStyle: ButtonStyle {
    @Binding var isHovered: Bool

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, isHovered: $isHovered)
    }

    private struct BodyView: View {
        let configuration: Configuration
        @Binding var isHovered: Bool

        @Environment(\.meridianTheme) private var theme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

        var body: some View {
            let suppressMotion = reduceMotion || isOffscreenCapture
            let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
            let pressed = configuration.isPressed

            configuration.label
                .padding(.horizontal, 11)
                .padding(.vertical, 8.5)
                .background {
                    ZStack {
                        shape.fill(theme.primarySoft)
                        if pressed {
                            shape.fill(theme.primaryFill.opacity(theme.isDark ? 0.18 : 0.13))
                        } else if isHovered {
                            shape.fill(theme.primaryFill.opacity(theme.isDark ? 0.11 : 0.075))
                        }
                    }
                }
                .overlay(
                    shape.strokeBorder(
                        isHovered ? theme.primaryFill.opacity(0.32) : theme.primaryFill.opacity(0.12),
                        lineWidth: 0.75
                    )
                )
                .contentShape(shape)
                .scaleEffect(pressed && !suppressMotion ? 0.98 : 1.0)
                .animation(WorkbenchMotion.press(reduceMotion: suppressMotion), value: pressed)
                .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: suppressMotion), value: isHovered)
                .onHover { entering in
                    isHovered = entering
                }
        }
    }
}

private struct HUDCapsuleSegmentButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration)
    }

    private struct BodyView: View {
        let configuration: Configuration

        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

        var body: some View {
            let suppressMotion = reduceMotion || isOffscreenCapture
            configuration.label
                .scaleEffect(configuration.isPressed && !suppressMotion ? 0.97 : 1.0)
                .animation(WorkbenchMotion.press(reduceMotion: suppressMotion), value: configuration.isPressed)
        }
    }
}

private struct HUDCleanScreenCardButtonStyle: ButtonStyle {
    @Binding var isHovered: Bool

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, isHovered: $isHovered)
    }

    private struct BodyView: View {
        let configuration: Configuration
        @Binding var isHovered: Bool

        @Environment(\.meridianTheme) private var theme
        @Environment(\.meridianSurfaceLevel) private var parentLevel
        @Environment(\.displayScale) private var displayScale
        @Environment(\.colorSchemeContrast) private var contrast
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

        var body: some View {
            let suppressMotion = reduceMotion || isOffscreenCapture
            let resolvedLevel = parentLevel.next
            let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
            let pressed = configuration.isPressed
            let onePx = 1.0 / max(displayScale, 1.0)
            let idleStroke = contrast == .increased ? theme.controlBorder : theme.cardOpticalStroke
            let hoverStroke = contrast == .increased
                ? theme.primaryFill.opacity(0.72)
                : (theme.isDark ? Color.white.opacity(0.20) : theme.controlBorder.opacity(0.62))

            configuration.label
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    ZStack {
                        shape.fill(theme.surfaceColor(for: resolvedLevel))
                        if pressed {
                            shape.fill(theme.inkPrimary.opacity(theme.isDark ? 0.09 : 0.06))
                        } else if isHovered {
                            shape.fill(theme.hoverFill.opacity(0.72))
                        }
                    }
                }
                .overlay(
                    shape.strokeBorder(
                        isHovered ? hoverStroke : idleStroke,
                        lineWidth: contrast == .increased ? 1.0 : max(0.75, onePx)
                    )
                )
                .contentShape(shape)
                .scaleEffect(pressed && !suppressMotion ? 0.985 : 1.0)
                .animation(WorkbenchMotion.press(reduceMotion: suppressMotion), value: pressed)
                .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: suppressMotion), value: isHovered)
                .onHover { entering in
                    isHovered = entering
                }
                .environment(\.meridianSurfaceLevel, resolvedLevel)
        }
    }
}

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
