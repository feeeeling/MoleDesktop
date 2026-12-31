import SwiftUI
import AppKit
import MoleDesktopCore

/// Lightweight tactile press feedback for segmented lens controls.
private struct LensSegmentPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    func makeBody(configuration: Configuration) -> some View {
        let reduced = reduceMotion || isOffscreenCapture
        configuration.label
            .scaleEffect(configuration.isPressed && !reduced ? 0.97 : 1.0)
            .animation(WorkbenchMotion.press(reduceMotion: reduced), value: configuration.isPressed)
    }
}

/// Subtle tactile dismiss button for tinted feedback banners and receipt cards.
private struct BannerDismissButtonStyle: ButtonStyle {
    let size: CGFloat
    @Environment(\.meridianTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        let reduced = reduceMotion || isOffscreenCapture
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)

        configuration.label
            .foregroundStyle(isHovered ? theme.inkPrimary : theme.inkTertiary)
            .frame(width: size, height: size)
            .background(
                shape.fill(
                    configuration.isPressed
                        ? theme.inkPrimary.opacity(theme.isDark ? 0.14 : 0.09)
                        : (isHovered ? theme.inkPrimary.opacity(theme.isDark ? 0.09 : 0.06) : .clear)
                )
            )
            .contentShape(shape)
            .scaleEffect(configuration.isPressed && !reduced ? 0.91 : 1.0)
            .animation(WorkbenchMotion.press(reduceMotion: reduced), value: configuration.isPressed)
            .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: reduced), value: isHovered)
            .onHover { entering in isHovered = entering }
    }
}

/// Top 3-lens segmented pill bar for the `Clean` workspace (Spec §2.3 Stage 2):
/// System & App Caches · Installers · Build Artifacts.
struct CleanThreeLensBar<Trailing: View>: View {
    @Binding var selectedTab: StorageWorkspaceTab
    let cachesBytes: Int64
    let installersCount: Int
    let artifactsCount: Int
    @ViewBuilder let trailing: () -> Trailing

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Namespace private var lensNamespace
    @State private var hoveredTab: StorageWorkspaceTab?

    private var cleanLenses: [StorageWorkspaceTab] { [.caches, .installers, .buildArtifacts] }
    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 3) {
                ForEach(cleanLenses) { tab in
                    lensButton(tab)
                }
            }
            .padding(3)
            .background(theme.block, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(theme.cardOpticalStroke, lineWidth: 0.75)
            )

            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(theme.page)
        .onDisappear {
            hoveredTab = nil
        }
    }

    private func lensButton(_ tab: StorageWorkspaceTab) -> some View {
        let isSelected = selectedTab == tab
        let isHovered = hoveredTab == tab
        let shape = RoundedRectangle(cornerRadius: 7.5, style: .continuous)
        let activeFill = theme.isDark ? theme.inset : theme.card

        return Button {
            withAnimation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion)) {
                selectedTab = tab
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? theme.primaryInk : (isHovered ? theme.inkPrimary : theme.inkSecondary))
                    .frame(width: 14, height: 14)

                ZStack {
                    Text(lensTitle(tab))
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .hidden()
                    Text(lensTitle(tab))
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? theme.inkPrimary : (isHovered ? theme.inkPrimary : theme.inkSecondary))
                        .lineLimit(1)
                }

                if let badge = lensBadge(tab) {
                    Text(badge)
                        .font(.system(size: 10, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(isSelected ? theme.primaryInk : theme.inkTertiary)
                        .lineLimit(1)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .frame(minWidth: tab == .caches ? 44 : 24)
                        .background(isSelected ? theme.primarySoft : theme.inset, in: Capsule(style: .continuous))
                        .transition(effectiveReduceMotion ? .opacity : .scale(scale: 0.85).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background {
                if isSelected {
                    shape
                        .fill(activeFill)
                        .overlay(shape.strokeBorder(theme.cardOpticalStroke, lineWidth: 0.75))
                        .shadow(color: .black.opacity(theme.isDark ? 0.22 : 0.055), radius: 3.5, x: 0, y: 1.5)
                        .matchedGeometryEffect(id: "cleanLensActivePill", in: lensNamespace)
                } else if isHovered {
                    shape.fill(theme.hoverFill)
                }
            }
            .contentShape(shape)
            .animation(WorkbenchMotion.dataMeter(reduceMotion: effectiveReduceMotion), value: lensBadge(tab))
        }
        .buttonStyle(LensSegmentPressStyle())
        .onHover { hovering in
            withAnimation(WorkbenchMotion.hover(entering: hovering, reduceMotion: effectiveReduceMotion)) {
                hoveredTab = hovering ? tab : (hoveredTab == tab ? nil : hoveredTab)
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func lensTitle(_ tab: StorageWorkspaceTab) -> String {
        switch tab {
        case .caches: return l10n.tr("系统与应用缓存", "System & App Caches")
        case .installers: return l10n.tr("安装包", "Installers")
        case .buildArtifacts: return l10n.tr("项目构建产物", "Build Artifacts")
        case .diskMap: return L10n.navDisk(l10n.resolved)
        }
    }

    private func lensBadge(_ tab: StorageWorkspaceTab) -> String? {
        switch tab {
        case .caches:
            guard cachesBytes > 0 else { return nil }
            return cachesBytes < 100_000_000
                ? ByteFormatting.format(cachesBytes)
                : ByteFormatting.formatCompactGB(cachesBytes)
        case .installers: return installersCount > 0 ? "\(installersCount)" : nil
        case .buildArtifacts: return artifactsCount > 0 ? "\(artifactsCount)" : nil
        case .diskMap: return nil
        }
    }
}

/// Non-silent structured feedback banner powered by Meridian theme tokens (`R3-08`, `R3-14`).
struct StorageFeedbackBannerView: View {
    let banner: WorkbenchFeedbackBanner
    let onDismiss: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var showAllDetails = false

    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }

    private var tone: (icon: String, fg: Color, bg: Color, pillTone: WorkbenchStatusTone) {
        switch banner.tone {
        case .success:
            return ("checkmark.circle.fill", theme.successInk, theme.successSoft, .healthy)
        case .warning:
            return ("exclamationmark.triangle.fill", theme.warningInk, theme.warningSoft, .caution)
        case .error:
            return ("xmark.octagon.fill", theme.dangerInk, theme.dangerSoft, .danger)
        case .info:
            return ("info.circle.fill", theme.inkSecondary, theme.block, .neutral)
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let hasMultipleDetails = banner.details.count > 1

        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: tone.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tone.fg)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text(banner.message)
                        .workbenchBody(weight: .semibold)
                        .fixedSize(horizontal: false, vertical: true)
                    if let detail = banner.detail, !detail.isEmpty, !showAllDetails {
                        Text(detail)
                            .workbenchCaption(tint: theme.inkSecondary)
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: 8)

                if hasMultipleDetails {
                    Button {
                        withAnimation(WorkbenchMotion.disclosure(opening: !showAllDetails, reduceMotion: effectiveReduceMotion)) {
                            showAllDetails.toggle()
                        }
                    } label: {
                        Text(
                            showAllDetails
                                ? l10n.tr("收起明细", "Hide Details")
                                : l10n.tr("查看全部 (\(banner.details.count))", "Show All (\(banner.details.count))")
                        )
                        .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(PrismSoftPillButtonStyle(tone: tone.pillTone, horizontalPadding: 8, verticalPadding: 3))
                }

                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(BannerDismissButtonStyle(size: 22))
                .help(L10n.close(l10n.resolved))
            }

            if showAllDetails && !banner.details.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(banner.details.enumerated()), id: \.offset) { idx, reason in
                            HStack(alignment: .top, spacing: 6) {
                                Text("\(idx + 1).")
                                    .workbenchCaption(weight: .semibold, tint: tone.fg)
                                    .frame(width: 20, alignment: .trailing)
                                Text(reason)
                                    .workbenchCaption(tint: theme.inkPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 116)
                .padding(.top, 2)
                .transition(effectiveReduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(tone.bg, in: shape)
        .overlay(shape.strokeBorder(tone.fg.opacity(0.28), lineWidth: 1))
        .clipped()
    }
}

/// Independent persistent Trash execution receipt consumer (`R3-08`).
struct StorageLastTrashReceiptView: View {
    let planID: UUID?
    let source: CleanPlanSource?
    let report: TrashBatchExecutionReport
    let wasCancelled: Bool
    let unprocessedPaths: [String]
    let onDismiss: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var isExpanded = false

    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }

    private var shortPlanTag: String {
        planID.map { String($0.uuidString.prefix(8)) } ?? "Receipt"
    }

    private var toneColor: Color {
        (!report.failureReasons.isEmpty || wasCancelled) ? theme.warningInk : theme.successInk
    }

    private var pillTone: WorkbenchStatusTone {
        (!report.failureReasons.isEmpty || wasCancelled) ? .caution : .healthy
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let trashedItems = report.outcomes.filter(\.didMoveToTrash)
        let failedReasons = report.failureReasons

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: failedReasons.isEmpty && !wasCancelled ? "checkmark.seal.fill" : "exclamationmark.bubble.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(toneColor)

                Text(l10n.tr("清理回执 #\(shortPlanTag)", "Trash Receipt #\(shortPlanTag)"))
                    .workbenchCaption(weight: .semibold, tint: theme.inkPrimary)

                Text(
                    l10n.tr(
                        "已移至废纸篓 \(trashedItems.count) 项（释放 \(ByteFormatting.format(report.freedBytes))）",
                        "Moved \(trashedItems.count) (\(ByteFormatting.format(report.freedBytes)))"
                    )
                )
                .workbenchCaption(weight: .medium, tint: theme.inkSecondary)
                .contentTransition(.numericText())

                if !failedReasons.isEmpty {
                    SemanticStatusPill(
                        l10n.tr("\(failedReasons.count) 项安全拦截", "\(failedReasons.count) Blocked"),
                        systemImage: "exclamationmark.triangle.fill",
                        tone: .caution
                    )
                }
                if wasCancelled && !unprocessedPaths.isEmpty {
                    SemanticStatusPill(
                        l10n.tr("\(unprocessedPaths.count) 项未处理", "\(unprocessedPaths.count) Skipped"),
                        systemImage: "stop.circle",
                        tone: .neutral
                    )
                }

                Spacer(minLength: 8)

                Button {
                    withAnimation(WorkbenchMotion.disclosure(opening: !isExpanded, reduceMotion: effectiveReduceMotion)) {
                        isExpanded.toggle()
                    }
                } label: {
                    Text(isExpanded ? l10n.tr("收起回执", "Hide") : l10n.tr("查看明细", "Details"))
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(PrismSoftPillButtonStyle(tone: pillTone, horizontalPadding: 8, verticalPadding: 3))

                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(BannerDismissButtonStyle(size: 20))
                .help(L10n.close(l10n.resolved))
            }

            if isExpanded {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(trashedItems.enumerated()), id: \.offset) { _, outcome in
                            HStack(spacing: 6) {
                                Text(l10n.tr("已移除", "Moved"))
                                    .workbenchCaption(weight: .semibold, tint: theme.successInk)
                                    .frame(width: 54, alignment: .leading)
                                Text(outcome.path).workbenchPath(lineLimit: 1)
                            }
                        }
                        ForEach(Array(failedReasons.enumerated()), id: \.offset) { _, reason in
                            HStack(alignment: .top, spacing: 6) {
                                Text(l10n.tr("已拦截", "Blocked"))
                                    .workbenchCaption(weight: .semibold, tint: theme.warningInk)
                                    .frame(width: 54, alignment: .leading)
                                Text(reason).workbenchCaption(tint: theme.inkPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        ForEach(Array(unprocessedPaths.enumerated()), id: \.offset) { _, path in
                            HStack(spacing: 6) {
                                Text(l10n.tr("已跳过", "Skipped"))
                                    .workbenchCaption(weight: .semibold, tint: theme.inkSecondary)
                                    .frame(width: 54, alignment: .leading)
                                Text(path).workbenchPath(lineLimit: 1)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 120)
                .padding(.top, 2)
                .transition(effectiveReduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.card, in: shape)
        .overlay(shape.strokeBorder(theme.cardOpticalStroke, lineWidth: 1))
        .clipped()
    }
}

/// Pure AppKit path helpers for Storage workspaces.
enum StoragePathActions {
    @MainActor
    static func revealInFinder(_ path: String) {
        let url = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            let parent = url.deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: parent.path) {
                NSWorkspace.shared.open(parent)
            }
        }
    }

    @MainActor
    static func copyPath(_ path: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
    }
}
