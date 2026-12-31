import SwiftUI
import MoleDesktopCore

/// MoleDesktop v2.0 `⌘5 维护 / Care` Workspace (Spec §2.3 Stage 5):
/// - Plain-language read-only diagnosis (zero raw CLI flags/jargon)
/// - 19 canonical tasks translated via `L10n.optimizeTaskTitle` & `PrismGlyphBadge`
/// - Live SQLite running-app blocker alert (Safari/Mail/Messages) & honest CLI batch scope banner (`R3-01`, `R3-10`)
/// - Frozen `MaintenanceConfirmSheet` & collapsible diagnostic output drawer
struct OptimizeView: View {
    let state: AppState

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var isDiagnosticsExpanded = false

    private var motionDisabled: Bool { reduceMotion || isOffscreenCapture }
    private var store: SoftwareMaintenanceStore { state.softwareMaintenance }
    private var isBusy: Bool { store.isScanningOptimize || store.isExecutingOptimize }
    private var activePlan: MaintenanceExecutionPlan? { store.currentMaintenancePlan }

    var body: some View {
        @Bindable var software = store
        @Bindable var nav = state.navigation

        VStack(spacing: 0) {
            if let banner = store.optimizeFeedback {
                StorageFeedbackBannerView(banner: banner) {
                    withAnimation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled)) {
                        store.optimizeFeedback = nil
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .transition(
                    motionDisabled
                        ? .opacity
                        : .move(edge: .top).combined(with: .opacity)
                )
            }

            if let scanWarning = store.optimizeScanWarning {
                StorageFeedbackBannerView(banner: scanWarning) {
                    withAnimation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled)) {
                        store.optimizeScanWarning = nil
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .transition(
                    motionDisabled
                        ? .opacity
                        : .move(edge: .top).combined(with: .opacity)
                )
            }

            ZStack {
                if isBusy {
                    busyStateView
                        .transition(.opacity)
                } else if case .failed = store.optimizeLoadState {
                    emptyOrErrorView
                        .transition(.opacity)
                } else if let result = store.optimizeResult, let plan = activePlan {
                    resultsScrollView(result: result, plan: plan)
                        .transition(.opacity)
                } else {
                    emptyOrErrorView
                        .transition(.opacity)
                }
            }
            .animation(WorkbenchMotion.stageTransition(reduceMotion: motionDisabled), value: isBusy)
        }
        .animation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled), value: store.optimizeFeedback != nil)
        .animation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled), value: store.optimizeScanWarning != nil)
        .background(theme.page)
        .onAppear { store.refreshRunningApplicationsStatus() }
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
                onConfirm: { frozenPlan in store.commitMaintenancePlan(frozenPlan) },
                onCancel: { store.pendingMaintenancePlan = nil },
                onCancelExecution: { store.cancelOptimizeExecution() }
            )
            .meridianRootTheme(themeStore: state.theme, l10n: state.l10n, elevatedSheet: true)
        }
    }

    private func resultsScrollView(result: OptimizeScanResult, plan: MaintenanceExecutionPlan) -> some View {
        let blockedIDs = Set(plan.blockedTasks.map(\.id))
        let excludedIDs = Set(plan.excludedTasks.map(\.id))
        let readyIDs = Set(plan.readyTasks.map(\.id))
        let hasWhitelistError = store.optimizeWhitelistOutcome.failureError != nil
        let hasSqliteBlocker = !plan.blockedTasks.isEmpty && !plan.blockingDatabaseApps.isEmpty
        let hasBatchExclusionBanner = !plan.excludedTasks.isEmpty && plan.scopeCapability == .cliBatchAllNonWhitelisted

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                summaryOverviewCard(result: result, plan: plan)

                if let wlError = store.optimizeWhitelistOutcome.failureError {
                    whitelistErrorBanner(wlError)
                        .transition(
                            motionDisabled
                                ? .opacity
                                : .move(edge: .top).combined(with: .opacity)
                        )
                }

                if hasSqliteBlocker {
                    sqlitePrerequisiteBanner(plan: plan)
                        .transition(
                            motionDisabled
                                ? .opacity
                                : .move(edge: .top).combined(with: .opacity)
                        )
                }

                if hasBatchExclusionBanner {
                    batchExclusionScopeBanner(plan: plan)
                        .transition(
                            motionDisabled
                                ? .opacity
                                : .move(edge: .top).combined(with: .opacity)
                        )
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(
                            l10n.tr(
                                "系统维护诊断清单（\(ByteFormatting.formatCount(result.tasks.count)) 项）",
                                "System Care Checklist (\(ByteFormatting.formatCount(result.tasks.count)) items)"
                            )
                        )
                        .workbenchCaption(weight: .semibold, tint: theme.inkSecondary)

                        Spacer()

                        if !store.optimizeProtectionPaths.isEmpty {
                            Label(
                                l10n.tr("已配置 \(store.optimizeProtectionPaths.count) 条维护排除规则", "\(store.optimizeProtectionPaths.count) care exclusions active"),
                                systemImage: "shield.lefthalf.filled"
                            )
                            .workbenchCaption(tint: theme.inkTertiary)
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(store.optimizeProtectionPaths.count)))
                        }
                    }

                    PrismCard(padding: 0, cornerRadius: MeridianMetrics.cardRadius) {
                        VStack(spacing: 2) {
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
                                        withAnimation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled)) {
                                            store.toggleMaintenanceTaskExclusion(task)
                                        }
                                    },
                                    onExcludePermanently: {
                                        withAnimation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled)) {
                                            store.persistMaintenanceExclusionsToWhitelist([task.actionID])
                                        }
                                    }
                                )
                                if idx < result.tasks.count - 1 {
                                    HairlineDivider().padding(.leading, 58).padding(.trailing, 10)
                                }
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 6)
                        .clipShape(RoundedRectangle(cornerRadius: MeridianMetrics.cardRadius, style: .continuous))
                    }
                }

                diagnosticsLogDrawerCard
            }
            .animation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled), value: hasWhitelistError)
            .animation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled), value: hasSqliteBlocker)
            .animation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled), value: hasBatchExclusionBanner)
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
    }

    private var diagnosticsLogDrawerCard: some View {
        PrismCard(padding: 8, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(WorkbenchMotion.disclosure(opening: !isDiagnosticsExpanded, reduceMotion: motionDisabled)) {
                        isDiagnosticsExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(theme.inkTertiary)
                            .frame(width: 12)
                            .rotationEffect(.degrees(isDiagnosticsExpanded ? 90 : 0))
                            .animation(
                                WorkbenchMotion.disclosure(opening: isDiagnosticsExpanded, reduceMotion: motionDisabled),
                                value: isDiagnosticsExpanded
                            )

                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.inkSecondary)

                        Text(
                            l10n.tr(
                                "查看引擎诊断日志（\(store.optimizeLogs.count) 行）",
                                "Diagnostic Output (\(store.optimizeLogs.count) lines)"
                            )
                        )
                        .workbenchCaption(weight: .semibold, tint: theme.inkSecondary)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(store.optimizeLogs.count)))

                        Spacer()

                        Text(isDiagnosticsExpanded ? l10n.tr("收起", "Collapse") : l10n.tr("展开", "Expand"))
                            .workbenchCaption(weight: .medium, tint: theme.inkTertiary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .prismHoverRow(cornerRadius: 8)
                }
                .buttonStyle(.plain)

                if isDiagnosticsExpanded {
                    VStack(alignment: .leading, spacing: 8) {
                        HairlineDivider()
                            .padding(.top, 6)
                        ScrollView {
                            Text(
                                store.optimizeLogs.isEmpty
                                    ? l10n.tr("暂无诊断日志输出。", "No diagnostic log output captured.")
                                    : store.optimizeLogs.joined(separator: "\n")
                            )
                            .workbenchDiagnosticCode()
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 140)
                        .padding(.horizontal, 6)
                        .padding(.bottom, 4)
                    }
                    .transition(
                        motionDisabled
                            ? .opacity
                            : .opacity.combined(with: .move(edge: .top))
                    )
                }
            }
            .clipped()
        }
    }

    private func summaryOverviewCard(result: OptimizeScanResult, plan: MaintenanceExecutionPlan) -> some View {
        let readyCount = plan.readyTasks.count
        let blockedCount = plan.blockedTasks.count
        let healthyCount = result.tasks.filter { $0.outcome == .healthy }.count
        let readyBytes = plan.readyEstimatedBytes
        let deferredBytes = plan.deferredEstimatedBytes
        let appSeparator = l10n.isChinese ? "、" : ", "
        let appNames = plan.blockingDatabaseApps
            .map { L10n.databaseAppName($0, l10n.resolved) }
            .joined(separator: appSeparator)
        let canReview = !isBusy && !store.isOptimizePreviewStaleAfterFailure && readyCount > 0

        let headline: String = {
            if !result.isDryRun {
                return result.hasFailedTasks
                    ? l10n.tr("维护已完成（存在部分异常）", "Care Completed With Errors")
                    : l10n.tr("系统安全维护已完成", "Safe System Care Applied")
            }
            return l10n.tr(
                "\(readyCount) 项安全优化可执行 · \(healthyCount) 项子系统健康",
                "\(readyCount) safe optimizations ready · \(healthyCount) healthy"
            )
        }()

        let detail: String = {
            if !result.isDryRun { return result.summaryDetail }
            if readyBytes > 0 && deferredBytes > 0 {
                return l10n.tr(
                    "预计立即释放 \(ByteFormatting.format(readyBytes))（关闭 \(appNames) 后可再释放 \(ByteFormatting.format(deferredBytes))）",
                    "Est. \(ByteFormatting.format(readyBytes)) ready now (+\(ByteFormatting.format(deferredBytes)) after closing \(appNames))"
                )
            }
            if readyBytes > 0 {
                return l10n.tr("预计释放 \(ByteFormatting.format(readyBytes)) 碎片缓存，不触碰任何个人文档。", "Est. \(ByteFormatting.format(readyBytes)) reclaimable with zero user-document risk.")
            }
            if deferredBytes > 0 {
                return l10n.tr("当前就绪项主要刷新系统缓存（关闭 \(appNames) 后可紧缩约 \(ByteFormatting.format(deferredBytes)) 数据库）。", "Ready tasks refresh caches (+\(ByteFormatting.format(deferredBytes)) deferred until \(appNames) close).")
            }
            return l10n.tr("将刷新系统缓存与注册表状态，全程只读预检后再确认执行。", "Cache, DNS, and registry refresh ready with zero document risk.")
        }()

        return PrismCard(padding: 18, cornerRadius: MeridianMetrics.heroCardRadius, shadow: .elevatedCard) {
            HStack(alignment: .center, spacing: 14) {
                PrismGlyphBadge("wrench.and.screwdriver.fill", tone: .connection, size: 42, iconSize: 19)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(headline)
                            .font(.system(size: 15, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(theme.inkPrimary)
                            .contentTransition(.numericText())
                            .animation(WorkbenchMotion.dataMeter(reduceMotion: motionDisabled), value: readyCount)
                            .animation(WorkbenchMotion.dataMeter(reduceMotion: motionDisabled), value: healthyCount)

                        if result.isDryRun && blockedCount > 0 {
                            SemanticStatusPill(
                                l10n.tr("\(blockedCount) 项已延后", "\(blockedCount) Deferred"),
                                systemImage: "clock.badge.exclamationmark",
                                tone: .caution
                            )
                            .transition(.opacity)
                        }
                    }
                    .frame(height: 22, alignment: .leading)

                    Text(detail)
                        .workbenchCaption(tint: theme.inkSecondary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 30, alignment: .topLeading)
                        .animation(WorkbenchMotion.dataMeter(reduceMotion: motionDisabled), value: readyBytes)
                        .animation(WorkbenchMotion.dataMeter(reduceMotion: motionDisabled), value: deferredBytes)
                }

                Spacer(minLength: 10)

                HStack(spacing: 8) {
                    Button { store.scanOptimizeDryRun() } label: {
                        Label(l10n.tr("重新诊断", "Diagnose Again"), systemImage: "arrow.clockwise")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(
                        PrismSecondaryButtonStyle(
                            cornerRadius: MeridianMetrics.controlRadius,
                            horizontalPadding: 12,
                            height: 34,
                            surface: .block
                        )
                    )

                    Button { store.requestMaintenanceConfirmation() } label: {
                        Label(
                            readyCount > 0
                                ? l10n.tr("执行安全维护 (\(readyCount))", "Run Safe Care (\(readyCount))")
                                : l10n.tr("执行安全维护", "Run Safe Care"),
                            systemImage: "checkmark.shield.fill"
                        )
                        .font(.system(size: 12.2, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(readyCount)))
                        .animation(WorkbenchMotion.dataMeter(reduceMotion: motionDisabled), value: readyCount)
                        .frame(minWidth: 152)
                    }
                    .buttonStyle(
                        PrismPrimaryButtonStyle(
                            tone: .safeTrash,
                            cornerRadius: MeridianMetrics.controlRadius,
                            horizontalPadding: 14,
                            height: 34
                        )
                    )
                    .disabled(!canReview)
                }
            }
        }
    }

    private func whitelistErrorBanner(_ error: WhitelistLoadError) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return HStack(spacing: 10) {
            Image(systemName: "xmark.octagon.fill").foregroundStyle(theme.dangerInk)
            VStack(alignment: .leading, spacing: 2) {
                Text(l10n.tr("维护排除名单读取失败 · 已安全拦截", "Care Exclusions Unreadable · Apply Blocked")).workbenchSection()
                Text(error.errorDescription ?? "").workbenchCaption(tint: theme.inkPrimary)
            }
            Spacer()
            Button { StoragePathActions.revealInFinder(error.filePath) } label: {
                Label(l10n.tr("定位配置文件", "Reveal Config"), systemImage: "arrow.up.forward.square")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .buttonStyle(
                PrismSecondaryButtonStyle(
                    cornerRadius: 7,
                    horizontalPadding: 10,
                    height: 28,
                    surface: .card
                )
            )
        }
        .padding(12)
        .background(theme.dangerSoft, in: shape)
        .overlay(shape.strokeBorder(theme.dangerInk.opacity(0.30), lineWidth: 1))
    }

    private func sqlitePrerequisiteBanner(plan: MaintenanceExecutionPlan) -> some View {
        let appSeparator = l10n.isChinese ? "、" : ", "
        let apps = plan.blockingDatabaseApps
            .map { L10n.databaseAppName($0, l10n.resolved) }
            .joined(separator: appSeparator)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return HStack(alignment: .center, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.warningInk)
            VStack(alignment: .leading, spacing: 2) {
                Text(l10n.tr("请先关闭 \(apps) 后再执行数据库紧缩优化", "Close \(apps) before running SQLite database optimization"))
                    .workbenchSection()
                Text(
                    l10n.tr(
                        "为防止运行中写入冲突，已自动延后数据库紧缩任务。关闭上述应用后点击「重新检测」，或将该项加入维护排除名单。",
                        "Database compaction is deferred while these apps hold SQLite locks. Quit them and re-check, or exclude SQLite compaction."
                    )
                )
                .workbenchCaption(tint: theme.inkPrimary)
                .lineLimit(2)
            }
            Spacer(minLength: 8)
            Button {
                withAnimation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled)) {
                    store.refreshRunningApplicationsStatus()
                }
            } label: {
                Label(l10n.tr("重新检测", "Re-check"), systemImage: "arrow.clockwise")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .buttonStyle(
                PrismSecondaryButtonStyle(
                    cornerRadius: 7,
                    horizontalPadding: 10,
                    height: 28,
                    surface: .card
                )
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(theme.warningSoft, in: shape)
        .overlay(shape.strokeBorder(theme.warningInk.opacity(0.32), lineWidth: 1))
    }

    private func batchExclusionScopeBanner(plan: MaintenanceExecutionPlan) -> some View {
        let excludedIDs = plan.excludedTasks.map(\.actionID)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return HStack(alignment: .center, spacing: 10) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.warningInk)
            VStack(alignment: .leading, spacing: 2) {
                Text(l10n.tr("引擎将一次性执行全部未排除的就绪维护项", "Engine applies all ready tasks not in Care Exclusions"))
                    .workbenchSection()
                Text(
                    l10n.tr(
                        "如需跳过您取消勾选的 \(excludedIDs.count) 项任务，请点击右侧保存到维护排除名单。",
                        "Save your \(excludedIDs.count) unchecked tasks to Care Exclusions before running."
                    )
                )
                .workbenchCaption(tint: theme.inkPrimary)
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(excludedIDs.count)))
            }
            Spacer(minLength: 8)
            Button {
                withAnimation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled)) {
                    store.persistMaintenanceExclusionsToWhitelist(excludedIDs)
                }
            } label: {
                Text(l10n.tr("保存到排除名单", "Save Exclusions"))
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .buttonStyle(
                PrismSecondaryButtonStyle(
                    cornerRadius: 7,
                    horizontalPadding: 10,
                    height: 28,
                    surface: .card
                )
            )

            Button {
                withAnimation(WorkbenchMotion.panelSpring(reduceMotion: motionDisabled)) {
                    store.clearMaintenanceExclusions()
                }
            } label: {
                Text(l10n.tr("恢复全选", "Include All"))
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .buttonStyle(PrismSoftPillButtonStyle(tone: .caution, horizontalPadding: 10, verticalPadding: 5))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(theme.warningSoft, in: shape)
        .overlay(shape.strokeBorder(theme.warningInk.opacity(0.32), lineWidth: 1))
    }

    private var busyStateView: some View {
        VStack(spacing: 14) {
            PrismScanningRing(size: 32, lineWidth: 2.8)
            Text(
                store.isExecutingOptimize
                    ? l10n.tr("正在执行安全系统维护…", "Applying safe system optimizations…")
                    : l10n.tr("正在执行只读系统健康诊断…", "Running read-only system care diagnosis…")
            )
            .workbenchSection()
            Text(l10n.tr("已排除项与个人文档均保持原封不动。", "Protected care exclusions and personal documents stay untouched."))
                .workbenchCaption()
            Button {
                if store.isExecutingOptimize { store.cancelOptimizeExecution() }
                else { store.cancelOptimizeScan() }
            } label: {
                Text(L10n.cancel(l10n.resolved))
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(
                PrismSecondaryButtonStyle(
                    cornerRadius: MeridianMetrics.controlRadius,
                    horizontalPadding: 14,
                    height: 30,
                    surface: .card
                )
            )
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var emptyOrErrorView: some View {
        switch store.optimizeLoadState {
        case .failed(let message):
            WorkbenchEmptyState(
                systemImage: "exclamationmark.octagon",
                title: l10n.tr("系统健康诊断失败", "Care Diagnosis Failed"),
                message: message,
                actionTitle: L10n.retry(l10n.resolved),
                action: { store.scanOptimizeDryRun() }
            )
        case .cancelled:
            WorkbenchEmptyState(
                systemImage: "stop.circle",
                title: l10n.tr("已取消系统诊断", "Care Diagnosis Cancelled"),
                message: l10n.tr("未做任何更改，可随时重新诊断。", "No system changes were made."),
                actionTitle: l10n.tr("开始系统健康诊断", "Diagnose System"),
                action: { store.scanOptimizeDryRun() }
            )
        case .empty:
            WorkbenchEmptyState(
                systemImage: "checkmark.circle",
                title: l10n.tr("所有子系统均处于健康状态", "All Subsystems Healthy"),
                message: l10n.tr("当前无需执行额外的系统养护任务。", "All checked subsystems are currently healthy."),
                actionTitle: l10n.tr("重新诊断", "Diagnose Again"),
                action: { store.scanOptimizeDryRun() }
            )
        default:
            WorkbenchEmptyState(
                systemImage: "wrench.and.screwdriver",
                title: l10n.tr("系统健康诊断与日常维护", "System Care & Diagnosis"),
                message: l10n.tr("只读检查访达缩略图、DNS 缓存、LaunchServices 注册表、Spotlight 索引与系统数据库紧缩机会。", "Inspect QuickLook caches, DNS, LaunchServices, Spotlight, and SQLite compaction opportunities before applying changes."),
                actionTitle: l10n.tr("开始只读健康诊断", "Run Care Diagnosis"),
                action: { store.scanOptimizeDryRun() }
            )
        }
    }
}
