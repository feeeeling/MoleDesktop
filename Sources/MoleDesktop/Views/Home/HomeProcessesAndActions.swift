import SwiftUI
import MoleDesktopCore

/// Row 3 Lower Deck: Left 58% Top 5 Active Processes (alternating rounded zebra blocks)
/// paired with Right 42% System Care Snapshot card (Spec §2.3 Stage 1).
struct HomeProcessesAndActions: View {
    private enum Layout {
        static let columnSpacing: CGFloat = 10
        static let pidWidth: CGFloat = 58
        static let memoryWidth: CGFloat = 78
        static let cpuWidth: CGFloat = 68
    }

    let processes: [ProcessMetric]
    let optimizeResult: OptimizeScanResult?
    let maintenancePlan: MaintenanceExecutionPlan?
    let onOpenCare: () -> Void
    let onRunCarePreview: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    @State private var isOpenCareHovered = false

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }

    var body: some View {
        GeometryReader { geo in
            let gap: CGFloat = 14
            let leftW = floor((geo.size.width - gap) * 0.57)
            HStack(alignment: .top, spacing: gap) {
                topProcessesCard
                    .frame(width: leftW)
                careSnapshotCard
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(minHeight: 248)
    }

    private var topProcessesCard: some View {
        let visible = Array(processes.prefix(5))
        return PrismCard(padding: 16, cornerRadius: MeridianMetrics.cardRadius, fillHeight: true) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: Layout.columnSpacing) {
                    Text(l10n.tr("活跃进程排行", "Top Active Processes"))
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(theme.inkPrimary)
                    Spacer(minLength: 8)
                    Text("PID")
                        .workbenchCaption(weight: .semibold)
                        .frame(width: Layout.pidWidth, alignment: .trailing)
                    Text(l10n.tr("内存", "Memory"))
                        .workbenchCaption(weight: .semibold)
                        .frame(width: Layout.memoryWidth, alignment: .trailing)
                    Text("CPU")
                        .workbenchCaption(weight: .semibold)
                        .frame(width: Layout.cpuWidth, alignment: .trailing)
                }
                .padding(.horizontal, 8)

                HairlineDivider()

                if visible.isEmpty {
                    Text(l10n.tr("暂未采集到进程排行数据", "No process telemetry available yet."))
                        .workbenchCaption()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                    VStack(spacing: 4) {
                        ForEach(Array(visible.enumerated()), id: \.element.id) { idx, proc in
                            HStack(spacing: Layout.columnSpacing) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(idx == 0 ? theme.primarySoft : theme.inset)
                                        .frame(width: 22, height: 22)
                                    Image(systemName: processSymbol(proc.name))
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(idx == 0 ? theme.primaryInk : theme.inkSecondary)
                                }

                                Text(proc.name)
                                    .font(.system(size: 12.2, weight: .medium))
                                    .foregroundStyle(theme.inkPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)

                                Spacer(minLength: 6)

                                Text("\(proc.pid)")
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundStyle(theme.inkTertiary)
                                    .frame(width: Layout.pidWidth, alignment: .trailing)

                                Text(proc.memoryBytes.map(ByteFormatting.format) ?? String(format: "%.1f%%", proc.memory))
                                    .font(.system(size: 11.8, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(theme.inkSecondary)
                                    .contentTransition(.numericText())
                                    .animation(
                                        WorkbenchMotion.dataMeter(reduceMotion: suppressMotion),
                                        value: proc.memoryBytes ?? Int64((proc.memory * 100).rounded())
                                    )
                                    .frame(width: Layout.memoryWidth, alignment: .trailing)

                                Text(String(format: "%.1f%%", proc.cpu))
                                    .font(.system(size: 12, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(proc.cpu >= 60 ? theme.warningInk : theme.inkPrimary)
                                    .contentTransition(.numericText(value: proc.cpu))
                                    .animation(
                                        WorkbenchMotion.dataMeter(reduceMotion: suppressMotion),
                                        value: proc.cpu
                                    )
                                    .frame(width: Layout.cpuWidth, alignment: .trailing)
                            }
                            .padding(.horizontal, 8)
                            .frame(height: 34)
                            .prismHoverRow(
                                cornerRadius: 8,
                                baseFill: idx.isMultiple(of: 2) ? theme.block : .clear
                            )
                        }
                    }
                }
            }
        }
    }

    private var careSnapshotCard: some View {
        let readyCount = maintenancePlan?.readyTasks.count ?? optimizeResult?.wouldApplyCount ?? 0
        let tasks = Array((optimizeResult?.tasks ?? []).prefix(4))

        return PrismCard(padding: 16, cornerRadius: MeridianMetrics.cardRadius, fillHeight: true) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(l10n.tr("系统日常维护", "System Care"))
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(theme.inkPrimary)
                    Spacer(minLength: 4)
                    if optimizeResult != nil {
                        SemanticStatusPill(
                            readyCount > 0
                                ? l10n.tr("\(readyCount) 项可执行", "\(readyCount) Ready")
                                : l10n.tr("状态健康", "Healthy"),
                            systemImage: readyCount > 0 ? "wrench.and.screwdriver.fill" : "checkmark.circle.fill",
                            tone: readyCount > 0 ? .primary : .healthy
                        )
                    }
                }
                .frame(height: 22)

                HairlineDivider()

                if !tasks.isEmpty {
                    VStack(spacing: 5) {
                        ForEach(tasks) { task in
                            let isBlocked = maintenancePlan?.blockedTasks.contains(where: { $0.id == task.id }) ?? false
                            Button(action: onOpenCare) {
                                HStack(spacing: 8) {
                                    Image(systemName: isBlocked ? "clock.badge.exclamationmark" : (task.outcome == .healthy ? "checkmark.circle.fill" : "sparkles"))
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(isBlocked ? theme.warningInk : (task.outcome == .healthy ? theme.successInk : theme.primaryInk))
                                        .frame(width: 16)

                                    Text(L10n.optimizeTaskTitle(actionID: task.actionID, fallback: task.title, l10n.resolved))
                                        .font(.system(size: 11.8, weight: .medium))
                                        .foregroundStyle(theme.inkPrimary)
                                        .lineLimit(1)
                                        .truncationMode(.tail)

                                    Spacer(minLength: 4)

                                    Group {
                                        if isBlocked {
                                            HStack(spacing: 3.5) {
                                                Image(systemName: "exclamationmark.triangle.fill")
                                                    .font(.system(size: 9, weight: .semibold))
                                                Text(l10n.tr("需关闭应用", "Quit Apps"))
                                                    .font(.system(size: 10, weight: .semibold))
                                            }
                                            .foregroundStyle(theme.warningInk)
                                            .padding(.horizontal, 6.5)
                                            .padding(.vertical, 2)
                                            .background(theme.warningSoft, in: Capsule(style: .continuous))
                                            .overlay(Capsule(style: .continuous).strokeBorder(theme.warningFill.opacity(0.45), lineWidth: 0.75))
                                            .fixedSize()
                                        } else {
                                            Text(L10n.optimizeOutcomeLabel(task.outcome, l10n.resolved))
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .foregroundStyle(task.outcome == .healthy ? theme.successInk : theme.inkSecondary)
                                                .fixedSize()
                                        }
                                    }
                                    .frame(minWidth: 76, alignment: .trailing)
                                }
                                .padding(.horizontal, 8)
                                .frame(height: 30)
                                .prismHoverRow(cornerRadius: 8, baseFill: theme.block)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(
                            l10n.tr(
                                "一键只读检查访达缩略图、DNS 缓存、启动服务与系统数据库状态，全程不自动改动文件。",
                                "Run a read-only check across QuickLook, DNS, LaunchServices, and SQLite databases."
                            )
                        )
                        .workbenchCaption(tint: theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxHeight: .infinity, alignment: .center)
                }

                Spacer(minLength: 0)

                HStack {
                    Button(action: onRunCarePreview) {
                        Label(l10n.tr("重新诊断", "Diagnose"), systemImage: "stethoscope")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(
                        PrismSecondaryButtonStyle(
                            cornerRadius: 7,
                            horizontalPadding: 9,
                            height: 26,
                            surface: .block
                        )
                    )

                    Spacer()

                    Button(action: onOpenCare) {
                        HStack(spacing: 4) {
                            Text(l10n.tr("查看维护", "Open Care"))
                                .font(.system(size: 11.5, weight: .semibold))
                            Text("→")
                                .font(.system(size: 11.5, weight: .semibold))
                                .offset(x: isOpenCareHovered && !suppressMotion ? 2 : 0)
                        }
                    }
                    .buttonStyle(
                        PrismSoftPillButtonStyle(
                            tone: .primary,
                            horizontalPadding: 10,
                            verticalPadding: 5
                        )
                    )
                    .onHover { entering in
                        withAnimation(WorkbenchMotion.hover(entering: entering, reduceMotion: suppressMotion)) {
                            isOpenCareHovered = entering
                        }
                    }
                }
            }
        }
    }

    private func processSymbol(_ name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("xcode") || lower.contains("swift") { return "hammer.fill" }
        if lower.contains("docker") { return "shippingbox.fill" }
        if lower.contains("arc") || lower.contains("safari") || lower.contains("chrome") { return "globe" }
        if lower.contains("windowserver") { return "macwindow" }
        return "app.fill"
    }
}
