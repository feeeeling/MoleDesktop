import SwiftUI
import MoleDesktopCore

/// Scheme D Storage Deep Clean host (`Caches` · `Installers` · `Build Artifacts`).
/// Binds `.sheet(item: $storage.pendingTrashPlan)` to frozen immutable `CleanExecutionPlan` instances (`R3-04`)
/// and synchronizes modal sheet exclusivity with `⌘K` (`R3-15`).
struct CleanView: View {
    let state: AppState

    private var hasOpenSheet: Bool {
        state.storage.pendingTrashPlan != nil || state.storage.isDeepCleanConfirmationPresented
    }

    var body: some View {
        @Bindable var nav = state.navigation
        @Bindable var storage = state.storage

        VStack(spacing: 0) {
            StorageSubTabBar(selectedTab: $nav.storageTab) {
                headerScanButton
            }

            HairlineDivider()

            if let banner = storage.feedbackBanner {
                StorageFeedbackBannerView(banner: banner) {
                    storage.feedbackBanner = nil
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
            }

            if let scanWarning = storage.scanWarningBanner {
                StorageFeedbackBannerView(banner: scanWarning) {
                    storage.scanWarningBanner = nil
                }
                .padding(.horizontal, 16)
                .padding(.top, storage.feedbackBanner == nil ? 10 : 6)
            }

            if let receipt = storage.lastTrashReport, storage.lastTrashPlanSource != .diskMap {
                StorageLastTrashReceiptView(
                    planID: storage.lastTrashPlanID,
                    source: storage.lastTrashPlanSource,
                    report: receipt,
                    wasCancelled: storage.lastTrashWasCancelled,
                    unprocessedPaths: storage.lastTrashUnprocessedPaths,
                    onDismiss: {
                        storage.lastTrashReport = nil
                        storage.lastTrashPlanID = nil
                        storage.lastTrashPlanSource = nil
                    }
                )
                .padding(.horizontal, 16)
                .padding(.top, (storage.feedbackBanner == nil && storage.scanWarningBanner == nil) ? 10 : 6)
            }

            Group {
                switch nav.storageTab {
                case .caches:
                    StorageCachesWorkspace(storage: storage, navigation: nav)
                case .installers:
                    StorageInstallersView(storage: storage)
                case .buildArtifacts:
                    StorageBuildArtifactsView(
                        storage: storage,
                        onOpenSettings: { state.openSettings() }
                    )
                case .diskMap:
                    EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(WorkbenchPalette.canvas)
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
        }
        .sheet(isPresented: $storage.isDeepCleanConfirmationPresented) {
            StorageDeepCleanSheet(
                whitelistError: storage.cleanWhitelistOutcome.failureError,
                isExecuting: storage.isExecutingDeepClean || storage.isExecutingClean,
                onCancel: { storage.isDeepCleanConfirmationPresented = false },
                onConfirmDeepClean: { storage.executeFullCLIClean() }
            )
        }
    }

    @ViewBuilder
    private var headerScanButton: some View {
        let storage = state.storage
        let isBusy = isActiveTabScanning

        HStack(spacing: 6) {
            if isBusy {
                Button(action: cancelActiveTabScan) {
                    Text("Cancel Scan")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(WorkbenchPalette.ink)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(
                            WorkbenchPalette.inset,
                            in: RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .help("Cancel active scan")
            } else {
                Button(action: triggerActiveTabScan) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11.5, weight: .medium))
                        Text(scanButtonTitle)
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(WorkbenchPalette.ink)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(
                        WorkbenchPalette.inset,
                        in: RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .disabled(storage.isExecutingClean || storage.isExecutingDeepClean)
                .help("Scan current storage view (⌘R)")
            }

            WorkbenchGlobalToolbarCluster(
                onOpenPalette: { state.navigation.toggleCommandPalette() },
                showInspectorToggle: state.navigation.storageTab == .caches,
                isInspectorPresented: state.navigation.effectiveInspectorPresented,
                onToggleInspector: { state.navigation.toggleInspector() }
            )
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
        case .caches: return state.storage.cleanResult == nil ? "Preview Scan" : "Rescan"
        case .installers: return state.storage.installers.isEmpty ? "Scan" : "Rescan"
        case .buildArtifacts: return state.storage.purgeArtifacts.isEmpty ? "Scan" : "Rescan"
        case .diskMap: return "Scan"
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
