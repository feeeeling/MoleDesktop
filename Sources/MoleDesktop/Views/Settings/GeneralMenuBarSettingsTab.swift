import SwiftUI
import MoleDesktopCore

/// Settings Sections 1 (`通用与语言 / General & Language`) and 3 (`菜单栏 / Menu Bar`) (Spec §4.3).
struct GeneralMenuBarSettingsTab: View {
    enum SectionMode { case general, menuBar }

    let state: AppState
    let section: SectionMode

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Namespace private var languageNamespace
    @Namespace private var menuBarStyleNamespace
    @State private var hoveredLanguage: AppLanguage?
    @State private var hoveredMenuBarStyle: MenuBarMetricStyle?
    @State private var refreshSpinDegrees: Double = 0

    private var effectiveReduceMotion: Bool {
        reduceMotion || isOffscreenCapture
    }

    private var shortcutRows: [(title: String, keys: String)] {
        let lang = l10n.resolved
        return [
            (L10n.navOverview(lang), "⌘1"),
            (L10n.navClean(lang), "⌘2"),
            (L10n.navDisk(lang), "⌘3"),
            (L10n.navApps(lang), "⌘4"),
            (L10n.navCare(lang), "⌘5"),
            (L10n.settingsEllipsis(lang), "⌘, / ⌘6"),
            (L10n.commandPaletteEllipsis(lang), "⌘K"),
            (L10n.showInspector(lang), "⌘⌥I"),
            (L10n.filterCurrentList(lang), "⌘F"),
            (L10n.refresh(lang), "⌘R")
        ]
    }

    var body: some View {
        let telemetry = state.telemetry
        let loc = state.l10n

        VStack(alignment: .leading, spacing: 14) {
            if section == .general {
                // 1. Language Card (Instant Zero-Restart Hot Switch with Continuous Sliding Segment)
                sectionGroup(title: l10n.tr("界面语言", "Interface Language")) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 3) {
                            ForEach(AppLanguage.allCases) { option in
                                let selected = loc.preference == option
                                let isHovered = hoveredLanguage == option
                                let thumbShape = RoundedRectangle(cornerRadius: 7.5, style: .continuous)

                                Button {
                                    withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                                        loc.preference = option
                                    }
                                } label: {
                                    ZStack {
                                        Text(L10n.languageName(option, l10n.resolved))
                                            .font(.system(size: 12, weight: .semibold))
                                            .lineLimit(1)
                                            .hidden()
                                        Text(L10n.languageName(option, l10n.resolved))
                                            .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                            .foregroundStyle(selected || isHovered ? theme.inkPrimary : theme.inkSecondary)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7.5)
                                    .background {
                                        if selected {
                                            thumbShape
                                                .fill(theme.card)
                                                .overlay(
                                                    thumbShape.strokeBorder(theme.primaryFill.opacity(0.36), lineWidth: 0.9)
                                                )
                                                .shadow(
                                                    color: .black.opacity(theme.isDark ? 0.24 : 0.06),
                                                    radius: 3,
                                                    y: 1
                                                )
                                                .matchedGeometryEffect(id: "languageSegmentSlider", in: languageNamespace)
                                        } else if isHovered {
                                            thumbShape.fill(theme.hoverFill)
                                        }
                                    }
                                    .contentShape(thumbShape)
                                    .animation(
                                        WorkbenchMotion.hover(entering: isHovered, reduceMotion: effectiveReduceMotion),
                                        value: isHovered
                                    )
                                }
                                .buttonStyle(SegmentPressButtonStyle(reduceMotion: effectiveReduceMotion))
                                .onHover { hovering in
                                    withAnimation(WorkbenchMotion.hover(entering: hovering, reduceMotion: effectiveReduceMotion)) {
                                        hoveredLanguage = hovering ? option : (hoveredLanguage == option ? nil : hoveredLanguage)
                                    }
                                }
                                .onDisappear {
                                    if hoveredLanguage == option { hoveredLanguage = nil }
                                }
                                .accessibilityAddTraits(selected ? .isSelected : [])
                            }
                        }
                        .padding(3)
                        .background(theme.block, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(theme.cardOpticalStroke, lineWidth: 0.75)
                        )
                        .animation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion), value: loc.preference)

                        Text(
                            l10n.tr(
                                "切换后主窗口、设置窗、菜单栏 HUD 与命令面板将立即生效，无需重启应用。",
                                "Changes apply instantaneously across the main window, Settings, Menu Bar HUD, and Command Palette without restarting."
                            )
                        )
                        .workbenchCaption()
                    }
                }

                // 2. Telemetry & Window Behavior Card
                sectionGroup(title: l10n.tr("实时监控与窗口行为", "Live Telemetry & Window Behavior")) {
                    VStack(spacing: 0) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l10n.tr("每 5 秒自动刷新硬件遥测", "Automatic 5-second telemetry polling"))
                                    .workbenchBody(weight: .medium)
                                Text(l10n.tr("仅更新总览与菜单栏指标，不干扰清理与应用列表滚动。", "Updates Overview and Menu Bar metrics without redrawing other workspaces."))
                                    .workbenchCaption()
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { telemetry.isAutoRefreshEnabled },
                                set: { telemetry.setAutoRefresh($0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .tint(theme.primaryFill)
                            .controlSize(.small)
                        }
                        .padding(.vertical, 6)

                        HairlineDivider()

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l10n.tr("关闭主窗口时驻留菜单栏", "Stay quiet in Menu Bar on ⌘W"))
                                    .workbenchBody(weight: .medium)
                                Text(l10n.tr("按 ⌘W 仅关闭主窗口；按 ⌘Q 彻底退出并自动释放屏幕常亮锁。", "⌘W closes only the window; ⌘Q quits cleanly and releases Keep Screen On locks."))
                                    .workbenchCaption()
                            }
                            Spacer()
                            Button {
                                if !effectiveReduceMotion {
                                    withAnimation(WorkbenchMotion.dataMeter(reduceMotion: false)) {
                                        refreshSpinDegrees += 360
                                    }
                                }
                                Task { await telemetry.refreshNow() }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .rotationEffect(.degrees(refreshSpinDegrees))
                                    Text(l10n.tr("立即刷新", "Refresh Now"))
                                        .font(.system(size: 11.5, weight: .medium))
                                }
                            }
                            .buttonStyle(
                                PrismSecondaryButtonStyle(
                                    cornerRadius: 8,
                                    horizontalPadding: 10,
                                    height: 28,
                                    surface: .block
                                )
                            )
                            .disabled(telemetry.isRefreshing)
                        }
                        .padding(.top, 8)
                    }
                }

                // 3. Keyboard Shortcuts Cheat-Sheet
                sectionGroup(title: l10n.tr("全局快捷键速查", "Keyboard Shortcuts")) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 8) {
                        ForEach(shortcutRows, id: \.keys) { row in
                            HStack {
                                Text(row.title).workbenchCaption(weight: .medium, tint: theme.inkPrimary)
                                Spacer()
                                KeycapHint(row.keys)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6.5)
                            .prismHoverRow(cornerRadius: 8, baseFill: theme.block)
                        }
                    }
                }
            } else {
                // Menu Bar Live Preview Strip
                sectionGroup(title: l10n.tr("实时菜单栏仿真预览", "Live Menu Bar Preview")) {
                    HStack {
                        Text("Finder   File   Edit   View")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.inkTertiary)
                        Spacer()
                        HStack(spacing: 5) {
                            Image(systemName: state.keepAwake.isActive ? "sun.max.fill" : "sparkle")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(theme.primaryInk)
                            if !telemetry.menuBarLabelText.isEmpty {
                                Text(telemetry.menuBarLabelText)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(theme.inkPrimary)
                                    .contentTransition(.numericText())
                                    .transition(.opacity)
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(theme.primarySoft, in: Capsule(style: .continuous))
                        .overlay(Capsule(style: .continuous).strokeBorder(theme.primaryFill.opacity(0.24), lineWidth: 0.75))
                        .frame(minWidth: 44, alignment: .trailing)
                        .animation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion), value: telemetry.menuBarMetricStyle)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .background(theme.block, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }

                // 4-Option Continuous Sliding Segmented Rail
                sectionGroup(title: l10n.tr("菜单栏指标显示样式", "Menu Bar Indicator Style")) {
                    VStack(spacing: 3) {
                        ForEach(MenuBarMetricStyle.allCases) { style in
                            let selected = telemetry.menuBarMetricStyle == style
                            let isHovered = hoveredMenuBarStyle == style
                            let thumbShape = RoundedRectangle(cornerRadius: 8, style: .continuous)

                            Button {
                                withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                                    telemetry.menuBarMetricStyle = style
                                }
                            } label: {
                                HStack(spacing: 9) {
                                    ZStack {
                                        if selected {
                                            Capsule(style: .continuous)
                                                .fill(theme.primaryFill)
                                                .frame(width: 3, height: 14)
                                                .matchedGeometryEffect(id: "menuBarStyleAccent", in: menuBarStyleNamespace)
                                        } else {
                                            Color.clear.frame(width: 3, height: 14)
                                        }
                                    }

                                    Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                                        .font(.system(size: 13))
                                        .foregroundStyle(selected ? theme.primaryFill : (isHovered ? theme.inkSecondary : theme.inkTertiary))

                                    ZStack(alignment: .leading) {
                                        Text(L10n.menuBarStyleLabel(style, l10n.resolved))
                                            .workbenchBody(weight: .semibold)
                                            .lineLimit(1)
                                            .hidden()
                                        Text(L10n.menuBarStyleLabel(style, l10n.resolved))
                                            .workbenchBody(
                                                weight: selected ? .semibold : .medium,
                                                tint: selected || isHovered ? theme.inkPrimary : theme.inkSecondary
                                            )
                                            .lineLimit(1)
                                    }

                                    Spacer()

                                    ZStack(alignment: .trailing) {
                                        Text(sampleText(for: style))
                                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                            .lineLimit(1)
                                            .hidden()
                                        Text(sampleText(for: style))
                                            .font(.system(size: 11, weight: selected ? .semibold : .medium, design: .monospaced))
                                            .foregroundStyle(selected ? theme.primaryInk : theme.inkTertiary)
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background {
                                    if selected {
                                        thumbShape
                                            .fill(theme.card)
                                            .overlay(
                                                thumbShape.strokeBorder(theme.primaryFill.opacity(0.36), lineWidth: 0.9)
                                            )
                                            .shadow(
                                                color: .black.opacity(theme.isDark ? 0.22 : 0.05),
                                                radius: 3,
                                                y: 1
                                            )
                                            .matchedGeometryEffect(id: "menuBarStyleSlider", in: menuBarStyleNamespace)
                                    } else if isHovered {
                                        thumbShape.fill(theme.hoverFill)
                                    }
                                }
                                .contentShape(thumbShape)
                                .animation(
                                    WorkbenchMotion.hover(entering: isHovered, reduceMotion: effectiveReduceMotion),
                                    value: isHovered
                                )
                            }
                            .buttonStyle(SegmentPressButtonStyle(reduceMotion: effectiveReduceMotion))
                            .onHover { hovering in
                                withAnimation(WorkbenchMotion.hover(entering: hovering, reduceMotion: effectiveReduceMotion)) {
                                    hoveredMenuBarStyle = hovering ? style : (hoveredMenuBarStyle == style ? nil : hoveredMenuBarStyle)
                                }
                            }
                            .onDisappear {
                                if hoveredMenuBarStyle == style { hoveredMenuBarStyle = nil }
                            }
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    .padding(4)
                    .background(theme.block, in: RoundedRectangle(cornerRadius: 10.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10.5, style: .continuous)
                            .strokeBorder(theme.cardOpticalStroke, lineWidth: 0.75)
                    )
                    .animation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion), value: telemetry.menuBarMetricStyle)
                }

                // Utilities Explanation Card
                sectionGroup(title: l10n.tr("菜单栏快捷小工具说明", "Menu Bar Utilities")) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            PrismGlyphBadge("cup.and.saucer.fill", tone: .settings, size: 24, iconSize: 11)
                            Text(l10n.tr("屏幕常亮：支持不限时 / 30 分钟 / 1 小时 / 2 小时，顶栏独立倒计时零重绘。", "Keep Screen On: ∞ / 30m / 1h / 2h presets with isolated 1s countdown leaf."))
                                .workbenchCaption(tint: theme.inkSecondary)
                        }
                        HStack(spacing: 8) {
                            PrismGlyphBadge("sparkles.rectangle.stack", tone: .connection, size: 24, iconSize: 11)
                            Text(l10n.tr("清洁屏幕模式：全屏黑屏并锁定按键，长按 Esc 1.5 秒或按 ⌃⌥Esc 立即退出。", "Clean Screen: dims all displays for safe wiping; hold Esc 1.5s or press ⌃⌥Esc to exit."))
                                .workbenchCaption(tint: theme.inkSecondary)
                        }
                    }
                }
            }
        }
        .onDisappear {
            hoveredLanguage = nil
            hoveredMenuBarStyle = nil
        }
    }

    private func sampleText(for style: MenuBarMetricStyle) -> String {
        switch style {
        case .compactAll: return "34% · 65% · 128 GB"
        case .diskFree: return "128 GB"
        case .cpuAndMemory: return "CPU 34% · RAM 65%"
        case .iconOnly: return "✦"
        }
    }

    private func sectionGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(theme.inkSecondary)
            PrismCard(padding: 13, cornerRadius: MeridianMetrics.cardRadius) {
                content()
            }
        }
    }
}

private struct SegmentPressButtonStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1.0)
            .animation(WorkbenchMotion.press(reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}
