import SwiftUI
import MoleDesktopCore

/// Clean inset-grouped maintenance row with `PrismGlyphBadge`, localized 19-task dictionary,
/// permanent exclude shortcut, and honest running-app deferral indicator.
struct MaintenanceTaskRow: View {
    let task: OptimizeTaskItem
    let isBlockedByOpenApps: Bool
    let isSelected: Bool
    let isExcludedLocally: Bool
    let onToggleSelect: () -> Void
    var onExcludePermanently: (() -> Void)? = nil

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var isHovered = false

    private var motionDisabled: Bool { reduceMotion || isOffscreenCapture }

    var body: some View {
        HStack(alignment: .center, spacing: 11) {
            leadingControl

            PrismGlyphBadge(taskSymbol, tone: taskGlyphTone, size: 28, iconSize: 13)

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 7) {
                    Text(L10n.optimizeTaskTitle(actionID: task.actionID, fallback: task.title, l10n.resolved))
                        .workbenchBody(weight: .semibold)
                        .lineLimit(1)

                    if let est = task.estimatedBytes, est > 0 {
                        Text(ByteFormatting.format(est))
                            .font(.system(size: 10.5, weight: .bold))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(est)))
                            .foregroundStyle(isBlockedByOpenApps ? theme.warningInk : theme.primaryInk)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(isBlockedByOpenApps ? theme.warningSoft : theme.primarySoft, in: Capsule(style: .continuous))
                            .fixedSize()
                    }
                }

                Text(L10n.optimizeTaskDescription(actionID: task.actionID, fallback: task.description, l10n.resolved))
                    .workbenchCaption(tint: theme.inkSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 10)

            // Zero-displacement reserved trailing action slot for permanent exclusion
            if task.outcome == .wouldApply, let onExcludePermanently {
                Button(action: onExcludePermanently) {
                    Text(l10n.tr("排除", "Exclude"))
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                }
                .buttonStyle(PrismSoftPillButtonStyle(tone: .neutral, horizontalPadding: 8, verticalPadding: 3.5))
                .frame(width: 60, alignment: .trailing)
                .opacity(isHovered ? 1.0 : 0.0)
                .allowsHitTesting(isHovered)
                .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: motionDisabled), value: isHovered)
                .help(l10n.tr("将此项永久添加到维护排除名单", "Add to Care Exclusions"))
            }

            trailingStatus
                .frame(minWidth: 96, alignment: .trailing)
                .animation(WorkbenchMotion.tabSlide(reduceMotion: motionDisabled), value: isSelected)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .prismHoverRow(
            isSelected: false,
            isChecked: task.outcome == .wouldApply && !isBlockedByOpenApps && isSelected,
            cornerRadius: 8,
            baseFill: isBlockedByOpenApps ? theme.warningSoft.opacity(0.45) : .clear,
            onHoverChanged: { entering in
                isHovered = entering
            }
        )
    }

    @ViewBuilder
    private var leadingControl: some View {
        if task.outcome == .wouldApply {
            if isBlockedByOpenApps {
                Image(systemName: "lock.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.warningInk)
                    .frame(width: 16, height: 16)
            } else {
                Toggle("", isOn: Binding(get: { isSelected }, set: { _ in onToggleSelect() }))
                    .labelsHidden()
                    .toggleStyle(WorkbenchCheckboxToggleStyle())
                    .frame(width: 16, height: 16)
            }
        } else if task.outcome == .failed {
            Image(systemName: "xmark.octagon.fill")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(theme.dangerInk)
                .frame(width: 16, height: 16)
        } else {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(theme.successInk)
                .frame(width: 16, height: 16)
        }
    }

    private var taskGlyphTone: PrismGlyphTone {
        if task.requiresClosedDatabaseApps { return .data }
        let lower = task.actionID.lowercased()
        if lower.contains("network") { return .connection }
        if lower.contains("cache") || lower.contains("saved") { return .settings }
        return .system
    }

    private var taskSymbol: String {
        if task.requiresClosedDatabaseApps { return "cylinder.split.1x2" }
        let lower = "\(task.actionID) \(task.title)".lowercased()
        if lower.contains("quicklook") || lower.contains("cache_refresh") || lower.contains("thumbnail") { return "photo.on.rectangle" }
        if lower.contains("dns") || lower.contains("network") { return "network" }
        if lower.contains("spotlight") { return "magnifyingglass" }
        if lower.contains("saved") || lower.contains("state") { return "clock.arrow.circlepath" }
        if lower.contains("disk") || lower.contains("verify") { return "checkmark.shield" }
        return "wrench.and.screwdriver"
    }

    @ViewBuilder
    private var trailingStatus: some View {
        if isBlockedByOpenApps {
            SemanticStatusPill(l10n.tr("需关闭应用", "Quit Apps"), systemImage: "pause.circle.fill", tone: .caution)
        } else {
            switch task.outcome {
            case .wouldApply:
                SemanticStatusPill(
                    isSelected ? L10n.optimizeOutcomeLabel(.wouldApply, l10n.resolved) : l10n.tr("已取消勾选", "Unchecked"),
                    systemImage: isSelected ? "sparkles" : "minus.circle",
                    tone: isSelected ? .primary : .caution
                )
            case .applied:
                SemanticStatusPill(L10n.optimizeOutcomeLabel(.applied, l10n.resolved), systemImage: "checkmark.circle.fill", tone: .healthy)
            case .healthy:
                SemanticStatusPill(L10n.optimizeOutcomeLabel(.healthy, l10n.resolved), systemImage: "checkmark.seal.fill", tone: .healthy)
            case .attention:
                SemanticStatusPill(L10n.optimizeOutcomeLabel(.attention, l10n.resolved), systemImage: "exclamationmark.triangle", tone: .caution)
            case .skipped:
                Text(L10n.optimizeOutcomeLabel(.skipped, l10n.resolved)).workbenchCaption()
            case .unavailable:
                Text(L10n.optimizeOutcomeLabel(.unavailable, l10n.resolved)).workbenchCaption()
            case .failed:
                SemanticStatusPill(L10n.optimizeOutcomeLabel(.failed, l10n.resolved), systemImage: "xmark.octagon.fill", tone: .danger)
            }
        }
    }
}

/// Immutable `MaintenanceExecutionPlan`-driven confirmation sheet (`R3-01`, `R3-10`).
struct MaintenanceConfirmSheet: View {
    private enum FocusTarget: Hashable { case cancel }

    let plan: MaintenanceExecutionPlan
    let isExecuting: Bool
    let onRecheck: () -> Void
    let onRefreshPreview: () -> Void
    let onPersistExclusions: ([String]) -> Void
    let onConfirm: (MaintenanceExecutionPlan) -> Void
    let onCancel: () -> Void
    let onCancelExecution: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @FocusState private var focusedTarget: FocusTarget?

    private var motionDisabled: Bool { reduceMotion || isOffscreenCapture }
    private var readyCount: Int { plan.readyTasks.count }
    private var hasScopeDrift: Bool {
        plan.commitBlockReasons.contains {
            if case .staleDryRunScopeChanged = $0 { return true }
            return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: plan.canCommit ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(plan.canCommit ? theme.primaryInk : theme.warningInk)
                    .frame(width: 36, height: 36)
                    .background(plan.canCommit ? theme.primarySoft : theme.warningSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .animation(WorkbenchMotion.themeCrossfade(reduceMotion: motionDisabled), value: plan.canCommit)

                VStack(alignment: .leading, spacing: 2) {
                    Text(l10n.tr("确认执行安全系统维护？", "Apply Safe System Care?")).workbenchTitle()
                    Text(
                        l10n.tr(
                            "引擎将作为单一安全批次运行全部未排除的就绪维护项。",
                            "Mole engine applies all non-excluded ready tasks in one verified batch."
                        )
                    )
                    .workbenchCaption(tint: theme.inkSecondary)
                }
            }

            HairlineDivider()

            if !plan.commitBlockReasons.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        SemanticStatusPill(l10n.tr("执行前范围检查未通过", "Pre-Commit Scope Check Required"), systemImage: "exclamationmark.triangle.fill", tone: .caution)
                        Spacer()
                        Button {
                            withAnimation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled)) {
                                onRecheck()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.clockwise").font(.system(size: 10.5, weight: .semibold))
                                Text(l10n.tr("重新检测", "Re-check")).font(.system(size: 11.2, weight: .semibold))
                            }
                        }
                        .buttonStyle(
                            PrismSecondaryButtonStyle(
                                cornerRadius: 7,
                                horizontalPadding: 10,
                                height: 26,
                                surface: .card
                            )
                        )
                    }
                    ForEach(Array(plan.commitBlockReasons.enumerated()), id: \.offset) { _, reason in
                        Text("• \(reason.userFacingExplanation)")
                            .workbenchCaption(tint: theme.inkPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if hasScopeDrift {
                        Button(action: onRefreshPreview) {
                            Label(l10n.tr("重新执行诊断预览", "Re-run Care Diagnosis"), systemImage: "arrow.clockwise")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .buttonStyle(
                            PrismPrimaryButtonStyle(
                                tone: .safeTrash,
                                cornerRadius: 7,
                                horizontalPadding: 11,
                                height: 28
                            )
                        )
                    }

                    let persistableIDs = (plan.excludedTasks + plan.blockedTasks).map(\.actionID)
                    if !persistableIDs.isEmpty && plan.scopeCapability == .cliBatchAllNonWhitelisted {
                        Button {
                            withAnimation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled)) {
                                onPersistExclusions(persistableIDs)
                            }
                        } label: {
                            Label(
                                l10n.tr("将延后/取消勾选的任务写入维护排除名单", "Save Deferred / Unchecked Tasks to Care Exclusions"),
                                systemImage: "shield.lefthalf.filled"
                            )
                            .font(.system(size: 11.5, weight: .semibold))
                        }
                        .buttonStyle(
                            PrismSecondaryButtonStyle(
                                cornerRadius: 7,
                                horizontalPadding: 11,
                                height: 28,
                                surface: .card
                            )
                        )
                    }
                }
                .padding(11)
                .background(theme.warningSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(theme.warningInk.opacity(0.30), lineWidth: 1)
                )
                .transition(
                    motionDisabled
                        ? .opacity
                        : .move(edge: .top).combined(with: .opacity)
                )
            }

            PrismCard(padding: 12, cornerRadius: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(l10n.tr("就绪维护项（\(readyCount)）", "Ready Tasks (\(readyCount))"))
                            .workbenchCaption(weight: .semibold, tint: theme.inkSecondary)
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(readyCount)))
                            .animation(WorkbenchMotion.dataMeter(reduceMotion: motionDisabled), value: readyCount)
                        Spacer()
                        if plan.readyEstimatedBytes > 0 {
                            Text(l10n.tr("预计释放 \(ByteFormatting.format(plan.readyEstimatedBytes))", "Est. \(ByteFormatting.format(plan.readyEstimatedBytes))"))
                                .workbenchCaption(weight: .semibold, tint: theme.primaryInk)
                                .monospacedDigit()
                                .contentTransition(.numericText(value: Double(plan.readyEstimatedBytes)))
                                .animation(WorkbenchMotion.dataMeter(reduceMotion: motionDisabled), value: plan.readyEstimatedBytes)
                        }
                    }

                    if plan.readyTasks.isEmpty {
                        Text(l10n.tr("当前没有可执行的维护任务。", "No maintenance tasks are ready to apply.")).workbenchCaption()
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(plan.readyTasks) { item in
                                    HStack(spacing: 6) {
                                        Image(systemName: "checkmark.circle").font(.system(size: 11)).foregroundStyle(theme.primaryInk)
                                        Text(L10n.optimizeTaskTitle(actionID: item.actionID, fallback: item.title, l10n.resolved))
                                            .workbenchBody(weight: .medium)
                                            .lineLimit(1)
                                        Spacer()
                                        if let est = item.estimatedBytes, est > 0 {
                                            Text(ByteFormatting.format(est))
                                                .workbenchCaption(tint: theme.inkSecondary)
                                                .monospacedDigit()
                                        }
                                    }
                                }
                            }
                        }
                        .frame(maxHeight: 140)
                    }
                }
            }

            HStack(spacing: 10) {
                Spacer()
                Button(action: isExecuting ? onCancelExecution : onCancel) {
                    Text(isExecuting ? l10n.tr("取消维护", "Cancel Maintenance") : L10n.cancel(l10n.resolved))
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .buttonStyle(
                    PrismSecondaryButtonStyle(
                        cornerRadius: 8,
                        horizontalPadding: 14,
                        height: 34,
                        surface: .block
                    )
                )
                .focused($focusedTarget, equals: .cancel)
                .keyboardShortcut(.cancelAction)

                let canSubmit = plan.canCommit && readyCount > 0 && !isExecuting
                Button { onConfirm(plan) } label: {
                    HStack(spacing: 6) {
                        if isExecuting {
                            PrismScanningRing(size: 13, lineWidth: 1.8, tint: theme.onPrimaryFill)
                        }
                        Text(
                            isExecuting
                                ? l10n.tr("正在执行…", "Applying…")
                                : l10n.tr("执行 \(readyCount) 项安全维护", "Apply \(readyCount) Optimizations")
                        )
                        .font(.system(size: 12.5, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(readyCount)))
                        .animation(WorkbenchMotion.dataMeter(reduceMotion: motionDisabled), value: readyCount)
                    }
                    .frame(minWidth: 168)
                }
                .buttonStyle(
                    PrismPrimaryButtonStyle(
                        tone: .safeTrash,
                        cornerRadius: 8,
                        horizontalPadding: 14,
                        height: 34
                    )
                )
                .disabled(!canSubmit)
            }
        }
        .padding(20)
        .frame(width: 520)
        .background(theme.page)
        .animation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled), value: plan.canCommit)
        .animation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled), value: plan.commitBlockReasons.count)
        .interactiveDismissDisabled(isExecuting)
        .onAppear { focusedTarget = .cancel }
        .onKeyPress(.escape) {
            if isExecuting { onCancelExecution() } else { onCancel() }
            return .handled
        }
    }
}
