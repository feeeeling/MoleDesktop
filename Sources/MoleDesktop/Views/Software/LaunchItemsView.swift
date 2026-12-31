import SwiftUI
import AppKit
import MoleDesktopCore

/// Apps · Startup Items Radar pinning orphaned (`.missing`) and unreadable (`.unreadable`) plists to top (`R3-21`).
struct LaunchItemsView: View {
    let store: SoftwareMaintenanceStore
    @Binding var searchText: String
    var isSearchFocused: FocusState<Bool>.Binding

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    private var motionDisabled: Bool { reduceMotion || isOffscreenCapture }

    private var filteredAgents: [LaunchAgentEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let sorted = store.sortedLaunchAgents
        guard !q.isEmpty else { return sorted }
        return sorted.filter {
            $0.label.localizedCaseInsensitiveContains(q)
                || $0.plistPath.localizedCaseInsensitiveContains(q)
                || ($0.program?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    private var focusedAgent: LaunchAgentEntry? {
        if let id = store.focusedLaunchAgentID, let match = filteredAgents.first(where: { $0.id == id }) {
            return match
        }
        return filteredAgents.first
    }

    var body: some View {
        VStack(spacing: 10) {
            if !store.attentionLaunchAgents.isEmpty {
                attentionSafetyBanner
                    .padding(.horizontal, 20)
                    .transition(
                        motionDisabled
                            ? .opacity
                            : .move(edge: .top).combined(with: .opacity)
                    )
            }

            if store.isLoadingLaunchAgents {
                VStack(spacing: 12) {
                    PrismScanningRing(size: 26, lineWidth: 2.4)
                    Text(l10n.tr("正在检查当前用户与全局启动项…", "Inspecting User & System LaunchAgents…")).workbenchCaption()
                    Button { store.cancelLaunchAgentsLoad() } label: {
                        Text(L10n.cancel(l10n.resolved))
                            .font(.system(size: 11.8, weight: .medium))
                    }
                    .buttonStyle(
                        PrismSecondaryButtonStyle(
                            cornerRadius: MeridianMetrics.controlRadius,
                            horizontalPadding: 12,
                            height: 28,
                            surface: .card
                        )
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredAgents.isEmpty {
                emptyOrErrorView
            } else {
                GeometryReader { geo in
                    let leftWidth = min(460, max(320, floor(geo.size.width * 0.50)))
                    HStack(alignment: .top, spacing: 14) {
                        agentsListCard(items: filteredAgents)
                            .frame(width: leftWidth)

                        if let agent = focusedAgent {
                            ZStack {
                                attributionInspector(for: agent)
                                    .id(agent.id)
                                    .transition(motionDisabled ? .identity : .opacity)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .animation(WorkbenchMotion.stageTransition(reduceMotion: motionDisabled), value: agent.id)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                }
            }
        }
        .animation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled), value: store.attentionLaunchAgents.isEmpty)
        .animation(WorkbenchMotion.stageTransition(reduceMotion: motionDisabled), value: store.isLoadingLaunchAgents)
    }

    private var attentionSafetyBanner: some View {
        let count = store.attentionLaunchAgents.count
        let firstAttention = store.attentionLaunchAgents.first
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        return HStack(spacing: 10) {
            SemanticStatusPill(
                l10n.tr("\(count) 项异常已置顶", "\(count) Needs Review"),
                systemImage: "exclamationmark.triangle.fill",
                tone: .caution
            )
            Text(
                l10n.tr(
                    "已自动置顶目标可执行文件丢失（孤儿 plist）或配置无法读取的启动项。请核实归属后在访达中定位处理。",
                    "Pinned to top: orphaned plists with missing binaries or unreadable configs. Inspect and reveal in Finder."
                )
            )
            .workbenchCaption(tint: theme.inkPrimary)
            .lineLimit(2)
            Spacer(minLength: 6)

            if let first = firstAttention, focusedAgent?.id != first.id {
                Button {
                    withAnimation(WorkbenchMotion.stageTransition(reduceMotion: motionDisabled)) {
                        searchText = ""
                        store.focusedLaunchAgentID = first.id
                    }
                } label: {
                    Text(l10n.tr("查看首项", "Focus First"))
                        .font(.system(size: 11.2, weight: .semibold))
                }
                .buttonStyle(PrismSoftPillButtonStyle(tone: .caution, horizontalPadding: 9, verticalPadding: 4.5))
            }

            Button { store.reloadLaunchAgents() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.clockwise").font(.system(size: 10.5, weight: .semibold))
                    Text(l10n.tr("重新检测", "Re-check")).font(.system(size: 11.2, weight: .semibold))
                }
            }
            .buttonStyle(
                PrismSecondaryButtonStyle(
                    cornerRadius: 7,
                    horizontalPadding: 9,
                    height: 26,
                    surface: .card
                )
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(theme.warningSoft, in: shape)
        .overlay(shape.strokeBorder(theme.warningInk.opacity(0.28), lineWidth: 1))
    }

    private func agentsListCard(items: [LaunchAgentEntry]) -> some View {
        let shape = RoundedRectangle(cornerRadius: MeridianMetrics.controlRadius, style: .continuous)
        let focused = isSearchFocused.wrappedValue
        let borderColor = focused ? theme.primaryFill : theme.controlBorder.opacity(0.6)
        let borderWidth: CGFloat = focused ? 1.8 : (contrast == .increased ? 1.4 : 0.9)

        return PrismCard(padding: 0, cornerRadius: MeridianMetrics.cardRadius, fillHeight: true) {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11.5))
                            .foregroundStyle(focused ? theme.primaryInk : theme.inkTertiary)
                        TextField(
                            l10n.tr("搜索启动项标识、plist 路径或目标程序…", "Filter launch agents by label, path, or binary…"),
                            text: $searchText
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.inkPrimary)
                        .focused(isSearchFocused)
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: {
                                Image(systemName: "xmark.circle.fill").font(.system(size: 11.5)).foregroundStyle(theme.inkTertiary)
                            }
                            .buttonStyle(.plain)
                        } else {
                            KeycapHint("⌘F")
                        }
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 28)
                    .background(theme.block, in: shape)
                    .overlay(shape.strokeBorder(borderColor, lineWidth: borderWidth))
                    .animation(WorkbenchMotion.hover(entering: focused, reduceMotion: motionDisabled), value: focused)

                    Text("\(filteredAgents.count)/\(store.launchAgents.count)")
                        .workbenchCaption(weight: .semibold)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(WorkbenchMotion.dataMeter(reduceMotion: motionDisabled), value: filteredAgents.count)
                        .fixedSize()
                        .frame(minWidth: 44, alignment: .trailing)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

                HairlineDivider()

                let activeID = focusedAgent?.id
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, agent in
                            let selected = activeID == agent.id
                            LaunchAgentRowView(
                                agent: agent,
                                isSelected: selected,
                                statusSymbol: statusSymbol(for: agent.binaryStatus),
                                statusTint: statusTint(for: agent.binaryStatus),
                                onSelect: {
                                    withAnimation(WorkbenchMotion.stageTransition(reduceMotion: motionDisabled)) {
                                        store.focusedLaunchAgentID = agent.id
                                    }
                                },
                                onRevealInFinder: { store.revealLaunchAgentInFinder(agent) }
                            )

                            if idx < items.count - 1 {
                                let nextAgent = items[idx + 1]
                                let hideDivider = selected || activeID == nextAgent.id
                                HairlineDivider()
                                    .padding(.leading, 38)
                                    .padding(.trailing, 10)
                                    .opacity(hideDivider ? 0 : 1)
                            }
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: MeridianMetrics.cardRadius, style: .continuous))
        }
    }

    private func attributionInspector(for agent: LaunchAgentEntry) -> some View {
        let status = agent.binaryStatus
        let statusTone: WorkbenchStatusTone = status == .verified ? .healthy : (status == .unreadable || status == .missing ? .danger : .caution)

        return PrismCard(padding: 16, cornerRadius: MeridianMetrics.cardRadius, fillHeight: true) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(agent.label).workbenchTitle()
                            Text(
                                agent.scope.lowercased().contains("user")
                                    ? l10n.tr("当前用户启动项 (~/Library/LaunchAgents)", "User LaunchAgent")
                                    : l10n.tr("系统全局启动项 (/Library/LaunchAgents)", "Global LaunchAgent")
                            )
                            .workbenchCaption(weight: .medium, tint: theme.inkSecondary)
                        }
                        Spacer()
                        SemanticStatusPill(
                            L10n.launchAgentStatusLabel(status, l10n.resolved),
                            systemImage: statusSymbol(for: status),
                            tone: statusTone
                        )
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(l10n.tr("诊断说明", "Status Explanation")).workbenchSection()
                        Text(statusExplanation(for: agent))
                            .workbenchCaption(tint: theme.inkPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        status == .missing || status == .unreadable ? theme.dangerSoft : theme.block,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )

                    PrismBlock(padding: 12, cornerRadius: 10) {
                        VStack(alignment: .leading, spacing: 10) {
                            detailField(
                                l10n.tr("配置文件路径 (.plist)", "Plist Location"),
                                value: PathFormatting.abbreviatingHome(agent.plistPath),
                                fullHelp: agent.plistPath
                            )
                            HairlineDivider()
                            detailField(
                                l10n.tr("指向的可执行程序", "Referenced Executable"),
                                value: agent.program.map { PathFormatting.abbreviatingHome($0) } ?? l10n.tr("未指定或无法读取", "Not specified"),
                                fullHelp: agent.program
                            )
                        }
                    }

                    HStack(spacing: 8) {
                        Button { store.revealLaunchAgentInFinder(agent) } label: {
                            Label(l10n.tr("在访达中定位 .plist 文件", "Reveal .plist in Finder"), systemImage: "arrow.up.forward.square")
                                .font(.system(size: 12.2, weight: .semibold))
                        }
                        .buttonStyle(
                            PrismPrimaryButtonStyle(
                                tone: .safeTrash,
                                cornerRadius: 8,
                                horizontalPadding: 14,
                                height: 34
                            )
                        )

                        Button { StoragePathActions.copyPath(agent.plistPath) } label: {
                            Label(L10n.copyPath(l10n.resolved), systemImage: "doc.on.doc")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .buttonStyle(
                            PrismSecondaryButtonStyle(
                                cornerRadius: 8,
                                horizontalPadding: 12,
                                height: 34,
                                surface: .block
                            )
                        )
                    }
                }
            }
        }
    }

    private func statusExplanation(for agent: LaunchAgentEntry) -> String {
        switch agent.binaryStatus {
        case .verified:
            return l10n.tr(
                "目标可执行文件存在于磁盘并具备执行权限 (+x)。为防止破坏正在使用的后台同步或更新服务，启动项雷达保持只读审查。",
                "Target executable exists on disk with +x permissions. Launch Items Radar stays safely read-only."
            )
        case .missing:
            return l10n.tr(
                "此 .plist 指向的目标可执行程序在磁盘上已不存在，通常属于已删除软件留下的孤儿启动项。建议在访达中确认后手动移至废纸篓。",
                "The referenced executable could not be found on disk — likely an orphaned helper from a removed app. Reveal the .plist in Finder to remove safely."
            )
        case .notExecutable:
            return l10n.tr("目标文件存在但缺少可执行权限 (+x)，launchd 无法直接运行。", "Target file exists but lacks executable permissions (+x).")
        case .unknown:
            return l10n.tr("目标路径为相对路径或受系统权限限制，暂无法核实可执行状态。", "Target path is relative or permission-restricted.")
        case .unreadable:
            return l10n.tr("此属性列表 (.plist) 无法解析或权限不足，请在访达中查看文件完整性。", "This plist file could not be read or parsed.")
        }
    }

    @ViewBuilder
    private var emptyOrErrorView: some View {
        WorkbenchEmptyState(
            systemImage: "bolt.horizontal.circle",
            title: l10n.tr("未找到匹配的启动项", "No Matching Launch Items"),
            message: l10n.tr("清空搜索条件或重新扫描 ~/Library/LaunchAgents。", "Clear search filter or reload LaunchAgents."),
            actionTitle: L10n.refresh(l10n.resolved),
            action: { searchText = ""; store.reloadLaunchAgents() }
        )
    }

    private func statusSymbol(for status: LaunchAgentBinaryStatus) -> String {
        switch status {
        case .verified: return "checkmark.circle.fill"
        case .missing, .notExecutable: return "exclamationmark.triangle.fill"
        case .unknown: return "questionmark.circle.fill"
        case .unreadable: return "xmark.octagon.fill"
        }
    }

    private func statusTint(for status: LaunchAgentBinaryStatus) -> Color {
        switch status {
        case .verified: return theme.successInk
        case .missing, .unreadable: return theme.dangerInk
        case .notExecutable, .unknown: return theme.warningInk
        }
    }

    private func detailField(_ label: String, value: String, fullHelp: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).workbenchCaption(weight: .semibold, tint: theme.inkSecondary)
            Text(value)
                .workbenchPath(lineLimit: 3)
                .textSelection(.enabled)
                .help(fullHelp ?? value)
        }
    }
}

/// Zero-displacement LaunchAgent list row with `.prismHoverRow` and tactile Finder reveal slot.
private struct LaunchAgentRowView: View {
    let agent: LaunchAgentEntry
    let isSelected: Bool
    let statusSymbol: String
    let statusTint: Color
    let onSelect: () -> Void
    let onRevealInFinder: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var isHovered = false

    private var motionDisabled: Bool { reduceMotion || isOffscreenCapture }
    private var needsAttention: Bool { agent.binaryStatus != .verified }

    var body: some View {
        let rowShape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        HStack(spacing: 9) {
            Image(systemName: statusSymbol)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(statusTint)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    ZStack(alignment: .leading) {
                        Text(agent.label)
                            .workbenchBody(weight: .semibold)
                            .lineLimit(1)
                            .hidden()
                        Text(agent.label)
                            .workbenchBody(weight: isSelected ? .semibold : .medium)
                            .lineLimit(1)
                    }
                    if needsAttention {
                        SemanticStatusPill(
                            L10n.launchAgentStatusLabel(agent.binaryStatus, l10n.resolved),
                            systemImage: "exclamationmark.triangle.fill",
                            tone: agent.binaryStatus == .missing || agent.binaryStatus == .unreadable ? .danger : .caution
                        )
                    }
                }
                HStack(spacing: 6) {
                    SemanticStatusPill(
                        agent.scope.lowercased().contains("user")
                            ? l10n.tr("当前用户", "User Agent")
                            : l10n.tr("系统全局", "Global Agent"),
                        systemImage: "person.crop.circle",
                        tone: .neutral
                    )
                    if agent.runAtLoad {
                        SemanticStatusPill(l10n.tr("登录自启", "RunAtLoad"), systemImage: "play.fill", tone: .healthy)
                    }
                    if agent.keepAlive {
                        SemanticStatusPill(l10n.tr("常驻守护", "KeepAlive"), systemImage: "arrow.triangle.2.circlepath", tone: .neutral)
                    }
                }
            }

            Spacer(minLength: 4)

            Button(action: onRevealInFinder) {
                Image(systemName: "arrow.up.forward.square")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(PrismIconButtonStyle(size: 26, cornerRadius: 7))
            .frame(width: 26, height: 26)
            .opacity(isHovered || isSelected ? 1.0 : 0.42)
            .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: motionDisabled), value: isHovered)
            .help(L10n.revealInFinder(l10n.resolved))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .prismHoverRow(
            isSelected: isSelected,
            cornerRadius: 8,
            baseFill: needsAttention ? theme.dangerSoft.opacity(0.38) : .clear,
            onHoverChanged: { entering in
                isHovered = entering
            }
        )
        .contentShape(rowShape)
        .onTapGesture {
            onSelect()
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
