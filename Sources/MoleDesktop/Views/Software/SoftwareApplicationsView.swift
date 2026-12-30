import SwiftUI
import MoleDesktopCore

/// Master-first responsive Applications workspace (~63% table : ~37% Application Inspector):
/// - Pixel-exact shared column geometry (`R3-25`) aligning `App Bundle`, `Leftovers`, and `Total` headers and rows.
/// - Compact `980×640` bottom uninstall bar & Review Paths sheet when Inspector is auto-collapsed (`R3-14`).
/// - Honest unscanned leftover rendering (`—`, never `0 B`) and accurate scanned coverage summary (`R3-18`).
/// - WCAG >= 3:1 search outline + Esc clear/unfocus (`R3-15`, `R3-23`).
struct SoftwareApplicationsView: View {
    private enum TableLayout {
        static let columnSpacing: CGFloat = 10
        static let bundleWidth: CGFloat = 78
        static let leftoverWidth: CGFloat = 78
        static let totalWidth: CGFloat = 78
    }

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

    @Environment(\.colorSchemeContrast) private var contrast
    @State private var activeSheet: ActiveSoftwareSheet?

    private var sortedApps: [InstalledApp] {
        store.filteredApps.sorted { lhs, rhs in
            let lLeftOpt = leftoverBytes(for: lhs), rLeftOpt = leftoverBytes(for: rhs)
            switch sortOrder {
            case .totalSize:
                // R3-18: Place apps with unknown/unscanned leftovers after scanned totals rather than treating them as 0 B.
                if (lLeftOpt == nil) != (rLeftOpt == nil) { return lLeftOpt != nil }
                let lTot = bundleBytes(for: lhs) + (lLeftOpt ?? 0)
                let rTot = bundleBytes(for: rhs) + (rLeftOpt ?? 0)
                if lTot != rTot { return lTot > rTot }
            case .leftoverSize:
                // Keep unscanned entries sorted below known values instead of treating them as 0 B (`R3-18`).
                if (lLeftOpt == nil) != (rLeftOpt == nil) { return lLeftOpt != nil }
                let lLeft = lLeftOpt ?? -1, rLeft = rLeftOpt ?? -1
                if lLeft != rLeft { return lLeft > rLeft }
            case .bundleSize:
                if lhs.bundleSizeBytes != rhs.bundleSizeBytes { return lhs.bundleSizeBytes > rhs.bundleSizeBytes }
            case .name: break
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private var maxTotalBytes: Int64 {
        sortedApps.map { bundleBytes(for: $0) + (leftoverBytes(for: $0) ?? 0) }.max() ?? 1
    }

    private var tableSummaryText: String {
        let scannedCount = sortedApps.filter { leftoverBytes(for: $0) != nil }.count
        let totalLeftovers = sortedApps.reduce(Int64(0)) { $0 + (leftoverBytes(for: $1) ?? 0) }
        let totalCombined = sortedApps.reduce(Int64(0)) { $0 + bundleBytes(for: $1) } + totalLeftovers
        let coverage = scannedCount < sortedApps.count
            ? " measured · \(scannedCount)/\(sortedApps.count) scanned"
            : ""
        return "\(ByteFormatting.pluralized(sortedApps.count, singular: "application")) · \(ByteFormatting.format(totalCombined)) total (\(ByteFormatting.format(totalLeftovers)) leftovers\(coverage))"
    }

    var body: some View {
        GeometryReader { geo in
            let showInspector = navigation.effectiveInspectorPresented && geo.size.width >= 700
            let inspectorWidth = min(392, max(348, floor(geo.size.width * 0.37)))

            HStack(spacing: 0) {
                applicationsListColumn(showCompactUninstallBar: !showInspector)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(WorkbenchPalette.canvas)

                if showInspector {
                    HairlineDivider(.vertical)
                    Group {
                        if let selected = store.selectedApp {
                            ApplicationDetailPane(store: store, navigation: navigation, app: selected, isCompact: true)
                        } else {
                            WorkbenchEmptyState(
                                systemImage: "app.badge.checkmark",
                                title: "Select an Application",
                                message: "Choose an application on the left to inspect its .app bundle, ~/Library leftovers, and uninstall mode."
                            )
                        }
                    }
                    .frame(width: inspectorWidth)
                    .frame(maxHeight: .infinity)
                    .background(WorkbenchPalette.surface)
                }
            }
        }
        // R3-14: Single unified Sheet router prevents sibling-sheet collisions between compact detail & uninstall confirmation.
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
                        Text("Inspect & Uninstall · \(selected.name)").workbenchSection()
                        Spacer()
                        Button("Done") { activeSheet = nil }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(WorkbenchPalette.surface)
                    HairlineDivider()
                    ApplicationDetailPane(store: store, navigation: navigation, app: selected, isCompact: false)
                }
                .frame(width: 520, height: 560)
                .background(WorkbenchPalette.canvas)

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
                    onCancelExecution: {
                        store.cancelActiveUninstall()
                    }
                )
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

    private var tableContextStrip: some View {
        let shape = RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
        let focused = isSearchFocused.wrappedValue
        let borderColor = focused ? WorkbenchPalette.accent : WorkbenchPalette.outline
        let borderWidth: CGFloat = focused ? 2 : (contrast == .increased ? 1.5 : 1)

        return HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11.5)).foregroundStyle(WorkbenchPalette.muted)
                TextField("Filter applications…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(WorkbenchPalette.ink)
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
                        Image(systemName: "xmark.circle.fill").font(.system(size: 11.5)).foregroundStyle(WorkbenchPalette.muted)
                    }
                    .buttonStyle(.plain)
                    .help("Clear filter (Esc)")
                    .accessibilityLabel("Clear application filter")
                } else {
                    KeycapHint("⌘F")
                }
            }
            .padding(.horizontal, 9).frame(height: 28)
            .background(WorkbenchPalette.canvas, in: shape)
            .overlay(shape.strokeBorder(borderColor, lineWidth: borderWidth))

            Menu {
                ForEach(SoftwareAppSortOrder.allCases) { order in
                    Button { sortOrder = order } label: {
                        if sortOrder == order { Label(order.rawValue, systemImage: "checkmark") }
                        else { Text(order.rawValue) }
                    }
                }
            } label: {
                Text("Sort: \(sortOrder.rawValue)")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(WorkbenchPalette.secondary)
            }
            .menuStyle(.borderlessButton)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(WorkbenchPalette.inset, in: shape)
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(WorkbenchPalette.surface)
    }

    private func applicationsListColumn(showCompactUninstallBar: Bool) -> some View {
        VStack(spacing: 0) {
            tableContextStrip
            HairlineDivider()

            // Shared column spacing & widths matching `applicationRow` pixel-for-pixel (`R3-25`).
            HStack(spacing: TableLayout.columnSpacing) {
                Text("Application").workbenchCaption(weight: .medium)
                Spacer(minLength: 8)
                Text("App Bundle").workbenchCaption(weight: .medium).frame(width: TableLayout.bundleWidth, alignment: .trailing)
                Text("Leftovers").workbenchCaption(weight: .medium).frame(width: TableLayout.leftoverWidth, alignment: .trailing)
                Text("Total").workbenchCaption(weight: .medium).frame(width: TableLayout.totalWidth, alignment: .trailing)
            }
            .padding(.horizontal, 14).frame(height: 28).background(WorkbenchPalette.inset)
            HairlineDivider()

            if store.isLoadingApps {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Scanning installed applications…").workbenchCaption()
                    Button("Cancel") { store.cancelAppsLoad() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if sortedApps.isEmpty {
                emptyOrErrorView
            } else {
                let maxTotal = maxTotalBytes
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(sortedApps) { app in
                            applicationRow(for: app, maxTotal: maxTotal)
                            HairlineDivider()
                        }
                    }
                }
            }

            // R3-14: Keep narrow-screen uninstall/staging bar pinned outside the filtered-empty branch
            // so selected-app totals and Clear Filter remain reachable even at zero search hits on 980×640.
            if !store.isLoadingApps {
                if showCompactUninstallBar, let selected = store.selectedApp {
                    compactNarrowUninstallBar(for: selected)
                } else if !sortedApps.isEmpty {
                    HairlineDivider()
                    HStack(spacing: 8) {
                        Text(tableSummaryText).workbenchCaption(weight: .medium, tint: WorkbenchPalette.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(WorkbenchPalette.surface)
                }
            }
        }
    }

    /// Ensures `980×640` narrow viewports with auto-collapsed Inspector keep uninstall mode, path review,
    /// and uninstall confirmation 100% reachable (`R3-14`).
    private func compactNarrowUninstallBar(for selected: InstalledApp) -> some View {
        let checked = store.selectedAppLeftovers.filter(\.isSelected)
        let checkedBytes = checked.reduce(Int64(0)) { $0 + $1.sizeBytes }
        let sizeText = ByteFormatting.format(checkedBytes)
        let isFull = store.includesAppBundleInSelection
        let hiddenByFilter = store.isSelectedAppHiddenByFilter
        let shape = RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)

        return VStack(spacing: 0) {
            HairlineDivider(.horizontal, emphasis: .strong)
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(selected.name).workbenchBody(weight: .semibold).lineLimit(1)
                        SemanticStatusPill(
                            isFull ? "Full Uninstall" : "Leftovers Only",
                            systemImage: isFull ? "trash.fill" : "sparkles",
                            tone: isFull ? .danger : .healthy
                        )
                        if !store.selectedAppRunningInstances.isEmpty {
                            SemanticStatusPill("Running", systemImage: "exclamationmark.triangle.fill", tone: .caution)
                        }
                    }
                    // R3-14: Always keep item count & byte totals visible alongside the hidden-selection warning.
                    HStack(spacing: 6) {
                        Text("\(ByteFormatting.pluralized(checked.count, singular: "path")) checked · \(sizeText)")
                            .workbenchCaption(weight: .medium, tint: WorkbenchPalette.secondary)
                            .lineLimit(1)
                        if hiddenByFilter {
                            Text("· Hidden by search filter — clear filter to uninstall")
                                .workbenchCaption(tint: WorkbenchPalette.amber)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 8)

                if hiddenByFilter {
                    Button("Clear Filter") {
                        store.softwareSearchText = ""
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Button {
                    activeSheet = .compactDetail(selected)
                } label: {
                    Label("Inspect Paths…", systemImage: "list.bullet.rectangle")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(WorkbenchPalette.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(WorkbenchPalette.canvas, in: shape)
                        .overlay(shape.strokeBorder(WorkbenchPalette.outline, lineWidth: 1))
                }
                .buttonStyle(.plain)

                let canCommit = !checked.isEmpty && !hiddenByFilter && !store.isLoadingLeftovers
                Button {
                    store.requestUninstallConfirmation()
                } label: {
                    Text(checked.isEmpty
                         ? (isFull ? "Uninstall…" : "Trash Leftovers…")
                         : (isFull ? "Uninstall (\(sizeText))…" : "Trash Leftovers (\(sizeText))…"))
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(canCommit ? (isFull ? WorkbenchPalette.onDestructive : WorkbenchPalette.onAction) : WorkbenchPalette.muted)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            canCommit ? (isFull ? WorkbenchPalette.destructiveFill : WorkbenchPalette.actionFill) : WorkbenchPalette.inset,
                            in: shape
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canCommit)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(WorkbenchPalette.surface)
        }
    }

    @ViewBuilder
    private var emptyOrErrorView: some View {
        let hasQuery = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if hasQuery {
            WorkbenchEmptyState(
                systemImage: "magnifyingglass",
                title: "No Matching Applications",
                message: "No installed applications match \"\(searchText)\".",
                actionTitle: "Clear Filter",
                action: { store.softwareSearchText = "" }
            )
        } else if case .failed(let msg) = store.appsLoadState {
            WorkbenchEmptyState(
                systemImage: "exclamationmark.octagon",
                title: "Application Scan Failed",
                message: msg,
                actionTitle: "Retry Scan",
                action: { store.reloadInstalledApps() }
            )
        } else if store.appsLoadState == .cancelled {
            WorkbenchEmptyState(
                systemImage: "stop.circle",
                title: "Application Scan Cancelled",
                message: "Scan stopped before completing. Run Scan Applications to inspect installed apps.",
                actionTitle: "Scan Applications",
                action: { store.reloadInstalledApps() }
            )
        } else {
            WorkbenchEmptyState(
                systemImage: "app.badge.checkmark",
                title: store.appsLoadState == .empty ? "No Applications Found" : "No Applications Loaded",
                message: "Scan /Applications and ~/Applications to inspect bundle and leftover sizes.",
                actionTitle: "Scan Applications",
                action: { store.reloadInstalledApps() }
            )
        }
    }

    private func applicationRow(for app: InstalledApp, maxTotal: Int64) -> some View {
        let isSelected = store.selectedAppID == app.id
        let appBytes = bundleBytes(for: app)
        let leftBytes = leftoverBytes(for: app)
        let totalBytes = appBytes + (leftBytes ?? 0)
        let highRatio = leftBytes != nil && totalBytes > 0 && Double(leftBytes ?? 0) / Double(totalBytes) >= 0.65

        return Button { store.selectApp(app) } label: {
            HStack(spacing: TableLayout.columnSpacing) {
                SoftwareAppIconView(app: app, size: 28)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(app.name).workbenchBody(weight: isSelected ? .semibold : .medium).lineLimit(1)
                        if let ver = app.version, !ver.isEmpty {
                            Text("v\(ver)").workbenchCaption(tint: WorkbenchPalette.muted).lineLimit(1)
                        }
                        if highRatio {
                            SemanticStatusPill("High Leftovers", systemImage: "exclamationmark.triangle", tone: .caution)
                        }
                    }
                    HStack(spacing: 8) {
                        Text("\(app.source) · \(app.bundleID)")
                            .workbenchCaption()
                            .lineLimit(1)
                        Spacer(minLength: 4)
                    }
                    ResidualRatioBar(
                        appBytes: appBytes,
                        leftoverBytes: leftBytes ?? 0,
                        scaleTotalBytes: maxTotal,
                        height: 4
                    )
                    .frame(width: 124, alignment: .leading)
                }

                Spacer(minLength: 8)

                Text(ByteFormatting.format(appBytes))
                    .workbenchMonoMetric(.compact, tint: WorkbenchPalette.secondary)
                    .frame(width: TableLayout.bundleWidth, alignment: .trailing)

                Text(leftBytes.map(ByteFormatting.format) ?? "—")
                    .workbenchMonoMetric(
                        .compact,
                        tint: leftBytes == nil
                            ? WorkbenchPalette.muted
                            : (highRatio ? WorkbenchPalette.amber : WorkbenchPalette.accentText)
                    )
                    .frame(width: TableLayout.leftoverWidth, alignment: .trailing)
                    .help(leftBytes == nil ? "Leftovers not scanned yet" : "Discovered ~/Library leftovers")

                Text(leftBytes == nil ? "\(ByteFormatting.format(appBytes))+" : ByteFormatting.format(totalBytes))
                    .workbenchMonoMetric(.compact, tint: WorkbenchPalette.ink)
                    .frame(width: TableLayout.totalWidth, alignment: .trailing)
            }
            .padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 56)
            .background(isSelected ? WorkbenchPalette.selection : WorkbenchPalette.canvas)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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
