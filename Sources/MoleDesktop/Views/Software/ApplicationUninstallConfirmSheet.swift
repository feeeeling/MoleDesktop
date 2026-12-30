import SwiftUI
import AppKit
import MoleDesktopCore

/// Immutable `UninstallExecutionPlan`-driven confirmation sheet (`R3-05`, `R3-09`):
/// - Lists ALL `plan.readyItems` in a scrollable full checklist (zero 5-item truncation!) with confidence badges & Finder/Copy actions.
/// - Surfaces active running-app blockers with Re-check button and disables Confirm while running.
/// - Surfaces Fail-Closed `uninstallProtection` whitelist blockers and any `plan.blockedItems`.
/// - Explicitly warns about preferences/local data impact in Leftovers Only mode.
/// - Locks default focus onto "Cancel".
struct ApplicationUninstallConfirmSheet: View {
    private enum FocusTarget: Hashable { case cancel }

    let plan: UninstallExecutionPlan
    let isExecuting: Bool
    let isCancelling: Bool
    let onRecheck: () -> Void
    let onConfirm: (UninstallExecutionPlan) -> Void
    let onCancel: () -> Void
    let onCancelExecution: () -> Void

    @FocusState private var focusedTarget: FocusTarget?

    private var isFullUninstall: Bool { plan.includesAppBundle }
    private var appBundleItem: UninstallPlannedItem? { plan.readyItems.first { $0.leftover.kind == .appBundle } }
    private var leftoverItems: [UninstallPlannedItem] { plan.readyItems.filter { $0.leftover.kind != .appBundle } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: isFullUninstall ? "exclamationmark.triangle.fill" : "trash.circle.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(isFullUninstall ? WorkbenchPalette.coral : WorkbenchPalette.accent)

                VStack(alignment: .leading, spacing: 2) {
                    Text(isFullUninstall
                         ? "Uninstall \(plan.app.name) & Leftovers to Trash?"
                         : "Move \(plan.app.name) Leftovers to Trash?")
                        .workbenchTitle()
                    Text(isFullUninstall
                         ? "The application bundle and all verified ~/Library paths below will move to macOS Trash."
                         : "The application bundle stays installed; selected ~/Library caches, preferences, and local app data below will move to Trash.")
                        .workbenchCaption(tint: WorkbenchPalette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HairlineDivider()

            if !plan.commitBlockReasons.isEmpty {
                WorkbenchSurfaceCard(padding: 10, fill: WorkbenchPalette.coralSoft) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            SemanticStatusPill(
                                plan.runningInstances.isEmpty ? "Commit Blocked" : "Quit \(plan.app.name) Before Proceeding",
                                systemImage: "exclamationmark.octagon.fill",
                                tone: .danger
                            )
                            Spacer()
                            Button("Re-check", action: onRecheck)
                                .buttonStyle(.plain)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(WorkbenchPalette.coral)
                        }
                        ForEach(Array(plan.commitBlockReasons.enumerated()), id: \.offset) { _, reason in
                            Text(reason.userFacingExplanation)
                                .workbenchCaption(tint: WorkbenchPalette.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            if plan.includesNonExactMatches {
                WorkbenchSurfaceCard(padding: 9, fill: WorkbenchPalette.amberSoft) {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(WorkbenchPalette.amber)
                        Text("This plan includes manually selected Shared or Heuristic paths. Verify each path below before moving to Trash.")
                            .workbenchCaption(tint: WorkbenchPalette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if let bundle = appBundleItem {
                WorkbenchSurfaceCard(padding: 10, fill: WorkbenchPalette.coralSoft) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            SemanticStatusPill("Application Bundle (.app)", systemImage: "app.badge", tone: .danger)
                            Spacer()
                            Text(ByteFormatting.formatCompactGB(bundle.leftover.sizeBytes))
                                .workbenchMonoMetric(.compact, tint: WorkbenchPalette.coral)
                        }
                        Text(bundle.standardizedPath)
                            .workbenchPath(lineLimit: 2)
                            .textSelection(.enabled)
                    }
                }
            }

            WorkbenchSurfaceCard(padding: 10, fill: WorkbenchPalette.surface) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("All Verified ~/Library Paths (\(ByteFormatting.formatCount(leftoverItems.count)))")
                            .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.secondary)
                        Spacer()
                        Text(ByteFormatting.pluralized(plan.readyItems.count, singular: "total item"))
                            .workbenchCaption(weight: .medium, tint: WorkbenchPalette.ink)
                    }

                    if leftoverItems.isEmpty {
                        Text("No ~/Library leftovers included in this plan.")
                            .workbenchCaption(tint: WorkbenchPalette.muted)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 5) {
                                ForEach(leftoverItems) { item in
                                    HStack(spacing: 6) {
                                        VStack(alignment: .leading, spacing: 1) {
                                            HStack(spacing: 5) {
                                                Text(item.leftover.kind.rawValue)
                                                    .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink)
                                                confidenceBadge(item.leftover.confidence)
                                            }
                                            Text(item.standardizedPath)
                                                .workbenchPath(lineLimit: 1)
                                        }
                                        Spacer(minLength: 8)
                                        Text(ByteFormatting.format(item.leftover.sizeBytes))
                                            .workbenchCaption(weight: .medium, tint: WorkbenchPalette.secondary)
                                            .fixedSize()
                                    }
                                    .contextMenu {
                                        Button("Reveal in Finder") { StoragePathActions.revealInFinder(item.standardizedPath) }
                                        Button("Copy Path") { StoragePathActions.copyPath(item.standardizedPath) }
                                    }
                                }
                            }
                        }
                        .frame(maxHeight: 150)
                    }

                    HairlineDivider()
                    HStack {
                        Text("Total Moving to Trash").workbenchBody(weight: .semibold)
                        Spacer()
                        Text("\(ByteFormatting.formatCompactGB(plan.readyBytes)) (\(ByteFormatting.format(plan.readyBytes)))")
                            .workbenchMonoMetric(.section, tint: isFullUninstall ? WorkbenchPalette.coral : WorkbenchPalette.accentText)
                    }
                }
            }

            if !plan.blockedItems.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Blocked by Protection or Identity Check (\(ByteFormatting.formatCount(plan.blockedItems.count)))")
                        .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.amber)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(plan.blockedItems) { blocked in
                                Text("• \(URL(fileURLWithPath: blocked.path).lastPathComponent): \(blocked.reason.userFacingExplanation)")
                                    .workbenchCaption(tint: WorkbenchPalette.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxHeight: 80)
                }
            }

            Text("File identities, running status, and uninstall protection rules are re-verified right before moving to macOS Trash.")
                .workbenchCaption(tint: WorkbenchPalette.muted)

            HStack(spacing: 10) {
                Spacer()
                Button(action: isExecuting ? onCancelExecution : onCancel) {
                    Text(isExecuting ? (isCancelling ? "Cancelling…" : "Cancel Remaining") : "Cancel")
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
                .disabled(isCancelling)
                .focused($focusedTarget, equals: .cancel)
                .keyboardShortcut(.cancelAction)

                let canSubmit = plan.canCommit && !isExecuting
                Button { onConfirm(plan) } label: {
                    Text(isExecuting
                         ? (isCancelling ? "Stopping…" : "Moving to Trash…")
                         : (isFullUninstall
                            ? "Move App & Leftovers to Trash (\(ByteFormatting.formatCompactGB(plan.readyBytes)))"
                            : "Move Leftovers to Trash (\(ByteFormatting.formatCompactGB(plan.readyBytes)))"))
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(canSubmit ? (isFullUninstall ? WorkbenchPalette.onDestructive : WorkbenchPalette.onAction) : WorkbenchPalette.muted)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(
                            canSubmit
                                ? (isFullUninstall ? WorkbenchPalette.destructiveFill : WorkbenchPalette.actionFill)
                                : WorkbenchPalette.inset,
                            in: RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
            }
        }
        .padding(18)
        .frame(width: 540)
        .background(WorkbenchPalette.canvas)
        .interactiveDismissDisabled(isExecuting)
        .onAppear { focusedTarget = .cancel }
        .onKeyPress(.escape) {
            if isExecuting { onCancelExecution() } else { onCancel() }
            return .handled
        }
    }

    @ViewBuilder
    private func confidenceBadge(_ confidence: LeftoverMatchConfidence) -> some View {
        switch confidence {
        case .exact:
            Text("Exact").workbenchCaption(weight: .medium, tint: WorkbenchPalette.accentText)
        case .sharedOrGroup:
            Text("Shared").workbenchCaption(weight: .semibold, tint: WorkbenchPalette.amber)
        case .heuristic:
            Text("Heuristic").workbenchCaption(weight: .semibold, tint: WorkbenchPalette.amber)
        }
    }
}
