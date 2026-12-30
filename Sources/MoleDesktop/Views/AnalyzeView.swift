import SwiftUI
import AppKit
import MoleDesktopCore

/// Scheme B + D3 Disk Map Workspace: shared D1 Storage header, quick presets, breadcrumbs,
/// horizontal 3-column analysis (Treemap/Donut · Ranked List · Folder Inspector),
/// generation-safe scanning (`R3-17`), and immutable `CleanExecutionPlan` Trash confirmation (`R3-04`).
struct AnalyzeView: View {
    let state: AppState

    @State private var chartMode: DiskMapChartMode = .treemap
    @State private var hoveredID: String?

    private var storage: StorageWorkbenchStore { state.storage }

    var body: some View {
        @Bindable var nav = state.navigation
        @Bindable var store = state.storage

        VStack(spacing: 0) {
            StorageSubTabBar(selectedTab: $nav.storageTab) { headerControls }
            HairlineDivider()
            StorageDiskMapChromeBars(storage: storage, chartMode: $chartMode)
            HairlineDivider()

            if let feedback = storage.analyzeFeedback {
                StorageFeedbackBannerView(banner: feedback) { storage.analyzeFeedback = nil }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
            }

            if let scanWarning = storage.analyzeScanWarning {
                StorageFeedbackBannerView(banner: scanWarning) { storage.analyzeScanWarning = nil }
                    .padding(.horizontal, 16)
                    .padding(.top, storage.analyzeFeedback == nil ? 10 : 6)
            }

            if let receipt = storage.lastTrashReport, storage.lastTrashPlanSource == .diskMap {
                StorageLastTrashReceiptView(
                    planID: storage.lastTrashPlanID,
                    source: .diskMap,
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
                .padding(.top, (storage.analyzeFeedback == nil && storage.analyzeScanWarning == nil) ? 10 : 6)
            }

            if storage.isAnalyzing {
                scanningView
            } else if let current = storage.currentAnalyzeNode {
                threeColumnStage(current: current)
            } else {
                emptyOrErrorView
            }
        }
        .background(WorkbenchPalette.canvas)
        .onChange(of: store.pendingTrashPlan != nil) { _, presented in
            nav.setModalSheetPresented(presented)
        }
        .onDisappear {
            if store.pendingTrashPlan != nil { nav.setModalSheetPresented(false) }
        }
        .sheet(item: $store.pendingTrashPlan) { plan in
            StorageTrashConfirmSheet(
                plan: plan,
                isExecuting: store.isExecutingClean,
                isCancelling: store.isCancellingExecution,
                completedCount: store.trashProgressCompleted,
                totalCount: store.trashProgressTotal,
                onCancel: {
                    store.pendingTrashPlan = nil
                    store.isTrashConfirmationPresented = false
                },
                onCancelExecution: { store.cancelActiveCleanExecution() },
                onConfirmTrash: { frozenPlan in store.commitTrashPlan(frozenPlan) }
            )
        }
    }

    @ViewBuilder
    private var emptyOrErrorView: some View {
        switch storage.diskMapLoadState {
        case .failed(let message):
            WorkbenchEmptyState(
                systemImage: "exclamationmark.octagon",
                title: "Disk Analysis Failed",
                message: message,
                actionTitle: "Retry Scan",
                action: { storage.startDiskAnalysis(path: storage.analyzeRootPath) }
            )
        case .cancelled:
            WorkbenchEmptyState(
                systemImage: "stop.circle",
                title: "Disk Scan Cancelled",
                message: "Select a preset location above or scan your Home directory whenever you are ready.",
                actionTitle: "Scan Home Directory",
                action: { storage.startDiskAnalysis(path: NSHomeDirectory()) }
            )
        default:
            WorkbenchEmptyState(
                systemImage: "chart.pie",
                title: "Analyze Disk Space",
                message: "Pick a preset location above or choose any folder to inspect space usage with Treemap, Donut, and safety-guided drill-down.",
                actionTitle: "Scan Home Directory",
                action: { storage.startDiskAnalysis(path: NSHomeDirectory()) }
            )
        }
    }

    private var headerControls: some View {
        HStack(spacing: 6) {
            Button(action: pickCustomFolder) {
                Label("Choose Folder…", systemImage: "folder.badge.plus")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(WorkbenchPalette.ink)
                    .padding(.horizontal, 9).frame(height: 28)
                    .background(WorkbenchPalette.inset, in: RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .help("Choose any directory to analyze")

            if storage.isAnalyzing {
                Button("Cancel") { storage.cancelDiskAnalysis() }.buttonStyle(.bordered).controlSize(.small)
            } else {
                Button { storage.startDiskAnalysis() } label: {
                    Text("Scan")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(WorkbenchPalette.onAction)
                        .padding(.horizontal, 12).frame(height: 28)
                        .background(WorkbenchPalette.actionFill, in: RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Scan root folder (\(storage.analyzeRootPath))")
            }

            WorkbenchGlobalToolbarCluster(
                onOpenPalette: { state.navigation.toggleCommandPalette() },
                showInspectorToggle: true,
                isInspectorPresented: state.navigation.effectiveInspectorPresented,
                onToggleInspector: { state.navigation.toggleInspector() }
            )
        }
    }

    private func threeColumnStage(current: DiskNode) -> some View {
        let showInspector = state.navigation.effectiveInspectorPresented
        return GeometryReader { proxy in
            let w = proxy.size.width
            if w >= 820 {
                let inspectorW: CGFloat = showInspector ? min(296, max(254, w * 0.28)) : 0
                let chartW = min(440, max(280, (w - inspectorW) * (showInspector ? 0.48 : 0.46)))
                HStack(spacing: 0) {
                    chartsPane(current: current).frame(width: chartW)
                    HairlineDivider(.vertical)
                    listPane(current: current).frame(maxWidth: .infinity)
                    if showInspector {
                        HairlineDivider(.vertical)
                        inspectorPane(current: current).frame(width: inspectorW)
                    }
                }
            } else if w >= 640 {
                let inspectorW = min(260, max(228, w * 0.35))
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        chartsPane(current: current).frame(height: 210)
                        HairlineDivider()
                        listPane(current: current).frame(maxHeight: .infinity)
                    }
                    .frame(maxWidth: .infinity)
                    if showInspector {
                        HairlineDivider(.vertical)
                        inspectorPane(current: current).frame(width: inspectorW)
                    }
                }
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        if let node = storage.focusedDiskNode {
                            let guidance = storage.protectionGuidance(for: node.path)
                            if guidance.isProtected {
                                ProtectedDirectoryBanner(
                                    directoryName: node.name,
                                    reason: guidance.reason,
                                    onDrillIn: (node.isDirectory && guidance.canDrillDown) ? { storage.drillDown(into: node) } : nil,
                                    onRevealInFinder: { StoragePathActions.revealInFinder(node.path) }
                                )
                                .padding(12)
                            }
                        }
                        chartsPane(current: current).frame(height: 220)
                        HairlineDivider()
                        listPane(current: current).frame(minHeight: 280)
                    }
                }
            }
        }
    }

    private func chartsPane(current: DiskNode) -> some View {
        StorageDiskMapChartsView(
            parent: current,
            chartMode: chartMode,
            focusedPath: storage.focusedDiskNodePath,
            hoveredID: $hoveredID,
            onFocusNode: { storage.focusedDiskNodePath = $0.path },
            onDrillDown: { storage.drillDown(into: $0) }
        )
    }

    private func listPane(current: DiskNode) -> some View {
        StorageDiskMapListView(
            storage: storage,
            parent: current,
            focusedPath: storage.focusedDiskNodePath,
            hoveredID: $hoveredID,
            onFocus: { storage.focusedDiskNodePath = $0.path },
            onDrillDown: { storage.drillDown(into: $0) },
            onRequestTrash: { storage.requestDiskNodeTrashConfirmation($0) }
        )
    }

    private func inspectorPane(current: DiskNode) -> some View {
        StorageDiskMapInspectorView(
            storage: storage,
            parentTotalBytes: current.sizeBytes,
            onDrillDown: { storage.drillDown(into: $0) },
            onRequestTrash: { storage.requestDiskNodeTrashConfirmation($0) }
        )
    }

    private var scanningView: some View {
        let activePath = storage.pendingAnalyzeRootPath ?? storage.analyzeRootPath
        return VStack(spacing: 10) {
            ProgressView().controlSize(.regular)
            Text("Scanning \(URL(fileURLWithPath: activePath).lastPathComponent)…").workbenchSection()
            Text("\(ByteFormatting.formatCount(storage.analyzeProgress.scannedFiles)) files · \(ByteFormatting.format(storage.analyzeProgress.scannedBytes))")
                .workbenchCaption(weight: .medium, tint: WorkbenchPalette.secondary)
            if storage.analyzeProgress.unreadableDirectories > 0 {
                Text("\(ByteFormatting.pluralized(storage.analyzeProgress.unreadableDirectories, singular: "unreadable directory")) skipped (permission restricted)")
                    .workbenchCaption(tint: WorkbenchPalette.amber)
            }
            if !storage.analyzeProgress.currentSubdirectory.isEmpty {
                Text(storage.analyzeProgress.currentSubdirectory).workbenchPath(lineLimit: 1).frame(maxWidth: 420)
            }
            Button("Cancel Scan") { storage.cancelDiskAnalysis() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func pickCustomFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Analyze"
        if panel.runModal() == .OK, let url = panel.url {
            storage.startDiskAnalysis(path: url.path)
        }
    }
}
