import SwiftUI
import MoleDesktopCore

/// Scheme D Home Workbench ("Quiet at first glance, precise at second glance").
/// Strictly observes `state.telemetry`, `state.navigation`, and lightweight reclaimable summary
/// — never observes `state.keepAwake` 1s countdowns.
struct StatusView: View {
    let state: AppState

    private var snapshot: StatusSnapshot { state.telemetry.snapshot }
    private var reclaimableBytes: Int64 { state.storage.cleanResult?.potentialSpaceBytes ?? 0 }
    private var hasScannedClean: Bool { state.storage.cleanResult != nil }

    var body: some View {
        VStack(spacing: 0) {
            HomeHeaderBar(
                hardware: snapshot.hardware,
                uptime: snapshot.uptime,
                lastUpdatedAt: state.telemetry.lastUpdatedAt,
                isBasicTelemetryMode: snapshot.isBasicTelemetryMode,
                isRefreshing: state.telemetry.isRefreshing,
                onPreviewClean: openPreviewClean,
                onRefresh: { Task { await state.telemetry.refreshNow() } },
                onOpenPalette: { state.navigation.toggleCommandPalette() }
            )

            HairlineDivider()

            ScrollView {
                VStack(spacing: 14) {
                    HomeCapacityOverviewBand(
                        snapshot: snapshot,
                        reclaimableBytes: reclaimableBytes,
                        hasScannedClean: hasScannedClean,
                        onOpenCaches: openPreviewClean,
                        onOpenDiskMap: openDiskMap
                    )

                    HomeComputeRow(
                        snapshot: snapshot,
                        cpuHistory: state.telemetry.cpuHistory,
                        memoryHistory: state.telemetry.memoryHistory
                    )

                    HomeSystemRow(snapshot: snapshot)

                    HomeProcessesAndActions(
                        processes: snapshot.topProcesses ?? [],
                        onNavigate: handleQuickNavigate
                    )
                }
                .padding(16)
            }
            .background(WorkbenchPalette.canvas)
        }
        .background(WorkbenchPalette.canvas)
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

    private func handleQuickNavigate(_ route: WorkbenchRoute) {
        state.navigation.apply(route: route)
        switch route {
        case .storage(.caches):
            if state.storage.cleanResult == nil && !state.storage.isScanningClean {
                state.storage.scanCleanDryRun()
            }
        case .storage(.diskMap):
            if state.storage.analyzeRootNode == nil && !state.storage.isAnalyzing {
                state.storage.startDiskAnalysis()
            }
        case .software(.applications):
            state.softwareMaintenance.loadSoftwareDataIfNeeded()
        default:
            break
        }
    }
}
