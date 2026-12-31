import SwiftUI
import AppKit
import MoleDesktopCore

enum SoftwareAppSortOrder: String, CaseIterable, Identifiable {
    case totalSize
    case leftoverSize
    case lastUsed
    case name

    var id: String { rawValue }

    func title(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .totalSize: return lang == .zhHans ? "按总占用" : "Total Size"
        case .leftoverSize: return lang == .zhHans ? "按残留大小" : "Leftover Size"
        case .lastUsed: return lang == .zhHans ? "按未用时长" : "Last Used"
        case .name: return lang == .zhHans ? "按名称" : "Name"
        }
    }
}

/// MoleDesktop v2.0 `⌘4 应用 / Apps` Workspace (Spec §2.3 Stage 4):
/// Two lenses: Installed Apps (with Bundle vs Leftover split gauge & confidence tiers) and Startup Items Radar.
struct SoftwareView: View {
    let state: AppState

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @FocusState private var isAppsSearchFocused: Bool
    @FocusState private var isLaunchSearchFocused: Bool
    @Namespace private var softwareTabNamespace
    @State private var hoveredTab: SoftwareWorkspaceTab?
    @State private var sortOrder: SoftwareAppSortOrder = .totalSize
    @State private var indexTask: Task<Void, Never>?

    private var store: SoftwareMaintenanceStore { state.softwareMaintenance }
    private var motionDisabled: Bool { reduceMotion || isOffscreenCapture }

    var body: some View {
        @Bindable var nav = state.navigation
        @Bindable var software = state.softwareMaintenance

        VStack(spacing: 0) {
            topControlStrip(nav: $nav.softwareTab)

            if let banner = store.softwareFeedback {
                SoftwareFeedbackStrip(
                    banner: banner,
                    outcomes: store.lastUninstallOutcomes,
                    showPermissionActions: store.lastUninstallHadPermissionDenied,
                    showFullDiskAccessAction: store.lastUninstallDeniedInsideContainers,
                    isRetryingWithAdmin: store.isExecutingUninstall,
                    onRetryWithAdmin: store.permissionDeniedRetryPlan != nil
                        ? { store.retryPermissionDeniedWithAdministratorPrivileges() }
                        : nil,
                    onOpenAppManagement: { store.openAppManagementSettings() },
                    onOpenFullDiskAccess: { store.openFullDiskAccessSettings() }
                ) {
                    withAnimation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled)) {
                        store.softwareFeedback = nil
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                .transition(
                    motionDisabled
                        ? .opacity
                        : .move(edge: .top).combined(with: .opacity)
                )
            }

            ZStack {
                switch state.navigation.softwareTab {
                case .applications:
                    SoftwareApplicationsView(
                        state: state,
                        store: store,
                        navigation: state.navigation,
                        sortOrder: $sortOrder,
                        searchText: $software.softwareSearchText,
                        isSearchFocused: $isAppsSearchFocused,
                        leftoverBytesByAppID: store.leftoverBytesByAppID
                    )
                    .transition(
                        motionDisabled
                            ? .identity
                            : .opacity.combined(with: .offset(y: 4))
                    )
                case .launchItems:
                    LaunchItemsView(
                        store: store,
                        searchText: $software.launchItemsSearchText,
                        isSearchFocused: $isLaunchSearchFocused
                    )
                    .transition(
                        motionDisabled
                            ? .identity
                            : .opacity.combined(with: .offset(y: 4))
                    )
                }
            }
            .animation(WorkbenchMotion.stageTransition(reduceMotion: motionDisabled), value: state.navigation.softwareTab)
        }
        .animation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled), value: store.softwareFeedback != nil)
        .background(theme.page)
        .onAppear {
            store.loadSoftwareDataIfNeeded()
            store.refreshRunningApplicationsStatus()
            if !store.installedApps.isEmpty {
                scheduleLeftoverIndexing()
            }
        }
        .onDisappear {
            indexTask?.cancel()
            hoveredTab = nil
        }
        .onChange(of: state.navigation.searchFocusTrigger) { _, _ in
            guard state.navigation.selectedDomain == .software else { return }
            switch state.navigation.softwareTab {
            case .applications: isAppsSearchFocused = true
            case .launchItems: isLaunchSearchFocused = true
            }
        }
        .onChange(of: store.appsRefreshToken) { _, _ in scheduleLeftoverIndexing() }
        .onChange(of: store.selectedAppLeftovers) { _, items in
            guard let id = store.selectedAppID, !store.isLoadingApps, !store.isLoadingLeftovers else { return }
            store.leftoverBytesByAppID[id] = items.filter { $0.kind != .appBundle }.reduce(0) { $0 + $1.sizeBytes }
        }
    }

    private func topControlStrip(nav: Binding<SoftwareWorkspaceTab>) -> some View {
        let isApps = nav.wrappedValue == .applications
        let isBusy = isApps ? store.isLoadingApps : store.isLoadingLaunchAgents

        return HStack(spacing: 10) {
            HStack(spacing: 3) {
                tabButton(
                    tab: .applications,
                    title: l10n.tr("已装应用", "Installed Apps"),
                    badgeCount: store.installedApps.count,
                    selection: nav
                )
                tabButton(
                    tab: .launchItems,
                    title: l10n.tr("启动项雷达", "Startup Items"),
                    badgeCount: store.attentionLaunchAgents.isEmpty ? store.launchAgents.count : store.attentionLaunchAgents.count,
                    warnBadge: !store.attentionLaunchAgents.isEmpty,
                    selection: nav
                )
            }
            .padding(3)
            .background(theme.block, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(theme.cardOpticalStroke, lineWidth: 0.75)
            )
            .animation(WorkbenchMotion.tabSlide(reduceMotion: motionDisabled), value: nav.wrappedValue)

            Spacer(minLength: 8)

            if isBusy {
                Button {
                    if isApps { store.cancelAppsLoad() }
                    else { store.cancelLaunchAgentsLoad() }
                } label: {
                    HStack(spacing: 5.5) {
                        PrismScanningRing(size: 11, lineWidth: 1.6)
                        Text(L10n.cancel(l10n.resolved))
                            .font(.system(size: 11.8, weight: .medium))
                    }
                    .frame(minWidth: 74)
                }
                .buttonStyle(
                    PrismSecondaryButtonStyle(
                        cornerRadius: MeridianMetrics.controlRadius,
                        horizontalPadding: 10,
                        height: 28,
                        surface: .block
                    )
                )
            } else {
                Button {
                    if isApps { store.reloadInstalledApps() }
                    else { store.reloadLaunchAgents() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .semibold))
                        Text(L10n.refresh(l10n.resolved)).font(.system(size: 11.8, weight: .semibold))
                    }
                    .frame(minWidth: 74)
                }
                .buttonStyle(
                    PrismSecondaryButtonStyle(
                        cornerRadius: MeridianMetrics.controlRadius,
                        horizontalPadding: 10,
                        height: 28,
                        surface: .card
                    )
                )
                .help("\(L10n.refresh(l10n.resolved)) (⌘R)")
            }

            let shown = state.navigation.effectiveInspectorPresented
            Button {
                withAnimation(WorkbenchMotion.inspectorToggle(reduceMotion: motionDisabled)) {
                    state.navigation.toggleInspector()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 11.5, weight: shown ? .semibold : .medium))
                        .frame(width: 14, height: 14)
                    ZStack {
                        Text(l10n.tr("详情栏", "Inspector"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .hidden()
                        Text(l10n.tr("详情栏", "Inspector"))
                            .font(.system(size: 11.5, weight: shown ? .semibold : .medium))
                    }
                }
                .foregroundStyle(shown ? theme.primaryInk : theme.inkSecondary)
            }
            .buttonStyle(
                PrismSecondaryButtonStyle(
                    cornerRadius: MeridianMetrics.controlRadius,
                    horizontalPadding: 9,
                    height: 28,
                    surface: .card
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: MeridianMetrics.controlRadius, style: .continuous)
                    .strokeBorder(shown ? theme.primaryFill.opacity(0.45) : .clear, lineWidth: 1)
                    .allowsHitTesting(false)
            )
            .help(shown ? "\(L10n.hideInspector(l10n.resolved)) (⌘⌥I)" : "\(L10n.showInspector(l10n.resolved)) (⌘⌥I)")
            .opacity(isApps ? 1 : 0)
            .allowsHitTesting(isApps)
            .accessibilityHidden(!isApps)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(theme.page)
    }

    private func tabButton(
        tab: SoftwareWorkspaceTab,
        title: String,
        badgeCount: Int,
        warnBadge: Bool = false,
        selection: Binding<SoftwareWorkspaceTab>
    ) -> some View {
        let active = selection.wrappedValue == tab
        let hovered = hoveredTab == tab && !active
        let activeFill = theme.isDark ? theme.inset : theme.card
        let pillShape = RoundedRectangle(cornerRadius: 7.5, style: .continuous)

        return Button {
            withAnimation(WorkbenchMotion.tabSlide(reduceMotion: motionDisabled)) {
                selection.wrappedValue = tab
            }
        } label: {
            HStack(spacing: 5.5) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                    .foregroundStyle(active ? theme.primaryInk : (hovered ? theme.inkPrimary : theme.inkSecondary))
                    .frame(width: 14, height: 14)
                ZStack {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .hidden()
                    Text(title)
                        .font(.system(size: 12, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? theme.inkPrimary : (hovered ? theme.inkPrimary : theme.inkSecondary))
                }
                if badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(.system(size: 10, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(badgeCount)))
                        .foregroundStyle(warnBadge ? theme.warningInk : (active ? theme.primaryInk : theme.inkTertiary))
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .frame(minWidth: 24)
                        .background(warnBadge ? theme.warningSoft : (active ? theme.primarySoft : theme.inset), in: Capsule(style: .continuous))
                        .animation(WorkbenchMotion.dataMeter(reduceMotion: motionDisabled), value: badgeCount)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background {
                ZStack {
                    if hovered {
                        pillShape.fill(theme.hoverFill)
                    }
                    if active {
                        pillShape
                            .fill(activeFill)
                            .overlay(pillShape.strokeBorder(theme.cardOpticalStroke, lineWidth: 0.75))
                            .shadow(color: .black.opacity(theme.isDark ? 0.22 : 0.05), radius: 2.5, y: 1)
                            .matchedGeometryEffect(id: "softwareTabActivePill", in: softwareTabNamespace)
                    }
                }
            }
            .contentShape(pillShape)
            .animation(WorkbenchMotion.hover(entering: hovered, reduceMotion: motionDisabled), value: hovered)
        }
        .buttonStyle(.plain)
        .onHover { entering in
            hoveredTab = entering ? tab : (hoveredTab == tab ? nil : hoveredTab)
        }
        .onDisappear {
            if hoveredTab == tab { hoveredTab = nil }
        }
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func scheduleLeftoverIndexing() {
        indexTask?.cancel()
        let apps = store.installedApps
        let service = store.softwareService
        let token = store.appsRefreshToken
        let loadGeneration = store.appsLoadGeneration
        indexTask = Task(priority: .utility) {
            for app in apps where !Task.isCancelled {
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
