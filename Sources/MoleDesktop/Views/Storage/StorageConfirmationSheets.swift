import SwiftUI
import AppKit
import MoleDesktopCore

private enum TrashConfirmFocus: Hashable { case cancel }

/// Immutable `CleanExecutionPlan`-driven Trash-First confirmation sheet with full bilingual copy & Meridian tokens.
struct StorageTrashConfirmSheet: View {
    let plan: CleanExecutionPlan
    let isExecuting: Bool
    let isCancelling: Bool
    let completedCount: Int
    let totalCount: Int
    let onCancel: () -> Void
    let onCancelExecution: () -> Void
    let onConfirmTrash: (CleanExecutionPlan) -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @FocusState private var focused: TrashConfirmFocus?

    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }

    var body: some View {
        let sizeStr = ByteFormatting.format(plan.readyBytes)
        let safeTotal = max(1, totalCount)
        let progressFraction = min(1.0, max(0.0, Double(completedCount) / Double(safeTotal)))

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: plan.whitelistLoadError != nil ? "xmark.shield.fill" : "trash.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(plan.whitelistLoadError != nil ? theme.dangerInk : theme.primaryInk)
                    .frame(width: 36, height: 36)
                    .background(
                        plan.whitelistLoadError != nil ? theme.dangerSoft : theme.primarySoft,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        l10n.tr(
                            "确认将 \(plan.readyCount) 个项目（\(sizeStr)）移至废纸篓？",
                            "Move \(plan.readyCount) Items (\(sizeStr)) to Trash?"
                        )
                    )
                    .workbenchTitle()
                    Text(
                        l10n.tr(
                            "已锁定物理文件指纹（inode），移入废纸篓后仍可在访达中还原。",
                            "File identities (inodes) are frozen; items remain recoverable in Finder Trash."
                        )
                    )
                    .workbenchCaption()
                }
            }

            HairlineDivider()

            if let wlError = plan.whitelistLoadError {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        SemanticStatusPill(
                            l10n.tr("保护白名单读取失败 · 已熔断", "Whitelist Unreadable · Fail-Closed"),
                            systemImage: "xmark.octagon.fill",
                            tone: .danger
                        )
                        Spacer()
                        Button {
                            StoragePathActions.revealInFinder(wlError.filePath)
                        } label: {
                            Text(l10n.tr("定位配置文件", "Reveal Config"))
                                .font(.system(size: 11.2, weight: .semibold))
                        }
                        .buttonStyle(PrismSoftPillButtonStyle(tone: .danger, horizontalPadding: 9, verticalPadding: 3.5))
                    }
                    Text(wlError.errorDescription ?? l10n.tr("保护白名单无法读取，已暂停清理操作。", "Cleanup blocked because protection rules could not be read."))
                        .workbenchCaption(tint: theme.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .background(theme.dangerSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            PrismCard(padding: 12, cornerRadius: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    summaryRow(
                        l10n.tr("即将移至废纸篓", "Ready to move to Trash"),
                        value: "\(l10n.count(plan.readyCount, zhUnit: "项", enSingular: "item")) · \(sizeStr)",
                        tint: theme.inkPrimary
                    )
                    summaryRow(
                        l10n.tr("保护与还原机制", "Destination"),
                        value: l10n.tr("macOS 废纸篓（可逆 · 物理指纹校验）", "macOS Trash (Reversible · Inode Verified)"),
                        tint: theme.primaryInk
                    )
                    if !plan.blockedItems.isEmpty {
                        summaryRow(
                            l10n.tr("提交前已拦截", "Intercepted before commit"),
                            value: l10n.tr("\(plan.blockedItems.count) 项受保护", "\(plan.blockedItems.count) blocked"),
                            tint: theme.warningInk
                        )
                    }
                }
            }

            if !plan.readyItems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(l10n.tr("已核验的待移动路径（\(ByteFormatting.formatCount(plan.readyItems.count))）", "Verified Paths (\(ByteFormatting.formatCount(plan.readyItems.count)))"))
                        .workbenchCaption(weight: .semibold, tint: theme.inkSecondary)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 3) {
                            ForEach(plan.readyItems) { item in
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.fileName).workbenchCaption(weight: .semibold, tint: theme.inkPrimary).lineLimit(1)
                                        Text(item.standardizedPath).workbenchPath(lineLimit: 1)
                                    }
                                    Spacer(minLength: 8)
                                    Text(ByteFormatting.format(item.sizeBytes))
                                        .workbenchMonoMetric(.compact, tint: theme.inkSecondary)
                                        .fixedSize()
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .prismHoverRow(cornerRadius: 6)
                                .contextMenu {
                                    Button(L10n.revealInFinder(l10n.resolved)) { StoragePathActions.revealInFinder(item.standardizedPath) }
                                    Button(L10n.copyPath(l10n.resolved)) { StoragePathActions.copyPath(item.standardizedPath) }
                                }
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxHeight: 150)
                    .background(theme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.cardOpticalStroke, lineWidth: 1))
                }
            }

            if !plan.blockedItems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(l10n.tr("已安全拦截项目（\(ByteFormatting.formatCount(plan.blockedItems.count))）", "Blocked Items (\(ByteFormatting.formatCount(plan.blockedItems.count)))"))
                        .workbenchCaption(weight: .semibold, tint: theme.warningInk)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(plan.blockedItems) { item in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(URL(fileURLWithPath: item.path).lastPathComponent)
                                        .workbenchCaption(weight: .semibold, tint: theme.inkPrimary)
                                    Text(item.reason.userFacingExplanation)
                                        .workbenchCaption(tint: theme.inkSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(10)
                    }
                    .frame(maxHeight: 108)
                    .background(theme.warningSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            if isExecuting {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 7) {
                        PrismScanningRing(size: 15, lineWidth: 2)
                        Text(isCancelling ? l10n.tr("正在停止剩余任务…", "Stopping after current item…") : l10n.tr("正在安全移至废纸篓…", "Moving verified items to Trash…"))
                            .workbenchCaption(weight: .semibold, tint: theme.inkPrimary)
                        Spacer()
                        Text("\(completedCount) / \(safeTotal)")
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(theme.primaryInk)
                            .contentTransition(.numericText(value: Double(completedCount)))
                            .animation(WorkbenchMotion.dataMeter(reduceMotion: effectiveReduceMotion), value: completedCount)
                    }

                    GeometryReader { proxy in
                        let barWidth = max(0, proxy.size.width * CGFloat(progressFraction))
                        ZStack(alignment: .leading) {
                            Capsule(style: .continuous)
                                .fill(theme.inset)
                            Capsule(style: .continuous)
                                .fill(theme.primaryFill)
                                .frame(width: barWidth)
                                .animation(WorkbenchMotion.dataMeter(reduceMotion: effectiveReduceMotion), value: progressFraction)
                        }
                    }
                    .frame(height: 6)
                }
                .transition(effectiveReduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }

            HairlineDivider()

            HStack(spacing: 10) {
                Spacer()
                Button(action: isExecuting ? onCancelExecution : onCancel) {
                    Text(
                        isExecuting
                            ? (isCancelling ? l10n.tr("正在取消…", "Cancelling…") : l10n.tr("取消剩余项", "Cancel Remaining"))
                            : L10n.cancel(l10n.resolved)
                    )
                    .font(.system(size: 12.5, weight: .semibold))
                }
                .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 8, horizontalPadding: 14, height: 32, surface: .block))
                .disabled(isCancelling)
                .focused($focused, equals: .cancel)
                .keyboardShortcut(.defaultAction)

                Button { onConfirmTrash(plan) } label: {
                    Text(
                        plan.canCommit
                            ? l10n.tr("移至废纸篓（\(sizeStr)）", "Move \(plan.readyCount) to Trash (\(sizeStr))")
                            : l10n.tr("无法执行", "Cannot Move")
                    )
                    .font(.system(size: 12.5, weight: .semibold))
                    .monospacedDigit()
                }
                .buttonStyle(PrismPrimaryButtonStyle(tone: .safeTrash, cornerRadius: 8, horizontalPadding: 14, height: 32))
                .disabled(!plan.canCommit || isExecuting)
            }
        }
        .padding(20)
        .frame(width: 530)
        .background(theme.page)
        .animation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion), value: isExecuting)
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
