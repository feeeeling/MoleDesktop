import SwiftUI
import MoleDesktopCore

/// Scheme D System Maintenance Workbench (`R3-01`, `R2-02`, `R1-06`, `R3-06`, `R3-07`, `R3-10`, `R3-19`):
/// - Strictly powered by Core's structured `MaintenanceExecutionPlan` & `estimatedBytes` (zero prose regex scraping).
/// - Zero fallback to unfiltered `summaryDetail` when `plan.readyEstimatedBytes == 0`.
/// - Truthfully enforces CLI batch scope contract (`cliBatchAllNonWhitelisted`): never silently runs full batch when tasks are excluded or SQLite apps are open.
/// - Native inset grouped list with calm badge restraint.
struct OptimizeView: View {
    let state: AppState

    private var store: SoftwareMaintenanceStore { state.softwareMaintenance }
    private var isBusy: Bool { store.isScanningOptimize || store.isExecutingOptimize }
    private var activePlan: MaintenanceExecutionPlan? { store.currentMaintenancePlan }

    var body: some View {
        @Bindable var software = store
        @Bindable var nav = state.navigation

        VStack(spacing: 0) {
            topActionStrip
            HairlineDivider()

            if let banner = store.optimizeFeedback {
                StorageFeedbackBannerView(banner: banner) {
                    store.optimizeFeedback = nil
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
            }

            if let scanWarning = store.optimizeScanWarning {
                StorageFeedbackBannerView(banner: scanWarning) {
                    store.optimizeScanWarning = nil
                }
                .padding(.horizontal, 16)
                .padding(.top, store.optimizeFeedback == nil ? 10 : 6)
            }

            if isBusy { busyStateView }
            else if case .failed = store.optimizeLoadState { emptyOrErrorView }
            else if let result = store.optimizeResult, let plan = activePlan {
                resultsScrollView(result: result, plan: plan)
            } else {
                emptyOrErrorView
            }
        }
        .background(WorkbenchPalette.canvas)
        .onAppear {
            store.refreshRunningApplicationsStatus()
        }
        .onChange(of: store.pendingMaintenancePlan != nil) { _, presented in
            nav.setModalSheetPresented(presented)
        }
        .onDisappear {
            if store.pendingMaintenancePlan != nil { nav.setModalSheetPresented(false) }
        }
        .sheet(item: $software.pendingMaintenancePlan) { plan in
            MaintenanceConfirmSheet(
                plan: plan,
                isExecuting: store.isExecutingOptimize,
                onRecheck: { _ = store.recheckPendingMaintenancePlan() },
                onRefreshPreview: { store.refreshDryRunFromConfirmation() },
                onPersistExclusions: { ids in
                    store.persistMaintenanceExclusionsToWhitelist(ids)
                    _ = store.recheckPendingMaintenancePlan()
                },
                onConfirm: { frozenPlan in
                    store.commitMaintenancePlan(frozenPlan)
                },
                onCancel: {
                    store.pendingMaintenancePlan = nil
                },
                onCancelExecution: {
                    store.cancelOptimizeExecution()
                }
            )
        }
    }

    @ViewBuilder
    private var emptyOrErrorView: some View {
        switch store.optimizeLoadState {
        case .failed(let message):
            WorkbenchEmptyState(
                systemImage: "exclamationmark.octagon",
                title: "Maintenance Preview Failed",
                message: message,
                actionTitle: "Retry Preview",
                action: { store.scanOptimizeDryRun() }
            )
        case .cancelled:
            WorkbenchEmptyState(
                systemImage: "stop.circle",
                title: "Maintenance Preview Cancelled",
                message: "No system changes were made. Run Preview Checks whenever you want to inspect maintenance tasks.",
                actionTitle: "Preview Maintenance Checks",
                action: { store.scanOptimizeDryRun() }
            )
        case .empty:
            WorkbenchEmptyState(
                systemImage: "checkmark.circle",
                title: "No Maintenance Tasks Reported",
                message: "All checked subsystems are currently healthy.",
                actionTitle: "Preview Again",
                action: { store.scanOptimizeDryRun() }
            )
        default:
            WorkbenchEmptyState(
                systemImage: "wrench.and.screwdriver",
                title: "Preview System Maintenance Checks",
                message: "Inspect QuickLook and icon caches, saved application states, DNS cache status, Spotlight indexing health, and SQLite database compaction opportunities before making any changes.",
                actionTitle: "Preview Maintenance Checks",
                action: { store.scanOptimizeDryRun() }
            )
        }
    }

    private var topActionStrip: some View {
        let shape = RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
        let readyCount = activePlan?.readyTasks.count ?? 0
        let canReview = !isBusy && !store.isOptimizePreviewStaleAfterFailure && (activePlan != nil) && readyCount > 0
        let canDirectCommit = activePlan?.canCommit ?? false
        let applyLabel = readyCount > 0
            ? (canDirectCommit
               ? "Apply \(ByteFormatting.pluralized(readyCount, singular: "Safe Optimization"))"
               : "Review \(ByteFormatting.pluralized(readyCount, singular: "Optimization"))…")
            : "Apply Safe Optimizations"

        return HStack(spacing: 8) {
            HStack(spacing: 8) {
                Text(headerStatusText)
                    .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.secondary)
                    .lineLimit(1)
                if !store.optimizeProtectionPaths.isEmpty {
                    Text("·").workbenchCaption()
                    Label(
                        "\(ByteFormatting.formatCount(store.optimizeProtectionPaths.count)) protected",
                        systemImage: "shield.lefthalf.filled"
                    )
                    .workbenchCaption(tint: WorkbenchPalette.muted)
                    .lineLimit(1)
                }
            }
            Spacer(minLength: 8)

            if isBusy {
                Button {
                    if store.isExecutingOptimize { store.cancelOptimizeExecution() }
                    else { store.cancelOptimizeScan() }
                } label: {
                    Text("Cancel")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(WorkbenchPalette.ink)
                        .padding(.horizontal, 10).frame(height: 28)
                        .background(WorkbenchPalette.inset, in: shape)
                }
                .buttonStyle(.plain)
            } else {
                Button { store.scanOptimizeDryRun() } label: {
                    Label("Preview Checks", systemImage: "magnifyingglass")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(WorkbenchPalette.ink)
                        .padding(.horizontal, 10).frame(height: 28)
                        .background(WorkbenchPalette.inset, in: shape)
                }
                .buttonStyle(.plain)
                .help("Run read-only maintenance preview (⌘R)")
            }

            Button { store.requestMaintenanceConfirmation() } label: {
                Label(applyLabel, systemImage: "checkmark.shield.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(canReview ? WorkbenchPalette.onAction : WorkbenchPalette.muted)
                    .padding(.horizontal, 11).frame(height: 28)
                    .background(canReview ? WorkbenchPalette.actionFill : WorkbenchPalette.inset, in: shape)
            }
            .buttonStyle(.plain)
            .disabled(!canReview)
            .help(canDirectCommit
                  ? "Review and apply \(readyCount) verified maintenance tasks"
                  : (readyCount == 0
                     ? "No actionable maintenance tasks ready"
                     : "Review execution scope and blockers before applying"))

            WorkbenchGlobalToolbarCluster(onOpenPalette: { state.navigation.toggleCommandPalette() })
        }
        .padding(.horizontal, 16).frame(height: WorkbenchMetrics.toolbarHeight).background(WorkbenchPalette.surface)
    }

    private var headerStatusText: String {
        guard let res = store.optimizeResult, let plan = activePlan else { return "Ready to Preview" }
        if !res.isDryRun {
            return res.hasFailedTasks ? "Maintenance Finished With Errors" : "Maintenance Applied"
        }
        return "\(ByteFormatting.pluralized(res.tasks.count, singular: "Check")) · \(plan.readyTasks.count) Ready"
    }

    private var busyStateView: some View {
        VStack(spacing: 10) {
            ProgressView().controlSize(.regular)
            Text(store.isExecutingOptimize ? "Applying safe system optimizations…" : "Running read-only maintenance preview checks…")
                .workbenchSection()
            Text("Protected maintenance rules remain untouched throughout this check.").workbenchCaption()
            Button("Cancel") {
                if store.isExecutingOptimize { store.cancelOptimizeExecution() }
                else { store.cancelOptimizeScan() }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func resultsScrollView(result: OptimizeScanResult, plan: MaintenanceExecutionPlan) -> some View {
        let blockedIDs = Set(plan.blockedTasks.map(\.id))
        let excludedIDs = Set(plan.excludedTasks.map(\.id))
        let readyIDs = Set(plan.readyTasks.map(\.id))

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let wlError = store.optimizeWhitelistOutcome.failureError {
                    whitelistErrorBanner(wlError)
                }

                if !plan.blockedTasks.isEmpty && !plan.blockingDatabaseApps.isEmpty {
                    sqlitePrerequisiteBanner(plan: plan)
                }

                if !plan.excludedTasks.isEmpty && plan.scopeCapability == .cliBatchAllNonWhitelisted {
                    batchExclusionScopeBanner(plan: plan)
                }

                summaryOverviewCard(result: result, plan: plan)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Maintenance Items (\(ByteFormatting.formatCount(result.tasks.count)))")
                        .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.secondary)

                    WorkbenchSurfaceCard(padding: 0, fill: WorkbenchPalette.canvas) {
                        VStack(spacing: 0) {
                            ForEach(Array(result.tasks.enumerated()), id: \.element.id) { idx, task in
                                let isBlocked = blockedIDs.contains(task.id)
                                let isSelected = readyIDs.contains(task.id)
                                let isExcluded = excludedIDs.contains(task.id)
                                MaintenanceTaskRow(
                                    task: task,
                                    isBlockedByOpenApps: isBlocked,
                                    isSelected: isSelected,
                                    isExcludedLocally: isExcluded,
                                    onToggleSelect: {
                                        guard task.outcome == .wouldApply && !isBlocked else { return }
                                        store.toggleMaintenanceTaskExclusion(task)
                                    }
                                )
                                if idx < result.tasks.count - 1 {
                                    HairlineDivider().padding(.leading, 40)
                                }
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: WorkbenchMetrics.cardRadius, style: .continuous))
                    }
                }

                WorkbenchDiagnosticsDisclosure("Diagnostic Log (\(ByteFormatting.pluralized(store.optimizeLogs.count, singular: "line")))") {
                    ScrollView {
                        Text(store.optimizeLogs.isEmpty ? "No diagnostic log output captured." : store.optimizeLogs.joined(separator: "\n"))
                            .workbenchDiagnosticCode().frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 120)
                }
            }
            .padding(16)
        }
    }

    private func whitelistErrorBanner(_ error: WhitelistLoadError) -> some View {
        let shape = RoundedRectangle(cornerRadius: WorkbenchMetrics.cardRadius, style: .continuous)
        return HStack(spacing: 10) {
            Image(systemName: "xmark.octagon.fill").foregroundStyle(WorkbenchPalette.coral)
            VStack(alignment: .leading, spacing: 2) {
                Text("Maintenance Protection Whitelist Unreadable · Apply Blocked").workbenchSection()
                Text(error.errorDescription ?? "Unable to read ~/.config/mole/whitelist_optimize.")
                    .workbenchCaption(tint: WorkbenchPalette.ink)
            }
            Spacer()
            Button("Reveal Config") { StoragePathActions.revealInFinder(error.filePath) }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(WorkbenchPalette.coralSoft, in: shape)
    }

    private func sqlitePrerequisiteBanner(plan: MaintenanceExecutionPlan) -> some View {
        let apps = plan.blockingDatabaseApps.map(\.displayName)
        let shape = RoundedRectangle(cornerRadius: WorkbenchMetrics.cardRadius, style: .continuous)
        return HStack(alignment: .center, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(WorkbenchPalette.amber)
            VStack(alignment: .leading, spacing: 2) {
                Text("Close Active Apps Before SQLite Database Compaction").workbenchSection()
                Text("Open now: \(apps.joined(separator: ", ")). Quit these apps and re-check, or add SQLite compaction to Maintenance Whitelist before applying.")
                    .workbenchCaption(tint: WorkbenchPalette.ink).lineLimit(2)
            }
            Spacer(minLength: 8)
            Button { store.refreshRunningApplicationsStatus() } label: {
                Label("Re-check", systemImage: "arrow.clockwise")
                    .font(.system(size: 11.5, weight: .medium)).foregroundStyle(WorkbenchPalette.ink)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(WorkbenchPalette.canvas, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(WorkbenchPalette.outline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("Re-check running browser and database applications")
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(WorkbenchPalette.amberSoft, in: shape)
        .overlay(shape.strokeBorder(WorkbenchPalette.amber.opacity(0.4), lineWidth: 1))
    }

    private func batchExclusionScopeBanner(plan: MaintenanceExecutionPlan) -> some View {
        let shape = RoundedRectangle(cornerRadius: WorkbenchMetrics.cardRadius, style: .continuous)
        let excludedIDs = plan.excludedTasks.map(\.actionID)
        return HStack(alignment: .center, spacing: 10) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(WorkbenchPalette.amber)
            VStack(alignment: .leading, spacing: 2) {
                Text("Mole CLI Runs Non-Whitelisted Tasks as a Single Batch").workbenchSection()
                Text("To guarantee \(ByteFormatting.pluralized(excludedIDs.count, singular: "unchecked task")) stay skipped, save them to your Maintenance Protection Whitelist before applying.")
                    .workbenchCaption(tint: WorkbenchPalette.ink)
            }
            Spacer(minLength: 8)
            Button("Save Exclusions") {
                store.persistMaintenanceExclusionsToWhitelist(excludedIDs)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            Button("Include All") {
                store.clearMaintenanceExclusions()
            }
            .buttonStyle(.plain)
            .workbenchCaption(weight: .semibold, tint: WorkbenchPalette.secondary)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(WorkbenchPalette.amberSoft, in: shape)
        .overlay(shape.strokeBorder(WorkbenchPalette.amber.opacity(0.4), lineWidth: 1))
    }

    private func summaryOverviewCard(result: OptimizeScanResult, plan: MaintenanceExecutionPlan) -> some View {
        let readyCount = plan.readyTasks.count
        let blockedCount = plan.blockedTasks.count
        let healthyCount = result.tasks.filter { $0.outcome == .healthy }.count
        let readyBytes = plan.readyEstimatedBytes
        let deferredBytes = plan.deferredEstimatedBytes
        let appNames = plan.blockingDatabaseApps.map(\.displayName).joined(separator: ", ")

        let headline: String = {
            if !result.isDryRun {
                if result.hasFailedTasks { return "Maintenance Completed With Errors" }
                return result.summaryHeadline.isEmpty ? "Maintenance Applied" : result.summaryHeadline
            }
            let base = "\(ByteFormatting.pluralized(readyCount, singular: "safe optimization")) ready"
            return blockedCount == 0 && healthyCount > 0 ? "\(base) · \(healthyCount) healthy" : base
        }()

        // Strictly derived from structured `plan.readyEstimatedBytes` / `plan.deferredEstimatedBytes` —
        // NEVER falls back to unfiltered `result.summaryDetail` when `readyBytes == 0` (`R3-01`, `R2-02`, `R1-06`).
        let detail: String = {
            if !result.isDryRun {
                return result.summaryDetail
            }
            if readyBytes > 0 && deferredBytes > 0 {
                return "Est. \(ByteFormatting.format(readyBytes)) ready now (+\(ByteFormatting.format(deferredBytes)) deferred until \(appNames) close)"
            }
            if readyBytes > 0 {
                return "Est. \(ByteFormatting.format(readyBytes)) reclaimable across \(ByteFormatting.pluralized(readyCount, singular: "ready task"))."
            }
            if deferredBytes > 0 {
                return "0 B directly reclaimable in ready tasks (+\(ByteFormatting.format(deferredBytes)) deferred until \(appNames) close)."
            }
            return readyCount > 0
                ? "Cache, DNS, and registry maintenance ready (no direct disk-size reduction measured)."
                : "No actionable maintenance tasks currently ready."
        }()

        return WorkbenchSurfaceCard(padding: 12, fill: WorkbenchPalette.surface) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(headline).workbenchTitle()
                    Text(detail).workbenchCaption(tint: WorkbenchPalette.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                if result.isDryRun && blockedCount > 0 {
                    let deferredLabel = deferredBytes > 0
                        ? "\(blockedCount) deferred · \(ByteFormatting.format(deferredBytes))"
                        : "\(blockedCount) deferred · quit apps"
                    SemanticStatusPill(deferredLabel, systemImage: "clock.badge.exclamationmark", tone: .caution)
                } else {
                    Text(result.isDryRun ? "Read-only preview" : (result.hasFailedTasks ? "Review failures" : "Completed"))
                        .workbenchCaption(weight: .medium, tint: result.hasFailedTasks ? WorkbenchPalette.coral : WorkbenchPalette.secondary)
                }
            }
        }
    }
}
