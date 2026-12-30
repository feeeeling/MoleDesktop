import SwiftUI
import MoleDesktopCore

/// Clean inset-grouped maintenance row without per-row borders or redundant green badges.
/// Routine states stay quiet plain text; only open-app blocked or failed tasks receive semantic pills.
struct MaintenanceTaskRow: View {
    let task: OptimizeTaskItem
    let isBlockedByOpenApps: Bool
    let isSelected: Bool
    let isExcludedLocally: Bool
    let onToggleSelect: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            leadingControl

            Image(systemName: taskSymbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isBlockedByOpenApps ? WorkbenchPalette.amber : WorkbenchPalette.secondary)
                .frame(width: 20, height: 20)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(task.title).workbenchBody(weight: .medium).lineLimit(1)
                    if let est = task.estimatedBytes, est > 0 {
                        Text(ByteFormatting.format(est))
                            .workbenchCaption(weight: .semibold, tint: isBlockedByOpenApps ? WorkbenchPalette.amber : WorkbenchPalette.accentText)
                            .fixedSize()
                    }
                }
                Text(mergedDetailLine)
                    .workbenchCaption(tint: WorkbenchPalette.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 10)
            trailingStatus
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(isBlockedByOpenApps ? WorkbenchPalette.amberSoft.opacity(0.45) : .clear)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var leadingControl: some View {
        if task.outcome == .wouldApply {
            Button(action: onToggleSelect) {
                if isBlockedByOpenApps {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(WorkbenchPalette.amber)
                        .frame(width: 16, height: 16)
                } else {
                    let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
                    ZStack {
                        shape
                            .fill(isSelected ? WorkbenchPalette.accent : WorkbenchPalette.canvas)
                            .frame(width: 14, height: 14)
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(WorkbenchPalette.onAction)
                        } else {
                            shape.strokeBorder(WorkbenchPalette.outline, lineWidth: 1.5)
                                .frame(width: 14, height: 14)
                        }
                    }
                    .frame(width: 16, height: 16)
                }
            }
            .buttonStyle(.plain)
            .disabled(isBlockedByOpenApps)
            .help(isBlockedByOpenApps ? "Close open apps before running SQLite compaction" : "Toggle task inclusion")
            .accessibilityLabel(isBlockedByOpenApps ? "\(task.title) deferred until apps close" : "Toggle \(task.title)")
            .accessibilityValue(isBlockedByOpenApps ? "Blocked" : (isSelected ? "Included" : "Excluded"))
        } else if task.outcome == .failed {
            Image(systemName: "xmark.octagon.fill")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(WorkbenchPalette.coral)
                .frame(width: 16, height: 16)
        } else {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(WorkbenchPalette.accent)
                .frame(width: 16, height: 16)
        }
    }

    private var mergedDetailLine: String {
        let prefix: String
        if task.outcome == .healthy { prefix = "Read-only check" }
        else if task.outcome == .failed { prefix = "Failed" }
        else if isBlockedByOpenApps { prefix = "Quit open apps first" }
        else if isExcludedLocally { prefix = "Excluded locally (persist to whitelist to skip in CLI batch)" }
        else { prefix = "Safe · Non-destructive" }
        return "\(prefix) · \(task.description)"
    }

    private var taskSymbol: String {
        if task.requiresClosedDatabaseApps { return "cylinder.split.1x2" }
        let lower = "\(task.actionID) \(task.title)".lowercased()
        if lower.contains("quicklook") || lower.contains("cache_refresh") || lower.contains("thumbnail") { return "photo.on.rectangle" }
        if lower.contains("dns") || lower.contains("network") { return "network" }
        if lower.contains("spotlight") { return "magnifyingglass" }
        if lower.contains("saved") || lower.contains("state") { return "clock.arrow.circlepath" }
        return "wrench.and.screwdriver"
    }

    @ViewBuilder
    private var trailingStatus: some View {
        if isBlockedByOpenApps {
            SemanticStatusPill("Deferred · Quit Apps", systemImage: "pause.circle.fill", tone: .caution)
        } else {
            switch task.outcome {
            case .wouldApply:
                Text(isSelected ? "Ready" : "Excluded")
                    .workbenchCaption(weight: .medium, tint: isSelected ? WorkbenchPalette.secondary : WorkbenchPalette.amber)
                    .fixedSize(horizontal: true, vertical: false)
            case .applied:
                Text("Applied")
                    .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.accentText)
            case .healthy:
                Text("Healthy")
                    .workbenchCaption(weight: .medium, tint: WorkbenchPalette.accentText)
            case .attention:
                SemanticStatusPill("Needs Review", systemImage: "exclamationmark.triangle", tone: .caution)
            case .skipped:
                Text("Skipped").workbenchCaption(tint: WorkbenchPalette.muted)
            case .unavailable:
                Text("Unavailable").workbenchCaption(tint: WorkbenchPalette.muted)
            case .failed:
                SemanticStatusPill("Failed", systemImage: "xmark.octagon.fill", tone: .danger)
            }
        }
    }
}

/// Immutable `MaintenanceExecutionPlan`-driven confirmation sheet (`R3-01`, `R3-10`):
/// - Eliminates `max(1, readyTaskCount)` — disables Apply whenever `plan.canCommit == false` or 0 ready tasks.
/// - Truthfully discloses `cliBatchAllNonWhitelisted` blockers (running database apps or unpersisted exclusions)
///   with one-click "Persist Exclusions to Whitelist" and live "Re-check" actions.
/// - Lists ALL ready, excluded, and blocked tasks in a scrollable view.
/// - Default focus locked onto "Cancel".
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

    @FocusState private var focusedTarget: FocusTarget?

    private var readyCount: Int { plan.readyTasks.count }
    private var hasScopeDrift: Bool {
        plan.commitBlockReasons.contains {
            if case .staleDryRunScopeChanged = $0 { return true }
            return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: plan.canCommit ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(plan.canCommit ? WorkbenchPalette.accent : WorkbenchPalette.amber)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Apply Safe System Optimizations?").workbenchTitle()
                    Text(plan.scopeCapability == .cliBatchAllNonWhitelisted
                         ? "Mole CLI runs all non-whitelisted maintenance tasks as one verified batch."
                         : "Applies the verified subset of maintenance tasks listed below.")
                        .workbenchCaption(tint: WorkbenchPalette.secondary)
                }
            }

            HairlineDivider()

            if !plan.commitBlockReasons.isEmpty {
                WorkbenchSurfaceCard(padding: 10, fill: WorkbenchPalette.amberSoft) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            SemanticStatusPill("Pre-Commit Scope Check Required", systemImage: "exclamationmark.triangle.fill", tone: .caution)
                            Spacer()
                            Button("Re-check", action: onRecheck)
                                .buttonStyle(.plain)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(WorkbenchPalette.amber)
                        }
                        ForEach(Array(plan.commitBlockReasons.enumerated()), id: \.offset) { _, reason in
                            Text("• \(reason.userFacingExplanation)")
                                .workbenchCaption(tint: WorkbenchPalette.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if hasScopeDrift {
                            Button {
                                onRefreshPreview()
                            } label: {
                                Label("Re-run Maintenance Preview", systemImage: "arrow.clockwise")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(WorkbenchPalette.onAction)
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(WorkbenchPalette.actionFill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 2)
                        }

                        let persistableIDs = (plan.excludedTasks + plan.blockedTasks).map(\.actionID)
                        if !persistableIDs.isEmpty && plan.scopeCapability == .cliBatchAllNonWhitelisted {
                            Button {
                                onPersistExclusions(persistableIDs)
                            } label: {
                                Label("Exclude Blocked/Unchecked Tasks in Maintenance Whitelist", systemImage: "shield.lefthalf.filled")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(WorkbenchPalette.ink)
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(WorkbenchPalette.canvas, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(WorkbenchPalette.outline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 2)
                        }
                    }
                }
            }

            WorkbenchSurfaceCard(padding: 10, fill: WorkbenchPalette.surface) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Ready Tasks (\(ByteFormatting.formatCount(readyCount)))")
                            .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.secondary)
                        Spacer()
                        if plan.readyEstimatedBytes > 0 {
                            Text("Est. \(ByteFormatting.format(plan.readyEstimatedBytes))")
                                .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.accentText)
                        }
                    }

                    if plan.readyTasks.isEmpty {
                        Text("No maintenance tasks are ready to apply.")
                            .workbenchCaption(tint: WorkbenchPalette.muted)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(plan.readyTasks) { item in
                                    HStack(spacing: 6) {
                                        Image(systemName: "checkmark.circle").font(.system(size: 11)).foregroundStyle(WorkbenchPalette.accent)
                                        Text(item.title).workbenchBody(weight: .medium).lineLimit(1)
                                        Spacer()
                                        if let est = item.estimatedBytes, est > 0 {
                                            Text(ByteFormatting.format(est)).workbenchCaption(tint: WorkbenchPalette.secondary)
                                        }
                                    }
                                }
                            }
                        }
                        .frame(maxHeight: 140)
                    }
                }
            }

            if !plan.blockedTasks.isEmpty || !plan.excludedTasks.isEmpty {
                WorkbenchSurfaceCard(padding: 10, fill: WorkbenchPalette.surface) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Not Included in Ready Set")
                            .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.secondary)
                        ForEach(plan.blockedTasks) { item in
                            Text("• Deferred (apps open): \(item.title)")
                                .workbenchCaption(tint: WorkbenchPalette.amber)
                        }
                        ForEach(plan.excludedTasks) { item in
                            Text("• Unchecked locally: \(item.title)")
                                .workbenchCaption(tint: WorkbenchPalette.amber)
                        }
                    }
                }
            }

            Text("Active browser/database apps and Maintenance Protection Whitelist rules are re-verified right before launching maintenance.")
                .workbenchCaption(tint: WorkbenchPalette.muted)

            HStack(spacing: 10) {
                Spacer()
                Button(action: isExecuting ? onCancelExecution : onCancel) {
                    Text(isExecuting ? "Cancel Maintenance" : "Cancel")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WorkbenchPalette.ink)
                        .padding(.horizontal, 16).padding(.vertical, 7)
                        .background(WorkbenchPalette.inset, in: RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
                                .strokeBorder(WorkbenchPalette.accent, lineWidth: focusedTarget == .cancel ? 2 : 0)
                        )
                }
                .buttonStyle(.plain)
                .focused($focusedTarget, equals: .cancel)
                .keyboardShortcut(.cancelAction)

                let canSubmit = plan.canCommit && readyCount > 0 && !isExecuting
                Button { onConfirm(plan) } label: {
                    Text(isExecuting
                         ? "Applying…"
                         : (readyCount > 0
                            ? "Apply \(ByteFormatting.pluralized(readyCount, singular: "Safe Optimization"))"
                            : "No Tasks Ready"))
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(canSubmit ? WorkbenchPalette.onAction : WorkbenchPalette.muted)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(
                            canSubmit ? WorkbenchPalette.actionFill : WorkbenchPalette.inset,
                            in: RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
            }
        }
        .padding(18)
        .frame(width: 510)
        .background(WorkbenchPalette.canvas)
        .interactiveDismissDisabled(isExecuting)
        .onAppear { focusedTarget = .cancel }
        .onKeyPress(.escape) {
            if isExecuting { onCancelExecution() } else { onCancel() }
            return .handled
        }
    }
}
