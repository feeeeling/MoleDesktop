import SwiftUI
import MoleDesktopCore

/// Clean · System & App Caches workspace (Spec §2.3 Stage 2):
/// - Live `⌘F` search filter + `Cleanable Only` toggle + `Expand/Collapse All`
/// - Top 8pt harmonized category proportion bar inside the grouped `PrismCard`
/// - Collapsible right `StoragePathInspectorView` (`⌘⌥I`)
/// - Floating bottom `SafeCollectorBar` bound to `CleanExecutionPlan` & isolated Deep Clean menu
struct StorageCachesWorkspace: View {
    let storage: StorageWorkbenchStore
    let navigation: WorkbenchNavigationStore

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @FocusState private var isSearchFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Environment(\.colorSchemeContrast) private var contrast

    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }

    var body: some View {
        VStack(spacing: 0) {
            if storage.isExecutingDeepClean {
                deepCleanProgressView
            } else if storage.isScanningClean {
                scanningCachesView
            } else if case .failed = storage.cleanLoadState {
                emptyOrErrorStateView
            } else if let result = storage.cleanResult {
                if case .partial(let partialDetail) = storage.cleanLoadState {
                    HStack(spacing: 8) {
                        SemanticStatusPill(l10n.tr("部分扫描结果", "Partial Preview"), systemImage: "exclamationmark.triangle.fill", tone: .caution)
                        Text(partialDetail)
                            .workbenchCaption(tint: theme.inkPrimary)
                            .lineLimit(2)
                        Spacer(minLength: 8)
                        Button { storage.scanCleanDryRun() } label: {
                            Text(L10n.rescan(l10n.resolved))
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 7, horizontalPadding: 10, height: 26, surface: .card))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(theme.warningSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(theme.warningInk.opacity(0.28), lineWidth: 1)
                    )
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                    .transition(effectiveReduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                }

                GeometryReader { proxy in
                    let showInlineInspector = navigation.effectiveInspectorPresented && proxy.size.width >= 680
                    let inspectorWidth = min(336, max(280, proxy.size.width * 0.31))

                    ZStack(alignment: .bottom) {
                        HStack(alignment: .top, spacing: 14) {
                            cachesListPane(result: result)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)

                            if showInlineInspector {
                                StoragePathInspectorView(
                                    storage: storage,
                                    onInspectInDiskMap: { path in
                                        let targetDir = directoryForDiskMapJump(path)
                                        navigation.apply(route: .storage(.diskMap))
                                        storage.startDiskAnalysis(path: targetDir)
                                    }
                                )
                                .frame(width: inspectorWidth)
                                .padding(.bottom, MeridianMetrics.collectorBottomInset)
                                .transition(
                                    effectiveReduceMotion
                                        ? .opacity
                                        : .move(edge: .trailing).combined(with: .opacity)
                                )
                            }
                        }
                        .padding(.horizontal, 20)
                        .animation(
                            WorkbenchMotion.inspectorToggle(reduceMotion: effectiveReduceMotion),
                            value: showInlineInspector
                        )

                        floatingCollectorBar(result: result)
                            .padding(.horizontal, 20)
                            .padding(.bottom, 14)
                    }
                }
            } else {
                emptyOrErrorStateView
            }
        }
        .onChange(of: navigation.searchFocusTrigger) { _, _ in
            if navigation.selectedDomain == .storage && navigation.storageTab == .caches {
                isSearchFocused = true
            }
        }
    }

    private var scanningCachesView: some View {
        let logSteps = max(0, storage.cleanLogs.count - 1)
        let lastLine = storage.cleanLogs.last ?? ""
        return VStack(spacing: 12) {
            PrismScanningRing(size: 32, lineWidth: 2.8)
            Text(l10n.tr("正在只读预检可清理缓存…", "Scanning reclaimable caches…"))
                .workbenchSection()
            Text(
                logSteps > 0
                    ? l10n.tr(
                        "已采集 \(ByteFormatting.formatCount(logSteps)) 条扫描记录",
                        "Collected \(ByteFormatting.formatCount(logSteps)) scan entries"
                    )
                    : " "
            )
            .font(.system(size: 11.8, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(theme.primaryInk)
            .contentTransition(.numericText(value: Double(logSteps)))
            .animation(WorkbenchMotion.dataMeter(reduceMotion: effectiveReduceMotion), value: logSteps)
            .frame(height: 18)
            .opacity(logSteps > 0 ? 1 : 0)
            Text(l10n.tr("扫描阶段绝不修改任何文件，确认后才会移至废纸篓。", "Read-only preview. No files are modified during scanning."))
                .workbenchCaption()
            Text(lastLine.isEmpty ? " " : lastLine)
                .workbenchPath(lineLimit: 1)
                .frame(maxWidth: 440, minHeight: 16, maxHeight: 16)
                .opacity(lastLine.isEmpty ? 0 : 1)
            Button { storage.cancelCleanScan() } label: {
                Text(l10n.tr("停止扫描", "Cancel Scan"))
                    .font(.system(size: 11.8, weight: .semibold))
            }
            .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: MeridianMetrics.controlRadius, horizontalPadding: 12, height: 28, surface: .card))
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var deepCleanProgressView: some View {
        let logSteps = max(0, storage.cleanLogs.count - 1)
        let lastLine = storage.cleanLogs.last ?? ""
        return VStack(spacing: 12) {
            PrismScanningRing(size: 32, lineWidth: 2.8, tint: theme.dangerFill)
            SemanticStatusPill(l10n.tr("深度清理进行中", "Deep Clean In Progress"), systemImage: "flame.fill", tone: .danger)
            Text(l10n.tr("正在执行引擎深度缓存清理…", "Running full automated cache & log cleanup…"))
                .workbenchSection()
            Text(
                logSteps > 0
                    ? l10n.tr(
                        "已处理 \(ByteFormatting.formatCount(logSteps)) 条引擎日志",
                        "Processed \(ByteFormatting.formatCount(logSteps)) engine events"
                    )
                    : " "
            )
            .font(.system(size: 11.8, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(theme.dangerInk)
            .contentTransition(.numericText(value: Double(logSteps)))
            .animation(WorkbenchMotion.dataMeter(reduceMotion: effectiveReduceMotion), value: logSteps)
            .frame(height: 18)
            .opacity(logSteps > 0 ? 1 : 0)
            Text(l10n.tr("严格遵守清理保护白名单，完成前请勿关闭应用。", "Honoring Clean Protection Whitelist. Do not close MoleDesktop until finished."))
                .workbenchCaption()
            Text(lastLine.isEmpty ? " " : lastLine)
                .workbenchPath(lineLimit: 1)
                .frame(maxWidth: 440, minHeight: 16, maxHeight: 16)
                .opacity(lastLine.isEmpty ? 0 : 1)
            Button { storage.cancelDeepClean() } label: {
                Text(l10n.tr("停止深度清理", "Cancel Deep Clean"))
                    .font(.system(size: 11.8, weight: .semibold))
            }
            .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: MeridianMetrics.controlRadius, horizontalPadding: 12, height: 28, surface: .card))
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var emptyOrErrorStateView: some View {
        switch storage.cleanLoadState {
        case .failed(let message):
            WorkbenchEmptyState(
                systemImage: "exclamationmark.octagon",
                title: l10n.tr("缓存预检扫描失败", "Cache Preview Scan Failed"),
                message: message,
                actionTitle: L10n.retry(l10n.resolved),
                action: { storage.scanCleanDryRun() }
            )
        case .cancelled:
            WorkbenchEmptyState(
                systemImage: "stop.circle",
                title: l10n.tr("已取消缓存预检", "Cache Preview Cancelled"),
                message: l10n.tr("未改动任何文件，可随时重新发起只读预检扫描。", "No files were modified. Run a preview scan whenever you are ready."),
                actionTitle: l10n.tr("重新预检扫描", "Run Preview Scan"),
                action: { storage.scanCleanDryRun() }
            )
        case .empty:
            WorkbenchEmptyState(
                systemImage: "checkmark.circle",
                title: l10n.tr("未发现可清理缓存", "No Reclaimable Caches Found"),
                message: l10n.tr("您的应用缓存、系统日志与开发缓存均已非常清爽。", "Your user caches, logs, and developer caches are already clean."),
                actionTitle: L10n.rescan(l10n.resolved),
                action: { storage.scanCleanDryRun() }
            )
        default:
            WorkbenchEmptyState(
                systemImage: "sparkles",
                title: l10n.tr("只读预检可安全清理缓存", "Preview Reclaimable Caches"),
                message: l10n.tr("发起一次只读扫描以盘点应用缓存、日志与开发工具缓存。勾选确认前不会改动任何磁盘文件。", "Run a read-only preview scan to inspect user caches, logs, and developer caches. Nothing is modified until you confirm."),
                actionTitle: l10n.tr("开始预检扫描", "Run Preview Scan"),
                action: { storage.scanCleanDryRun() }
            )
        }
    }

    private func cachesListPane(result: CleanScanResult) -> some View {
        @Bindable var store = storage
        let visible = storage.visibleCategories
        let allExpanded = !visible.isEmpty && visible.allSatisfy { storage.expandedCategoryIDs.contains($0.id) }
        let visibleSelectableCount = visible.reduce(0) { acc, cat in
            acc + cat.files.filter { !storage.protectionGuidance(for: $0.path).isProtected }.count
        }
        let visibleSelectedCount = visible.reduce(0) { acc, cat in
            acc + cat.files.filter { !storage.protectionGuidance(for: $0.path).isProtected && $0.isSelected }.count
        }
        let allVisibleSelected = visibleSelectableCount > 0 && visibleSelectedCount == visibleSelectableCount
        let searchShape = RoundedRectangle(cornerRadius: MeridianMetrics.controlRadius, style: .continuous)
        let searchBorderColor = isSearchFocused ? theme.primaryFill : theme.controlBorder.opacity(0.6)
        let searchBorderWidth: CGFloat = isSearchFocused ? 1.8 : (contrast == .increased ? 1.4 : 0.9)

        return VStack(spacing: 10) {
            // Filter & Summary Strip
            PrismCard(padding: 12, cornerRadius: MeridianMetrics.cardRadius) {
                VStack(spacing: 9) {
                    HStack(spacing: 8) {
                        SemanticStatusPill(
                            l10n.tr("只读安全预检", "Read-Only Preview"),
                            systemImage: "checkmark.shield",
                            tone: .healthy
                        )
                        Text(
                            l10n.tr(
                                "预计可回收 \(ByteFormatting.format(result.potentialSpaceBytes)) · 共 \(ByteFormatting.formatCount(result.totalItemCount)) 项",
                                "Estimated \(ByteFormatting.format(result.potentialSpaceBytes)) · \(ByteFormatting.formatCount(result.totalItemCount)) items"
                            )
                        )
                        .workbenchCaption(weight: .semibold, tint: theme.inkSecondary)
                        .contentTransition(.numericText())
                        .lineLimit(1)

                        Spacer(minLength: 4)

                        if let wlError = storage.cleanWhitelistOutcome.failureError {
                            SemanticStatusPill(
                                l10n.tr("白名单读取失败", "Whitelist Unreadable"),
                                systemImage: "xmark.octagon.fill",
                                tone: .danger
                            )
                            .help(wlError.errorDescription ?? "")
                        }

                        if visibleSelectableCount > 0 {
                            HStack(spacing: 5) {
                                Button {
                                    applyBulkVisibleSelection(visible: visible, select: !allVisibleSelected)
                                } label: {
                                    Text(allVisibleSelected ? l10n.tr("清空已选", "Clear") : l10n.tr("全选可见", "Select All"))
                                        .font(.system(size: 10.8, weight: .semibold))
                                        .lineLimit(1)
                                        .frame(minWidth: 66)
                                }
                                .buttonStyle(PrismSoftPillButtonStyle(tone: allVisibleSelected ? .neutral : .primary, horizontalPadding: 8, verticalPadding: 3))
                            }
                        }
                    }

                    // 8pt Category Proportion Bar (Spec §2.3 Stage 2)
                    categoryProportionBar(categories: result.categories, totalBytes: result.potentialSpaceBytes)

                    HStack(spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 11.5))
                                .foregroundStyle(isSearchFocused ? theme.primaryInk : theme.inkTertiary)
                            TextField(
                                l10n.tr("筛选已扫描路径或类别…", "Filter scanned paths or categories…"),
                                text: $store.searchQuery
                            )
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.inkPrimary)
                            .focused($isSearchFocused)
                            .onKeyPress(.escape) {
                                if !storage.searchQuery.isEmpty { storage.searchQuery = "" }
                                isSearchFocused = false
                                return .handled
                            }
                            if !storage.searchQuery.isEmpty {
                                Button {
                                    storage.searchQuery = ""
                                    isSearchFocused = false
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(theme.inkTertiary)
                                }
                                .buttonStyle(.plain)
                            } else {
                                KeycapHint("⌘F")
                            }
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 28)
                        .background(theme.block, in: searchShape)
                        .overlay(searchShape.strokeBorder(searchBorderColor, lineWidth: searchBorderWidth))
                        .animation(WorkbenchMotion.hover(entering: isSearchFocused, reduceMotion: effectiveReduceMotion), value: isSearchFocused)

                        Toggle(l10n.tr("仅看可清理", "Cleanable Only"), isOn: $store.showReclaimableOnly)
                            .toggleStyle(WorkbenchCheckboxToggleStyle())
                            .font(.system(size: 11.8, weight: .medium))
                            .foregroundStyle(theme.inkSecondary)
                            .fixedSize()

                        if storage.showSelectedOnly {
                            Button {
                                withAnimation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion)) {
                                    storage.clearAllCacheFilters()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(l10n.tr("仅显示已选", "Selected Only"))
                                    Image(systemName: "xmark.circle.fill").font(.system(size: 10))
                                }
                                .font(.system(size: 11, weight: .semibold))
                            }
                            .buttonStyle(PrismSoftPillButtonStyle(tone: .primary, horizontalPadding: 8.5, verticalPadding: 4))
                            .transition(effectiveReduceMotion ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
                        }

                        Button {
                            withAnimation(WorkbenchMotion.disclosure(opening: !allExpanded, reduceMotion: effectiveReduceMotion)) {
                                if allExpanded { storage.expandedCategoryIDs.removeAll() }
                                else { storage.expandedCategoryIDs = Set(visible.map(\.id)) }
                            }
                        } label: {
                            Text(allExpanded ? l10n.tr("全部折叠", "Collapse All") : l10n.tr("全部展开", "Expand All"))
                                .font(.system(size: 11.5, weight: .medium))
                                .lineLimit(1)
                                .frame(minWidth: 74)
                        }
                        .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 7, horizontalPadding: 9, height: 28, surface: .block))
                        .disabled(visible.isEmpty)
                    }
                }
            }

            // Grouped Category & File Tree
            ScrollViewReader { scrollProxy in
                ScrollView {
                    VStack(spacing: 0) {
                        if visible.isEmpty {
                            PrismCard(padding: 18, cornerRadius: MeridianMetrics.cardRadius) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(
                                            storage.isFilteringCaches
                                                ? l10n.tr("没有匹配的类别或路径", "No matching categories or paths")
                                                : l10n.tr("未发现可清理项目", "No reclaimable items found")
                                        )
                                        .workbenchSection()
                                        Text(
                                            storage.isFilteringCaches
                                                ? l10n.tr("清空搜索条件或关闭「仅看可清理」即可查看全部项目。", "Clear your filter to inspect all scanned items.")
                                                : l10n.tr("点击重新扫描以检查最新产生的缓存。", "Run Rescan to check for newly accumulated caches.")
                                        )
                                        .workbenchCaption()
                                    }
                                    Spacer()
                                    if storage.isFilteringCaches {
                                        Button {
                                            withAnimation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion)) {
                                                storage.clearAllCacheFilters()
                                            }
                                        } label: {
                                            Text(l10n.tr("清除筛选", "Clear Filter"))
                                                .font(.system(size: 11.8, weight: .semibold))
                                        }
                                        .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: MeridianMetrics.controlRadius, horizontalPadding: 11, height: 28, surface: .card))
                                    }
                                }
                            }
                        } else {
                            PrismCard(padding: 0, cornerRadius: MeridianMetrics.cardRadius) {
                                LazyVStack(spacing: 0) {
                                    ForEach(Array(visible.enumerated()), id: \.element.id) { idx, category in
                                        StorageCacheCategoryRow(
                                            category: category,
                                            categoryColor: theme.sunburstSwatches[idx % theme.sunburstSwatches.count].fill,
                                            storage: storage,
                                            onInspectInDiskMap: { path in
                                                let targetDir = directoryForDiskMapJump(path)
                                                navigation.apply(route: .storage(.diskMap))
                                                storage.startDiskAnalysis(path: targetDir)
                                            }
                                        )
                                        .id(category.id)
                                        if idx < visible.count - 1 {
                                            HairlineDivider()
                                        }
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: MeridianMetrics.cardRadius, style: .continuous))
                            }
                        }
                    }
                    .padding(.bottom, MeridianMetrics.collectorBottomInset)
                }
                .onChange(of: storage.showSelectedScrollToken) { _, _ in
                    let targetID = storage.focusedEntryPath ?? storage.focusedCategoryID
                    if let targetID {
                        withAnimation(effectiveReduceMotion ? nil : .easeOut(duration: 0.16)) {
                            scrollProxy.scrollTo(targetID, anchor: .top)
                        }
                    }
                }
            }
        }
        .onChange(of: storage.searchQuery) { _, newValue in
            if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                withAnimation(WorkbenchMotion.disclosure(opening: true, reduceMotion: effectiveReduceMotion)) {
                    storage.expandedCategoryIDs = Set(storage.visibleCategories.map(\.id))
                }
            }
        }
    }

    private func applyBulkVisibleSelection(visible: [CleanCategory], select: Bool) {
        let filterActive = storage.isFilteringCaches
        for cat in visible {
            let visiblePaths: Set<String>? = filterActive ? Set(cat.files.map(\.path)) : nil
            storage.toggleCleanCategory(cat.id, selected: select, visiblePaths: visiblePaths)
        }
    }

    private func categoryProportionBar(categories: [CleanCategory], totalBytes: Int64) -> some View {
        let swatches = theme.sunburstSwatches
        let segs: [CapacitySegment] = categories.enumerated().map { idx, cat in
            CapacitySegment(
                id: cat.id,
                label: L10n.cleanCategoryName(cat.name, l10n.resolved),
                bytes: cat.displayEstimatedBytes,
                tint: swatches[idx % swatches.count].fill
            )
        }
        return SegmentedCapacityBar(
            totalBytes: max(1, max(totalBytes, segs.reduce(0) { $0 + $1.bytes })),
            segments: segs,
            height: 8
        )
    }

    private func floatingCollectorBar(result: CleanScanResult) -> some View {
        let selectedFiles = storage.selectedEntries
        let count = selectedFiles.count
        let selectedCats = result.categories.filter { cat in
            cat.files.contains { storage.selectedEntryPaths.contains($0.path) }
        }
        let sizeText = ByteFormatting.format(storage.selectedBytes)
        let isBusy = storage.isScanningClean || storage.isExecutingClean || storage.isExecutingDeepClean
        let hasWhitelistError = !storage.cleanWhitelistOutcome.isSafeToProceed
        let swatches = theme.sunburstSwatches

        let segments: [(Double, Color)] = result.categories.enumerated().compactMap { idx, cat in
            let bytes = cat.files.filter { storage.selectedEntryPaths.contains($0.path) }.reduce(Int64(0)) { $0 + $1.sizeBytes }
            guard bytes > 0 else { return nil }
            return (Double(bytes), swatches[idx % swatches.count].fill)
        }

        let headline: String = {
            if count == 0 {
                return l10n.tr("尚未勾选待清理项目", "No items staged")
            }
            return l10n.tr(
                "已选 \(selectedCats.count) 类 · \(ByteFormatting.formatCount(count)) 条路径 · 共",
                "\(selectedCats.count) categories · \(ByteFormatting.formatCount(count)) paths staged ·"
            )
        }()

        let whitelistCount = storage.cleanWhitelistPatterns.count
        let safetySubtitle: String = {
            if hasWhitelistError {
                return l10n.tr("白名单读取异常，已启用安全熔断暂停清理", "Whitelist unreadable — Fail-Closed protection active")
            }
            return l10n.tr(
                "移至废纸篓（可随时还原）· 已保护 \(whitelistCount) 条白名单规则",
                "Reversible Trash-First mode · \(whitelistCount) whitelist rules active"
            )
        }()

        return SafeCollectorBar(
            headline: headline,
            sizeText: count > 0 ? sizeText : "",
            safetySubtitle: safetySubtitle,
            segments: segments,
            hiddenSelectedCount: storage.hiddenSelectedCount,
            onShowSelected: { storage.clearFiltersToShowSelected() },
            primaryTitle: count > 0
                ? l10n.tr("移至废纸篓 (\(sizeText))", "Move \(sizeText) to Trash")
                : l10n.tr("移至废纸篓", "Move to Trash"),
            commitTone: .safeTrash,
            canCommit: count > 0 && !isBusy && !storage.isCleanPreviewStaleAfterFailure && !hasWhitelistError,
            onCommit: { storage.requestTrashConfirmation() }
        ) {
            Menu {
                Button(L10n.rescan(l10n.resolved)) { storage.scanCleanDryRun() }
                if hasWhitelistError {
                    Button(l10n.tr("重新加载白名单", "Reload Protection Whitelist")) { storage.reloadCleanProtectionRules() }
                }
                Divider()
                Button(l10n.tr("深度清理…", "Deep Clean…"), role: .destructive) {
                    storage.reloadCleanProtectionRules()
                    storage.isDeepCleanConfirmationPresented = true
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11, weight: .semibold))
                    Text(l10n.tr("高级清理…", "Advanced…"))
                        .font(.system(size: 11.8, weight: .medium))
                }
                .foregroundStyle(theme.inkSecondary)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(theme.block, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(theme.cardOpticalStroke, lineWidth: 0.75)
                )
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(isBusy)
        }
    }

    private func directoryForDiskMapJump(_ path: String) -> String {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
            return path
        }
        return URL(fileURLWithPath: path).deletingLastPathComponent().path
    }
}
