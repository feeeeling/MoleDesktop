import AppKit
import SwiftUI
import MoleDesktopCore

/// High-density ranked directory & file ledger for `⌘3 磁盘 / Disk` synced live with Sunburst / Treemap.
struct StorageDiskMapListView: View {
    let storage: StorageWorkbenchStore
    let parent: DiskNode
    let focusedPath: String?
    let hoverCoordinator: DiskMapHoverCoordinator
    let onFocus: (DiskNode) -> Void
    let onDrillDown: (DiskNode) -> Void
    let onRequestTrash: (DiskNode) -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var showAllChildren = false
    @State private var guidanceByPath: [String: ProtectedPathGuidance] = [:]
    @FocusState private var keyboardFocusedPath: String?

    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }

    private static let defaultLimit = 80
    private static let sizeColumnWidth: CGFloat = 76
    private static let shareColumnWidth: CGFloat = 48
    private static let trailingSlotWidth: CGFloat = 44

    private var guidanceCacheKey: String {
        "\(parent.id)::\(showAllChildren)::\(storage.cleanWhitelistPatterns.joined(separator: "|"))"
    }

    private func rebuildGuidanceCache(for visible: [DiskNode]) {
        var next: [String: ProtectedPathGuidance] = [:]
        next.reserveCapacity(visible.count)
        for child in visible {
            next[child.path] = storage.protectionGuidance(for: child.path)
        }
        guidanceByPath = next
    }

    private static func fallbackUnprotectedGuidance(for path: String) -> ProtectedPathGuidance {
        ProtectedPathGuidance(
            path: path,
            isProtected: false,
            kind: nil,
            title: "Eligible for Trash",
            reason: "This path is outside protected system and top-level personal folder boundaries.",
            suggestedNextStep: "Verify item details and move to Trash when ready.",
            canTrash: true,
            canDrillDown: true,
            canRevealInFinder: true
        )
    }

    var body: some View {
        let totalCount = parent.children.count
        let visible = showAllChildren ? parent.children : Array(parent.children.prefix(Self.defaultLimit))
        let chartHoveredID = hoverCoordinator.chartHoveredID
        let swatches = theme.sunburstSwatches

        PrismCard(padding: 0, cornerRadius: MeridianMetrics.cardRadius, fillHeight: true) {
            GeometryReader { geo in
                let showShare = geo.size.width >= 300

                VStack(spacing: 0) {
                    if case .partiallyReadable(let count, let sample) = parent.readState {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(theme.warningInk)
                                Text(
                                    l10n.tr(
                                        "有 \(count) 个受权限保护的子目录未能读取。",
                                        "\(ByteFormatting.pluralized(count, singular: "subdirectory")) could not be read due to permissions."
                                    )
                                )
                                .workbenchCaption(weight: .medium, tint: theme.inkPrimary)
                                .lineLimit(1)
                                Spacer()
                                Button {
                                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                                        NSWorkspace.shared.open(url)
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "externaldrive.badge.checkmark")
                                            .font(.system(size: 9.5, weight: .semibold))
                                        Text(l10n.tr("完全磁盘访问", "Full Disk Access"))
                                            .font(.system(size: 10.5, weight: .medium))
                                    }
                                }
                                .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 6.5, horizontalPadding: 8, height: 22, surface: .card))
                            }

                            SystemPermissionAppDragGuideView(style: .compactHUD, showHelperLine: false)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(theme.warningSoft)
                        .help(sample)
                        HairlineDivider()
                    }

                    HStack(spacing: 8) {
                        Text(l10n.tr("目录与文件排行", "Directory & File Ranking"))
                            .workbenchCaption(weight: .semibold, tint: theme.inkSecondary)
                        Spacer(minLength: 4)
                        Text(l10n.tr("体积", "Size"))
                            .workbenchCaption(weight: .semibold)
                            .frame(width: Self.sizeColumnWidth, alignment: .trailing)
                        if showShare {
                            Text(l10n.tr("占比", "Share"))
                                .workbenchCaption(weight: .semibold)
                                .frame(width: Self.shareColumnWidth, alignment: .trailing)
                        }
                        Color.clear.frame(width: Self.trailingSlotWidth, height: 1)
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(theme.block.opacity(0.65))

                    HairlineDivider()

                    if parent.isUnreadable {
                        VStack(spacing: 12) {
                            WorkbenchEmptyState(
                                systemImage: "lock.slash",
                                title: l10n.tr("需要目录访问权限", "Permission Required"),
                                message: parent.readState.errorSummary ?? l10n.tr("macOS 阻止了读取该目录。", "macOS prevented reading this directory."),
                                actionTitle: l10n.tr("打开完全磁盘访问设置", "Open Full Disk Access"),
                                action: {
                                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                                        NSWorkspace.shared.open(url)
                                    }
                                }
                            )
                            SystemPermissionAppDragGuideView(style: .standardBanner)
                                .padding(.horizontal, 20)
                                .padding(.bottom, 12)
                        }
                    } else if visible.isEmpty {
                        WorkbenchEmptyState(
                            systemImage: "folder",
                            title: l10n.tr("空目录", "Empty Directory"),
                            message: l10n.tr("该目录内不包含任何文件。", "This directory contains 0 items.")
                        )
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(visible.enumerated()), id: \.element.id) { idx, child in
                                    let swatch = swatches[min(idx, swatches.count - 1)]
                                    let childPrefix = child.path.hasSuffix("/") ? child.path : child.path + "/"
                                    let isRowFocused = (focusedPath == child.path) || (focusedPath?.hasPrefix(childPrefix) == true)
                                    let cachedGuidance = guidanceByPath[child.path] ?? Self.fallbackUnprotectedGuidance(for: child.path)
                                    DiskMapRankedRow(
                                        child: child,
                                        parentSizeBytes: parent.sizeBytes,
                                        swatch: swatch,
                                        isFocused: isRowFocused,
                                        isExternallyHovered: chartHoveredID == child.id,
                                        guidance: cachedGuidance,
                                        showShare: showShare,
                                        sizeColumnWidth: Self.sizeColumnWidth,
                                        shareColumnWidth: Self.shareColumnWidth,
                                        trailingSlotWidth: Self.trailingSlotWidth,
                                        onHoverChanged: { entering in
                                            if entering {
                                                hoverCoordinator.setListHover(child.id)
                                            } else {
                                                hoverCoordinator.clearListHover(ifMatching: child.id)
                                            }
                                        },
                                        onFocus: {
                                            keyboardFocusedPath = child.path
                                            onFocus(child)
                                        },
                                        onDrillDown: { onDrillDown(child) },
                                        onAddToWhitelist: { storage.addPathToCleanWhitelist(child.path) },
                                        onRequestTrash: { onRequestTrash(child) }
                                    )
                                    .focused($keyboardFocusedPath, equals: child.path)
                                    .onChange(of: keyboardFocusedPath) { _, newPath in
                                        if newPath == child.path { onFocus(child) }
                                    }
                                    if idx < visible.count - 1 {
                                        HairlineDivider().padding(.leading, 36)
                                    }
                                }
                            }
                            .background(
                                DiskMapScrollActivityObserver { scrolling in
                                    hoverCoordinator.setListScrolling(scrolling)
                                }
                            )
                        }

                        if !showAllChildren && totalCount > Self.defaultLimit {
                            HairlineDivider()
                            HStack(spacing: 8) {
                                Text(l10n.tr("已显示 \(visible.count) / \(totalCount) 项", "Showing \(visible.count) of \(totalCount) items"))
                                    .workbenchCaption(tint: theme.inkSecondary)
                                Spacer()
                                Button {
                                    withAnimation(WorkbenchMotion.disclosure(opening: true, reduceMotion: effectiveReduceMotion)) {
                                        showAllChildren = true
                                    }
                                } label: {
                                    Text(l10n.tr("展开全部 \(totalCount) 项", "Show All \(totalCount)"))
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .buttonStyle(PrismSoftPillButtonStyle(tone: .primary, horizontalPadding: 9, verticalPadding: 3.5))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(theme.block.opacity(0.5))
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: MeridianMetrics.cardRadius, style: .continuous))
        }
        .onChange(of: parent.id) { _, _ in
            showAllChildren = false
        }
        .task(id: guidanceCacheKey) {
            let currentVisible = showAllChildren ? parent.children : Array(parent.children.prefix(Self.defaultLimit))
            rebuildGuidanceCache(for: currentVisible)
        }
    }
}

/// Isolated ranked directory/file row with `.prismHoverRow`, live chart hover sync,
/// and a stable trailing action slot (Reveal in Finder + Drill-Down chevron).
private struct DiskMapRankedRow: View {
    let child: DiskNode
    let parentSizeBytes: Int64
    let swatch: SunburstSwatch
    let isFocused: Bool
    let isExternallyHovered: Bool
    let guidance: ProtectedPathGuidance
    let showShare: Bool
    let sizeColumnWidth: CGFloat
    let shareColumnWidth: CGFloat
    let trailingSlotWidth: CGFloat
    let onHoverChanged: (Bool) -> Void
    let onFocus: () -> Void
    let onDrillDown: () -> Void
    let onAddToWhitelist: () -> Void
    let onRequestTrash: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var isLocalHovered = false

    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }
    private var isProtected: Bool { guidance.isProtected }

    var body: some View {
        let frac = child.fraction(of: parentSizeBytes)
        let showQuickReveal = (isLocalHovered || isFocused) && !isOffscreenCapture

        return HStack(spacing: 8) {
            Circle()
                .fill(child.isUnreadable ? theme.warningFill : swatch.fill)
                .frame(width: 7.5, height: 7.5)

            Image(systemName: child.isUnreadable ? "lock.slash" : (child.isDirectory ? "folder.fill" : "doc"))
                .font(.system(size: 12))
                .foregroundStyle(child.isUnreadable ? theme.warningInk : (child.isDirectory ? theme.inkSecondary : theme.inkTertiary))
                .frame(width: 15)

            VStack(alignment: .leading, spacing: 3.5) {
                HStack(spacing: 4) {
                    ZStack(alignment: .leading) {
                        Text(child.name)
                            .workbenchBody(weight: .semibold)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .hidden()
                        Text(child.name)
                            .workbenchBody(weight: isFocused ? .semibold : .medium)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    if isProtected {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 9.5))
                            .foregroundStyle(theme.warningInk)
                            .help(L10n.protectionReason(guidance, l10n.resolved))
                    } else if child.isPartiallyReadable {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 9.5))
                            .foregroundStyle(theme.warningInk)
                    }
                }
                SegmentedCapacityBar(
                    totalBytes: max(1, parentSizeBytes),
                    segments: [CapacitySegment(id: child.id, label: child.name, bytes: child.sizeBytes, tint: swatch.fill)],
                    height: 4.5
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(child.isUnreadable ? l10n.tr("无权限", "No Access") : ByteFormatting.format(child.sizeBytes))
                .workbenchMonoMetric(.compact, tint: child.isUnreadable ? theme.warningInk : theme.inkPrimary)
                .frame(width: sizeColumnWidth, alignment: .trailing)

            if showShare {
                Text(child.isUnreadable ? "—" : String(format: "%.1f%%", frac * 100))
                    .workbenchCaption()
                    .frame(width: shareColumnWidth, alignment: .trailing)
            }

            // Stable trailing slot: Reveal-in-Finder (fades in on hover/focus) + Drill-Down chevron
            HStack(spacing: 4) {
                Button { StoragePathActions.revealInFinder(child.path) } label: {
                    Image(systemName: "arrow.up.forward.square")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .buttonStyle(PrismIconButtonStyle(size: 22, cornerRadius: 5.5))
                .opacity(showQuickReveal ? 1 : 0)
                .allowsHitTesting(showQuickReveal)
                .animation(WorkbenchMotion.hover(entering: showQuickReveal, reduceMotion: effectiveReduceMotion), value: showQuickReveal)
                .help(L10n.revealInFinder(l10n.resolved))

                if child.isDirectory && !child.isUnreadable {
                    Button(action: onDrillDown) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(isLocalHovered || isFocused ? theme.inkPrimary : theme.inkTertiary)
                            .frame(width: 18, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(l10n.tr("进入 \(child.name)", "Drill Into \(child.name)"))
                } else {
                    Color.clear.frame(width: 18, height: 22)
                }
            }
            .frame(width: trailingSlotWidth, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .prismHoverRow(
            isSelected: isFocused,
            isExternallyHovered: isExternallyHovered,
            cornerRadius: 0,
            baseFill: .clear,
            onHoverChanged: { entering in
                isLocalHovered = entering
                onHoverChanged(entering)
            }
        )
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.return) {
            if child.isDirectory && !child.isUnreadable { onDrillDown(); return .handled }
            onFocus(); return .handled
        }
        .onKeyPress(.rightArrow) {
            if child.isDirectory && !child.isUnreadable { onDrillDown(); return .handled }
            return .ignored
        }
        .onTapGesture(count: 1) {
            onFocus()
        }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                if child.isDirectory && !child.isUnreadable {
                    onDrillDown()
                }
            }
        )
        .contextMenu {
            if child.isDirectory && !child.isUnreadable {
                Button(l10n.tr("进入 \(child.name)", "Drill Into \(child.name)")) { onDrillDown() }
            }
            Button(L10n.revealInFinder(l10n.resolved)) { StoragePathActions.revealInFinder(child.path) }
            Button(L10n.copyPath(l10n.resolved)) { StoragePathActions.copyPath(child.path) }
            if !isProtected && !child.isUnreadable {
                Divider()
                Button(l10n.tr("加入清理白名单", "Add to Clean Whitelist")) { onAddToWhitelist() }
                Button(l10n.tr("移至废纸篓…", "Move to Trash…"), role: .destructive) { onRequestTrash() }
            }
        }
    }
}
