import SwiftUI
import AppKit
import MoleDesktopCore

private enum TrashConfirmFocus: Hashable { case cancel }

/// Immutable `CleanExecutionPlan`-driven Trash-First confirmation sheet (`R3-02`, `R3-03`, `R3-04`, `R3-07`).
/// - Displays exact `plan.readyCount` and `plan.readyBytes` (never mutable live selection bytes).
/// - Surfaces Fail-Closed `plan.whitelistLoadError` blocking all execution when rules cannot be read.
/// - Lists ALL `plan.readyItems` and ALL `plan.blockedItems` in scrollable sections (zero 5/8-item truncation).
/// - Shows real determinate `ProgressView` while executing and supports clean mid-batch cancellation.
/// - Locks default keyboard focus onto Cancel.
struct StorageTrashConfirmSheet: View {
    let plan: CleanExecutionPlan
    let isExecuting: Bool
    let isCancelling: Bool
    let completedCount: Int
    let totalCount: Int
    let onCancel: () -> Void
    let onCancelExecution: () -> Void
    let onConfirmTrash: (CleanExecutionPlan) -> Void

    @FocusState private var focused: TrashConfirmFocus?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: plan.whitelistLoadError != nil ? "xmark.shield.fill" : "trash")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(plan.whitelistLoadError != nil ? WorkbenchPalette.coral : WorkbenchPalette.accent)
                    .frame(width: 32, height: 32)
                    .background(
                        plan.whitelistLoadError != nil ? WorkbenchPalette.coralSoft : WorkbenchPalette.accentSoft,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text("Move Verified \(plan.source.rawValue) to Trash?").workbenchTitle()
                    Text("Frozen plan · items remain recoverable in macOS Trash until emptied.").workbenchCaption()
                }
            }

            HairlineDivider()

            if let wlError = plan.whitelistLoadError {
                WorkbenchSurfaceCard(padding: 12, fill: WorkbenchPalette.coralSoft) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            SemanticStatusPill("Protection Whitelist Unreadable · Blocked", systemImage: "xmark.octagon.fill", tone: .danger)
                            Spacer()
                            Button("Reveal Config") {
                                StoragePathActions.revealInFinder(wlError.filePath)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(WorkbenchPalette.coral)
                        }
                        Text(wlError.errorDescription ?? "Cleanup is blocked because protection rules could not be safely read.")
                            .workbenchCaption(tint: WorkbenchPalette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            WorkbenchSurfaceCard(padding: 12, fill: WorkbenchPalette.surface) {
                VStack(alignment: .leading, spacing: 8) {
                    summaryRow(
                        "Ready to move to Trash",
                        value: "\(ByteFormatting.pluralized(plan.readyCount, singular: "item")) · \(ByteFormatting.format(plan.readyBytes))",
                        tint: WorkbenchPalette.ink
                    )
                    summaryRow("Source", value: plan.source.rawValue, tint: WorkbenchPalette.secondary)
                    summaryRow("Destination", value: "macOS Trash (Reversible · Identity Verified)", tint: WorkbenchPalette.accentText)
                    if !plan.blockedItems.isEmpty {
                        summaryRow(
                            "Intercepted before commit",
                            value: "\(ByteFormatting.pluralized(plan.blockedItems.count, singular: "item")) blocked",
                            tint: WorkbenchPalette.amber
                        )
                    }
                }
            }

            if !plan.readyItems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Verified Paths to Move (\(ByteFormatting.formatCount(plan.readyItems.count)))")
                        .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.secondary)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 5) {
                            ForEach(plan.readyItems) { item in
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.fileName)
                                            .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink)
                                            .lineLimit(1)
                                        Text(item.standardizedPath)
                                            .workbenchPath(lineLimit: 1)
                                    }
                                    Spacer(minLength: 8)
                                    Text(ByteFormatting.format(item.sizeBytes))
                                        .workbenchMonoMetric(.compact, tint: WorkbenchPalette.secondary)
                                        .fixedSize()
                                }
                                .contextMenu {
                                    Button("Reveal in Finder") { StoragePathActions.revealInFinder(item.standardizedPath) }
                                    Button("Copy Path") { StoragePathActions.copyPath(item.standardizedPath) }
                                }
                            }
                        }
                        .padding(8)
                    }
                    .frame(maxHeight: 148)
                    .background(WorkbenchPalette.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(WorkbenchPalette.hairlineSubtle, lineWidth: 1)
                    )
                }
            }

            if !plan.blockedItems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Blocked Items (\(ByteFormatting.formatCount(plan.blockedItems.count)))")
                        .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.amber)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(plan.blockedItems) { item in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(URL(fileURLWithPath: item.path).lastPathComponent)
                                        .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink)
                                    Text(item.reason.userFacingExplanation)
                                        .workbenchCaption(tint: WorkbenchPalette.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(8)
                    }
                    .frame(maxHeight: 112)
                    .background(WorkbenchPalette.amberSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }

            if isExecuting {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(isCancelling ? "Stopping after current item…" : "Moving verified items to Trash…")
                            .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink)
                        Spacer()
                        Text("\(completedCount) / \(max(1, totalCount))")
                            .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.secondary)
                    }
                    ProgressView(value: Double(completedCount), total: Double(max(1, totalCount)))
                        .progressViewStyle(.linear)
                        .tint(WorkbenchPalette.accent)
                }
            }

            HairlineDivider()

            HStack(spacing: 10) {
                Spacer()
                Button(action: isExecuting ? onCancelExecution : onCancel) {
                    Text(isExecuting ? (isCancelling ? "Cancelling…" : "Cancel Remaining") : "Cancel")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WorkbenchPalette.ink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(WorkbenchPalette.inset, in: RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isCancelling)
                .focused($focused, equals: .cancel)
                .keyboardShortcut(.defaultAction)

                Button { onConfirmTrash(plan) } label: {
                    Text(plan.canCommit ? "Move \(plan.readyCount) to Trash (\(ByteFormatting.format(plan.readyBytes)))" : "Cannot Move")
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(plan.canCommit && !isExecuting ? WorkbenchPalette.onAction : WorkbenchPalette.muted)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            plan.canCommit && !isExecuting ? WorkbenchPalette.actionFill : WorkbenchPalette.inset,
                            in: RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!plan.canCommit || isExecuting)
            }
        }
        .padding(18)
        .frame(width: 520)
        .background(WorkbenchPalette.canvas)
        .interactiveDismissDisabled(isExecuting)
        .onAppear { focused = .cancel }
        .onKeyPress(.escape) {
            if isExecuting { onCancelExecution() } else { onCancel() }
            return .handled
        }
    }

    private func summaryRow(_ label: String, value: String, tint: Color) -> some View {
        HStack {
            Text(label).workbenchCaption()
            Spacer()
            Text(value).workbenchCaption(weight: .semibold, tint: tint)
        }
    }
}
