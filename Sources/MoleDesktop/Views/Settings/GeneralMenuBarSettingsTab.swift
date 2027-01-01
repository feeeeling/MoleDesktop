import SwiftUI
import MoleDesktopCore

/// Settings Sections 1 (`通用与语言 / General & Language`) and 3 (`菜单栏与悬浮面板 / Menu Bar & HUD`) (Spec §4.3).
struct GeneralMenuBarSettingsTab: View {
    enum SectionMode { case general, menuBar }

    let state: AppState
    let section: SectionMode

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Namespace private var languageNamespace
    @Namespace private var menuBarLayoutNamespace
    @Namespace private var materialNamespace
    @Namespace private var cadenceNamespace
    @State private var hoveredLanguage: AppLanguage?
    @State private var hoveredMenuBarLayout: MenuBarDisplayLayout?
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

                // 2b. System Permissions & Direct Drag-to-Settings Guide
                systemPermissionsOverviewCard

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
                menuBarAndHUDSettingsContent
            }
        }
        .onDisappear {
            hoveredLanguage = nil
            hoveredMenuBarLayout = nil
        }
    }

    // MARK: - System Permissions Overview & Drag-to-Settings Card

    private var systemPermissionsOverviewCard: some View {
        let btStatus = state.systemControls.bluetooth.authorizationStatus
        let audioTapStatus = state.audioRouting.tapPermissionState
        let hasFDA = state.systemControls.hasFullDiskAccess
        let hasAX = state.systemControls.isAccessibilityTrusted

        let btPill: (String, WorkbenchStatusTone) = {
            switch btStatus {
            case .allowedAlways: return (l10n.tr("已授权", "Granted"), .healthy)
            case .notDetermined: return (l10n.tr("未请求", "Not Requested"), .neutral)
            case .denied, .restricted: return (l10n.tr("未开启", "Not Granted"), .caution)
            }
        }()
        let audioPill: (String, WorkbenchStatusTone) = {
            switch audioTapStatus {
            case .active: return (l10n.tr("已启用", "Active"), .healthy)
            case .notRequested: return (l10n.tr("按需启用", "On Demand"), .neutral)
            case .denied: return (l10n.tr("需要授权", "Needs Access"), .caution)
            case .unsupportedOS: return (l10n.tr("系统不支持", "Unsupported"), .neutral)
            }
        }()

        return sectionGroup(title: l10n.tr("系统权限与快捷授权", "System Permissions & Quick Grant")) {
            VStack(alignment: .leading, spacing: 8) {
                permissionAuditRow(
                    icon: "wave.3.right",
                    title: l10n.tr("蓝牙权限", "Bluetooth"),
                    detail: l10n.tr("读取已配对外设电量并在悬浮面板中一键连接/断开。", "Reads paired peripheral battery and toggles device connections in HUD."),
                    statusLabel: btPill.0,
                    tone: btPill.1,
                    actionTitle: btStatus == .notDetermined ? l10n.tr("请求授权", "Request") : l10n.tr("打开设置", "Settings"),
                    action: {
                        if btStatus == .notDetermined {
                            state.systemControls.requestBluetoothAuthorization()
                        } else {
                            state.systemControls.openBluetoothPrivacySettings()
                        }
                    }
                )

                HairlineDivider()

                permissionAuditRow(
                    icon: "slider.vertical.3",
                    title: l10n.tr("系统音频录制 (Process Tap)", "System Audio Recording"),
                    detail: l10n.tr("仅在开启分应用音量或防回声对齐时按需使用，绝不录音上传。", "Opt-in only for per-app volume/routing and ms delay sync; never records."),
                    statusLabel: audioPill.0,
                    tone: audioPill.1,
                    actionTitle: l10n.tr("打开设置", "Settings"),
                    action: { state.audioRouting.openSystemAudioCapturePrivacySettings() }
                )

                HairlineDivider()

                permissionAuditRow(
                    icon: "externaldrive.badge.checkmark",
                    title: l10n.tr("完全磁盘访问权限", "Full Disk Access"),
                    detail: l10n.tr("用于完整扫描受保护的资源库目录、应用残留与磁盘空间分布。", "Enables scanning protected Library folders, app leftovers, and Disk Map."),
                    statusLabel: hasFDA ? l10n.tr("已授权", "Granted") : l10n.tr("未开启", "Not Granted"),
                    tone: hasFDA ? .healthy : .caution,
                    actionTitle: l10n.tr("打开设置", "Settings"),
                    action: { state.systemControls.openFullDiskAccessSettings() }
                )

                HairlineDivider()

                permissionAuditRow(
                    icon: "keyboard",
                    title: l10n.tr("辅助功能权限", "Accessibility"),
                    detail: l10n.tr("仅用于「清洁键盘」模式下临时安全拦截按键输入。", "Required only to safely block keystrokes during Clean Keyboard mode."),
                    statusLabel: hasAX ? l10n.tr("已授权", "Granted") : l10n.tr("未开启", "Not Granted"),
                    tone: hasAX ? .healthy : .neutral,
                    actionTitle: l10n.tr("打开设置", "Settings"),
                    action: { state.systemControls.openAccessibilitySettings() }
                )

                HairlineDivider()

                HStack(alignment: .top, spacing: 10) {
                    SystemPermissionAppDragGuideView(style: .standardBanner)
                    Spacer(minLength: 4)
                    Button {
                        Task {
                            await state.systemControls.refreshPermissionsAndSystemTogglesOnForeground()
                            state.audioRouting.refreshPermissionStateOnForeground()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10, weight: .semibold))
                            Text(l10n.tr("刷新状态", "Recheck"))
                                .font(.system(size: 11, weight: .medium))
                        }
                    }
                    .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 7.5, horizontalPadding: 9, height: 26, surface: .block))
                }
                .padding(.top, 2)
            }
        }
        .onAppear {
            guard !isOffscreenCapture else { return }
            Task {
                await state.systemControls.refreshPermissionsAndSystemTogglesOnForeground()
                state.audioRouting.refreshPermissionStateOnForeground()
            }
        }
    }

    private func permissionAuditRow(
        icon: String,
        title: String,
        detail: String,
        statusLabel: String,
        tone: WorkbenchStatusTone,
        actionTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        let statusSymbol: String = {
            switch tone {
            case .healthy: return "checkmark.circle.fill"
            case .caution, .danger: return "exclamationmark.circle.fill"
            case .neutral, .primary: return "circle"
            }
        }()

        return HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(theme.block)
                    .frame(width: 26, height: 26)
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.inkSecondary)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .workbenchBody(weight: .medium)
                    SemanticStatusPill(statusLabel, systemImage: statusSymbol, tone: tone)
                }
                Text(detail)
                    .workbenchCaption()
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Button(action: action) {
                HStack(spacing: 3.5) {
                    Text(actionTitle)
                        .font(.system(size: 11, weight: .medium))
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 8.8, weight: .semibold))
                }
            }
            .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 7, horizontalPadding: 9, height: 24, surface: .block))
        }
        .padding(.vertical, 3)
    }

    // MARK: - Upgraded Menu Bar & Floating Control Center Settings

    private var menuBarAndHUDSettingsContent: some View {
        let prefs = state.hudPreferences

        return VStack(alignment: .leading, spacing: 14) {
            liveMenuBarPreviewCard
            menuBarLayoutSelectorCard
            hudAppearanceAndInteractionCard
            hudModuleOrchestrationCard
            hudQuickActionsConfigCard
            cadenceHardwareAndHelperCard

            HStack {
                Spacer()
                Button {
                    withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                        prefs.resetAllToDefaults()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(l10n.tr("恢复悬浮面板与菜单栏全部默认设置", "Reset All Menu Bar & HUD Preferences"))
                            .font(.system(size: 11.5, weight: .medium))
                    }
                }
                .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 8, horizontalPadding: 11, height: 28, surface: .card))
            }
        }
        .onAppear {
            state.thermalFan.refreshHelperStatus()
        }
    }

    // MARK: 1. Real-Time Menu Bar Simulation Preview Strip

    private var liveMenuBarPreviewCard: some View {
        let prefs = state.hudPreferences
        let config = prefs.menuBarConfig
        let content = state.telemetry.menuBarDisplayContent(
            config: config,
            thermal: state.thermalFan.snapshot,
            unit: prefs.temperatureUnit
        )
        let severityTint = severityColor(for: content.severity)
        let severitySoft = severitySoftColor(for: content.severity)

        return sectionGroup(title: l10n.tr("实时菜单栏仿真预览", "Live Menu Bar Preview")) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("   Mole   File   Edit   View")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.inkTertiary)
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    HUDMenuBarLabelView(state: state)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .frame(minHeight: 24)
                        .background(severitySoft, in: Capsule(style: .continuous))
                        .overlay(Capsule(style: .continuous).strokeBorder(severityTint.opacity(0.28), lineWidth: 0.75))
                        .animation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion), value: config.layout)
                        .animation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion), value: config.legacyStyle)

                    Image(systemName: "wifi")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.inkTertiary)
                    Image(systemName: "switch.2")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.inkTertiary)
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(theme.block, in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                Text(
                    l10n.tr(
                        "当前预览已同步实时硬件遥测；开启「阈值告警变色」后，CPU / 内存 / 温度偏高时将自动呈琥珀或珊瑚提醒色。",
                        "Live telemetry preview. With threshold colorization enabled, elevated CPU, memory, or temperature shifts tint to amber or coral."
                    )
                )
                .workbenchCaption()
            }
        }
    }

    // MARK: 2. Menu Bar Display Layout & Threshold Options

    private var menuBarLayoutSelectorCard: some View {
        let prefs = state.hudPreferences
        let config = prefs.menuBarConfig

        return sectionGroup(title: l10n.tr("菜单栏显示布局与指标样式", "Menu Bar Layout & Indicators")) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(spacing: 3) {
                    ForEach(MenuBarDisplayLayout.allCases) { layout in
                        let selected = config.layout == layout
                        let isHovered = hoveredMenuBarLayout == layout
                        let thumbShape = RoundedRectangle(cornerRadius: 8, style: .continuous)

                        Button {
                            withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                                var updated = prefs.menuBarConfig
                                updated.layout = layout
                                if layout == .legacySingleLine && updated.legacyStyle == .iconOnly {
                                    updated.legacyStyle = .diskFree
                                    state.telemetry.menuBarMetricStyle = .diskFree
                                }
                                prefs.menuBarConfig = updated
                            }
                        } label: {
                            HStack(spacing: 9) {
                                ZStack {
                                    if selected {
                                        Capsule(style: .continuous)
                                            .fill(theme.primaryFill)
                                            .frame(width: 3, height: 14)
                                            .matchedGeometryEffect(id: "menuBarLayoutAccent", in: menuBarLayoutNamespace)
                                    } else {
                                        Color.clear.frame(width: 3, height: 14)
                                    }
                                }

                                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                                    .font(.system(size: 13))
                                    .foregroundStyle(selected ? theme.primaryFill : (isHovered ? theme.inkSecondary : theme.inkTertiary))

                                Text(layout.title(l10n.resolved))
                                    .workbenchBody(
                                        weight: selected ? .semibold : .medium,
                                        tint: selected || isHovered ? theme.inkPrimary : theme.inkSecondary
                                    )
                                    .lineLimit(1)

                                Spacer()

                                Text(sampleText(for: layout))
                                    .font(.system(size: 10.8, weight: selected ? .semibold : .medium, design: .monospaced))
                                    .foregroundStyle(selected ? theme.primaryInk : theme.inkTertiary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background {
                                if selected {
                                    thumbShape
                                        .fill(theme.card)
                                        .overlay(thumbShape.strokeBorder(theme.primaryFill.opacity(0.36), lineWidth: 0.9))
                                        .shadow(color: .black.opacity(theme.isDark ? 0.22 : 0.05), radius: 3, y: 1)
                                        .matchedGeometryEffect(id: "menuBarLayoutSlider", in: menuBarLayoutNamespace)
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
                                hoveredMenuBarLayout = hovering ? layout : (hoveredMenuBarLayout == layout ? nil : hoveredMenuBarLayout)
                            }
                        }
                        .onDisappear {
                            if hoveredMenuBarLayout == layout { hoveredMenuBarLayout = nil }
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

                // Classic single-line sub-style picker
                if config.layout == .legacySingleLine {
                    let classicChoices: [MenuBarMetricStyle] = [.diskFree, .cpuAndMemory, .compactAll]
                    VStack(alignment: .leading, spacing: 6) {
                        Text(l10n.tr("经典单行内容", "Classic Single-Line Metric"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.inkSecondary)

                        HStack(spacing: 4) {
                            ForEach(classicChoices) { style in
                                let selected = config.legacyStyle == style
                                settingsPillOption(
                                    title: L10n.menuBarStyleLabel(style, l10n.resolved),
                                    isSelected: selected
                                ) {
                                    withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                                        var updated = prefs.menuBarConfig
                                        updated.legacyStyle = style
                                        updated.layout = .legacySingleLine
                                        prefs.menuBarConfig = updated
                                        state.telemetry.menuBarMetricStyle = style
                                    }
                                }
                            }
                        }
                        .padding(3)
                        .background(theme.block, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }

                HairlineDivider()

                settingsSwitchRow(
                    title: l10n.tr("阈值告警变色", "Colorize by Threshold"),
                    subtitle: l10n.tr("CPU、内存或温度达到警戒阈值时高亮菜单栏指标", "Tint menu bar indicators when CPU, RAM, or temperature crosses thresholds"),
                    isOn: Binding(
                        get: { prefs.menuBarConfig.colorizeByThreshold },
                        set: {
                            var updated = prefs.menuBarConfig
                            updated.colorizeByThreshold = $0
                            prefs.menuBarConfig = updated
                        }
                    )
                )

                HairlineDivider()

                settingsSwitchRow(
                    title: l10n.tr("显示防休眠唤醒微标", "Show Keep-Awake Badge"),
                    subtitle: l10n.tr("屏幕常亮或系统唤醒生效时在菜单栏展示状态徽标", "Show an indicator badge while Keep Screen On or Keep Awake is active"),
                    isOn: Binding(
                        get: { prefs.menuBarConfig.showKeepAwakeBadge },
                        set: {
                            var updated = prefs.menuBarConfig
                            updated.showKeepAwakeBadge = $0
                            prefs.menuBarConfig = updated
                        }
                    )
                )

                if config.layout == .thermalAndFan {
                    HairlineDivider()

                    settingsSwitchRow(
                        title: l10n.tr("同时显示活跃风扇转速", "Show Active Fan RPM"),
                        subtitle: l10n.tr("当风扇运转时在温度旁附带当前 RPM 读数", "Display live fan RPM beside peak temperature when fans are spinning"),
                        isOn: Binding(
                            get: { prefs.menuBarConfig.showFanWhenActive },
                            set: {
                                var updated = prefs.menuBarConfig
                                updated.showFanWhenActive = $0
                                prefs.menuBarConfig = updated
                            }
                        )
                    )
                }
            }
        }
    }

    // MARK: 3. Floating Control Center Appearance & Interaction

    private var hudAppearanceAndInteractionCard: some View {
        let prefs = state.hudPreferences

        return sectionGroup(title: l10n.tr("悬浮控制中心外观与交互", "Floating Control Center Appearance & Behavior")) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(l10n.tr("面板表面材质", "Panel Material"))
                        .font(.system(size: 11.2, weight: .semibold))
                        .foregroundStyle(theme.inkSecondary)

                    HStack(spacing: 3) {
                        ForEach(HUDMaterialStyle.allCases) { material in
                            let selected = prefs.materialStyle == material
                            let thumbShape = RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            Button {
                                withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                                    prefs.materialStyle = material
                                }
                            } label: {
                                Text(material.title(l10n.resolved))
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? theme.inkPrimary : theme.inkSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .background {
                                        if selected {
                                            thumbShape
                                                .fill(theme.card)
                                                .overlay(thumbShape.strokeBorder(theme.primaryFill.opacity(0.36), lineWidth: 0.9))
                                                .shadow(color: .black.opacity(theme.isDark ? 0.22 : 0.05), radius: 2.5, y: 1)
                                                .matchedGeometryEffect(id: "hudMaterialSlider", in: materialNamespace)
                                        }
                                    }
                                    .contentShape(thumbShape)
                            }
                            .buttonStyle(SegmentPressButtonStyle(reduceMotion: effectiveReduceMotion))
                        }
                    }
                    .padding(3)
                    .background(theme.block, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.cardOpticalStroke, lineWidth: 0.75))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(l10n.tr("面板打开动画", "Open Animation"))
                        .font(.system(size: 11.2, weight: .semibold))
                        .foregroundStyle(theme.inkSecondary)

                    HStack(spacing: 4) {
                        ForEach(HUDOpenAnimationStyle.allCases) { anim in
                            settingsPillOption(
                                title: anim.title(l10n.resolved),
                                isSelected: prefs.openAnimationStyle == anim
                            ) {
                                withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                                    prefs.openAnimationStyle = anim
                                }
                            }
                        }
                    }
                    .padding(3)
                    .background(theme.block, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }

                HairlineDivider()

                settingsSwitchRow(
                    title: l10n.tr("悬浮面板文字加粗", "Bold Panel Typography"),
                    subtitle: l10n.tr("提升菜单栏悬浮控制中心内数值与标签的视觉辨识度", "Increases weight of metrics and labels inside the floating HUD"),
                    isOn: Binding(get: { prefs.boldPanelText }, set: { prefs.boldPanelText = $0 })
                )

                HairlineDivider()

                settingsSwitchRow(
                    title: l10n.tr("鼠标悬停 0.3 秒自动展开", "Hover 0.3s to Open"),
                    subtitle: l10n.tr("指针停留在状态栏 Mole 图标上 0.3 秒后自动展开控制中心", "Automatically reveals the HUD after hovering over the menu bar item for 0.3s"),
                    isOn: Binding(get: { prefs.hoverToOpenEnabled }, set: { prefs.hoverToOpenEnabled = $0 })
                )

                HairlineDivider()

                settingsSwitchRow(
                    title: l10n.tr("并排显示二级详情窗格", "Side-by-Side Detail Pane"),
                    subtitle: l10n.tr("点击性能、风扇、音频或清理模块时在侧边并排展开详情", "Opens hardware, fan, audio, and clean details alongside the main HUD column"),
                    isOn: Binding(get: { prefs.sideBySideDetailsEnabled }, set: { prefs.sideBySideDetailsEnabled = $0 })
                )

                HairlineDivider()

                settingsSwitchRow(
                    title: l10n.tr("重新打开时恢复上次详情页", "Remember Last Detail Page"),
                    subtitle: l10n.tr("再次打开悬浮控制中心时自动回到关闭前正在查看的详情", "Restores the previously active detail view when reopening the HUD"),
                    isOn: Binding(get: { prefs.rememberLastDetailEnabled }, set: { prefs.rememberLastDetailEnabled = $0 })
                )
            }
        }
    }

    // MARK: 4. Floating Panel Module Orchestration

    private var hudModuleOrchestrationCard: some View {
        let prefs = state.hudPreferences
        let order = prefs.moduleOrder

        return sectionGroup(
            title: l10n.tr("悬浮面板模块编排", "HUD Module Layout"),
            trailing: {
                Button(l10n.tr("恢复默认顺序", "Reset Default Order")) {
                    withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                        prefs.resetModuleOrder()
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.primaryInk)
            }
        ) {
            VStack(spacing: 5) {
                ForEach(Array(order.enumerated()), id: \.element.id) { index, module in
                    let enabled = prefs.isModuleEnabled(module)
                    HStack(spacing: 9) {
                        Toggle("", isOn: Binding(
                            get: { enabled },
                            set: { prefs.setModuleEnabled(module, $0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(WorkbenchCheckboxToggleStyle())

                        PrismGlyphBadge(module.systemImage, tone: enabled ? .connection : .system, size: 22, iconSize: 10.5)

                        Text(module.title(l10n.resolved))
                            .workbenchBody(weight: enabled ? .semibold : .medium, tint: enabled ? theme.inkPrimary : theme.inkTertiary)
                            .lineLimit(1)

                        Spacer()

                        reorderControls(
                            canMoveUp: index > 0,
                            canMoveDown: index < order.count - 1,
                            onMoveUp: {
                                withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                                    prefs.moveModule(module, toIndex: index - 1)
                                }
                            },
                            onMoveDown: {
                                withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                                    prefs.moveModule(module, toIndex: index + 1)
                                }
                            }
                        )
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6.5)
                    .prismHoverRow(cornerRadius: 8, baseFill: theme.block.opacity(enabled ? 0.9 : 0.45))
                }
            }
        }
    }

    // MARK: 5. Quick Actions Grid Customization

    private var hudQuickActionsConfigCard: some View {
        let prefs = state.hudPreferences
        let order = prefs.quickActionOrder

        return sectionGroup(
            title: l10n.tr("快捷操作网格定制", "Quick Actions Grid"),
            trailing: {
                Button(l10n.tr("恢复默认网格", "Reset Grid")) {
                    withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                        prefs.resetQuickActions()
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.primaryInk)
            }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(l10n.tr("每行列数", "Columns"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.inkSecondary)
                        HStack(spacing: 3) {
                            ForEach([2, 3, 4], id: \.self) { cols in
                                settingsPillOption(
                                    title: l10n.tr("\(cols) 列", "\(cols) Cols"),
                                    isSelected: prefs.quickActionColumns == cols
                                ) {
                                    withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                                        prefs.quickActionColumns = cols
                                    }
                                }
                            }
                        }
                        .padding(3)
                        .background(theme.block, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text(l10n.tr("方块高度", "Tile Height"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.inkSecondary)
                        HStack(spacing: 3) {
                            ForEach(HUDQuickActionTileHeight.allCases) { h in
                                settingsPillOption(
                                    title: h.title(l10n.resolved),
                                    isSelected: prefs.quickActionTileHeight == h
                                ) {
                                    withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                                        prefs.quickActionTileHeight = h
                                    }
                                }
                            }
                        }
                        .padding(3)
                        .background(theme.block, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }

                VStack(spacing: 4) {
                    ForEach(Array(order.enumerated()), id: \.element.id) { index, action in
                        let enabled = prefs.isQuickActionEnabled(action)
                        HStack(spacing: 9) {
                            Toggle("", isOn: Binding(
                                get: { enabled },
                                set: { prefs.setQuickActionEnabled(action, $0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(WorkbenchCheckboxToggleStyle())

                            Image(systemName: action.systemImage)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(enabled ? theme.primaryInk : theme.inkTertiary)
                                .frame(width: 18)

                            Text(action.title(l10n.resolved))
                                .workbenchBody(weight: enabled ? .medium : .regular, tint: enabled ? theme.inkPrimary : theme.inkTertiary)
                                .lineLimit(1)

                            Spacer()

                            reorderControls(
                                canMoveUp: index > 0,
                                canMoveDown: index < order.count - 1,
                                onMoveUp: {
                                    withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                                        prefs.moveQuickAction(action, toIndex: index - 1)
                                    }
                                },
                                onMoveDown: {
                                    withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                                        prefs.moveQuickAction(action, toIndex: index + 1)
                                    }
                                }
                            )
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
                        .prismHoverRow(cornerRadius: 8, baseFill: theme.block.opacity(enabled ? 0.85 : 0.42))
                    }
                }

                HairlineDivider()

                settingsSwitchRow(
                    title: l10n.tr("清洁键盘时同时屏蔽触控板与鼠标", "Block Trackpad & Mouse During Clean Keyboard"),
                    subtitle: l10n.tr("擦拭掌托与触控板时防止误触点击（长按 Esc 3 秒随时解锁）", "Prevents accidental clicks while wiping palm rest & trackpad (hold Esc 3s to exit)"),
                    isOn: Binding(
                        get: { prefs.blockPointerDuringKeyboardClean },
                        set: { prefs.blockPointerDuringKeyboardClean = $0 }
                    )
                )
            }
        }
    }

    // MARK: 6. Cadence, Temperature Unit & Local Whitelisted SMC Fan Helper

    private var cadenceHardwareAndHelperCard: some View {
        let prefs = state.hudPreferences
        let thermal = state.thermalFan

        return sectionGroup(title: l10n.tr("采集频率、温度单位与本地风扇助手", "Sampling Cadence, Units & SMC Fan Helper")) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(l10n.tr("前后台遥测采样档位（展开 / 后台）", "Telemetry Cadence (Foreground / Background)"))
                        .font(.system(size: 11.2, weight: .semibold))
                        .foregroundStyle(theme.inkSecondary)

                    HStack(spacing: 3) {
                        ForEach(HUDCadencePreset.allCases) { preset in
                            let selected = prefs.cadencePreset == preset
                            let thumbShape = RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            Button {
                                withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                                    prefs.cadencePreset = preset
                                }
                            } label: {
                                Text(preset.title(l10n.resolved))
                                    .font(.system(size: 11.2, weight: selected ? .semibold : .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(selected ? theme.inkPrimary : theme.inkSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .background {
                                        if selected {
                                            thumbShape
                                                .fill(theme.card)
                                                .overlay(thumbShape.strokeBorder(theme.primaryFill.opacity(0.36), lineWidth: 0.9))
                                                .shadow(color: .black.opacity(theme.isDark ? 0.22 : 0.05), radius: 2.5, y: 1)
                                                .matchedGeometryEffect(id: "hudCadenceSlider", in: cadenceNamespace)
                                        }
                                    }
                                    .contentShape(thumbShape)
                            }
                            .buttonStyle(SegmentPressButtonStyle(reduceMotion: effectiveReduceMotion))
                        }
                    }
                    .padding(3)
                    .background(theme.block, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.cardOpticalStroke, lineWidth: 0.75))
                }

                settingsSwitchRow(
                    title: l10n.tr("后台保留 90 点性能趋势曲线", "Keep Background 90-Point Trend History"),
                    subtitle: l10n.tr("面板关闭后继续按后台低频记录趋势，下次展开即刻呈现连续波形", "Continues low-power sampling while closed so sparklines open with history"),
                    isOn: Binding(
                        get: { prefs.keepBackgroundTrendHistory },
                        set: { prefs.keepBackgroundTrendHistory = $0 }
                    )
                )

                HairlineDivider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.tr("温度显示单位", "Temperature Unit"))
                            .workbenchBody(weight: .medium)
                        Text(l10n.tr("同步应用于菜单栏、温度传感器、电池温度与风扇曲线", "Applies across Menu Bar, thermal sensors, battery temp & fan curves"))
                            .workbenchCaption()
                    }
                    Spacer()
                    HStack(spacing: 3) {
                        ForEach(TemperatureUnit.allCases) { unit in
                            settingsPillOption(
                                title: unit.title(l10n.resolved),
                                isSelected: prefs.temperatureUnit == unit
                            ) {
                                withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                                    prefs.temperatureUnit = unit
                                }
                            }
                            .frame(minWidth: 88)
                        }
                    }
                    .padding(2.5)
                    .background(theme.block, in: RoundedRectangle(cornerRadius: 8.5, style: .continuous))
                }

                HairlineDivider()

                // Local Whitelisted SMC Fan Helper Management Row
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 10) {
                        PrismGlyphBadge("fanblades.fill", tone: .system, size: 26, iconSize: 12)
                        VStack(alignment: .leading, spacing: 2.5) {
                            HStack(spacing: 6) {
                                Text(l10n.tr("本地白名单 SMC 风扇控速助手", "Local Whitelisted SMC Fan Helper"))
                                    .workbenchBody(weight: .semibold)
                                helperStatusPill(thermal.helperStatus)
                            }
                            Text(
                                l10n.tr(
                                    "可选组件 · 仅白名单放行风扇模式与目标转速键（\(thermal.snapshot.capability.localizedDescription(l10n.resolved))）。安装后四档调速无需重复输入密码。",
                                    "Optional · strict fan-key whitelist only (\(thermal.snapshot.capability.localizedDescription(l10n.resolved))). Enables passwordless fan control."
                                )
                            )
                            .workbenchCaption(tint: theme.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 8)

                        HStack(spacing: 6) {
                            if thermal.isManagingHelper {
                                PrismScanningRing(size: 16, lineWidth: 2)
                            } else {
                                switch thermal.helperStatus {
                                case .notInstalled:
                                    Button(l10n.tr("安装助手", "Install")) {
                                        Task { await thermal.installHelper() }
                                    }
                                    .buttonStyle(PrismPrimaryButtonStyle(tone: .safeTrash, cornerRadius: 8, horizontalPadding: 11, height: 28))
                                    .font(.system(size: 11.2, weight: .semibold))
                                    .disabled(!thermal.snapshot.capability.supportsControl)

                                case .outdated:
                                    Button(l10n.tr("更新助手", "Update")) {
                                        Task { await thermal.installHelper() }
                                    }
                                    .buttonStyle(PrismPrimaryButtonStyle(tone: .safeTrash, cornerRadius: 8, horizontalPadding: 10, height: 28))
                                    .font(.system(size: 11, weight: .semibold))
                                    .disabled(!thermal.snapshot.capability.supportsControl)

                                    Button(l10n.tr("卸载", "Uninstall")) {
                                        Task { await thermal.uninstallHelper() }
                                    }
                                    .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 8, horizontalPadding: 9, height: 28, surface: .block))
                                    .font(.system(size: 11, weight: .medium))

                                case .installed:
                                    Button(l10n.tr("卸载助手", "Uninstall")) {
                                        Task { await thermal.uninstallHelper() }
                                    }
                                    .buttonStyle(PrismSoftPillButtonStyle(tone: .danger, horizontalPadding: 10, verticalPadding: 5))
                                    .font(.system(size: 11.2, weight: .semibold))
                                }
                            }
                        }
                    }

                    if let err = thermal.lastError {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(theme.dangerInk)
                            Text(err)
                                .workbenchCaption(tint: theme.dangerInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(8)
                        .background(theme.dangerSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else if let msg = thermal.lastStatusMessage {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(theme.successInk)
                            Text(msg)
                                .workbenchCaption(tint: theme.successInk)
                        }
                        .padding(8)
                        .background(theme.successSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func helperStatusPill(_ status: SMCHelperStatus) -> some View {
        switch status {
        case .notInstalled:
            return SemanticStatusPill(l10n.tr("未安装", "Not Installed"), systemImage: "circle", tone: .neutral)
        case .installed(_, let version):
            return SemanticStatusPill(l10n.tr("已安装 v\(version)", "Installed v\(version)"), systemImage: "checkmark.seal.fill", tone: .healthy)
        case .outdated(_, let cur, let expected):
            return SemanticStatusPill(l10n.tr("需更新 \(cur)→\(expected)", "Update \(cur)→\(expected)"), systemImage: "arrow.triangle.2.circlepath", tone: .caution)
        }
    }

    private func severityColor(for severity: MenuBarMetricSeverity) -> Color {
        switch severity {
        case .normal: return theme.primaryInk
        case .warning: return theme.warningInk
        case .critical: return theme.dangerInk
        }
    }

    private func severitySoftColor(for severity: MenuBarMetricSeverity) -> Color {
        switch severity {
        case .normal: return theme.primarySoft
        case .warning: return theme.warningSoft
        case .critical: return theme.dangerSoft
        }
    }

    private func sampleText(for layout: MenuBarDisplayLayout) -> String {
        switch layout {
        case .legacySingleLine: return "34% · 65% · 128 GB"
        case .trioIntegrated: return "▮▮ 34/65 | 46°"
        case .dualLineCompact: return "CPU 34% / RAM 65%"
        case .thermalAndFan: return "46°C · 1200 RPM"
        case .microRing: return "◔ 34%"
        case .iconOnly: return "✦"
        }
    }

    private func settingsSwitchRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .workbenchBody(weight: .medium)
                Text(subtitle)
                    .workbenchCaption()
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(theme.primaryFill)
                .controlSize(.small)
        }
    }

    private func settingsPillOption(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? theme.inkPrimary : theme.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
                .background {
                    if isSelected {
                        shape
                            .fill(theme.card)
                            .overlay(shape.strokeBorder(theme.primaryFill.opacity(0.36), lineWidth: 0.85))
                            .shadow(color: .black.opacity(theme.isDark ? 0.22 : 0.05), radius: 2, y: 1)
                    }
                }
                .contentShape(shape)
        }
        .buttonStyle(SegmentPressButtonStyle(reduceMotion: effectiveReduceMotion))
    }

    private func reorderControls(
        canMoveUp: Bool,
        canMoveDown: Bool,
        onMoveUp: @escaping () -> Void,
        onMoveDown: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 3) {
            Button(action: onMoveUp) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 10, weight: .bold))
            }
            .buttonStyle(PrismIconButtonStyle(size: 22, cornerRadius: 6))
            .disabled(!canMoveUp)
            .accessibilityLabel(l10n.tr("上移", "Move Up"))

            Button(action: onMoveDown) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
            }
            .buttonStyle(PrismIconButtonStyle(size: 22, cornerRadius: 6))
            .disabled(!canMoveDown)
            .accessibilityLabel(l10n.tr("下移", "Move Down"))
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

    private func sectionGroup<Trailing: View, Content: View>(
        title: String,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.inkSecondary)
                Spacer()
                trailing()
            }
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
