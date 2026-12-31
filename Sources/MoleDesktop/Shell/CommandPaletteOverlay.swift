import AppKit
import SwiftUI
import MoleDesktopCore

/// Keyboard-first macOS `⌘K` frosted Command Palette with full bilingual support,
/// aligned `⌘1`–`⌘5` routes, quick theme/language switchers, Raycast-smooth `matchedGeometryEffect`
/// selection slider, and exact focus restoration (`R3-15`).
struct CommandPaletteOverlay: View {
    let state: AppState
    var showsBackdrop: Bool = true

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var paletteNamespace
    @FocusState private var isQueryFocused: Bool
    @State private var query = ""
    @State private var highlightedIndex = 0
    @State private var lastKeyboardNavAt: Date = .distantPast

    private struct PaletteCommand: Identifiable {
        let id, title, subtitle, systemImage, keywords: String
        let shortcut: String?
        let perform: () -> Void
    }

    private var allCommands: [PaletteCommand] {
        let nav = state.navigation
        let lang = l10n.resolved
        return [
            .init(
                id: "d.overview",
                title: l10n.tr("前往 总览", "Go to Overview"),
                subtitle: l10n.tr("240° 健康弧、存储地平线、核心负载与活跃进程", "Health meridian gauge, storage horizon, cores & processes"),
                systemImage: MeridianTopDestination.overview.systemImage,
                keywords: "overview home status dashboard 总览 概览 健康",
                shortcut: "⌘1"
            ) { nav.apply(route: .home) },
            .init(
                id: "d.clean",
                title: l10n.tr("前往 清理 · 系统与应用缓存", "Go to Clean · Caches"),
                subtitle: l10n.tr("只读预检缓存、安装包与项目构建产物", "Safe preview of caches, installers & build artifacts"),
                systemImage: MeridianTopDestination.clean.systemImage,
                keywords: "clean cache logs storage 清理 缓存",
                shortcut: "⌘2"
            ) { nav.apply(route: .storage(.caches)) },
            .init(
                id: "d.disk",
                title: l10n.tr("前往 磁盘 · 太阳环与树图", "Go to Disk · Sunburst & Treemap"),
                subtitle: l10n.tr("双层同心太阳环、矩形树图与目录排行", "Concentric sunburst, treemap & folder drill-down"),
                systemImage: MeridianTopDestination.disk.systemImage,
                keywords: "disk map analyze sunburst treemap 磁盘 空间 太阳环",
                shortcut: "⌘3"
            ) { nav.apply(route: .storage(.diskMap)) },
            .init(
                id: "d.apps",
                title: l10n.tr("前往 应用 · 已装软件与残留", "Go to Apps · Installed & Leftovers"),
                subtitle: l10n.tr("应用本体与资源库残留比例尺、安全卸载", "App bundles, Library leftovers & safe uninstall"),
                systemImage: MeridianTopDestination.apps.systemImage,
                keywords: "apps software uninstall leftovers 应用 软件 卸载",
                shortcut: "⌘4"
            ) { nav.apply(route: .software(.applications)) },
            .init(
                id: "d.care",
                title: l10n.tr("前往 维护 · 系统健康诊断", "Go to Care · System Diagnosis"),
                subtitle: {
                    if let count = state.softwareMaintenance.optimizeResult?.tasks.count, count > 0 {
                        return l10n.tr(
                            "\(ByteFormatting.formatCount(count)) 项标准系统安全养护与数据库锁预检",
                            "\(ByteFormatting.formatCount(count)) safe system care checks & database lock precheck"
                        )
                    }
                    return l10n.tr(
                        "只读系统安全养护诊断与数据库锁预检",
                        "Read-only system care diagnosis & database lock precheck"
                    )
                }(),
                systemImage: MeridianTopDestination.care.systemImage,
                keywords: "care maintenance optimize sqlite 维护 优化 诊断",
                shortcut: "⌘5"
            ) { nav.apply(route: .maintenance) },
            .init(
                id: "a.settings",
                title: l10n.tr("打开设置…", "Open Settings…"),
                subtitle: l10n.tr("语言、多主题色板、菜单栏、白名单与引擎", "Language, themes, menu bar, safety rules & engine"),
                systemImage: "gearshape",
                keywords: "settings preferences theme language 设置 主题 语言",
                shortcut: "⌘,"
            ) { state.openSettings() },
            .init(
                id: "s.installers",
                title: l10n.tr("清理 · 安装包扫描", "Clean · Installers"),
                subtitle: l10n.tr("查找下载文件夹中残留的 .dmg、.pkg 与归档", "Find leftover DMG, PKG & installer archives"),
                systemImage: "shippingbox",
                keywords: "dmg pkg installer 安装包",
                shortcut: nil
            ) { nav.apply(route: .storage(.installers)) },
            .init(
                id: "s.artifacts",
                title: l10n.tr("清理 · 项目构建产物", "Clean · Build Artifacts"),
                subtitle: l10n.tr("扫描闲置的 node_modules、DerivedData 与 target", "Scan idle node_modules, DerivedData & target folders"),
                systemImage: "hammer",
                keywords: "purge node_modules deriveddata build 构建 产物",
                shortcut: nil
            ) { nav.apply(route: .storage(.buildArtifacts)) },
            .init(
                id: "sw.launch",
                title: l10n.tr("应用 · 启动项雷达", "Apps · Startup Items"),
                subtitle: l10n.tr("排查孤儿启动项与无效后台代理配置", "Inspect LaunchAgents and orphaned binaries"),
                systemImage: "bolt.horizontal.circle",
                keywords: "launchd startup agents orphan 启动项 孤儿",
                shortcut: nil
            ) { nav.apply(route: .software(.launchItems)) },
            .init(
                id: "sc.caches",
                title: l10n.tr("立即执行安全缓存预检", "Run Safe Cache Preview Scan"),
                subtitle: l10n.tr("只读扫描可回收缓存，不修改任何文件", "Read-only scan without modifying files"),
                systemImage: "magnifyingglass",
                keywords: "dry run scan clean 扫描 预检",
                shortcut: nil
            ) {
                nav.apply(route: .storage(.caches))
                state.storage.scanCleanDryRun()
            },
            .init(
                id: "sc.care",
                title: l10n.tr("立即执行系统健康诊断", "Run System Care Diagnosis"),
                subtitle: l10n.tr("只读检查缓存、网络与数据库养护机会", "Inspect safe system maintenance tasks"),
                systemImage: "stethoscope",
                keywords: "care optimize diagnose 诊断 维护",
                shortcut: nil
            ) {
                nav.apply(route: .maintenance)
                state.softwareMaintenance.scanOptimizeDryRun()
            },
            .init(
                id: "aw.toggle",
                title: state.keepAwake.isActive
                    ? l10n.tr("关闭屏幕常亮", "Turn Off Keep Screen On")
                    : l10n.tr("开启屏幕常亮（不限时）", "Keep Screen On · Indefinite"),
                subtitle: l10n.tr("防止 macOS 显示器自动休眠", "Toggle display sleep lock"),
                systemImage: "cup.and.saucer.fill",
                keywords: "caffeine awake display sleep 常亮 防休眠",
                shortcut: nil
            ) { state.keepAwake.toggle() },
            .init(
                id: "aw.60",
                title: l10n.tr("屏幕常亮 · 1 小时", "Keep Screen On · 1 Hour"),
                subtitle: l10n.tr("定时防休眠并在顶栏显示倒计时", "Timed display sleep lock"),
                systemImage: "timer",
                keywords: "awake 1h 60m 常亮 定时",
                shortcut: nil
            ) { state.keepAwake.enable(preset: .hour1) },
            .init(
                id: "t.cleanScreen",
                title: l10n.tr("开启清洁屏幕模式", "Launch Clean Screen"),
                subtitle: l10n.tr("黑屏并锁定键盘以便擦拭（长按 Esc 1.5 秒退出）", "Black out displays for safe wiping (Hold Esc 1.5s)"),
                systemImage: "sparkles.rectangle.stack",
                keywords: "wipe keyboard lock clean screen 清洁 屏幕 擦拭",
                shortcut: nil
            ) { state.startCleanScreen() },
            .init(
                id: "t.language",
                title: lang == .zhHans ? "Switch Interface to English" : "切换界面为简体中文",
                subtitle: lang == .zhHans ? "Instant live switch without restarting" : "零重启全应用实时切换中英双语",
                systemImage: "globe",
                keywords: "language locale chinese english 中文 英文 语言",
                shortcut: nil
            ) { state.l10n.preference = (lang == .zhHans) ? .en : .zhHans },
            .init(
                id: "v.inspector",
                title: nav.effectiveInspectorPresented ? L10n.hideInspector(lang) : L10n.showInspector(lang),
                subtitle: l10n.tr("切换右侧安全详情检查器", "Toggle right-hand details inspector"),
                systemImage: "sidebar.right",
                keywords: "panel details inspector 详情栏 检查器",
                shortcut: "⌘⌥I"
            ) {
                withAnimation(WorkbenchMotion.inspectorToggle(reduceMotion: reduceMotion)) {
                    nav.toggleInspector()
                }
            }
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
        ZStack(alignment: .top) {
            if showsBackdrop {
                Color.black.opacity(theme.isDark ? 0.50 : 0.24)
                    .ignoresSafeArea()
                    .onTapGesture { dismiss() }
            }

            VStack(spacing: 0) {
                searchHeader
                HairlineDivider()
                commandList
            }
            .frame(maxWidth: 540)
            .prismGlassSurface(
                cornerRadius: MeridianMetrics.cardRadius,
                tintOpacity: theme.isDark ? 0.86 : 0.90,
                rimColor: theme.controlBorder.opacity(0.65)
            )
            .prismShadow(.floatingDock)
            .padding(.top, 56)
            .padding(.horizontal, 24)
        }
        .onAppear {
            state.navigation.capturePaletteFocusIfNeeded()
            highlightedIndex = 0
            isQueryFocused = true
        }
        .onChange(of: query) { _, _ in
            withAnimation(WorkbenchMotion.tabSlide(reduceMotion: reduceMotion)) {
                highlightedIndex = 0
            }
        }
        .onKeyPress(.upArrow) { moveSelection(delta: -1); return .handled }
        .onKeyPress(.downArrow) { moveSelection(delta: 1); return .handled }
        .onKeyPress(.return) { executeHighlighted(); return .handled }
        .onKeyPress(.escape) { dismiss(); return .handled }
    }

    private var searchHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(theme.inkTertiary)
            TextField(
                l10n.tr("跳转到功能页、执行扫描或开启小工具…", "Jump to workspace, run scan, or toggle utility…"),
                text: $query
            )
            .textFieldStyle(.plain)
            .font(.system(size: 13.5))
            .foregroundStyle(theme.inkPrimary)
            .focused($isQueryFocused)
            .onSubmit { executeHighlighted() }
            KeycapHint("Esc")
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
    }

    private var commandList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    if filteredCommands.isEmpty {
                        Text(l10n.tr("未找到匹配的命令", "No matching commands"))
                            .workbenchCaption()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    } else {
                        ForEach(Array(filteredCommands.enumerated()), id: \.element.id) { index, cmd in
                            commandRow(cmd, index: index, isHighlighted: index == highlightedIndex)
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
                    withAnimation(WorkbenchMotion.tabSlide(reduceMotion: reduceMotion)) {
                        proxy.scrollTo(filteredCommands[newIndex].id, anchor: .center)
                    }
                }
            }
        }
    }

    private func commandRow(_ cmd: PaletteCommand, index: Int, isHighlighted: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return HStack(spacing: 10) {
            Image(systemName: cmd.systemImage)
                .font(.system(size: 13, weight: isHighlighted ? .semibold : .medium))
                .foregroundStyle(isHighlighted ? theme.primaryInk : theme.inkSecondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1.5) {
                Text(cmd.title)
                    .workbenchBody(weight: .semibold, tint: theme.inkPrimary)
                Text(cmd.subtitle)
                    .workbenchCaption(tint: isHighlighted ? theme.inkSecondary : theme.inkTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let shortcut = cmd.shortcut { KeycapHint(shortcut) }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background {
            if isHighlighted {
                shape
                    .fill(theme.selectionFill)
                    .overlay(shape.strokeBorder(theme.primaryFill.opacity(0.24), lineWidth: 0.75))
                    .matchedGeometryEffect(id: "paletteSelection", in: paletteNamespace)
            }
        }
        .contentShape(shape)
        .onHover { entering in
            guard entering, highlightedIndex != index else { return }
            // Ignore scroll-under-stationary-pointer events immediately after keyboard arrow navigation.
            guard Date().timeIntervalSince(lastKeyboardNavAt) >= 0.22 else { return }
            withAnimation(WorkbenchMotion.tabSlide(reduceMotion: reduceMotion)) {
                highlightedIndex = index
            }
        }
    }

    private func moveSelection(delta: Int) {
        let count = filteredCommands.count
        guard count > 0 else { return }
        lastKeyboardNavAt = Date()
        withAnimation(WorkbenchMotion.tabSlide(reduceMotion: reduceMotion)) {
            highlightedIndex = (highlightedIndex + delta + count) % count
        }
    }

    private func executeHighlighted() {
        guard filteredCommands.indices.contains(highlightedIndex) else { return }
        run(filteredCommands[highlightedIndex])
    }

    private func run(_ command: PaletteCommand) {
        dismiss(restoreFocus: true)
        withAnimation(WorkbenchMotion.stageTransition(reduceMotion: reduceMotion)) {
            command.perform()
        }
    }

    private func dismiss(restoreFocus: Bool = true) {
        withAnimation(WorkbenchMotion.panelSpring(reduceMotion: reduceMotion)) {
            state.navigation.dismissCommandPalette(restoreFocus: restoreFocus)
        }
    }
}
