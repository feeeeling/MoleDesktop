import SwiftUI
import MoleDesktopCore

/// Non-silent feedback banner + scrollable outcomes audit for Software & Uninstall operations.
struct SoftwareFeedbackStrip: View {
    let banner: WorkbenchFeedbackBanner
    let outcomes: [SafeTrashOutcome]
    var showPermissionActions: Bool = false
    var showFullDiskAccessAction: Bool = false
    var isRetryingWithAdmin: Bool = false
    var onRetryWithAdmin: (() -> Void)? = nil
    var onOpenAppManagement: (() -> Void)? = nil
    var onOpenFullDiskAccess: (() -> Void)? = nil
    let onDismiss: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var showOutcomesAudit = false

    private var motionDisabled: Bool { reduceMotion || isOffscreenCapture }

    private var hasExpandableItems: Bool {
        !outcomes.isEmpty || banner.details.count > 1
    }

    private var statusTone: WorkbenchStatusTone {
        switch banner.tone {
        case .error: return .danger
        case .warning: return .caution
        case .success: return .healthy
        case .info: return .neutral
        }
    }

    var body: some View {
        let isWarn = banner.tone == .warning || banner.tone == .error
        let fg = banner.tone == .error ? theme.dangerInk : (isWarn ? theme.warningInk : theme.successInk)
        let bg = banner.tone == .error ? theme.dangerSoft : (isWarn ? theme.warningSoft : theme.successSoft)
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: isWarn ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(fg)
                VStack(alignment: .leading, spacing: 1) {
                    Text(banner.message).workbenchCaption(weight: .semibold, tint: theme.inkPrimary)
                    if let detail = banner.detail, !detail.isEmpty, !showOutcomesAudit {
                        Text(detail).workbenchCaption(tint: theme.inkSecondary).lineLimit(2)
                    }
                }
                Spacer()
                if hasExpandableItems {
                    let count = max(outcomes.count, banner.details.count)
                    Button {
                        withAnimation(WorkbenchMotion.disclosure(opening: !showOutcomesAudit, reduceMotion: motionDisabled)) {
                            showOutcomesAudit.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(
                                showOutcomesAudit
                                    ? l10n.tr("收起明细", "Hide Details")
                                    : l10n.tr("查看明细 (\(count))", "Details (\(count))")
                            )
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(count)))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8.5, weight: .bold))
                                .rotationEffect(.degrees(showOutcomesAudit ? 180 : 0))
                                .animation(
                                    WorkbenchMotion.disclosure(opening: showOutcomesAudit, reduceMotion: motionDisabled),
                                    value: showOutcomesAudit
                                )
                        }
                    }
                    .buttonStyle(PrismSoftPillButtonStyle(tone: statusTone, horizontalPadding: 8.5, verticalPadding: 3.5))
                }
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .semibold))
                }
                .buttonStyle(PrismIconButtonStyle(size: 22, cornerRadius: 6))
                .help(L10n.close(l10n.resolved))
            }

            if showPermissionActions {
                HStack(spacing: 8) {
                    if let onRetryWithAdmin {
                        Button(action: onRetryWithAdmin) {
                            HStack(spacing: 5) {
                                if isRetryingWithAdmin {
                                    PrismScanningRing(size: 10.5, lineWidth: 1.5)
                                } else {
                                    Image(systemName: "lock.open.fill")
                                        .font(.system(size: 10, weight: .semibold))
                                }
                                Text(
                                    isRetryingWithAdmin
                                        ? l10n.tr("正在管理员提权移至废纸篓…", "Moving to Trash as Admin…")
                                        : l10n.tr("以管理员权限重试", "Retry as Admin")
                                )
                                .font(.system(size: 11, weight: .semibold))
                            }
                        }
                        .buttonStyle(PrismSoftPillButtonStyle(tone: .caution, horizontalPadding: 9, verticalPadding: 4))
                        .disabled(isRetryingWithAdmin)
                    }

                    if let onOpenAppManagement {
                        Button(action: onOpenAppManagement) {
                            HStack(spacing: 4.5) {
                                Image(systemName: "gearshape.fill")
                                    .font(.system(size: 10, weight: .semibold))
                                Text(l10n.tr("打开「应用管理」权限", "Open App Management"))
                                    .font(.system(size: 11, weight: .medium))
                            }
                        }
                        .buttonStyle(
                            PrismSecondaryButtonStyle(
                                cornerRadius: 7,
                                horizontalPadding: 9,
                                height: 24,
                                surface: .card
                            )
                        )
                    }

                    if showFullDiskAccessAction, let onOpenFullDiskAccess {
                        Button(action: onOpenFullDiskAccess) {
                            HStack(spacing: 4.5) {
                                Image(systemName: "externaldrive.badge.checkmark")
                                    .font(.system(size: 10, weight: .semibold))
                                Text(l10n.tr("完全磁盘访问权限", "Full Disk Access"))
                                    .font(.system(size: 11, weight: .medium))
                            }
                        }
                        .buttonStyle(
                            PrismSecondaryButtonStyle(
                                cornerRadius: 7,
                                horizontalPadding: 9,
                                height: 24,
                                surface: .card
                            )
                        )
                    }

                    Spacer(minLength: 0)
                }
                .padding(.top, 2)

                SystemPermissionAppDragGuideView(style: .standardBanner)
                    .padding(.top, 2)
            }

            if showOutcomesAudit && hasExpandableItems {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        if !outcomes.isEmpty {
                            ForEach(Array(outcomes.enumerated()), id: \.offset) { _, outcome in
                                HStack(spacing: 6) {
                                    Image(systemName: outcome.didMoveToTrash ? "checkmark.circle" : "exclamationmark.circle")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(outcome.didMoveToTrash ? theme.successInk : theme.warningInk)
                                    Text(outcome.userFacingMessage).workbenchPath(lineLimit: 2)
                                }
                            }
                        } else {
                            ForEach(Array(banner.details.enumerated()), id: \.offset) { idx, reason in
                                Text("\(idx + 1). \(reason)")
                                    .workbenchCaption(tint: theme.inkPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 116)
                .padding(.top, 2)
                .transition(
                    motionDisabled
                        ? .opacity
                        : .opacity.combined(with: .move(edge: .top))
                )
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(bg, in: shape)
        .overlay(shape.strokeBorder(fg.opacity(0.28), lineWidth: 1))
        .clipShape(shape)
    }
}
