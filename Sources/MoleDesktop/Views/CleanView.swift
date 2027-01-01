import SwiftUI
import MoleDesktopCore

/// Tactile active-aware inspector toggle button matching `PrismSecondaryButtonStyle` geometry
/// with soft theme tint + border when active.
private struct CleanInspectorToggleButtonStyle: ButtonStyle {
    let isActive: Bool

    @Environment(\.meridianTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        let reduced = reduceMotion || isOffscreenCapture
        let shape = RoundedRectangle(cornerRadius: MeridianMetrics.controlRadius, style: .continuous)
        let pressed = configuration.isPressed && isEnabled
        let activeHover = isHovered && isEnabled
        let idleStroke = contrast == .increased ? theme.controlBorder : theme.cardOpticalStroke
        let hoverStroke = contrast == .increased ? theme.controlBorder : theme.controlBorder.opacity(0.68)

        configuration.label
            .foregroundStyle(isActive ? theme.primaryInk : (activeHover ? theme.inkPrimary : theme.inkSecondary))
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background {
                ZStack {
                    shape.fill(isActive ? theme.primarySoft : theme.card)
                    if activeHover || pressed {
                        shape.fill(
                            pressed
                                ? theme.inkPrimary.opacity(theme.isDark ? 0.11 : 0.075)
                                : (isActive ? theme.primaryFill.opacity(0.08) : theme.hoverFill)
                        )
                    }
                }
            }
            .overlay(
                shape.strokeBorder(
                    isActive
                        ? theme.primaryFill.opacity(activeHover ? 0.62 : 0.42)
                        : (activeHover ? hoverStroke : idleStroke),
                    lineWidth: isActive ? 1.0 : (contrast == .increased ? 1.0 : 0.75)
                )
            )
            .contentShape(shape)
            .scaleEffect(pressed && !reduced ? 0.97 : 1.0)
            .animation(WorkbenchMotion.press(reduceMotion: reduced), value: pressed)
            .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: reduced), value: isHovered)
            .animation(WorkbenchMotion.tabSlide(reduceMotion: reduced), value: isActive)
            .onHover { entering in isHovered = entering }
    }
}

/// MoleDesktop v2.0 `⌘2 清理 / Clean` Workspace hosting the 3 Clean lenses:
/// 1. System & App Caches  2. Installers  3. Build Artifacts
/// Strictly binds immutable frozen `CleanExecutionPlan` sheets (`R3-04`) and `SafeCollectorBar`.
struct CleanView: View {
    let state: AppState

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }

    private var hasOpenSheet: Bool {
        state.storage.pendingTrashPlan != nil || state.storage.isDeepCleanConfirmationPresented
    }

    private var bannerTransition: AnyTransition {
        effectiveReduceMotion
            ? .opacity
            : .move(edge: .top).combined(with: .opacity)
    }

    private var lensTransition: AnyTransition {
        effectiveReduceMotion
            ? .opacity
            : .opacity.combined(with: .offset(y: 6))
    }

    var body: some View {
        @Bindable var nav = state.navigation
        @Bindable var storage = state.storage
        let hasReceipt = storage.lastTrashReport != nil && storage.lastTrashPlanSource != .diskMap

        VStack(spacing: 0) {
            CleanThreeLensBar(
                selectedTab: $nav.storageTab,
                cachesBytes: storage.cleanResult?.potentialSpaceBytes ?? 0,
                installersCount: storage.installers.count,
                artifactsCount: storage.purgeArtifacts.count
            ) {
                headerActions
            }

            VStack(spacing: 0) {
                if let banner = storage.feedbackBanner,
                   !(hasReceipt && storage.isFeedbackBannerMirroredByReceipt)
                {
                    StorageFeedbackBannerView(banner: banner) {
                        withAnimation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion)) {
                            storage.feedbackBanner = nil
                            storage.isFeedbackBannerMirroredByReceipt = false
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .transition(bannerTransition)
                }

                if let scanWarning = storage.scanWarningBanner {
                    StorageFeedbackBannerView(banner: scanWarning) {
                        withAnimation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion)) {
                            storage.scanWarningBanner = nil
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 6)
                    .transition(bannerTransition)
                }

                if let receipt = storage.lastTrashReport, storage.lastTrashPlanSource != .diskMap {
                    StorageLastTrashReceiptView(
                        planID: storage.lastTrashPlanID,
                        source: storage.lastTrashPlanSource,
                        report: receipt,
                        wasCancelled: storage.lastTrashWasCancelled,
                        unprocessedPaths: storage.lastTrashUnprocessedPaths,
                        onDismiss: {
                            withAnimation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion)) {
                                storage.dismissLastTrashReceipt()
                            }
                        }
                    )
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .transition(bannerTransition)
                }
            }
            .animation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion), value: storage.feedbackBanner)
            .animation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion), value: storage.scanWarningBanner)
            .animation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion), value: hasReceipt)

            ZStack {
                switch nav.storageTab {
                case .caches:
                    StorageCachesWorkspace(storage: storage, navigation: nav)
                        .transition(lensTransition)
                case .installers:
                    StorageInstallersView(storage: storage)
                        .transition(lensTransition)
                case .buildArtifacts:
                    StorageBuildArtifactsView(
                        storage: storage,
                        onOpenSettings: { state.openSettings(section: .safety) }
                    )
                    .transition(lensTransition)
                case .diskMap:
                    EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(WorkbenchMotion.stageTransition(reduceMotion: effectiveReduceMotion), value: nav.storageTab)
        }
        .background(theme.page)
        .onChange(of: hasOpenSheet) { _, presented in
            nav.setModalSheetPresented(presented)
        }
        .onDisappear {
            if hasOpenSheet { nav.setModalSheetPresented(false) }
        }
        .sheet(item: $storage.pendingTrashPlan) { plan in
            StorageTrashConfirmSheet(
                plan: plan,
                isExecuting: storage.isExecutingClean,
                isCancelling: storage.isCancellingExecution,
                completedCount: storage.trashProgressCompleted,
                totalCount: storage.trashProgressTotal,
                onCancel: {
                    storage.pendingTrashPlan = nil
                    storage.isTrashConfirmationPresented = false
                },
                onCancelExecution: {
                    storage.cancelActiveCleanExecution()
                },
                onConfirmTrash: { frozenPlan in
                    storage.commitTrashPlan(frozenPlan)
                }
            )
            .meridianRootTheme(themeStore: state.theme, l10n: state.l10n, elevatedSheet: true)
        }
        .sheet(isPresented: $storage.isDeepCleanConfirmationPresented) {
            StorageDeepCleanSheet(
                whitelistError: storage.cleanWhitelistOutcome.failureError,
                isExecuting: storage.isExecutingDeepClean || storage.isExecutingClean,
                onCancel: { storage.isDeepCleanConfirmationPresented = false },
                onConfirmDeepClean: { storage.executeFullCLIClean() }
            )
            .meridianRootTheme(themeStore: state.theme, l10n: state.l10n, elevatedSheet: true)
        }
    }

    @ViewBuilder
    private var headerActions: some View {
        let storage = state.storage
        let isBusy = isActiveTabScanning
        let isCaches = state.navigation.storageTab == .caches
        let shown = state.navigation.effectiveInspectorPresented

        HStack(spacing: 8) {
            if isBusy {
                Button(action: cancelActiveTabScan) {
                    HStack(spacing: 5) {
                        PrismScanningRing(size: 12, lineWidth: 1.6)
                        Text(l10n.tr("停止扫描", "Cancel Scan"))
                            .font(.system(size: 11.8, weight: .medium))
                            .lineLimit(1)
                    }
                    .frame(minWidth: 88)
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
                Button(action: triggerActiveTabScan) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                        Text(scanButtonTitle)
                            .font(.system(size: 11.8, weight: .semibold))
                            .lineLimit(1)
                    }
                    .frame(minWidth: 88)
                }
                .buttonStyle(
                    PrismSecondaryButtonStyle(
                        cornerRadius: MeridianMetrics.controlRadius,
                        horizontalPadding: 10,
                        height: 28,
                        surface: .card
                    )
                )
                .disabled(storage.isExecutingClean || storage.isExecutingDeepClean)
                .help("\(L10n.rescan(l10n.resolved)) (⌘R)")
            }

            Button {
                withAnimation(WorkbenchMotion.inspectorToggle(reduceMotion: effectiveReduceMotion)) {
                    state.navigation.toggleInspector()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 11.5, weight: .medium))
                    Text(l10n.tr("详情栏", "Inspector"))
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                }
            }
            .buttonStyle(CleanInspectorToggleButtonStyle(isActive: shown))
            .opacity(isCaches ? 1 : 0)
            .allowsHitTesting(isCaches)
            .accessibilityHidden(!isCaches)
            .help(isCaches ? (shown ? "\(L10n.hideInspector(l10n.resolved)) (⌘⌥I)" : "\(L10n.showInspector(l10n.resolved)) (⌘⌥I)") : "")
        }
    }

    private var isActiveTabScanning: Bool {
        switch state.navigation.storageTab {
        case .caches: return state.storage.isScanningClean
        case .installers: return state.storage.isScanningInstallers
        case .buildArtifacts: return state.storage.isScanningPurge
        case .diskMap: return state.storage.isAnalyzing
        }
    }

    private var scanButtonTitle: String {
        switch state.navigation.storageTab {
        case .caches:
            return state.storage.cleanResult == nil ? l10n.tr("预检扫描", "Preview Scan") : L10n.rescan(l10n.resolved)
        case .installers:
            return state.storage.installers.isEmpty ? l10n.tr("扫描安装包", "Scan") : L10n.rescan(l10n.resolved)
        case .buildArtifacts:
            return state.storage.purgeArtifacts.isEmpty ? l10n.tr("扫描构建产物", "Scan") : L10n.rescan(l10n.resolved)
        case .diskMap:
            return L10n.rescan(l10n.resolved)
        }
    }

    private func triggerActiveTabScan() {
        switch state.navigation.storageTab {
        case .caches: state.storage.scanCleanDryRun()
        case .installers: state.storage.scanInstallersDryRun()
        case .buildArtifacts: state.storage.scanPurgeDryRun()
        case .diskMap: state.storage.startDiskAnalysis()
        }
    }

    private func cancelActiveTabScan() {
        switch state.navigation.storageTab {
        case .caches: state.storage.cancelCleanScan()
        case .installers: state.storage.cancelInstallersScan()
        case .buildArtifacts: state.storage.cancelPurgeScan()
        case .diskMap: state.storage.cancelDiskAnalysis()
        }
    }
}
