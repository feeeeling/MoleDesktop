import SwiftUI
import MoleDesktopCore

/// MoleDesktop v2.0 `⌘1 总览 / Overview` Stage (Spec §2.3 Stage 1):
/// Equal-height 3-row precision grid with 240° HealthMeridianGauge, StorageHorizonBar,
/// 8P+4E Per-Core Equalizer, Unified Memory well, 4-card Environment Telemetry Ribbon,
/// Top 5 Active Processes zebra table, and System Care Snapshot.
/// Strictly observes `state.telemetry`, `state.storage.cleanResult`, and `state.softwareMaintenance.optimizeResult`
/// — never observes 1s `keepAwake` countdown ticks.
struct StatusView: View {
    let state: AppState

    @Environment(\.meridianTheme) private var theme

    private var snapshot: StatusSnapshot { state.telemetry.snapshot }
    private var reclaimableBytes: Int64 { state.storage.cleanResult?.potentialSpaceBytes ?? 0 }
    private var hasScannedClean: Bool { state.storage.cleanResult != nil }

    var body: some View {
        GeometryReader { proxy in
            let isCompact = proxy.size.width < 1040
            let gap: CGFloat = isCompact ? 12 : 14
            let outerPad: CGFloat = isCompact ? 16 : 20

            ScrollView {
                VStack(spacing: gap) {
                    // Row 1: Hero Meridian Health + Storage Horizon | Apple Silicon Compute | Unified Memory
                    HStack(alignment: .top, spacing: gap) {
                        HomeCapacityOverviewBand(
                            snapshot: snapshot,
                            reclaimableBytes: reclaimableBytes,
                            hasScannedClean: hasScannedClean,
                            onOpenCaches: openPreviewClean,
                            onOpenDiskMap: openDiskMap
                        )
                        .frame(width: isCompact ? 404 : 458)

                        HomeCPUCard(
                            snapshot: snapshot,
                            cpuHistory: state.telemetry.cpuHistory
                        )
                        .frame(maxWidth: .infinity)

                        HomeMemoryCard(
                            snapshot: snapshot,
                            memoryHistory: state.telemetry.memoryHistory
                        )
                        .frame(width: isCompact ? 222 : 244)
                    }
                    .frame(height: 248)

                    // Row 2: 4-Card Environment Telemetry Ribbon
                    HomeSystemRow(snapshot: snapshot)

                    // Row 3: Equal-Height Lower Deck (58% Top 5 Processes | 42% System Care Snapshot)
                    HomeProcessesAndActions(
                        processes: snapshot.topProcesses ?? [],
                        optimizeResult: state.softwareMaintenance.optimizeResult,
                        maintenancePlan: state.softwareMaintenance.currentMaintenancePlan,
                        onOpenCare: openCare,
                        onRunCarePreview: {
                            state.navigation.apply(route: .maintenance)
                            state.softwareMaintenance.scanOptimizeDryRun()
                        }
                    )
                }
                .padding(.horizontal, outerPad)
                .padding(.vertical, 16)
            }
            .background(theme.page)
        }
        .background(theme.page)
    }

    private func openPreviewClean() {
        state.navigation.apply(route: .storage(.caches))
        if state.storage.cleanResult == nil && !state.storage.isScanningClean {
            state.storage.scanCleanDryRun()
        }
    }

    private func openDiskMap() {
        state.navigation.apply(route: .storage(.diskMap))
        if state.storage.analyzeRootNode == nil && !state.storage.isAnalyzing {
            state.storage.startDiskAnalysis()
        }
    }

    private func openCare() {
        state.navigation.apply(route: .maintenance)
    }
}
