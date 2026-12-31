import SwiftUI
import AppKit
import MoleDesktopCore

/// Immutable `UninstallExecutionPlan`-driven confirmation sheet with full bilingual copy (`R3-05`, `R3-09`).
struct ApplicationUninstallConfirmSheet: View {
    private enum FocusTarget: Hashable { case cancel }

    let plan: UninstallExecutionPlan
    let isExecuting: Bool
    let isCancelling: Bool
    let onRecheck: () -> Void
    let onConfirm: (UninstallExecutionPlan) -> Void
    let onCancel: () -> Void
    let onCancelExecution: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @FocusState private var focusedTarget: FocusTarget?

    private var motionDisabled: Bool { reduceMotion || isOffscreenCapture }
    private var isFullUninstall: Bool { plan.includesAppBundle }
    private var appBundleItem: UninstallPlannedItem? { plan.readyItems.first { $0.leftover.kind == .appBundle } }
    private var leftoverItems: [UninstallPlannedItem] { plan.readyItems.filter { $0.leftover.kind != .appBundle } }

    var body: some View {
        let sizeStr = ByteFormatting.format(plan.readyBytes)

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: isFullUninstall ? "exclamationmark.triangle.fill" : "trash.circle.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(isFullUninstall ? theme.dangerInk : theme.primaryInk)
                    .frame(width: 36, height: 36)
                    .background(
                        isFullUninstall ? theme.dangerSoft : theme.primarySoft,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        isFullUninstall
                            ? l10n.tr("确认卸载 \(plan.app.name) 及其关联数据（\(sizeStr)）？", "Uninstall \(plan.app.name) and Data (\(sizeStr))?")
                            : l10n.tr("确认清理 \(plan.app.name) 的关联残留（\(sizeStr)）？", "Move \(plan.app.name) Leftovers (\(sizeStr)) to Trash?")
                    )
                    .workbenchTitle()
                    Text(
                        isFullUninstall
                            ? l10n.tr("应用本体与下方已核验的 ~/Library 路径将移至废纸篓，可在访达中还原。", "App bundle and verified ~/Library paths will move to macOS Trash.")
                            : l10n.tr("保留主程序，仅将勾选的 ~/Library 缓存与数据移至废纸篓。", "App bundle stays installed; checked ~/Library items will move to Trash.")
                    )
                    .workbenchCaption(tint: theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            HairlineDivider()

            if !plan.commitBlockReasons.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        SemanticStatusPill(
                            plan.runningInstances.isEmpty
                                ? l10n.tr("提交已拦截", "Commit Blocked")
                                : l10n.tr("请先退出 \(plan.app.name)", "Quit \(plan.app.name) First"),
                            systemImage: "exclamationmark.octagon.fill",
                            tone: .danger
                        )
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
                        Text(reason.userFacingExplanation)
                            .workbenchCaption(tint: theme.inkPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(11)
                .background(theme.dangerSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(theme.dangerInk.opacity(0.28), lineWidth: 1)
                )
                .transition(
                    motionDisabled
                        ? .opacity
                        : .move(edge: .top).combined(with: .opacity)
                )
            }

            if plan.includesNonExactMatches {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(theme.warningInk)
                    Text(
                        l10n.tr(
                            "本次操作包含手动勾选的「共享容器」或「名称推测」路径，请逐项确认后再执行。",
                            "Includes manually checked Shared or Heuristic paths. Verify each path below before continuing."
                        )
                    )
                    .workbenchCaption(tint: theme.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .background(theme.warningSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(theme.warningInk.opacity(0.28), lineWidth: 1)
                )
                .transition(
                    motionDisabled
                        ? .opacity
                        : .move(edge: .top).combined(with: .opacity)
                )
            }

            if let bundle = appBundleItem {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        SemanticStatusPill(l10n.tr("应用本体 (.app)", "Application Bundle (.app)"), systemImage: "app.badge", tone: .danger)
                        Spacer()
                        Text(ByteFormatting.format(bundle.leftover.sizeBytes))
                            .workbenchMonoMetric(.compact, tint: theme.dangerInk)
                            .contentTransition(.numericText(value: Double(bundle.leftover.sizeBytes)))
                    }
                    Text(bundle.standardizedPath).workbenchPath(lineLimit: 2).textSelection(.enabled)
                }
                .padding(11)
                .background(theme.dangerSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            PrismCard(padding: 12, cornerRadius: 12) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(l10n.tr("已核验的 ~/Library 路径（\(leftoverItems.count)）", "Verified ~/Library Paths (\(leftoverItems.count))"))
                            .workbenchCaption(weight: .semibold, tint: theme.inkSecondary)
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(leftoverItems.count)))
                        Spacer()
                        Text(l10n.count(plan.readyItems.count, zhUnit: "项", enSingular: "item"))
                            .workbenchCaption(weight: .semibold, tint: theme.inkPrimary)
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(plan.readyItems.count)))
                    }

                    if !leftoverItems.isEmpty {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 5) {
                                ForEach(leftoverItems) { item in
                                    HStack(spacing: 6) {
                                        VStack(alignment: .leading, spacing: 1) {
                                            HStack(spacing: 5) {
                                                Text(L10n.leftoverKindLabel(item.leftover.kind, l10n.resolved))
                                                    .workbenchCaption(weight: .semibold, tint: theme.inkPrimary)
                                                Text(L10n.confidenceLabel(item.leftover.confidence, l10n.resolved))
                                                    .workbenchCaption(
                                                        weight: .semibold,
                                                        tint: item.leftover.confidence == .exact ? theme.primaryInk : theme.warningInk
                                                    )
                                            }
                                            Text(item.standardizedPath).workbenchPath(lineLimit: 1)
                                        }
                                        Spacer(minLength: 8)
                                        Text(ByteFormatting.format(item.leftover.sizeBytes))
                                            .workbenchCaption(weight: .medium, tint: theme.inkSecondary)
                                            .monospacedDigit()
                                            .fixedSize()
                                    }
                                }
                            }
                        }
                        .frame(maxHeight: 148)
                    }

                    HairlineDivider()

                    HStack {
                        Text(l10n.tr("总计移至废纸篓", "Total Moving to Trash")).workbenchBody(weight: .semibold)
                        Spacer()
                        Text(sizeStr)
                            .workbenchMonoMetric(.section, tint: isFullUninstall ? theme.dangerInk : theme.primaryInk)
                            .contentTransition(.numericText(value: Double(plan.readyBytes)))
                            .animation(WorkbenchMotion.dataMeter(reduceMotion: motionDisabled), value: plan.readyBytes)
                    }
                }
            }

            HStack(spacing: 10) {
                Spacer()
                Button(action: isExecuting ? onCancelExecution : onCancel) {
                    Text(isExecuting ? l10n.tr("停止剩余项", "Cancel Remaining") : L10n.cancel(l10n.resolved))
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
                .disabled(isCancelling)
                .focused($focusedTarget, equals: .cancel)
                .keyboardShortcut(.cancelAction)

                let canSubmit = plan.canCommit && !isExecuting
                Button { onConfirm(plan) } label: {
                    HStack(spacing: 6) {
                        if isExecuting {
                            PrismScanningRing(
                                size: 13,
                                lineWidth: 1.8,
                                tint: isFullUninstall ? theme.onDangerFill : theme.onPrimaryFill
                            )
                        }
                        Text(
                            isExecuting
                                ? l10n.tr("正在移至废纸篓…", "Moving to Trash…")
                                : (isFullUninstall
                                   ? l10n.tr("确认卸载并移至废纸篓（\(sizeStr)）", "Move App & Leftovers to Trash (\(sizeStr))")
                                   : l10n.tr("确认清理残留（\(sizeStr)）", "Move Leftovers to Trash (\(sizeStr))"))
                        )
                        .font(.system(size: 12.5, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    }
                }
                .buttonStyle(
                    PrismPrimaryButtonStyle(
                        tone: isFullUninstall ? .destructiveUninstall : .safeTrash,
                        cornerRadius: 8,
                        horizontalPadding: 14,
                        height: 34
                    )
                )
                .disabled(!canSubmit)
            }
        }
        .padding(20)
        .frame(width: 540)
        .background(theme.page)
        .animation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled), value: plan.commitBlockReasons.count)
        .animation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled), value: plan.canCommit)
        .interactiveDismissDisabled(isExecuting)
        .onAppear { focusedTarget = .cancel }
        .onKeyPress(.escape) {
            if isExecuting { onCancelExecution() } else { onCancel() }
            return .handled
        }
    }
}
