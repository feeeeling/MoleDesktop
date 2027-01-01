import AppKit
import SwiftUI
import MoleDesktopCore

// MARK: - HUD Mole Quick Clean Main Card

/// Mole-exclusive Quick Clean card surfacing scanned reclaimable cache volume,
/// live Trash size/count, one-click dry-run or workbench jump, and detail expansion.
struct HUDMoleQuickCleanModuleCard: View {
    let state: AppState

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Environment(\.hudDismissAction) private var dismissHUD
    @State private var isHeaderHovered = false

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }
    private var cleanResult: CleanScanResult? { state.storage.cleanResult }
    private var trash: TrashStatusSnapshot { state.systemControls.trash }
    private var isDetailOpen: Bool { state.hudTelemetry.activeDetailPage == .moleQuickClean }

    var body: some View {
        let reclaimableBytes = cleanResult?.potentialSpaceBytes ?? 0
        let cacheReadout: String = {
            if state.storage.isScanningClean {
                return l10n.tr("预检扫描中…", "Scanning…")
            }
            if cleanResult == nil {
                return l10n.tr("点击预检缓存", "Tap to Preview")
            }
            if reclaimableBytes <= 0 {
                return l10n.tr("已保持洁净", "Clean")
            }
            return ByteFormatting.format(reclaimableBytes)
        }()

        let trashSummary: String = {
            if trash.itemCount == 0 {
                return l10n.tr("废纸篓为空", "Trash Empty")
            }
            return l10n.tr(
                "废纸篓 \(ByteFormatting.format(trash.totalBytes)) · \(ByteFormatting.formatCount(trash.itemCount)) 项",
                "Trash \(ByteFormatting.format(trash.totalBytes)) · \(ByteFormatting.pluralized(trash.itemCount, singular: "item"))"
            )
        }()

        PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        state.hudTelemetry.toggleDetailPage(.moleQuickClean)
                    } label: {
                        HStack(spacing: 8) {
                            HUDNeutralIconPlate(systemImage: "sparkles", size: 24, iconSize: 11.5)
                            VStack(alignment: .leading, spacing: 1.5) {
                                HStack(spacing: 5) {
                                    Text(l10n.tr("Mole 快速清理", "Mole Quick Clean"))
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(theme.inkPrimary)
                                        .lineLimit(1)
                                    if reclaimableBytes > 0 {
                                        Text(cacheReadout)
                                            .font(.system(size: 10.2, weight: .semibold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundStyle(theme.primaryInk)
                                            .contentTransition(.numericText())
                                    }
                                }

                                Text(reclaimableBytes > 0 ? trashSummary : "\(cacheReadout) · \(trashSummary)")
                                    .font(.system(size: 9.8, weight: .regular))
                                    .monospacedDigit()
                                    .foregroundStyle(glass.bareGlassSecondaryInk)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { isHeaderHovered = $0 }
                    .onDisappear { isHeaderHovered = false }

                    if state.storage.isScanningClean {
                        PrismScanningRing(size: 16, lineWidth: 2)
                            .padding(.trailing, 2)
                    } else if reclaimableBytes > 0 {
                        Button(l10n.tr("前往清理", "Clean")) {
                            openWorkbench(route: .storage(.caches))
                        }
                        .buttonStyle(HUDGlassPillButtonStyle(emphasis: .subtleAccent, horizontalPadding: 9, verticalPadding: 4))
                        .font(.system(size: 10.4, weight: .medium))
                    } else {
                        Button(l10n.tr("预检扫描", "Scan")) {
                            state.storage.scanCleanDryRun()
                        }
                        .buttonStyle(HUDGlassPillButtonStyle(emphasis: .neutral, horizontalPadding: 9, verticalPadding: 4))
                        .font(.system(size: 10.4, weight: .medium))
                    }

                    Button {
                        state.hudTelemetry.toggleDetailPage(.moleQuickClean)
                    } label: {
                        Image(systemName: isDetailOpen ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(isDetailOpen || isHeaderHovered ? theme.inkPrimary : theme.inkTertiary)
                            .frame(width: 16, height: 22)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(l10n.tr("展开清理详情", "Expand Clean Details"))
                }
            }
        }
    }

    private func openWorkbench(route: WorkbenchRoute) {
        dismissHUD?()
        state.navigation.apply(route: route)
        state.openMainWindow()
        openWindow(id: "main")
    }
}

// MARK: - HUD Quick Clean Detail View (With Mandatory 2-Step Finder Empty Trash)

struct HUDQuickCleanDetailView: View {
    let state: AppState

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Environment(\.hudDetailHeaderHostedExternally) private var headerHostedExternally
    @Environment(\.hudDismissAction) private var dismissHUD

    @State private var isConfirmingEmptyTrash = false

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var storage: StorageWorkbenchStore { state.storage }
    private var trash: TrashStatusSnapshot { state.systemControls.trash }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !headerHostedExternally {
                detailHeader
            }
            overviewMetricsGrid
            cacheScanAndRoutesCard
            safeTrashCard

            if let feedback = state.systemControls.lastActionFeedback {
                feedbackStrip(message: feedback.message, isError: feedback.isError)
            }
        }
        .task {
            guard !isOffscreenCapture else { return }
            await state.systemControls.refreshTrashStatus()
        }
        .onChange(of: trash.itemCount) { _, newCount in
            if newCount == 0 {
                isConfirmingEmptyTrash = false
            }
        }
    }

    private var detailHeader: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(WorkbenchMotion.panelSpring(reduceMotion: suppressMotion)) {
                    state.hudTelemetry.selectDetailPage(nil)
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(PrismIconButtonStyle(size: 26, cornerRadius: 7))
            .accessibilityLabel(l10n.tr("返回", "Back"))

            VStack(alignment: .leading, spacing: 1) {
                Text(l10n.tr("Mole 快速清理", "Mole Quick Clean"))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(theme.inkPrimary)
                Text(l10n.tr("安全预检、工作台直达与访达清空废纸篓", "Dry-run preview & Finder-safe Trash"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(theme.inkTertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button {
                Task { await state.systemControls.refreshTrashStatus() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .buttonStyle(PrismIconButtonStyle(size: 26, cornerRadius: 7))
            .help(L10n.refresh(l10n.resolved))
        }
    }

    private var overviewMetricsGrid: some View {
        let cacheBytes = storage.cleanResult?.potentialSpaceBytes ?? 0
        let cacheSubtitle: String = {
            if storage.isScanningClean { return l10n.tr("扫描中…", "Scanning…") }
            guard let res = storage.cleanResult else { return l10n.tr("尚未扫描", "Not scanned") }
            return l10n.count(res.totalItemCount, zhUnit: "项", enSingular: "item")
        }()

        let installersBytes = storage.installers.reduce(Int64(0)) { $0 + max(0, $1.sizeBytes) }
        let artifactsBytes = storage.purgeArtifacts.reduce(Int64(0)) { $0 + max(0, $1.sizeBytes) }

        return LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)],
            spacing: 7
        ) {
            summaryMetricCard(
                icon: "sparkles",
                tone: .settings,
                title: l10n.tr("可回收缓存", "Caches"),
                value: storage.cleanResult == nil ? "—" : ByteFormatting.format(cacheBytes),
                subtitle: cacheSubtitle,
                accentValue: cacheBytes > 0
            )
            summaryMetricCard(
                icon: "shippingbox",
                tone: .connection,
                title: l10n.tr("安装包", "Installers"),
                value: l10n.count(storage.installers.count, zhUnit: "个", enSingular: "file"),
                subtitle: installersBytes > 0 ? ByteFormatting.format(installersBytes) : l10n.tr("可于清理页扫描", "Scan in Clean"),
                accentValue: !storage.installers.isEmpty
            )
            summaryMetricCard(
                icon: "hammer",
                tone: .data,
                title: l10n.tr("构建产物", "Build Artifacts"),
                value: l10n.count(storage.purgeArtifacts.count, zhUnit: "项", enSingular: "item"),
                subtitle: artifactsBytes > 0 ? ByteFormatting.format(artifactsBytes) : l10n.tr("开发项目缓存", "Project builds"),
                accentValue: !storage.purgeArtifacts.isEmpty
            )
            summaryMetricCard(
                icon: "trash",
                tone: .system,
                title: l10n.tr("废纸篓", "Trash"),
                value: trash.itemCount == 0 ? l10n.tr("空", "Empty") : ByteFormatting.format(trash.totalBytes),
                subtitle: l10n.count(trash.itemCount, zhUnit: "项", enSingular: "item"),
                accentValue: trash.itemCount > 0
            )
        }
    }

    private func summaryMetricCard(
        icon: String,
        tone: PrismGlyphTone,
        title: String,
        value: String,
        subtitle: String,
        accentValue: Bool
    ) -> some View {
        let _ = tone
        return PrismCard(padding: 10, cornerRadius: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(theme.inkSecondary)
                    Text(title)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(theme.inkSecondary)
                        .lineLimit(1)
                }

                Text(value)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(accentValue ? theme.primaryInk : theme.inkPrimary)
                    .lineLimit(1)
                    .contentTransition(.numericText())

                Text(subtitle)
                    .font(.system(size: 9.6, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(theme.inkTertiary)
                    .lineLimit(1)
            }
        }
    }

    private var cacheScanAndRoutesCard: some View {
        PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 9) {
                Button {
                    storage.scanCleanDryRun()
                } label: {
                    HStack(spacing: 7) {
                        if storage.isScanningClean {
                            PrismScanningRing(size: 13, lineWidth: 1.8, tint: theme.primaryInk)
                        } else {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 11, weight: .medium))
                        }
                        Text(
                            storage.isScanningClean
                                ? l10n.tr("正在安全预检缓存…", "Running Dry-Run Cache Scan…")
                                : l10n.tr("一键发起只读缓存预检", "Run Safe Cache Dry-Run")
                        )
                        .font(.system(size: 11.4, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(HUDGlassActionButtonStyle(emphasis: .neutral, cornerRadius: 9, horizontalPadding: 12, height: 31))
                .disabled(storage.isScanningClean)

                Text(l10n.tr("直达主工作台", "Open Workbench Workspace"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(theme.inkTertiary)

                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                    spacing: 6
                ) {
                    routeJumpButton(title: L10n.navClean(l10n.resolved), icon: "sparkles", route: .storage(.caches))
                    routeJumpButton(title: L10n.navDisk(l10n.resolved), icon: "chart.pie", route: .storage(.diskMap))
                    routeJumpButton(title: L10n.navApps(l10n.resolved), icon: "square.grid.2x2", route: .software(.applications))
                    routeJumpButton(title: L10n.navCare(l10n.resolved), icon: "wrench.and.screwdriver", route: .maintenance)
                }
            }
        }
    }

    private func routeJumpButton(title: String, icon: String, route: WorkbenchRoute) -> some View {
        Button {
            dismissHUD?()
            state.navigation.apply(route: route)
            state.openMainWindow()
            openWindow(id: "main")
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(theme.inkSecondary)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 2)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 8.8, weight: .medium))
                    .foregroundStyle(theme.inkTertiary)
            }
        }
        .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 8, horizontalPadding: 9, height: 29, surface: .block))
    }

    private var safeTrashCard: some View {
        PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    HUDNeutralIconPlate(systemImage: "trash", size: 24, iconSize: 11)
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(l10n.tr("废纸篓管理", "Trash Management"))
                            .font(.system(size: 11.6, weight: .semibold))
                            .foregroundStyle(theme.inkPrimary)
                        Text(
                            trash.itemCount == 0
                                ? l10n.tr("当前废纸篓为空，无需清理", "Trash is currently empty")
                                : l10n.tr(
                                    "共 \(ByteFormatting.formatCount(trash.itemCount)) 项 · 占用 \(ByteFormatting.format(trash.totalBytes))",
                                    "\(ByteFormatting.pluralized(trash.itemCount, singular: "item")) · \(ByteFormatting.format(trash.totalBytes))"
                                )
                        )
                        .font(.system(size: 10, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(theme.inkSecondary)
                    }
                    Spacer()
                }

                if isConfirmingEmptyTrash && trash.itemCount > 0 {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(theme.dangerInk)
                            Text(
                                l10n.tr(
                                    "将通过访达清空 \(ByteFormatting.formatCount(trash.itemCount)) 项（\(ByteFormatting.format(trash.totalBytes))）且不可撤销，确认继续？",
                                    "Finder will empty \(ByteFormatting.pluralized(trash.itemCount, singular: "item")) (\(ByteFormatting.format(trash.totalBytes))). This cannot be undone."
                                )
                            )
                            .font(.system(size: 10.4, weight: .medium))
                            .foregroundStyle(theme.dangerInk)
                            .fixedSize(horizontal: false, vertical: true)
                        }

                        HStack(spacing: 7) {
                            Button(L10n.cancel(l10n.resolved)) {
                                withAnimation(WorkbenchMotion.disclosure(opening: false, reduceMotion: suppressMotion)) {
                                    isConfirmingEmptyTrash = false
                                }
                            }
                            .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 8, horizontalPadding: 10, height: 28, surface: .card))
                            .font(.system(size: 11, weight: .semibold))

                            Button {
                                isConfirmingEmptyTrash = false
                                Task { await state.systemControls.emptyTrashViaFinderConfirmed() }
                            } label: {
                                Text(l10n.tr("确认通过访达清空", "Confirm Empty Trash"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(PrismPrimaryButtonStyle(tone: .destructiveUninstall, cornerRadius: 8, horizontalPadding: 10, height: 28))
                        }
                    }
                    .padding(9)
                    .background(theme.dangerSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(theme.dangerInk.opacity(0.28), lineWidth: 0.9)
                    )
                    .transition(.opacity)
                } else {
                    Button {
                        withAnimation(WorkbenchMotion.disclosure(opening: true, reduceMotion: suppressMotion)) {
                            isConfirmingEmptyTrash = true
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if state.systemControls.isEmptyingTrash {
                                PrismScanningRing(size: 13, lineWidth: 1.8, tint: theme.dangerInk)
                            } else {
                                Image(systemName: "trash")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            Text(
                                state.systemControls.isEmptyingTrash
                                    ? l10n.tr("正在通过访达清空…", "Emptying via Finder…")
                                    : l10n.tr("安全清空废纸篓…", "Safely Empty Trash…")
                            )
                            .font(.system(size: 11.2, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(
                        PrismSoftPillButtonStyle(
                            tone: trash.itemCount > 0 ? .danger : .neutral,
                            horizontalPadding: 12,
                            verticalPadding: 6
                        )
                    )
                    .disabled(trash.itemCount == 0 || state.systemControls.isEmptyingTrash)
                }
            }
        }
    }

    private func feedbackStrip(message: String, isError: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(isError ? theme.dangerInk : theme.successInk)
            Text(message)
                .font(.system(size: 10.3, weight: .medium))
                .foregroundStyle(isError ? theme.dangerInk : theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button {
                state.systemControls.lastActionFeedback = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(theme.inkTertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6.5)
        .background(isError ? theme.dangerSoft : theme.successSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
