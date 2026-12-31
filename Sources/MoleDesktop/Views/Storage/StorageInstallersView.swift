import SwiftUI
import MoleDesktopCore

/// Clean · Installers lens with cross-domain deduplication notice (`R4-02`) and floating `SafeCollectorBar`.
struct StorageInstallersView: View {
    let storage: StorageWorkbenchStore

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }
    private var actionableSelectedItems: [InstallerEntry] { storage.actionableSelectedInstallers }
    private var overlapExcludedCount: Int { storage.overlapExcludedSelectedInstallersCount }
    private var selectedBytes: Int64 { storage.deduplicatedSelectedInstallersBytes }

    private var selectableInstallers: [InstallerEntry] {
        storage.installers.filter { item in
            !(item.resolvedPath.map { storage.protectionGuidance(for: $0).isProtected } ?? false)
        }
    }

    private var allSelectableChecked: Bool {
        !selectableInstallers.isEmpty && selectableInstallers.allSatisfy(\.isSelected)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if storage.isScanningInstallers {
                VStack(spacing: 12) {
                    PrismScanningRing(size: 32, lineWidth: 2.8)
                    Text(l10n.tr("正在扫描残留安装包…", "Scanning leftover installer packages…"))
                        .workbenchSection()
                    Text(l10n.tr("检查「下载」、「文稿」与软件缓存目录中的 .dmg / .pkg 文件。", "Checking Downloads, Documents, and package caches."))
                        .workbenchCaption()
                    Button { storage.cancelInstallersScan() } label: {
                        Text(l10n.tr("停止扫描", "Cancel Scan"))
                            .font(.system(size: 11.8, weight: .semibold))
                    }
                    .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: MeridianMetrics.controlRadius, horizontalPadding: 12, height: 28, surface: .card))
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if case .failed = storage.installersLoadState {
                emptyOrErrorView
            } else if storage.installers.isEmpty {
                emptyOrErrorView
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if overlapExcludedCount > 0 {
                            HStack(spacing: 8) {
                                Image(systemName: "square.on.square")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(theme.primaryInk)
                                Text(
                                    l10n.tr(
                                        "已自动扣除与「系统与应用缓存」重叠的 \(overlapExcludedCount) 个安装包体积，避免重复计费。",
                                        "Automatically deduplicated \(overlapExcludedCount) installers already counted in Caches."
                                    )
                                )
                                .workbenchCaption(weight: .medium, tint: theme.inkSecondary)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(theme.primarySoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .transition(effectiveReduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                        }

                        HStack(spacing: 8) {
                            Text(
                                l10n.tr(
                                    "已发现的安装包（\(ByteFormatting.formatCount(storage.installers.count))）",
                                    "Discovered Installers (\(ByteFormatting.formatCount(storage.installers.count)))"
                                )
                            )
                            .workbenchCaption(weight: .semibold, tint: theme.inkSecondary)
                            .contentTransition(.numericText())

                            Spacer(minLength: 8)

                            if !selectableInstallers.isEmpty {
                                Button {
                                    toggleAllInstallers(select: !allSelectableChecked)
                                } label: {
                                    Text(allSelectableChecked ? l10n.tr("清空已选", "Clear") : l10n.tr("全选", "Select All"))
                                        .font(.system(size: 10.8, weight: .semibold))
                                        .lineLimit(1)
                                        .frame(minWidth: 66)
                                }
                                .buttonStyle(PrismSoftPillButtonStyle(tone: allSelectableChecked ? .neutral : .primary, horizontalPadding: 8.5, verticalPadding: 3))
                            }
                        }

                        PrismCard(padding: 0, cornerRadius: MeridianMetrics.cardRadius) {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(storage.installers.enumerated()), id: \.element.id) { idx, item in
                                    InstallerItemRow(
                                        item: item,
                                        isProtected: item.resolvedPath.map { storage.protectionGuidance(for: $0).isProtected } ?? false,
                                        overlapsWithCaches: storage.installerOverlapsWithCaches(item),
                                        onToggle: { storage.toggleInstaller(item.id) }
                                    )
                                    if idx < storage.installers.count - 1 {
                                        HairlineDivider().padding(.leading, 40)
                                    }
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: MeridianMetrics.cardRadius, style: .continuous))
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, MeridianMetrics.collectorBottomInset)
                }

                floatingCollectorBar
                    .padding(.horizontal, 20)
                    .padding(.bottom, 14)
            }
        }
    }

    private func toggleAllInstallers(select: Bool) {
        withAnimation(WorkbenchMotion.press(reduceMotion: effectiveReduceMotion)) {
            for item in selectableInstallers where item.isSelected != select {
                storage.toggleInstaller(item.id)
            }
        }
    }

    @ViewBuilder
    private var emptyOrErrorView: some View {
        switch storage.installersLoadState {
        case .failed(let message):
            WorkbenchEmptyState(
                systemImage: "exclamationmark.octagon",
                title: l10n.tr("安装包扫描失败", "Installer Scan Failed"),
                message: message,
                actionTitle: L10n.retry(l10n.resolved),
                action: { storage.scanInstallersDryRun() }
            )
        case .cancelled:
            WorkbenchEmptyState(
                systemImage: "stop.circle",
                title: l10n.tr("已取消安装包扫描", "Installer Scan Cancelled"),
                message: l10n.tr("扫描已提前停止，可随时重新扫描下载目录。", "Scan stopped before completing."),
                actionTitle: l10n.tr("扫描安装包", "Scan Installers"),
                action: { storage.scanInstallersDryRun() }
            )
        case .empty:
            WorkbenchEmptyState(
                systemImage: "checkmark.circle",
                title: l10n.tr("未发现残留安装包", "No Leftover Installers Found"),
                message: l10n.tr("在下载、文稿与缓存中未找到多余的 .dmg、.pkg、.iso 或 .xip 安装包。", "No leftover .dmg, .pkg, .iso, or .xip files were found."),
                actionTitle: L10n.rescan(l10n.resolved),
                action: { storage.scanInstallersDryRun() }
            )
        default:
            WorkbenchEmptyState(
                systemImage: "shippingbox",
                title: l10n.tr("查找残留安装包", "Find Leftover Installers"),
                message: l10n.tr("扫描已下载的 .dmg、.pkg、.iso 与 .xip 安装包，核对后安全移至废纸篓。", "Inspect leftover .dmg, .pkg, .iso, and .xip installers before moving safely to Trash."),
                actionTitle: l10n.tr("扫描安装包", "Scan Installers"),
                action: { storage.scanInstallersDryRun() }
            )
        }
    }

    private var floatingCollectorBar: some View {
        let sizeText = ByteFormatting.format(selectedBytes)
        let actionableCount = actionableSelectedItems.count
        let headline = overlapExcludedCount > 0
            ? l10n.tr(
                "待移至废纸篓 \(actionableCount) 项（已去重 \(overlapExcludedCount) 项）·",
                "\(actionableCount) to trash (\(overlapExcludedCount) already in Caches) ·"
            )
            : l10n.tr(
                "已选 \(actionableCount) / \(storage.installers.count) 个安装包 ·",
                "\(actionableCount) of \(storage.installers.count) selected ·"
            )

        return SafeCollectorBar(
            headline: headline,
            sizeText: actionableCount > 0 ? sizeText : "",
            safetySubtitle: l10n.tr("移至废纸篓（可随时还原）· 跨页物理去重已开启", "Reversible Trash-First mode · Cross-tab deduplication active"),
            segments: actionableSelectedItems.enumerated().map { idx, item in
                (Double(item.sizeBytes), theme.sunburstSwatches[idx % theme.sunburstSwatches.count].fill)
            },
            primaryTitle: actionableCount > 0
                ? l10n.tr("移至废纸篓 (\(sizeText))", "Move \(sizeText) to Trash")
                : l10n.tr("移至废纸篓", "Move to Trash"),
            commitTone: .safeTrash,
            canCommit: actionableCount > 0 && !storage.isExecutingClean && !storage.isInstallersPreviewStaleAfterFailure,
            onCommit: { storage.requestInstallersTrashConfirmation() }
        ) {
            Button { storage.scanInstallersDryRun() } label: {
                Text(L10n.rescan(l10n.resolved))
                    .font(.system(size: 11.8, weight: .medium))
            }
            .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 8, horizontalPadding: 10, height: 32, surface: .block))
            .disabled(storage.isScanningInstallers || storage.isExecutingClean)
        }
    }
}

/// Isolated installer row with `.prismHoverRow` and a stable trailing Reveal-in-Finder button slot.
private struct InstallerItemRow: View {
    let item: InstallerEntry
    let isProtected: Bool
    let overlapsWithCaches: Bool
    let onToggle: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var isHovered = false

    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }

    var body: some View {
        let showTrailing = (isHovered || item.isSelected) && !isOffscreenCapture

        return HStack(spacing: 10) {
            if isProtected {
                Image(systemName: "lock.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.warningInk)
                    .frame(width: 18, height: 18)
            } else {
                Toggle("", isOn: Binding(get: { item.isSelected }, set: { _ in onToggle() }))
                    .labelsHidden()
                    .toggleStyle(WorkbenchCheckboxToggleStyle())
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.fileName).workbenchBody(weight: .medium).lineLimit(1)
                let displayPath = item.resolvedPath.map { PathFormatting.abbreviatingHome($0) } ?? item.sourceLabel
                Text(displayPath)
                    .workbenchPath(lineLimit: 1)
                    .help(item.resolvedPath ?? item.sourceLabel)
            }

            Spacer(minLength: 8)

            if overlapsWithCaches {
                SemanticStatusPill(l10n.tr("已含于缓存", "In Caches"), systemImage: "square.on.square", tone: .primary)
            }

            SemanticStatusPill(item.sourceLabel, systemImage: "folder", tone: .neutral)

            Text(item.sizeDisplay)
                .workbenchMonoMetric(.compact, tint: theme.inkPrimary)
                .frame(width: 78, alignment: .trailing)

            // Stable trailing action slot (never shifts layout)
            Group {
                if let path = item.resolvedPath {
                    Button { StoragePathActions.revealInFinder(path) } label: {
                        Image(systemName: "arrow.up.forward.square")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(PrismIconButtonStyle(size: 26, cornerRadius: 6))
                    .opacity(showTrailing ? 1 : 0)
                    .allowsHitTesting(showTrailing)
                    .animation(WorkbenchMotion.hover(entering: showTrailing, reduceMotion: effectiveReduceMotion), value: showTrailing)
                    .help(L10n.revealInFinder(l10n.resolved))
                } else {
                    Color.clear
                }
            }
            .frame(width: 26, height: 26)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9.5)
        .prismHoverRow(
            isSelected: false,
            isChecked: item.isSelected,
            cornerRadius: 0,
            baseFill: theme.card,
            onHoverChanged: { entering in
                isHovered = entering
            }
        )
        .onTapGesture {
            if !isProtected { onToggle() }
        }
    }
}
