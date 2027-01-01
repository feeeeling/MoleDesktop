import SwiftUI
import AppKit
import MoleDesktopCore

/// Right application inspector card featuring `BundleLeftoverSplitGauge` (12pt dual-color ratio gauge)
/// and confidence-tiered (`Exact` / `Shared` / `Heuristic`) checklist (Spec §2.3 Stage 4).
struct ApplicationDetailPane: View {
    let store: SoftwareMaintenanceStore
    let navigation: WorkbenchNavigationStore
    let app: InstalledApp
    let isCompact: Bool

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var hoveredPathID: String?
    @State private var collapsedTiers: Set<LeftoverMatchConfidence> = []

    private var motionDisabled: Bool { reduceMotion || isOffscreenCapture }

    private var bundleBytes: Int64 {
        let scanned = store.selectedAppLeftovers.filter { $0.kind == .appBundle }.reduce(Int64(0)) { $0 + $1.sizeBytes }
        return scanned > 0 ? scanned : app.bundleSizeBytes
    }

    private var leftoverBytes: Int64 {
        store.selectedAppLeftovers.filter { $0.kind != .appBundle }.reduce(Int64(0)) { $0 + $1.sizeBytes }
    }

    private var isFullUninstall: Bool { store.includesAppBundleInSelection }
    private var runningInstances: [RunningAppDescriptor] { store.selectedAppRunningInstances }
    private var isHiddenByFilter: Bool { store.isSelectedAppHiddenByFilter }

    private var groupedLeftovers: [(tier: LeftoverMatchConfidence, items: [AppLeftover])] {
        LeftoverMatchConfidence.allCases.compactMap { tier in
            let items = store.selectedAppLeftovers.filter { $0.confidence == tier }
            return items.isEmpty ? nil : (tier, items)
        }
    }

    var body: some View {
        PrismCard(padding: 0, cornerRadius: MeridianMetrics.cardRadius, fillHeight: true) {
            VStack(spacing: 0) {
                detailHeader
                HairlineDivider()

                if store.isLoadingLeftovers {
                    VStack(spacing: 12) {
                        PrismScanningRing(size: 24, lineWidth: 2.3)
                        Text(l10n.tr("正在检索应用本体与 ~/Library 残留…", "Inspecting bundle and ~/Library leftovers…"))
                            .workbenchCaption()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            if isHiddenByFilter {
                                hiddenSelectionBanner
                                    .transition(motionDisabled ? .opacity : .move(edge: .top).combined(with: .opacity))
                            }
                            if !runningInstances.isEmpty {
                                runningAppAlertBanner
                                    .transition(motionDisabled ? .opacity : .move(edge: .top).combined(with: .opacity))
                            }
                            if !store.selectedAppLeftoverReadErrors.isEmpty {
                                leftoverReadErrorsBanner
                                    .transition(motionDisabled ? .opacity : .move(edge: .top).combined(with: .opacity))
                            }
                            uninstallModeSelector
                            associatedFilesSection
                        }
                        .padding(14)
                        .animation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled), value: isHiddenByFilter)
                        .animation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled), value: runningInstances.isEmpty)
                        .animation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled), value: store.selectedAppLeftoverReadErrors.count)
                    }
                    .transition(.opacity)
                }
            }
            .animation(WorkbenchMotion.stageTransition(reduceMotion: motionDisabled), value: store.isLoadingLeftovers)
            .clipShape(RoundedRectangle(cornerRadius: MeridianMetrics.cardRadius, style: .continuous))
        }
    }

    private var detailHeader: some View {
        let totalBytes = bundleBytes + leftoverBytes
        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 11) {
                SoftwareAppIconView(app: app, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(app.name).workbenchTitle().lineLimit(1)
                        if let ver = app.version, !ver.isEmpty {
                            Text("v\(ver)")
                                .workbenchCaption(weight: .semibold, tint: theme.inkTertiary)
                        }
                    }
                    Text(
                        app.bundleID.isEmpty
                            ? PathFormatting.abbreviatingHome(app.path)
                            : "\(app.bundleID) · \(localizedSource(app.source))"
                    )
                    .workbenchPath(lineLimit: 1)
                    .help(app.path)
                }
                Spacer(minLength: 4)
                Button { revealInFinder(app.path) } label: {
                    Label(l10n.tr("访达", "Finder"), systemImage: "arrow.up.forward.square")
                        .font(.system(size: 11.2, weight: .medium))
                }
                .buttonStyle(
                    PrismSecondaryButtonStyle(
                        cornerRadius: 7,
                        horizontalPadding: 9,
                        height: 27,
                        surface: .block
                    )
                )
            }

            // Signature 12pt Bundle vs Leftover Split Gauge (Spec §2.3 Stage 4)
            // Always rendered with equal-height silent placeholder track while loading for 0.0pt vertical shift.
            VStack(alignment: .leading, spacing: 6) {
                Group {
                    if store.isLoadingLeftovers {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(theme.inset)
                            .frame(height: 12)
                    } else {
                        SegmentedCapacityBar(
                            totalBytes: max(1, totalBytes),
                            segments: [
                                CapacitySegment(id: "bundle", label: "Bundle", bytes: bundleBytes, tint: theme.series2),
                                CapacitySegment(id: "leftover", label: "Leftover", bytes: leftoverBytes, tint: theme.primaryFill)
                            ],
                            height: 12
                        )
                    }
                }
                .frame(height: 12)

                HStack(spacing: 12) {
                    HStack(spacing: 5) {
                        Circle().fill(theme.series2).frame(width: 7, height: 7)
                        Text(l10n.tr("应用本体 \(ByteFormatting.format(bundleBytes))", "App Bundle \(ByteFormatting.format(bundleBytes))"))
                            .workbenchCaption(weight: .semibold, tint: theme.inkSecondary)
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(bundleBytes)))
                            .animation(WorkbenchMotion.dataMeter(reduceMotion: motionDisabled), value: bundleBytes)
                    }
                    HStack(spacing: 5) {
                        Circle()
                            .fill(store.isLoadingLeftovers ? theme.inkTertiary.opacity(0.35) : theme.primaryFill)
                            .frame(width: 7, height: 7)
                        if store.isLoadingLeftovers {
                            Text(l10n.tr("资源库残留 扫描中…", "Library Data Scanning…"))
                                .workbenchCaption(weight: .medium, tint: theme.inkTertiary)
                        } else {
                            Text(l10n.tr("资源库残留 \(ByteFormatting.format(leftoverBytes))", "Library Data \(ByteFormatting.format(leftoverBytes))"))
                                .workbenchCaption(weight: .semibold, tint: theme.primaryInk)
                                .monospacedDigit()
                                .contentTransition(.numericText(value: Double(leftoverBytes)))
                                .animation(WorkbenchMotion.dataMeter(reduceMotion: motionDisabled), value: leftoverBytes)
                        }
                    }
                    Spacer(minLength: 4)
                    Text(store.isLoadingLeftovers ? "\(ByteFormatting.format(bundleBytes))+" : ByteFormatting.format(totalBytes))
                        .workbenchCaption(weight: .bold, tint: store.isLoadingLeftovers ? theme.inkTertiary : theme.inkPrimary)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(totalBytes)))
                        .animation(WorkbenchMotion.dataMeter(reduceMotion: motionDisabled), value: totalBytes)
                }
                .lineLimit(1)
                .frame(height: 16)
            }
        }
        .padding(14)
    }

    private var uninstallModeSelector: some View {
        HStack(spacing: 8) {
            modeOptionButton(
                mode: .removeAppAndLeftovers,
                title: l10n.tr("全选本体与残留", "Select App + Leftovers"),
                icon: "checklist.checked",
                isDestructive: true
            )
            modeOptionButton(
                mode: .leftoversOnly,
                title: l10n.tr("仅勾选残留项", "Select Leftovers Only"),
                icon: "sparkles",
                isDestructive: false
            )
        }
    }

    private func modeOptionButton(mode: UninstallMode, title: String, icon: String, isDestructive: Bool) -> some View {
        let selected = store.uninstallMode == mode
        let pillTone: WorkbenchStatusTone = selected ? (isDestructive ? .danger : .primary) : .neutral
        let activeBorder = isDestructive ? theme.dangerInk.opacity(0.42) : theme.primaryInk.opacity(0.42)

        return Button {
            withAnimation(WorkbenchMotion.tabSlide(reduceMotion: motionDisabled)) {
                store.applyUninstallMode(mode)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                ZStack {
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                        .hidden()
                    Text(title)
                        .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(
            PrismSoftPillButtonStyle(
                tone: pillTone,
                horizontalPadding: 11,
                verticalPadding: 7
            )
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(selected ? activeBorder : .clear, lineWidth: 1)
                .allowsHitTesting(false)
        )
        .animation(WorkbenchMotion.tabSlide(reduceMotion: motionDisabled), value: selected)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var associatedFilesSection: some View {
        let hasNonExact = store.selectedAppLeftovers.contains { $0.confidence != .exact }
        let groups = groupedLeftovers
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(
                    l10n.tr(
                        "关联路径与置信度清单（\(ByteFormatting.formatCount(store.selectedAppLeftovers.count))）",
                        "Associated Paths (\(ByteFormatting.formatCount(store.selectedAppLeftovers.count)))"
                    )
                )
                .workbenchCaption(weight: .semibold, tint: theme.inkSecondary)
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(store.selectedAppLeftovers.count)))
                Spacer()
                if hasNonExact {
                    Text(l10n.tr("共享/推测项默认不勾选", "Shared / Heuristic unchecked by default"))
                        .workbenchCaption(weight: .medium, tint: theme.warningInk)
                }
            }

            ForEach(groups, id: \.tier) { group in
                confidenceTierGroup(tier: group.tier, items: group.items)
            }
        }
    }

    private func confidenceTierGroup(tier: LeftoverMatchConfidence, items: [AppLeftover]) -> some View {
        let isExpanded = !collapsedTiers.contains(tier)
        let tierBytes = items.reduce(Int64(0)) { $0 + $1.sizeBytes }
        let selectedCount = items.filter(\.isSelected).count
        let isCautionTier = tier != .exact

        return PrismBlock(padding: 0, cornerRadius: MeridianMetrics.blockRadius) {
            VStack(spacing: 0) {
                Button {
                    withAnimation(WorkbenchMotion.disclosure(opening: !isExpanded, reduceMotion: motionDisabled)) {
                        if isExpanded {
                            collapsedTiers.insert(tier)
                        } else {
                            collapsedTiers.remove(tier)
                        }
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(theme.inkTertiary)
                            .frame(width: 12)
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                            .animation(
                                WorkbenchMotion.disclosure(opening: isExpanded, reduceMotion: motionDisabled),
                                value: isExpanded
                            )

                        Image(systemName: confidenceSymbol(for: tier))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isCautionTier ? theme.warningInk : theme.primaryInk)

                        Text(confidenceTierTitle(for: tier))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.inkPrimary)

                        Text("\(selectedCount)/\(items.count)")
                            .font(.system(size: 10, weight: .bold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(isCautionTier ? theme.warningInk : theme.primaryInk)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(isCautionTier ? theme.warningSoft : theme.primarySoft, in: Capsule(style: .continuous))
                            .animation(WorkbenchMotion.dataMeter(reduceMotion: motionDisabled), value: selectedCount)

                        Spacer(minLength: 4)

                        Text(ByteFormatting.format(tierBytes))
                            .workbenchMonoMetric(.compact, tint: theme.inkSecondary)
                            .contentTransition(.numericText(value: Double(tierBytes)))
                            .fixedSize()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .prismHoverRow(cornerRadius: 8)
                }
                .buttonStyle(.plain)

                if isExpanded {
                    HairlineDivider()
                    VStack(spacing: 1) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                            associatedPathRow(item)
                            if idx < items.count - 1 {
                                HairlineDivider().padding(.leading, 38).padding(.trailing, 8)
                            }
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 4)
                    .transition(
                        motionDisabled
                            ? .opacity
                            : .opacity.combined(with: .move(edge: .top))
                    )
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: MeridianMetrics.blockRadius, style: .continuous))
        }
    }

    private func confidenceTierTitle(for tier: LeftoverMatchConfidence) -> String {
        switch tier {
        case .exact:
            return l10n.tr("精确匹配", "Exact Match")
        case .sharedOrGroup:
            return L10n.confidenceLabel(.sharedOrGroup, l10n.resolved)
        case .heuristic:
            return L10n.confidenceLabel(.heuristic, l10n.resolved)
        }
    }

    private func confidenceSymbol(for tier: LeftoverMatchConfidence) -> String {
        switch tier {
        case .exact: return "checkmark.seal.fill"
        case .sharedOrGroup: return "person.2.fill"
        case .heuristic: return "questionmark.circle.fill"
        }
    }

    private func associatedPathRow(_ item: AppLeftover) -> some View {
        let isApp = item.kind == .appBundle
        let isHovered = hoveredPathID == item.id
        return HStack(spacing: 8) {
            Toggle("", isOn: Binding(get: { item.isSelected }, set: { _ in store.toggleLeftover(item.id) }))
                .labelsHidden()
                .toggleStyle(WorkbenchCheckboxToggleStyle())

            Image(systemName: item.kind.systemImage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isApp ? theme.dangerInk : theme.inkSecondary)
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(item.fileName).workbenchBody(weight: .medium).lineLimit(1)
                    if item.confidence == .sharedOrGroup {
                        SemanticStatusPill(L10n.confidenceLabel(.sharedOrGroup, l10n.resolved), systemImage: "person.2", tone: .caution)
                    } else if item.confidence == .heuristic {
                        SemanticStatusPill(L10n.confidenceLabel(.heuristic, l10n.resolved), systemImage: "questionmark.circle", tone: .caution)
                    }
                }
                HStack(spacing: 5) {
                    Text(L10n.leftoverKindLabel(item.kind, l10n.resolved))
                        .workbenchCaption(weight: .semibold, tint: isApp ? theme.dangerInk : theme.inkSecondary)
                        .fixedSize()
                    Text("·").workbenchCaption()
                    Text(PathFormatting.abbreviatingHome(item.path))
                        .workbenchPath(lineLimit: 1)
                        .help(item.path)
                }
            }

            Spacer(minLength: 4)

            Text(ByteFormatting.format(item.sizeBytes))
                .workbenchMonoMetric(.compact, tint: theme.inkPrimary)
                .contentTransition(.numericText(value: Double(item.sizeBytes)))
                .fixedSize()
                .frame(minWidth: 68, alignment: .trailing)

            Button { revealInFinder(item.path) } label: {
                Image(systemName: "arrow.up.forward.square")
                    .font(.system(size: 11))
            }
            .buttonStyle(PrismIconButtonStyle(size: 24, cornerRadius: 6))
            .frame(width: 24, height: 24)
            .opacity(isHovered ? 1 : 0)
            .allowsHitTesting(isHovered)
            .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: motionDisabled), value: isHovered)
            .help(L10n.revealInFinder(l10n.resolved))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 7)
        .prismHoverRow(
            isSelected: false,
            isChecked: item.isSelected && !isApp,
            cornerRadius: 7,
            baseFill: isApp && item.isSelected ? theme.dangerSoft.opacity(0.68) : .clear,
            onHoverChanged: { entering in
                hoveredPathID = entering ? item.id : (hoveredPathID == item.id ? nil : hoveredPathID)
            }
        )
        .contextMenu {
            Button(L10n.revealInFinder(l10n.resolved)) { revealInFinder(item.path) }
            Button(L10n.copyPath(l10n.resolved)) { StoragePathActions.copyPath(item.path) }
        }
    }

    private var hiddenSelectionBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "eye.slash.fill").foregroundStyle(theme.warningInk)
            VStack(alignment: .leading, spacing: 2) {
                Text(l10n.tr("\(app.name) 已被当前搜索筛选隐藏", "\(app.name) is hidden by search filter"))
                    .workbenchCaption(weight: .semibold, tint: theme.inkPrimary)
                Text(l10n.tr("清除搜索词或选择可见应用后即可提交卸载。", "Clear the search filter before uninstalling."))
                    .workbenchCaption(tint: theme.inkSecondary)
            }
            Spacer(minLength: 4)
            Button {
                withAnimation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled)) {
                    store.softwareSearchText = ""
                }
            } label: {
                Text(l10n.tr("清除筛选", "Clear Filter"))
                    .font(.system(size: 11.2, weight: .semibold))
            }
            .buttonStyle(
                PrismSecondaryButtonStyle(
                    cornerRadius: 7,
                    horizontalPadding: 9,
                    height: 26,
                    surface: .card
                )
            )
        }
        .padding(10)
        .background(theme.warningSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(theme.warningInk.opacity(0.28), lineWidth: 1)
        )
    }

    private var runningAppAlertBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                SemanticStatusPill(l10n.tr("应用正在运行", "Application Running"), systemImage: "exclamationmark.triangle.fill", tone: .danger)
                Spacer()
                Button {
                    withAnimation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled)) {
                        store.refreshRunningApplicationsStatus()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise").font(.system(size: 10, weight: .semibold))
                        Text(l10n.tr("重新检测", "Re-check")).font(.system(size: 11, weight: .semibold))
                    }
                }
                .buttonStyle(PrismSoftPillButtonStyle(tone: .danger, horizontalPadding: 9, verticalPadding: 4))
            }
            Text(
                l10n.tr(
                    "\(app.name) 正在运行，请先退出应用后再卸载或清理其关联文件。",
                    "Quit \(app.name) before removing its app bundle or Library data."
                )
            )
            .workbenchCaption(tint: theme.inkPrimary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(theme.dangerSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(theme.dangerInk.opacity(0.28), lineWidth: 1)
        )
    }

    private var leftoverReadErrorsBanner: some View {
        let errors = store.selectedAppLeftoverReadErrors
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                SemanticStatusPill(
                    l10n.tr("\(errors.count) 个资源库目录受权限限制", "\(errors.count) Library Folders Unreadable"),
                    systemImage: "exclamationmark.triangle.fill",
                    tone: .caution
                )
                Spacer(minLength: 0)
                Button {
                    store.openFullDiskAccessSettings()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "externaldrive.badge.checkmark")
                            .font(.system(size: 10, weight: .semibold))
                        Text(l10n.tr("完全磁盘访问权限", "Full Disk Access"))
                            .font(.system(size: 11, weight: .medium))
                    }
                }
                .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 7, horizontalPadding: 9, height: 24, surface: .card))
            }
            Text(errors.first ?? "")
                .workbenchCaption(tint: theme.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)

            SystemPermissionAppDragGuideView(style: .standardBanner)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.warningSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(theme.warningInk.opacity(0.28), lineWidth: 1)
        )
    }

    private func localizedSource(_ raw: String) -> String {
        guard l10n.isChinese else { return raw }
        switch raw {
        case "Installer": return "安装包"
        case "Direct": return "直接安装"
        default: return raw
        }
    }

    private func revealInFinder(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}
