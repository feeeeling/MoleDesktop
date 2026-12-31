import SwiftUI
import AppKit
import MoleDesktopCore

/// MoleDesktop v2.0 `⌘3 磁盘 / Disk` Workspace (Spec §2.3 Stage 3):
/// - Interactive breadcrumbs, quick directory presets, and Sunburst ↔ Treemap sliding toggle
/// - Dual-ring `ConcentricSunburstView` + ranked directory list + collapsible D3 Protected Inspector
/// - Floating bottom `SafeCollectorBar` bound to immutable `CleanExecutionPlan` (`R3-04`, `R3-17`)
struct AnalyzeView: View {
    let state: AppState

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var chartMode: DiskMapChartMode = .sunburst
    @State private var hoverCoordinator = DiskMapHoverCoordinator()

    private var storage: StorageWorkbenchStore { state.storage }
    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }

    private var bannerTransition: AnyTransition {
        effectiveReduceMotion
            ? .opacity
            : .move(edge: .top).combined(with: .opacity)
    }

    var body: some View {
        @Bindable var nav = state.navigation
        @Bindable var store = state.storage
        let hasDiskReceipt = storage.lastTrashReport != nil && storage.lastTrashPlanSource == .diskMap

        VStack(spacing: 0) {
            StorageDiskMapChromeBars(
                storage: storage,
                chartMode: $chartMode,
                isInspectorPresented: nav.effectiveInspectorPresented,
                onToggleInspector: { nav.toggleInspector() },
                onPickFolder: pickCustomFolder
            )

            VStack(spacing: 0) {
                if let feedback = storage.analyzeFeedback {
                    StorageFeedbackBannerView(banner: feedback) {
                        withAnimation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion)) {
                            storage.analyzeFeedback = nil
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                    .transition(bannerTransition)
                }

                if let scanWarning = storage.analyzeScanWarning {
                    StorageFeedbackBannerView(banner: scanWarning) {
                        withAnimation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion)) {
                            storage.analyzeScanWarning = nil
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                    .transition(bannerTransition)
                }

                if let receipt = storage.lastTrashReport, storage.lastTrashPlanSource == .diskMap {
                    StorageLastTrashReceiptView(
                        planID: storage.lastTrashPlanID,
                        source: .diskMap,
                        report: receipt,
                        wasCancelled: storage.lastTrashWasCancelled,
                        unprocessedPaths: storage.lastTrashUnprocessedPaths,
                        onDismiss: {
                            withAnimation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion)) {
                                storage.lastTrashReport = nil
                                storage.lastTrashPlanID = nil
                                storage.lastTrashPlanSource = nil
                            }
                        }
                    )
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                    .transition(bannerTransition)
                }
            }
            .animation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion), value: storage.analyzeFeedback)
            .animation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion), value: storage.analyzeScanWarning)
            .animation(WorkbenchMotion.panelSpring(reduceMotion: effectiveReduceMotion), value: hasDiskReceipt)

            if storage.isAnalyzing {
                scanningView
            } else if let current = storage.currentAnalyzeNode {
                stageWithCollector(current: current)
            } else {
                emptyOrErrorView
            }
        }
        .background(theme.page)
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
            .meridianRootTheme(themeStore: state.theme, l10n: state.l10n, elevatedSheet: true)
        }
    }

    private func stageWithCollector(current: DiskNode) -> some View {
        let showInspector = state.navigation.effectiveInspectorPresented

        return GeometryReader { proxy in
            let w = proxy.size.width
            let isInspectorVisible = showInspector && w >= 880
            let inspectorW: CGFloat = isInspectorVisible ? min(296, max(254, w * 0.27)) : 0
            let chartW: CGFloat = min(404, max(310, (w - inspectorW - 60) * (isInspectorVisible ? 0.48 : 0.45)))

            ZStack(alignment: .bottom) {
                HStack(alignment: .top, spacing: 14) {
                    StorageDiskMapChartsView(
                        parent: current,
                        canNavigateUp: storage.analyzeBreadcrumbs.count > 1,
                        chartMode: chartMode,
                        focusedPath: storage.focusedDiskNodePath,
                        hoverCoordinator: hoverCoordinator,
                        onFocusNode: { storage.focusedDiskNodePath = $0.path },
                        onDrillDown: { storage.drillDown(into: $0) },
                        onNavigateUp: {
                            let idx = max(0, storage.analyzeBreadcrumbs.count - 2)
                            storage.navigateBreadcrumb(to: idx)
                        }
                    )
                    .frame(width: chartW)

                    StorageDiskMapListView(
                        storage: storage,
                        parent: current,
                        focusedPath: storage.focusedDiskNodePath,
                        hoverCoordinator: hoverCoordinator,
                        onFocus: { storage.focusedDiskNodePath = $0.path },
                        onDrillDown: { storage.drillDown(into: $0) },
                        onRequestTrash: { storage.requestDiskNodeTrashConfirmation($0) }
                    )
                    .frame(maxWidth: .infinity)

                    if isInspectorVisible {
                        StorageDiskMapInspectorView(
                            storage: storage,
                            parentTotalBytes: current.sizeBytes,
                            onDrillDown: { storage.drillDown(into: $0) },
                            onRequestTrash: { storage.requestDiskNodeTrashConfirmation($0) }
                        )
                        .frame(width: inspectorW)
                        .transition(
                            effectiveReduceMotion
                                ? .opacity
                                : .move(edge: .trailing).combined(with: .opacity)
                        )
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, MeridianMetrics.collectorBottomInset)
                .animation(
                    WorkbenchMotion.inspectorToggle(reduceMotion: effectiveReduceMotion),
                    value: isInspectorVisible
                )

                diskCollectorBar(current: current, isInspectorVisible: isInspectorVisible)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 14)
            }
        }
    }

    private func diskCollectorBar(current: DiskNode, isInspectorVisible: Bool) -> some View {
        let focused = storage.focusedDiskNode ?? current
        let guidance = storage.protectionGuidance(for: focused.path)
        let canTrash = !guidance.isProtected && !focused.isUnreadable
        let sizeText = focused.isUnreadable ? "—" : ByteFormatting.format(focused.sizeBytes)
        let slices = DiskMapLayoutEngine.buildSlices(for: current, swatches: theme.sunburstSwatches, maxItems: 5)
        let segments = slices.map { (Double($0.sizeBytes), $0.swatch.fill) }
        let abbreviatedPath = PathFormatting.abbreviatingHome(focused.path)

        let headline = canTrash
            ? l10n.tr("当前聚焦：\(focused.name) ·", "Focused: \(focused.name) ·")
            : l10n.tr("当前聚焦：\(focused.name)（受保护）·", "Focused: \(focused.name) (Protected) ·")

        let subtitle = canTrash
            ? l10n.tr("\(abbreviatedPath) · 可核对后移至废纸篓", "\(abbreviatedPath) · Eligible for reversible Trash")
            : "\(abbreviatedPath) · \(L10n.protectionTitle(guidance, l10n.resolved))"

        return SafeCollectorBar(
            headline: headline,
            sizeText: sizeText,
            safetySubtitle: subtitle,
            segments: segments,
            primaryTitle: canTrash
                ? l10n.tr("移至废纸篓 (\(sizeText))", "Move \(sizeText) to Trash")
                : l10n.tr("受保护已锁定", "Protected · Locked"),
            commitTone: .safeTrash,
            canCommit: canTrash && !storage.isExecutingClean,
            onCommit: { storage.requestDiskNodeTrashConfirmation(focused) }
        ) {
            // Avoid duplicating Drill Down / Reveal buttons when the right Folder Inspector is already open (P2-4)
            if !isInspectorVisible {
                let canDrillDown = focused.isDirectory && !focused.isUnreadable && focused.path != current.path
                HStack(spacing: 8) {
                    Button {
                        if canDrillDown {
                            storage.drillDown(into: focused)
                        }
                    } label: {
                        Label(l10n.tr("进入子目录", "Drill Down"), systemImage: "folder.badge.magnifyingglass")
                            .font(.system(size: 11.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .buttonStyle(PrismSoftPillButtonStyle(tone: .primary, horizontalPadding: 11, verticalPadding: 7))
                    .disabled(!canDrillDown)

                    Button { StoragePathActions.revealInFinder(focused.path) } label: {
                        Label(L10n.revealInFinder(l10n.resolved), systemImage: "folder")
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                    }
                    .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 8, horizontalPadding: 10, height: 32, surface: .block))
                }
            }
        }
    }

    @ViewBuilder
    private var emptyOrErrorView: some View {
        switch storage.diskMapLoadState {
        case .failed(let message):
            WorkbenchEmptyState(
                systemImage: "exclamationmark.octagon",
                title: l10n.tr("磁盘空间分析失败", "Disk Analysis Failed"),
                message: message,
                actionTitle: L10n.retry(l10n.resolved),
                action: { storage.startDiskAnalysis(path: storage.analyzeRootPath) }
            )
        case .cancelled:
            WorkbenchEmptyState(
                systemImage: "stop.circle",
                title: l10n.tr("已取消磁盘分析", "Disk Scan Cancelled"),
                message: l10n.tr("点击上方快捷目录或重新扫描个人主目录以查看空间太阳环。", "Select a preset folder above or scan your Home directory."),
                actionTitle: l10n.tr("扫描个人主目录", "Scan Home Directory"),
                action: { storage.startDiskAnalysis(path: NSHomeDirectory()) }
            )
        default:
            WorkbenchEmptyState(
                systemImage: "circle.hexagongrid",
                title: l10n.tr("可视化分析磁盘空间", "Analyze Disk Space"),
                message: l10n.tr("选择上方快捷目录或任意文件夹，通过双层同心太阳环与矩形树图定位空间大户。", "Choose a preset or folder above to visualize space distribution with Concentric Sunburst and Treemap."),
                actionTitle: l10n.tr("扫描个人主目录", "Scan Home Directory"),
                action: { storage.startDiskAnalysis(path: NSHomeDirectory()) }
            )
        }
    }

    private var scanningView: some View {
        let activePath = storage.pendingAnalyzeRootPath ?? storage.analyzeRootPath
        let scannedFiles = storage.analyzeProgress.scannedFiles
        let scannedBytes = storage.analyzeProgress.scannedBytes

        return VStack(spacing: 11) {
            PrismScanningRing(size: 34, lineWidth: 3)

            Text(
                l10n.tr(
                    "正在分析 \(URL(fileURLWithPath: activePath).lastPathComponent)（已扫 \(ByteFormatting.formatCount(scannedFiles)) 项）…",
                    "Analyzing \(URL(fileURLWithPath: activePath).lastPathComponent) (\(ByteFormatting.formatCount(scannedFiles)) items)…"
                )
            )
            .workbenchSection()
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(scannedFiles)))
            .animation(WorkbenchMotion.dataMeter(reduceMotion: effectiveReduceMotion), value: scannedFiles)

            Text(ByteFormatting.format(scannedBytes))
                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(theme.primaryInk)
                .contentTransition(.numericText(value: Double(scannedBytes)))
                .animation(WorkbenchMotion.dataMeter(reduceMotion: effectiveReduceMotion), value: scannedBytes)

            let currentSubdir = storage.analyzeProgress.currentSubdirectory
            Text(currentSubdir.isEmpty ? " " : currentSubdir)
                .workbenchPath(lineLimit: 1)
                .frame(maxWidth: 420, minHeight: 16, maxHeight: 16)
                .opacity(currentSubdir.isEmpty ? 0 : 1)

            Button { storage.cancelDiskAnalysis() } label: {
                Text(l10n.tr("停止分析", "Stop"))
                    .font(.system(size: 11.8, weight: .semibold))
            }
            .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: MeridianMetrics.controlRadius, horizontalPadding: 14, height: 28, surface: .card))
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func pickCustomFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = l10n.tr("分析此目录", "Analyze")
        if panel.runModal() == .OK, let url = panel.url {
            storage.startDiskAnalysis(path: url.path)
        }
    }
}
