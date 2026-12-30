import SwiftUI
import AppKit
import MoleDesktopCore

enum SoftwareAppSortOrder: String, CaseIterable, Identifiable {
    case totalSize = "Total Size"
    case leftoverSize = "Leftovers"
    case bundleSize = "App Size"
    case name = "Name"
    var id: String { rawValue }
}

/// Scheme D Software Workbench: Applications (bundle + leftover GB & ResidualRatioBar + explicit uninstall mode)
/// and Launch Items (orphan/unreadable-first read-only triage with independent search and Finder reveal).
struct SoftwareView: View {
    let state: AppState

    @FocusState private var isAppsSearchFocused: Bool
    @FocusState private var isLaunchSearchFocused: Bool
    @State private var sortOrder: SoftwareAppSortOrder = .totalSize
    @State private var indexTask: Task<Void, Never>?

    private var store: SoftwareMaintenanceStore { state.softwareMaintenance }

    var body: some View {
        @Bindable var nav = state.navigation
        @Bindable var software = state.softwareMaintenance

        VStack(spacing: 0) {
            topControlStrip(nav: $nav.softwareTab)
            HairlineDivider()

            if let banner = store.softwareFeedback {
                SoftwareFeedbackStrip(banner: banner, outcomes: store.lastUninstallOutcomes) {
                    store.softwareFeedback = nil
                }
                HairlineDivider()
            }

            switch state.navigation.softwareTab {
            case .applications:
                SoftwareApplicationsView(
                    store: store,
                    navigation: state.navigation,
                    sortOrder: $sortOrder,
                    searchText: $software.softwareSearchText,
                    isSearchFocused: $isAppsSearchFocused,
                    leftoverBytesByAppID: store.leftoverBytesByAppID
                )
            case .launchItems:
                LaunchItemsView(
                    store: store,
                    searchText: $software.launchItemsSearchText,
                    isSearchFocused: $isLaunchSearchFocused
                )
            }
        }
        .background(WorkbenchPalette.canvas)
        .onAppear {
            store.loadSoftwareDataIfNeeded()
            store.refreshRunningApplicationsStatus()
            if !store.installedApps.isEmpty {
                scheduleLeftoverIndexing()
            }
        }
        .onDisappear { indexTask?.cancel() }
        .onChange(of: state.navigation.searchFocusTrigger) { _, _ in
            guard state.navigation.selectedDomain == .software else { return }
            switch state.navigation.softwareTab {
            case .applications: isAppsSearchFocused = true
            case .launchItems: isLaunchSearchFocused = true
            }
        }
        // R3-18: Index strictly after appsRefreshToken increments upon committing the new app list.
        .onChange(of: store.appsRefreshToken) { _, _ in scheduleLeftoverIndexing() }
        .onChange(of: store.selectedAppLeftovers) { _, items in
            guard let id = store.selectedAppID, !store.isLoadingApps, !store.isLoadingLeftovers else { return }
            store.leftoverBytesByAppID[id] = items.filter { $0.kind != .appBundle }.reduce(0) { $0 + $1.sizeBytes }
        }
    }

    private func topControlStrip(nav: Binding<SoftwareWorkspaceTab>) -> some View {
        let fieldShape = RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
        let isBusy = nav.wrappedValue == .applications ? store.isLoadingApps : store.isLoadingLaunchAgents

        return HStack(spacing: 10) {
            HStack(spacing: 2) {
                tabButton(tab: .applications, title: "Applications", badgeCount: store.installedApps.count, selection: nav)
                tabButton(
                    tab: .launchItems, title: "Launch Items",
                    badgeCount: store.attentionLaunchAgents.count,
                    warnBadge: !store.attentionLaunchAgents.isEmpty, selection: nav
                )
            }
            .padding(2)
            .background(WorkbenchPalette.inset, in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            Spacer(minLength: 8)

            if isBusy {
                Button {
                    if nav.wrappedValue == .applications { store.cancelAppsLoad() }
                    else { store.cancelLaunchAgentsLoad() }
                } label: {
                    Text("Cancel")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(WorkbenchPalette.ink)
                        .padding(.horizontal, 9).frame(height: 28)
                        .background(WorkbenchPalette.inset, in: fieldShape)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    if nav.wrappedValue == .applications { store.reloadInstalledApps() }
                    else { store.reloadLaunchAgents() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.clockwise").font(.system(size: 11.5, weight: .medium))
                        Text("Refresh").font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(WorkbenchPalette.ink)
                    .padding(.horizontal, 9).frame(height: 28)
                    .background(WorkbenchPalette.inset, in: fieldShape)
                }
                .buttonStyle(.plain)
                .help("Refresh current list (⌘R)")
                .accessibilityLabel("Refresh current list")
            }

            WorkbenchGlobalToolbarCluster(
                onOpenPalette: { state.navigation.toggleCommandPalette() },
                showInspectorToggle: nav.wrappedValue == .applications,
                isInspectorPresented: state.navigation.effectiveInspectorPresented,
                onToggleInspector: { state.navigation.toggleInspector() }
            )
        }
        .padding(.horizontal, 16)
        .frame(height: WorkbenchMetrics.toolbarHeight)
        .background(WorkbenchPalette.surface)
    }

    private func tabButton(
        tab: SoftwareWorkspaceTab, title: String, badgeCount: Int,
        warnBadge: Bool = false, selection: Binding<SoftwareWorkspaceTab>
    ) -> some View {
        let active = selection.wrappedValue == tab
        return Button { selection.wrappedValue = tab } label: {
            HStack(spacing: 5) {
                Image(systemName: tab.systemImage).font(.system(size: 11.5, weight: .medium))
                Text(title).font(.system(size: 12, weight: active ? .semibold : .medium))
                if badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(warnBadge ? WorkbenchPalette.amber : WorkbenchPalette.muted)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(warnBadge ? WorkbenchPalette.amberSoft : WorkbenchPalette.surface, in: Capsule())
                }
            }
            .foregroundStyle(active ? WorkbenchPalette.ink : WorkbenchPalette.secondary)
            .padding(.horizontal, 10).frame(height: 24)
            .background(active ? WorkbenchPalette.canvas : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func scheduleLeftoverIndexing() {
        indexTask?.cancel()
        let apps = store.installedApps, service = store.softwareService
        let token = store.appsRefreshToken
        let loadGeneration = store.appsLoadGeneration
        indexTask = Task(priority: .utility) {
            for app in apps where !Task.isCancelled {
                // R3-18: Verify both appsLoadGeneration and appsRefreshToken before work AND before write-back
                // so a refresh starting mid-index can never leak stale pre-refresh bytes into the new cache.
                let decision: (stale: Bool, alreadyCached: Bool) = await MainActor.run {
                    let isStale = store.appsLoadGeneration != loadGeneration || store.appsRefreshToken != token
                    return (isStale, store.leftoverBytesByAppID[app.id] != nil)
                }
                if decision.stale { return }
                if decision.alreadyCached { continue }

                let detailed = await service.discoverLeftoversDetailed(for: app, includeMoleDryRun: false)
                guard !Task.isCancelled else { return }
                let bytes = detailed.leftovers.filter { $0.kind != .appBundle }.reduce(Int64(0)) { $0 + $1.sizeBytes }
                await MainActor.run {
                    guard store.appsLoadGeneration == loadGeneration, store.appsRefreshToken == token else { return }
                    if store.leftoverBytesByAppID[app.id] == nil {
                        store.leftoverBytesByAppID[app.id] = bytes
                    }
                }
            }
        }
    }
}
