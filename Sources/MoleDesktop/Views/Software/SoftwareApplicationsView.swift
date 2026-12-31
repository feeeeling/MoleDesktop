import SwiftUI
import MoleDesktopCore

/// Apps workspace split stage: Left searchable/sortable app catalog (`~440 pt`, bare 32×32 icons,
/// unused >60d & high-leftover tags) + Right `ApplicationDetailPane` + Floating bottom `SafeCollectorBar`.
struct SoftwareApplicationsView: View {
    let state: AppState
    let store: SoftwareMaintenanceStore
    let navigation: WorkbenchNavigationStore
    @Binding var sortOrder: SoftwareAppSortOrder
    @Binding var searchText: String
    var isSearchFocused: FocusState<Bool>.Binding
    let leftoverBytesByAppID: [String: Int64]

    private enum ActiveSoftwareSheet: Identifiable {
        case compactDetail(InstalledApp)
        case confirmUninstall(UninstallExecutionPlan)

        var id: String {
            switch self {
            case .compactDetail(let app): return "detail::\(app.id)"
            case .confirmUninstall(let plan): return "confirm::\(plan.id.uuidString)"
            }
        }
    }

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var activeSheet: ActiveSoftwareSheet?

    private var motionDisabled: Bool { reduceMotion || isOffscreenCapture }

    private var sortedApps: [InstalledApp] {
        store.filteredApps.sorted { lhs, rhs in
            let lLeftOpt = leftoverBytes(for: lhs), rLeftOpt = leftoverBytes(for: rhs)
            switch sortOrder {
            case .totalSize:
                if (lLeftOpt == nil) != (rLeftOpt == nil) { return lLeftOpt != nil }
                let lTot = bundleBytes(for: lhs) + (lLeftOpt ?? 0)
                let rTot = bundleBytes(for: rhs) + (rLeftOpt ?? 0)
                if lTot != rTot { return lTot > rTot }
            case .leftoverSize:
                if (lLeftOpt == nil) != (rLeftOpt == nil) { return lLeftOpt != nil }
                let lLeft = lLeftOpt ?? -1, rLeft = rLeftOpt ?? -1
                if lLeft != rLeft { return lLeft > rLeft }
            case .lastUsed:
                let lDate = lhs.lastUsedDate ?? .distantFuture
                let rDate = rhs.lastUsedDate ?? .distantFuture
                if lDate != rDate { return lDate < rDate }
            case .name:
                break
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private var maxTotalBytes: Int64 {
        sortedApps.map { bundleBytes(for: $0) + (leftoverBytes(for: $0) ?? 0) }.max() ?? 1
    }

    var body: some View {
        GeometryReader { geo in
            let showInspector = navigation.effectiveInspectorPresented && geo.size.width >= 760
            let leftWidth = showInspector ? min(442, max(356, floor(geo.size.width * 0.43))) : geo.size.width - 40

            ZStack(alignment: .bottom) {
                HStack(alignment: .top, spacing: 14) {
                    applicationsCatalogCard
                        .frame(width: showInspector ? leftWidth : nil)
                        .frame(maxWidth: showInspector ? leftWidth : .infinity, maxHeight: .infinity)

                    if showInspector {
                        ZStack {
                            if let selected = store.selectedApp {
                                ApplicationDetailPane(store: store, navigation: navigation, app: selected, isCompact: false)
                                    .id(selected.id)
                                    .transition(motionDisabled ? .identity : .opacity)
                            } else {
                                PrismCard(padding: 20, cornerRadius: MeridianMetrics.cardRadius, fillHeight: true) {
                                    WorkbenchEmptyState(
                                        systemImage: "square.stack.3d.up",
                                        title: l10n.tr("选择左侧应用查看详情", "Select an Application"),
                                        message: l10n.tr("查看应用本体与 ~/Library 残留双色比例尺、置信度分级清单与安全卸载选项。", "Inspect .app bundle vs ~/Library leftovers, confidence tiers, and safe uninstall options.")
                                    )
                                }
                                .transition(motionDisabled ? .identity : .opacity)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .animation(WorkbenchMotion.stageTransition(reduceMotion: motionDisabled), value: store.selectedAppID)
                        .transition(
                            motionDisabled
                                ? .identity
                                : .move(edge: .trailing).combined(with: .opacity)
                        )
                    }
                }
                .animation(WorkbenchMotion.inspectorToggle(reduceMotion: motionDisabled), value: showInspector)
                .padding(.horizontal, 20)
                .padding(.bottom, MeridianMetrics.collectorBottomInset)

                if let selected = store.selectedApp {
                    appsCollectorBar(for: selected, showInspectSheetButton: !showInspector)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 14)
                }
            }
        }
        .sheet(item: $activeSheet, onDismiss: {
            if case .confirmUninstall = activeSheet {
                store.pendingUninstallPlan = nil
            }
            navigation.setModalSheetPresented(false)
        }) { sheet in
            switch sheet {
            case .compactDetail(let selected):
                VStack(spacing: 0) {
                    HStack {
                        Text(l10n.tr("应用残留核查 · \(selected.name)", "Inspect & Uninstall · \(selected.name)"))
                            .workbenchSection()
                        Spacer()
                        Button(L10n.done(l10n.resolved)) { activeSheet = nil }
                            .buttonStyle(
                                PrismSecondaryButtonStyle(
                                    cornerRadius: MeridianMetrics.controlRadius,
                                    horizontalPadding: 11,
                                    height: 26,
                                    surface: .card
                                )
                            )
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(theme.page)
                    HairlineDivider()
                    ApplicationDetailPane(store: store, navigation: navigation, app: selected, isCompact: true)
                        .padding(14)
                }
                .frame(width: 540, height: 560)
                .background(theme.page)
                .meridianRootTheme(themeStore: state.theme, l10n: state.l10n, elevatedSheet: true)

            case .confirmUninstall(let plan):
                ApplicationUninstallConfirmSheet(
                    plan: plan,
                    isExecuting: store.isExecutingUninstall,
                    isCancelling: store.isCancellingUninstall,
                    onRecheck: { store.recheckPendingUninstallPlan() },
                    onConfirm: { frozenPlan in store.commitUninstallPlan(frozenPlan) },
                    onCancel: {
                        store.pendingUninstallPlan = nil
                        activeSheet = nil
                    },
                    onCancelExecution: { store.cancelActiveUninstall() }
                )
                .meridianRootTheme(themeStore: state.theme, l10n: state.l10n, elevatedSheet: true)
            }
        }
        .onChange(of: store.pendingUninstallPlan) { _, newPlan in
            if let plan = newPlan {
                activeSheet = .confirmUninstall(plan)
            } else if case .confirmUninstall = activeSheet {
                activeSheet = nil
            }
        }
        .onChange(of: activeSheet != nil) { _, presented in
            navigation.setModalSheetPresented(presented)
        }
        .onDisappear {
            if activeSheet != nil { navigation.setModalSheetPresented(false) }
        }
    }

    private var applicationsCatalogCard: some View {
        let shape = RoundedRectangle(cornerRadius: MeridianMetrics.controlRadius, style: .continuous)
        let focused = isSearchFocused.wrappedValue
        let borderColor = focused ? theme.primaryFill : theme.controlBorder.opacity(0.6)
        let borderWidth: CGFloat = focused ? 1.8 : (contrast == .increased ? 1.4 : 0.9)

        return PrismCard(padding: 0, cornerRadius: MeridianMetrics.cardRadius, fillHeight: true) {
            VStack(spacing: 0) {
                // Search & Sort Strip
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11.5))
                            .foregroundStyle(focused ? theme.primaryInk : theme.inkTertiary)
                        TextField(
                            l10n.tr("搜索应用名称或 Bundle ID…", "Search apps or bundle IDs…"),
                            text: $searchText
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.inkPrimary)
                        .focused(isSearchFocused)
                        .onKeyPress(.escape) {
                            if !searchText.isEmpty { searchText = "" }
                            isSearchFocused.wrappedValue = false
                            return .handled
                        }
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                                isSearchFocused.wrappedValue = false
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
                    .background(theme.block, in: shape)
                    .overlay(shape.strokeBorder(borderColor, lineWidth: borderWidth))
                    .animation(WorkbenchMotion.hover(entering: focused, reduceMotion: motionDisabled), value: focused)

                    Menu {
                        ForEach(SoftwareAppSortOrder.allCases) { order in
                            Button {
                                withAnimation(WorkbenchMotion.tabSlide(reduceMotion: motionDisabled)) {
                                    sortOrder = order
                                }
                            } label: {
                                if sortOrder == order {
                                    Label(order.title(l10n.resolved), systemImage: "checkmark")
                                } else {
                                    Text(order.title(l10n.resolved))
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(sortOrder.title(l10n.resolved))
                                .font(.system(size: 11.2, weight: .medium))
                                .foregroundStyle(theme.inkSecondary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(theme.inkTertiary)
                        }
                        .frame(minWidth: 76)
                    }
                    .menuStyle(.borderlessButton)
                    .padding(.horizontal, 9)
                    .frame(minWidth: 94, minHeight: 28, maxHeight: 28)
                    .prismHoverRow(isSelected: false, cornerRadius: MeridianMetrics.controlRadius, baseFill: theme.block)
                    .fixedSize()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

                HairlineDivider()

                if store.isLoadingApps {
                    VStack(spacing: 12) {
                        PrismScanningRing(size: 26, lineWidth: 2.4)
                        Text(l10n.tr("正在盘点已安装应用…", "Scanning installed applications…")).workbenchCaption()
                        Button { store.cancelAppsLoad() } label: {
                            Text(L10n.cancel(l10n.resolved))
                                .font(.system(size: 11.8, weight: .medium))
                        }
                        .buttonStyle(
                            PrismSecondaryButtonStyle(
                                cornerRadius: MeridianMetrics.controlRadius,
                                horizontalPadding: 12,
                                height: 28,
                                surface: .card
                            )
                        )
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if sortedApps.isEmpty {
                    emptyOrErrorView
                } else {
                    let apps = sortedApps
                    let maxTotal = maxTotalBytes
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(apps.enumerated()), id: \.element.id) { idx, app in
                                applicationRow(for: app, maxTotal: maxTotal)
                                if idx < apps.count - 1 {
                                    let nextApp = apps[idx + 1]
                                    let hideDivider = store.selectedAppID == app.id || store.selectedAppID == nextApp.id
                                    HairlineDivider()
                                        .padding(.leading, 58)
                                        .padding(.trailing, 10)
                                        .opacity(hideDivider ? 0 : 1)
                                }
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 6)
                        .animation(WorkbenchMotion.tabSlide(reduceMotion: motionDisabled), value: sortOrder)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: MeridianMetrics.cardRadius, style: .continuous))
        }
    }

    private func applicationRow(for app: InstalledApp, maxTotal: Int64) -> some View {
        let isSelected = store.selectedAppID == app.id
        let appBytes = bundleBytes(for: app)
        let leftBytes = leftoverBytes(for: app)
        let totalBytes = appBytes + (leftBytes ?? 0)
        let leftPct = totalBytes > 0 ? Int((Double(leftBytes ?? 0) / Double(totalBytes) * 100.0).rounded()) : 0
        let highRatio = leftBytes != nil && leftPct >= 50
        let unusedDays: Int? = app.lastUsedDate.map { Int(Date().timeIntervalSince($0) / 86_400) }
        let isUnusedLong = (unusedDays ?? 0) >= 60

        return Button {
            withAnimation(WorkbenchMotion.stageTransition(reduceMotion: motionDisabled)) {
                store.selectApp(app)
            }
        } label: {
            HStack(spacing: 10) {
                SoftwareAppIconView(app: app, size: 32)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(app.name)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(theme.inkPrimary)
                            .lineLimit(1)

                        if isUnusedLong, let days = unusedDays {
                            Text(l10n.tr("超 \(days) 天未用", "Unused >\(days)d"))
                                .font(.system(size: 9.5, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(theme.warningInk)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(theme.warningSoft, in: Capsule(style: .continuous))
                                .fixedSize()
                        } else if highRatio {
                            Text(l10n.tr("残留占 \(leftPct)%", "\(leftPct)% Leftovers"))
                                .font(.system(size: 9.5, weight: .semibold))
                                .monospacedDigit()
                                .contentTransition(.numericText(value: Double(leftPct)))
                                .foregroundStyle(theme.warningInk)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(theme.warningSoft, in: Capsule(style: .continuous))
                                .fixedSize()
                                .animation(WorkbenchMotion.dataMeter(reduceMotion: motionDisabled), value: leftPct)
                        }
                    }

                    ResidualRatioBar(
                        appBytes: appBytes,
                        leftoverBytes: leftBytes ?? 0,
                        scaleTotalBytes: maxTotal,
                        height: 4.5
                    )
                    .frame(maxWidth: 160)
                }

                Spacer(minLength: 6)

                VStack(alignment: .trailing, spacing: 2) {
                    Text(leftBytes == nil ? "\(ByteFormatting.format(appBytes))+" : ByteFormatting.format(totalBytes))
                        .font(.system(size: 12.2, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(totalBytes)))
                        .foregroundStyle(theme.inkPrimary)
                        .animation(WorkbenchMotion.dataMeter(reduceMotion: motionDisabled), value: totalBytes)
                    Text(
                        leftBytes.map { "\(ByteFormatting.format(appBytes)) + \(ByteFormatting.format($0))" }
                            ?? ByteFormatting.format(appBytes)
                    )
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(theme.inkTertiary)
                    .animation(WorkbenchMotion.dataMeter(reduceMotion: motionDisabled), value: leftBytes)
                }
                .fixedSize()
                .frame(minWidth: 96, alignment: .trailing)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .frame(minHeight: 50)
            .prismHoverRow(isSelected: isSelected, cornerRadius: 8)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func appsCollectorBar(for selected: InstalledApp, showInspectSheetButton: Bool) -> some View {
        let checked = store.selectedAppLeftovers.filter(\.isSelected)
        let checkedBytes = checked.reduce(Int64(0)) { $0 + $1.sizeBytes }
        let sizeStr = ByteFormatting.format(checkedBytes)
        let isFull = store.includesAppBundleInSelection
        let hiddenByFilter = store.isSelectedAppHiddenByFilter
        let running = !store.selectedAppRunningInstances.isEmpty
        let canCommit = !checked.isEmpty && !hiddenByFilter && !store.isLoadingLeftovers && !store.isExecutingUninstall

        let bundleChecked = checked.filter { $0.kind == .appBundle }.reduce(Int64(0)) { $0 + $1.sizeBytes }
        let leftoverChecked = checked.filter { $0.kind != .appBundle }.reduce(Int64(0)) { $0 + $1.sizeBytes }

        let headline = isFull
            ? l10n.tr("即将卸载 \(selected.name)（共 \(checked.count) 项）·", "Uninstall \(selected.name) (\(checked.count) items) ·")
            : l10n.tr("仅清理 \(selected.name) 残留（\(checked.count) 项）·", "Clean \(selected.name) leftovers (\(checked.count) items) ·")

        let safetySubtitle: String = {
            if running {
                return l10n.tr("\(selected.name) 正在运行，请先退出后再提交", "Quit \(selected.name) before moving files to Trash")
            }
            if hiddenByFilter {
                return l10n.tr("当前选中的应用已被搜索隐藏，请清除筛选后操作", "Selected app is hidden by search filter")
            }
            return isFull
                ? l10n.tr("包含 .app 主程序与已勾残留 · 移至废纸篓可还原", "Includes .app bundle & checked Library items · Reversible Trash")
                : l10n.tr("保留主程序，仅清理选中的 ~/Library 残留文件", "Keeps .app installed; moves checked ~/Library data to Trash")
        }()

        return SafeCollectorBar(
            headline: headline,
            sizeText: checked.isEmpty ? "" : sizeStr,
            safetySubtitle: safetySubtitle,
            segments: [
                (Double(bundleChecked), theme.dangerFill),
                (Double(leftoverChecked), theme.primaryFill)
            ],
            primaryTitle: isFull
                ? l10n.tr("卸载应用及残留 (\(sizeStr))", "Uninstall App (\(sizeStr))")
                : l10n.tr("仅清理残留 (\(sizeStr))", "Clean Leftovers (\(sizeStr))"),
            commitTone: isFull ? .destructiveUninstall : .safeTrash,
            canCommit: canCommit,
            onCommit: { store.requestUninstallConfirmation() }
        ) {
            HStack(spacing: 8) {
                if showInspectSheetButton {
                    Button { activeSheet = .compactDetail(selected) } label: {
                        Label(l10n.tr("检查路径…", "Inspect Paths…"), systemImage: "list.bullet.rectangle")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .buttonStyle(
                        PrismSecondaryButtonStyle(
                            cornerRadius: 8,
                            horizontalPadding: 10,
                            height: 32,
                            surface: .block
                        )
                    )

                    if isFull {
                        Button {
                            withAnimation(WorkbenchMotion.tabSlide(reduceMotion: motionDisabled)) {
                                store.applyUninstallMode(.leftoversOnly)
                            }
                        } label: {
                            Text(l10n.tr("仅勾选残留项", "Select Leftovers Only"))
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .buttonStyle(
                            PrismSecondaryButtonStyle(
                                cornerRadius: 8,
                                horizontalPadding: 10,
                                height: 32,
                                surface: .block
                            )
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var emptyOrErrorView: some View {
        let hasQuery = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if hasQuery {
            WorkbenchEmptyState(
                systemImage: "magnifyingglass",
                title: l10n.tr("未找到匹配应用", "No Matching Applications"),
                message: l10n.tr("没有匹配「\(searchText)」的已装软件。", "No installed applications match \"\(searchText)\"."),
                actionTitle: l10n.tr("清除筛选", "Clear Filter"),
                action: { store.softwareSearchText = "" }
            )
        } else if case .failed(let msg) = store.appsLoadState {
            WorkbenchEmptyState(
                systemImage: "exclamationmark.octagon",
                title: l10n.tr("应用扫描失败", "Application Scan Failed"),
                message: msg,
                actionTitle: L10n.retry(l10n.resolved),
                action: { store.reloadInstalledApps() }
            )
        } else {
            WorkbenchEmptyState(
                systemImage: "square.stack.3d.up",
                title: l10n.tr("尚未盘点已装应用", "No Applications Loaded"),
                message: l10n.tr("扫描 /Applications 与 ~/Applications 以核查应用本体与资源库残留。", "Scan /Applications and ~/Applications to inspect bundles and leftovers."),
                actionTitle: l10n.tr("开始盘点应用", "Scan Applications"),
                action: { store.reloadInstalledApps() }
            )
        }
    }

    private func bundleBytes(for app: InstalledApp) -> Int64 {
        if store.selectedAppID == app.id, !store.isLoadingLeftovers {
            let scanned = store.selectedAppLeftovers.filter { $0.kind == .appBundle }.reduce(Int64(0)) { $0 + $1.sizeBytes }
            if scanned > 0 { return scanned }
        }
        return app.bundleSizeBytes
    }

    private func leftoverBytes(for app: InstalledApp) -> Int64? {
        if store.selectedAppID == app.id, !store.isLoadingLeftovers {
            return store.selectedAppLeftovers.filter { $0.kind != .appBundle }.reduce(Int64(0)) { $0 + $1.sizeBytes }
        }
        return leftoverBytesByAppID[app.id]
    }
}
