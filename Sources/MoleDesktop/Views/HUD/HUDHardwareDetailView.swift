import SwiftUI
import AppKit
import MoleDesktopCore

/// 352pt Hardware Detail View handling `.cpuAndProcesses`, `.memory`, `.network`, and `.diskIO`.
/// Features a pinned 4-tab sliding switcher, interactive 90-point real-time single/dual-series chart
/// with hover scrubbing (zero layout jump), per-domain metric cards, and Top 8 live processes
/// with protected-process lock tooltips and safe SIGTERM / confirmed SIGKILL termination.
struct HUDHardwareDetailView: View {
    let state: AppState
    let page: HUDDetailPage

    init(state: AppState, page: HUDDetailPage) {
        self.state = state
        self.page = page
    }

    private enum HardwareTab: String, CaseIterable, Identifiable {
        case cpuAndProcesses
        case memory
        case network
        case diskIO

        var id: String { rawValue }

        var detailPage: HUDDetailPage {
            switch self {
            case .cpuAndProcesses: return .cpuAndProcesses
            case .memory: return .memory
            case .network: return .network
            case .diskIO: return .diskIO
            }
        }

        func shortLabel(_ lang: ResolvedLanguage) -> String {
            switch self {
            case .cpuAndProcesses: return "CPU"
            case .memory: return lang == .zhHans ? "内存" : "RAM"
            case .network: return lang == .zhHans ? "网络" : "Net"
            case .diskIO: return lang == .zhHans ? "磁盘" : "Disk"
            }
        }

        static func from(_ page: HUDDetailPage) -> HardwareTab {
            switch page {
            case .cpuAndProcesses: return .cpuAndProcesses
            case .memory: return .memory
            case .network: return .network
            case .diskIO: return .diskIO
            default: return .cpuAndProcesses
            }
        }
    }

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Environment(\.hudDetailHeaderHostedExternally) private var headerHostedExternally

    @Namespace private var tabNamespace
    @Namespace private var sortNamespace

    @State private var hoveredChartIndex: Int? = nil
    @State private var pendingForceKillProcess: LiveProcessInfo? = nil
    @State private var terminatingPIDs: Set<Int32> = []

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var activeTab: HardwareTab { HardwareTab.from(page) }
    private var snap: SystemStatusSnapshot { state.telemetry.snapshot }
    private var history: HUDTelemetryHistory { state.hudTelemetry.history }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !headerHostedExternally {
                detailHeaderBar
            }
            tabSwitcherStrip

            switch activeTab {
            case .cpuAndProcesses:
                cpuAndProcessesContent
            case .memory:
                memoryContent
            case .network:
                networkContent
            case .diskIO:
                diskIOContent
            }
        }
        .onChange(of: page) { _, _ in
            hoveredChartIndex = nil
            pendingForceKillProcess = nil
        }
    }

    // MARK: - Unified Top Header & 4-Tab Switcher

    private var detailHeaderBar: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
                    state.hudTelemetry.selectDetailPage(nil)
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(PrismIconButtonStyle(size: 26, cornerRadius: 7))
            .help(l10n.tr("关闭详情", "Close Details"))

            Text(activeTab.detailPage.title(l10n.resolved))
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(theme.inkPrimary)
                .lineLimit(1)

            Spacer(minLength: 4)

            HStack(spacing: 5) {
                PrismPulseIndicator(
                    color: theme.primaryFill,
                    size: 5.5,
                    isActive: !suppressMotion
                )
                Text(l10n.tr("实时", "Live"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.inkTertiary)
            }
        }
        .frame(height: 26)
    }

    private var tabSwitcherStrip: some View {
        let trackShape = Capsule(style: .continuous)
        return HStack(spacing: 2) {
            ForEach(HardwareTab.allCases) { tab in
                let isSelected = activeTab == tab
                let pill = Capsule(style: .continuous)
                let label = tab.shortLabel(l10n.resolved)

                Button {
                    withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
                        state.hudTelemetry.selectDetailPage(tab.detailPage)
                    }
                } label: {
                    Text(label)
                        .font(.system(size: 10.6, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? theme.inkPrimary : glass.bareGlassSecondaryInk)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4.5)
                        .background {
                            if isSelected {
                                pill
                                    .fill(glass.elevatedChipFill)
                                    .overlay(pill.strokeBorder(glass.wellStroke, lineWidth: 0.5))
                                    .matchedGeometryEffect(id: "hudHardwareTabPill", in: tabNamespace)
                            }
                        }
                        .contentShape(pill)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2.5)
        .background(glass.recessedTrackFill, in: trackShape)
        .animation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion), value: activeTab)
    }

    // MARK: - 1. CPU & Processes Page

    private var cpuAndProcessesContent: some View {
        let series = normalizedSeries(history.cpu.values, fallback: snap.cpu.usage)
        let timestamps = history.timestamps.values
        let displayUsage = scrubbedValue(in: series) ?? snap.cpu.usage

        return VStack(alignment: .leading, spacing: 10) {
            // 90-Point Interactive CPU Chart Card
            PrismCard(padding: 12, cornerRadius: MeridianMetrics.cardRadius) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l10n.tr("CPU 总占用率", "CPU Utilization"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(theme.inkSecondary)
                            chartSubtitleView(
                                timestamps: timestamps,
                                defaultText: snap.hardware.cpuModel.isEmpty
                                    ? cpuCoreSummary(snap.cpu)
                                    : L10n.cpuModel(snap.hardware.cpuModel, l10n.resolved)
                            )
                        }
                        Spacer(minLength: 4)
                        Text(String(format: "%.1f%%", displayUsage))
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(hoveredChartIndex != nil ? theme.primaryInk : severityColor(displayUsage, warn: 72, crit: 88))
                            .frame(minWidth: 66, alignment: .trailing)
                    }

                    HUDInteractiveTrendChart(
                        primaryValues: series,
                        secondaryValues: nil,
                        primaryColor: theme.primaryFill,
                        secondaryColor: theme.series2,
                        fixedUpperBound: 100.0,
                        scaleFormatter: { String(format: "%.0f%%", $0) },
                        hoveredIndex: $hoveredChartIndex,
                        suppressMotion: suppressMotion,
                        height: 82
                    )
                }
            }

            // CPU Metrics Grid (Load 1/5/15m, P/E Cores, Valid GPU if available)
            PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        metricWell(
                            title: l10n.tr("1 分钟负载", "Load 1m"),
                            value: String(format: "%.2f", snap.cpu.load1)
                        )
                        metricWell(
                            title: l10n.tr("5 分钟负载", "Load 5m"),
                            value: String(format: "%.2f", snap.cpu.load5)
                        )
                        metricWell(
                            title: l10n.tr("15 分钟负载", "Load 15m"),
                            value: String(format: "%.2f", snap.cpu.load15)
                        )
                    }

                    HStack(spacing: 6) {
                        metricWell(
                            title: l10n.tr("核心架构", "Core Topology"),
                            value: cpuCoreSummary(snap.cpu)
                        )
                        if let gpuUsage = snap.primaryValidGPUUsage {
                            metricWell(
                                title: "GPU",
                                value: String(format: "%.1f%%", gpuUsage),
                                valueTint: theme.primaryInk
                            )
                        } else if let peakTemp = state.thermalFan.snapshot.peakCPUTempC ?? snap.thermal?.cpuTemp {
                            metricWell(
                                title: l10n.tr("CPU 峰值温度", "Peak CPU Temp"),
                                value: state.hudPreferences.temperatureUnit.format(peakTemp, decimals: 1),
                                valueTint: peakTemp >= 85 ? theme.dangerInk : (peakTemp >= 72 ? theme.warningInk : theme.inkPrimary)
                            )
                        } else {
                            metricWell(
                                title: l10n.tr("活跃进程数", "Processes"),
                                value: "\(max(snap.procs, state.hudTelemetry.topProcesses.count))"
                            )
                        }
                    }
                }
            }

            // Top 8 Live Processes Card
            topProcessesCard
        }
    }

    private var topProcessesCard: some View {
        let processes = Array(state.hudTelemetry.topProcesses.prefix(8))

        return PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(l10n.tr("Top 8 进程", "Top 8 Processes"))
                        .font(.system(size: 11.8, weight: .bold))
                        .foregroundStyle(theme.inkPrimary)

                    Spacer(minLength: 4)

                    // Sort Segmented Toggle (By CPU / By Memory)
                    HStack(spacing: 2) {
                        ForEach(ProcessSortKey.allCases) { key in
                            let selected = state.hudTelemetry.processSortKey == key
                            let pill = Capsule(style: .continuous)
                            Button {
                                withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
                                    state.hudTelemetry.processSortKey = key
                                }
                            } label: {
                                Text(key == .cpu ? l10n.tr("按 CPU", "CPU") : l10n.tr("按内存", "RAM"))
                                    .font(.system(size: 9.8, weight: selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? theme.inkPrimary : glass.bareGlassSecondaryInk)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background {
                                        if selected {
                                            pill
                                                .fill(glass.elevatedChipFill)
                                                .overlay(pill.strokeBorder(glass.wellStroke, lineWidth: 0.5))
                                                .matchedGeometryEffect(id: "hudProcSortPill", in: sortNamespace)
                                        }
                                    }
                                    .contentShape(pill)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .background(glass.recessedTrackFill, in: Capsule(style: .continuous))
                }

                // Force-Kill (SIGKILL) Explicit Confirmation Card (In-pane so MenuBarExtra never dismisses)
                if let target = pendingForceKillProcess {
                    forceKillConfirmationCard(for: target)
                        .transition(suppressMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
                }

                // Last Process Action Feedback Banner
                if let feedback = state.hudTelemetry.lastProcessFeedback {
                    HStack(spacing: 6) {
                        Image(systemName: feedback.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(feedback.isError ? theme.dangerInk : theme.successInk)
                        Text(feedback.message)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(feedback.isError ? theme.dangerInk : theme.inkPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Button {
                            state.hudTelemetry.lastProcessFeedback = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(theme.inkTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        feedback.isError ? theme.dangerSoft : theme.successSoft,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                }

                if processes.isEmpty {
                    Text(l10n.tr("正在采集实时进程列表…", "Sampling live processes…"))
                        .workbenchCaption()
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 12)
                } else {
                    VStack(spacing: 3) {
                        ForEach(Array(processes.enumerated()), id: \.element.id) { idx, proc in
                            processRow(proc, zebra: idx.isMultiple(of: 2))
                        }
                    }
                }
            }
        }
    }

    private func processRow(_ proc: LiveProcessInfo, zebra: Bool) -> some View {
        let isBusy = terminatingPIDs.contains(proc.pid)

        return HStack(spacing: 6) {
            HUDProcessIconView(iconPath: proc.iconPath, processName: proc.name, size: 18)

            VStack(alignment: .leading, spacing: 1) {
                Text(proc.name)
                    .font(.system(size: 11.2, weight: .medium))
                    .foregroundStyle(theme.inkPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text("PID \(proc.pid)")
                    .font(.system(size: 9, weight: .regular, design: .monospaced))
                    .foregroundStyle(theme.inkTertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Text(String(format: "%.1f%%", proc.cpuPercent))
                .font(.system(size: 10.8, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(proc.cpuPercent >= 60 ? theme.warningInk : theme.inkPrimary)
                .frame(width: 44, alignment: .trailing)

            Text(ByteFormatting.formatCompactGB(proc.memoryBytes))
                .font(.system(size: 10.2, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(theme.inkSecondary)
                .frame(width: 52, alignment: .trailing)

            // Stable trailing action slot (44pt fixed width to eliminate layout shifts)
            HStack(spacing: 3) {
                if !proc.isUserTerminable {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.inkTertiary.opacity(0.75))
                        .frame(width: 44, height: 22, alignment: .center)
                        .help(proc.protectionReason ?? l10n.tr("受保护系统进程，禁止退出", "Protected macOS system process"))
                } else if isBusy {
                    PrismScanningRing(size: 13, lineWidth: 1.6)
                        .frame(width: 44, height: 22, alignment: .center)
                } else {
                    // Gentle Quit (SIGTERM)
                    Button {
                        performTerminate(pid: proc.pid, force: false)
                    } label: {
                        Image(systemName: "xmark.circle")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.inkSecondary)
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(l10n.tr("温和退出（SIGTERM）", "Quit Process (SIGTERM)"))

                    // Force Quit (SIGKILL) — triggers explicit two-step confirmation
                    Button {
                        withAnimation(WorkbenchMotion.panelSpring(reduceMotion: suppressMotion)) {
                            pendingForceKillProcess = proc
                        }
                    } label: {
                        Image(systemName: "bolt.slash.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(theme.dangerInk.opacity(0.85))
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(l10n.tr("强制退出（SIGKILL，需二次确认）", "Force Quit (SIGKILL, confirms first)"))
                }
            }
            .frame(width: 44, alignment: .trailing)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .prismHoverRow(
            isSelected: pendingForceKillProcess?.pid == proc.pid,
            cornerRadius: 7,
            baseFill: zebra ? (hudUsesLiquidGlass ? glass.wellFill : theme.block.opacity(0.65)) : .clear
        )
    }

    private func forceKillConfirmationCard(for proc: LiveProcessInfo) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.octagon.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.dangerInk)
                Text(
                    l10n.tr(
                        "确认强制退出「\(proc.name)」？",
                        "Force quit \"\(proc.name)\"?"
                    )
                )
                .font(.system(size: 11.2, weight: .bold))
                .foregroundStyle(theme.inkPrimary)
                .lineLimit(1)
            }

            Text(
                l10n.tr(
                    "将向 PID \(proc.pid) 发送 SIGKILL 立即终止进程，未保存的数据将会丢失。建议先尝试温和退出（SIGTERM）。",
                    "Sends SIGKILL to PID \(proc.pid) immediately. Any unsaved work in this process will be lost."
                )
            )
            .font(.system(size: 10.2, weight: .regular))
            .foregroundStyle(theme.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 6) {
                Button {
                    withAnimation(WorkbenchMotion.panelSpring(reduceMotion: suppressMotion)) {
                        pendingForceKillProcess = nil
                    }
                } label: {
                    Text(L10n.cancel(l10n.resolved))
                        .font(.system(size: 10.8, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 7, horizontalPadding: 8, height: 25, surface: .card))

                Button {
                    let targetPID = proc.pid
                    withAnimation(WorkbenchMotion.panelSpring(reduceMotion: suppressMotion)) {
                        pendingForceKillProcess = nil
                    }
                    performTerminate(pid: targetPID, force: true)
                } label: {
                    Text(l10n.tr("强制退出 (SIGKILL)", "Force Quit (SIGKILL)"))
                        .font(.system(size: 10.8, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrismPrimaryButtonStyle(tone: .destructiveUninstall, cornerRadius: 7, horizontalPadding: 8, height: 25))
            }
        }
        .padding(9)
        .background(theme.dangerSoft, in: shape)
        .overlay(shape.strokeBorder(theme.dangerFill.opacity(0.42), lineWidth: 1))
    }

    private func performTerminate(pid: Int32, force: Bool) {
        terminatingPIDs.insert(pid)
        Task { @MainActor in
            _ = await state.hudTelemetry.terminateProcess(pid: pid, force: force)
            terminatingPIDs.remove(pid)
        }
    }

    // MARK: - 2. Memory Page

    private var memoryContent: some View {
        let series = normalizedSeries(history.memory.values, fallback: snap.memory.usedPercent)
        let timestamps = history.timestamps.values
        let displayPct = scrubbedValue(in: series) ?? snap.memory.usedPercent
        let pressureMeta = memoryPressureDescriptor(snap.memory.pressure)

        let cachedBytes = max(0, snap.memory.cached ?? 0)
        let activeUsedBytes = max(0, snap.memory.used - min(snap.memory.used, cachedBytes))
        let topByMem = state.hudTelemetry.topProcesses
            .sorted { $0.memoryBytes > $1.memoryBytes }
            .prefix(5)

        return VStack(alignment: .leading, spacing: 10) {
            // 90-Point Memory Chart
            PrismCard(padding: 12, cornerRadius: MeridianMetrics.cardRadius) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(l10n.tr("内存使用率", "Memory Usage"))
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(theme.inkSecondary)
                                HUDQuietStatusLabel(
                                    text: pressureMeta.label,
                                    dotColor: pressureMeta.tone == .danger ? theme.dangerFill : (pressureMeta.tone == .caution ? theme.warningFill : theme.successFill.opacity(0.75)),
                                    textColor: pressureMeta.tone == .danger ? theme.dangerInk : (pressureMeta.tone == .caution ? theme.warningInk : glass.bareGlassSecondaryInk),
                                    fontSize: 9.8
                                )
                            }
                            chartSubtitleView(
                                timestamps: timestamps,
                                defaultText: "\(ByteFormatting.format(snap.memory.used)) / \(ByteFormatting.format(snap.memory.total))"
                            )
                        }
                        Spacer(minLength: 4)
                        Text(String(format: "%.1f%%", displayPct))
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(hoveredChartIndex != nil ? theme.primaryInk : severityColor(displayPct, warn: 78, crit: 90))
                            .frame(minWidth: 66, alignment: .trailing)
                    }

                    HUDInteractiveTrendChart(
                        primaryValues: series,
                        secondaryValues: nil,
                        primaryColor: theme.series2,
                        secondaryColor: theme.primaryFill,
                        fixedUpperBound: 100.0,
                        scaleFormatter: { String(format: "%.0f%%", $0) },
                        hoveredIndex: $hoveredChartIndex,
                        suppressMotion: suppressMotion,
                        height: 82
                    )
                }
            }

            // Breakdown Bar + 2x2 Grid
            PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
                VStack(alignment: .leading, spacing: 9) {
                    SegmentedCapacityBar(
                        totalBytes: max(1, snap.memory.total),
                        segments: [
                            CapacitySegment(id: "used", label: l10n.tr("已用", "Used"), bytes: activeUsedBytes, tint: theme.series2),
                            CapacitySegment(id: "cached", label: l10n.tr("缓存", "Cached"), bytes: cachedBytes, tint: theme.primaryFill.opacity(0.65))
                        ],
                        height: 7
                    )

                    HStack(spacing: 6) {
                        metricWell(title: l10n.tr("已使用", "Used"), value: ByteFormatting.format(snap.memory.used))
                        metricWell(title: l10n.tr("可用内存", "Available"), value: ByteFormatting.format(snap.memory.available), valueTint: theme.successInk)
                    }

                    HStack(spacing: 6) {
                        metricWell(
                            title: l10n.tr("文件缓存", "Cached"),
                            value: snap.memory.cached.map(ByteFormatting.format) ?? "—"
                        )
                        metricWell(
                            title: l10n.tr("交换空间 (Swap)", "Swap"),
                            value: swapSummaryText(snap.memory),
                            valueTint: (snap.memory.swapUsed ?? 0) > 2_000_000_000 ? theme.warningInk : theme.inkPrimary
                        )
                    }
                }
            }

            // Top Memory Processes Quick Peek
            PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(l10n.tr("内存占用排行", "Top Memory Consumers"))
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(theme.inkPrimary)
                        Spacer()
                        Button {
                            state.hudTelemetry.processSortKey = .memory
                            withAnimation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion)) {
                                state.hudTelemetry.selectDetailPage(.cpuAndProcesses)
                            }
                        } label: {
                            Text(l10n.tr("管理进程 →", "Manage →"))
                                .font(.system(size: 10.2, weight: .semibold))
                        }
                        .buttonStyle(PrismSoftPillButtonStyle(tone: .primary, horizontalPadding: 7, verticalPadding: 2.5))
                    }

                    if topByMem.isEmpty {
                        Text(l10n.tr("正在采集进程内存快照…", "Sampling memory consumers…"))
                            .workbenchCaption()
                            .padding(.vertical, 6)
                    } else {
                        VStack(spacing: 3) {
                            ForEach(Array(topByMem.enumerated()), id: \.element.id) { idx, proc in
                                HStack(spacing: 7) {
                                    HUDProcessIconView(iconPath: proc.iconPath, processName: proc.name, size: 17)
                                    Text(proc.name)
                                        .font(.system(size: 11.2, weight: .medium))
                                        .foregroundStyle(theme.inkPrimary)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(ByteFormatting.format(proc.memoryBytes))
                                        .font(.system(size: 10.8, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(theme.inkPrimary)
                                        .frame(width: 68, alignment: .trailing)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .background(
                                    idx.isMultiple(of: 2) ? (hudUsesLiquidGlass ? glass.wellFill : theme.block.opacity(0.65)) : .clear,
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 3. Network Page

    private var networkContent: some View {
        let net = state.hudTelemetry.networkTraffic
        let rxSeriesMBs = normalizedSeries(history.networkRxBps.values.map { $0 / 1_048_576.0 }, fallback: net?.rxMBs ?? 0)
        let txSeriesMBs = normalizedSeries(history.networkTxBps.values.map { $0 / 1_048_576.0 }, fallback: net?.txMBs ?? 0)
        let timestamps = history.timestamps.values

        let liveRx = scrubbedValue(in: rxSeriesMBs) ?? (net?.rxMBs ?? snap.totalRxMBsIfAvailable ?? 0)
        let liveTx = scrubbedValue(in: txSeriesMBs) ?? (net?.txMBs ?? snap.totalTxMBsIfAvailable ?? 0)

        return VStack(alignment: .leading, spacing: 10) {
            // 90-Point Dual-Line Network Chart
            PrismCard(padding: 12, cornerRadius: MeridianMetrics.cardRadius) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l10n.tr("实时上下行速率", "Live Network Throughput"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(theme.inkSecondary)
                            chartSubtitleView(
                                timestamps: timestamps,
                                defaultText: net?.primaryInterfaceName.map { iface in
                                    if let ip = net?.primaryIPAddress {
                                        return "\(iface) · \(ip)"
                                    }
                                    return iface
                                } ?? l10n.tr("活跃网络接口", "Active Network Interface")
                            )
                        }
                        Spacer(minLength: 4)
                    }

                    HStack(spacing: 8) {
                        legendRatePill(
                            prefix: "↓ " + l10n.tr("下载", "Down"),
                            value: ByteFormatting.formatRateMBs(liveRx),
                            dotColor: theme.primaryFill
                        )
                        legendRatePill(
                            prefix: "↑ " + l10n.tr("上传", "Up"),
                            value: ByteFormatting.formatRateMBs(liveTx),
                            dotColor: theme.series2
                        )
                    }

                    HUDInteractiveTrendChart(
                        primaryValues: rxSeriesMBs,
                        secondaryValues: txSeriesMBs,
                        primaryColor: theme.primaryFill,
                        secondaryColor: theme.series2,
                        fixedUpperBound: nil,
                        scaleFormatter: { ByteFormatting.formatRateMBs($0) },
                        hoveredIndex: $hoveredChartIndex,
                        suppressMotion: suppressMotion,
                        height: 86
                    )
                }
            }

            // Session Totals + Reset
            PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(l10n.tr("本次会话累计流量", "Session Cumulative Totals"))
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(theme.inkPrimary)
                        Spacer()
                        Button {
                            state.hudTelemetry.resetNetworkSessionTotals()
                        } label: {
                            Label(l10n.tr("清零统计", "Reset"), systemImage: "arrow.counterclockwise")
                                .font(.system(size: 10.2, weight: .semibold))
                        }
                        .buttonStyle(PrismSecondaryButtonStyle(cornerRadius: 7, horizontalPadding: 8, height: 24, surface: .block))
                    }

                    HStack(spacing: 6) {
                        metricWell(
                            title: l10n.tr("累计下载 ↓", "Total Downloaded ↓"),
                            value: ByteFormatting.format(Int64(clamping: net?.sessionRxBytes ?? 0)),
                            valueTint: theme.primaryInk
                        )
                        metricWell(
                            title: l10n.tr("累计上传 ↑", "Total Uploaded ↑"),
                            value: ByteFormatting.format(Int64(clamping: net?.sessionTxBytes ?? 0)),
                            valueTint: theme.series2
                        )
                    }
                }
            }

            // Active Interface & Local IP Card
            PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(l10n.tr("活跃接口与内网地址", "Interfaces & Local IP"))
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(theme.inkPrimary)

                    let interfaces = net?.interfaces ?? snap.network ?? []
                    if interfaces.isEmpty {
                        Text(l10n.tr("暂无活跃物理网络接口", "No active physical network interfaces detected."))
                            .workbenchCaption()
                    } else {
                        VStack(spacing: 4) {
                            ForEach(interfaces) { iface in
                                HStack(spacing: 7) {
                                    Text(iface.name)
                                        .font(.system(size: 10.8, weight: .bold, design: .monospaced))
                                        .foregroundStyle(iface.name == net?.primaryInterfaceName ? theme.primaryInk : theme.inkPrimary)
                                        .frame(width: 44, alignment: .leading)

                                    Text(iface.ip.isEmpty ? l10n.tr("未分配 IP", "No IPv4") : iface.ip)
                                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(theme.inkSecondary)
                                        .lineLimit(1)

                                    Spacer(minLength: 4)

                                    Text("↓\(ByteFormatting.formatRateMBs(iface.rxRateMBs))")
                                        .font(.system(size: 9.8, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(theme.inkTertiary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(glass.wellFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 4. Disk I/O Page

    private var diskIOContent: some View {
        let io = state.hudTelemetry.diskIO
        let readSeriesMBs = normalizedSeries(history.diskReadBps.values.map { $0 / 1_048_576.0 }, fallback: io?.readMBs ?? snap.diskIO?.readRate ?? 0)
        let writeSeriesMBs = normalizedSeries(history.diskWriteBps.values.map { $0 / 1_048_576.0 }, fallback: io?.writeMBs ?? snap.diskIO?.writeRate ?? 0)
        let timestamps = history.timestamps.values

        let liveRead = scrubbedValue(in: readSeriesMBs) ?? (io?.readMBs ?? snap.diskIO?.readRate ?? 0)
        let liveWrite = scrubbedValue(in: writeSeriesMBs) ?? (io?.writeMBs ?? snap.diskIO?.writeRate ?? 0)

        return VStack(alignment: .leading, spacing: 10) {
            // 90-Point Dual-Line Disk I/O Chart
            PrismCard(padding: 12, cornerRadius: MeridianMetrics.cardRadius) {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.tr("磁盘实时读写吞吐", "Live Disk Read / Write"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.inkSecondary)
                        chartSubtitleView(
                            timestamps: timestamps,
                            defaultText: l10n.tr("IOBlockStorageDriver 原生块设备遥测", "Native IOBlockStorageDriver Telemetry")
                        )
                    }

                    HStack(spacing: 8) {
                        legendRatePill(
                            prefix: l10n.tr("读取", "Read"),
                            value: ByteFormatting.formatRateMBs(liveRead),
                            dotColor: theme.primaryFill
                        )
                        legendRatePill(
                            prefix: l10n.tr("写入", "Write"),
                            value: ByteFormatting.formatRateMBs(liveWrite),
                            dotColor: theme.warningFill
                        )
                    }

                    HUDInteractiveTrendChart(
                        primaryValues: readSeriesMBs,
                        secondaryValues: writeSeriesMBs,
                        primaryColor: theme.primaryFill,
                        secondaryColor: theme.warningFill,
                        fixedUpperBound: nil,
                        scaleFormatter: { ByteFormatting.formatRateMBs($0) },
                        hoveredIndex: $hoveredChartIndex,
                        suppressMotion: suppressMotion,
                        height: 86
                    )
                }
            }

            // Cumulative I/O Card
            if let io {
                PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
                    HStack(spacing: 6) {
                        metricWell(
                            title: l10n.tr("开机累计读取", "Boot Cumulative Read"),
                            value: ByteFormatting.format(Int64(clamping: io.cumulativeReadBytes)),
                            valueTint: theme.primaryInk
                        )
                        metricWell(
                            title: l10n.tr("开机累计写入", "Boot Cumulative Write"),
                            value: ByteFormatting.format(Int64(clamping: io.cumulativeWriteBytes)),
                            valueTint: theme.warningInk
                        )
                    }
                }
            }

            // Mounted Volumes Capacity Card
            PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(l10n.tr("磁盘卷容量", "Storage Volumes"))
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(theme.inkPrimary)

                    if snap.disks.isEmpty {
                        Text(l10n.tr("暂无磁盘卷信息", "No storage volumes reported."))
                            .workbenchCaption()
                    } else {
                        VStack(spacing: 7) {
                            ForEach(snap.disks) { disk in
                                volumeRow(disk)
                            }
                        }
                    }
                }
            }
        }
    }

    private func volumeRow(_ disk: DiskMetric) -> some View {
        let barTint = disk.usedPercent >= 90 ? theme.dangerFill : (disk.usedPercent >= 80 ? theme.warningFill : theme.primaryFill)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: disk.external ? "externaldrive.fill" : "internaldrive.fill")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(disk.external ? theme.series2 : theme.primaryInk)
                Text(disk.displayName)
                    .font(.system(size: 11.2, weight: .semibold))
                    .foregroundStyle(theme.inkPrimary)
                    .lineLimit(1)
                if disk.external {
                    Text(l10n.tr("外置", "Ext"))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(theme.inkSecondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(theme.inset, in: Capsule(style: .continuous))
                }
                Spacer(minLength: 4)
                Text(String(format: "%.0f%%", disk.usedPercent))
                    .font(.system(size: 10.8, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(disk.usedPercent >= 88 ? theme.warningInk : theme.inkPrimary)
            }

            SegmentedCapacityBar(
                totalBytes: max(1, disk.total),
                segments: [CapacitySegment(id: disk.id, label: disk.displayName, bytes: disk.used, tint: barTint)],
                height: 6
            )

            HStack(spacing: 6) {
                Text(
                    l10n.tr(
                        "已用 \(ByteFormatting.format(disk.used)) / \(ByteFormatting.format(disk.total))",
                        "Used \(ByteFormatting.format(disk.used)) / \(ByteFormatting.format(disk.total))"
                    )
                )
                .font(.system(size: 9.8, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(theme.inkTertiary)
                Spacer(minLength: 4)
                Text(
                    l10n.tr(
                        "可用 \(ByteFormatting.format(disk.free))",
                        "\(ByteFormatting.format(disk.free)) free"
                    )
                )
                .font(.system(size: 9.8, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(theme.inkSecondary)
            }
        }
        .padding(8)
        .background(glass.wellFill, in: RoundedRectangle(cornerRadius: MeridianMetrics.blockRadius, style: .continuous))
    }

    // MARK: - Shared Detail Helpers

    private func metricWell(title: String, value: String, valueTint: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 9.8, weight: .medium))
                .foregroundStyle(theme.inkTertiary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 12.2, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(valueTint ?? theme.inkPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(glass.wellFill, in: RoundedRectangle(cornerRadius: MeridianMetrics.blockRadius, style: .continuous))
    }

    private func legendRatePill(prefix: String, value: String, dotColor: Color) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(dotColor)
                .frame(width: 6, height: 6)
            Text(prefix)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(theme.inkSecondary)
            Spacer(minLength: 2)
            Text(value)
                .font(.system(size: 11.2, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(theme.inkPrimary)
                .lineLimit(1)
                .frame(minWidth: 58, alignment: .trailing)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .background(glass.wellFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func chartSubtitleView(timestamps: [Date], defaultText: String) -> some View {
        Group {
            if let idx = hoveredChartIndex {
                let timeLabel: String = {
                    if timestamps.indices.contains(idx) {
                        return Self.scrubTimeFormatter.string(from: timestamps[idx])
                    }
                    return "#\(idx + 1)"
                }()
                Text(l10n.tr("历史回看 · \(timeLabel)", "History · \(timeLabel)"))
                    .foregroundStyle(theme.primaryInk)
            } else {
                Text(defaultText)
                    .foregroundStyle(theme.inkTertiary)
            }
        }
        .font(.system(size: 10, weight: .medium))
        .monospacedDigit()
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(height: 14, alignment: .leading)
    }

    private func scrubbedValue(in values: [Double]) -> Double? {
        guard let idx = hoveredChartIndex, values.indices.contains(idx) else { return nil }
        return values[idx]
    }

    private func normalizedSeries(_ raw: [Double], fallback: Double) -> [Double] {
        if raw.count >= 2 { return raw }
        let v = raw.first ?? fallback
        return [v, v]
    }

    private func severityColor(_ pct: Double, warn: Double, crit: Double) -> Color {
        if pct >= crit { return theme.dangerInk }
        if pct >= warn { return theme.warningInk }
        return theme.inkPrimary
    }

    private func cpuCoreSummary(_ cpu: CPUMetrics) -> String {
        if let p = cpu.pCoreCount, let e = cpu.eCoreCount, p > 0 || e > 0 {
            let total = cpu.logicalCPU > 0 ? cpu.logicalCPU : (p + e)
            return "\(total)C (\(p)P+\(e)E)"
        }
        return "\(max(1, cpu.logicalCPU > 0 ? cpu.logicalCPU : cpu.coreCount)) Cores"
    }

    private func memoryPressureDescriptor(_ raw: String) -> (label: String, symbol: String, tone: WorkbenchStatusTone) {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "critical", "red", "high":
            return (l10n.tr("高压", "Critical"), "exclamationmark.triangle.fill", .danger)
        case "warn", "warning", "yellow", "moderate":
            return (l10n.tr("偏高", "Elevated"), "gauge.with.dots.needle.67percent", .caution)
        default:
            return (l10n.tr("正常", "Normal"), "checkmark.circle.fill", .healthy)
        }
    }

    private func swapSummaryText(_ mem: MemoryMetrics) -> String {
        guard let used = mem.swapUsed else { return "—" }
        if let total = mem.swapTotal, total > 0 {
            return "\(ByteFormatting.formatCompactGB(used)) / \(ByteFormatting.formatCompactGB(total))"
        }
        return ByteFormatting.formatCompactGB(used)
    }

    private static let scrubTimeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df
    }()
}

// MARK: - Interactive 90-Point Single/Dual-Series Canvas Chart

private struct HUDInteractiveTrendChart: View {
    let primaryValues: [Double]
    let secondaryValues: [Double]?
    let primaryColor: Color
    let secondaryColor: Color
    let fixedUpperBound: Double?
    let scaleFormatter: (Double) -> String
    @Binding var hoveredIndex: Int?
    let suppressMotion: Bool
    let height: CGFloat

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass

    var body: some View {
        let glass = HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
        let count = primaryValues.count
        let maxVal: Double = {
            if let fixed = fixedUpperBound { return max(1, fixed) }
            let pMax = primaryValues.max() ?? 0
            let sMax = secondaryValues?.max() ?? 0
            return max(0.25, max(pMax, sMax) * 1.18)
        }()

        GeometryReader { proxy in
            let size = proxy.size
            let primaryPoints = mapPoints(primaryValues, maxVal: maxVal, in: size)
            let secondaryPoints = secondaryValues.map { mapPoints($0, maxVal: maxVal, in: size) }

            ZStack(alignment: .topTrailing) {
                Canvas { ctx, canvasSize in
                    guard canvasSize.width > 12, canvasSize.height > 12, primaryPoints.count >= 2 else { return }

                    // Subtle horizontal gridlines at 25%, 50%, 75%
                    for frac in [0.25, 0.5, 0.75] {
                        let y = 6 + (canvasSize.height - 12) * CGFloat(frac)
                        var grid = Path()
                        grid.move(to: CGPoint(x: 4, y: y))
                        grid.addLine(to: CGPoint(x: canvasSize.width - 4, y: y))
                        ctx.stroke(
                            grid,
                            with: .color(theme.hairline.opacity(0.65)),
                            style: StrokeStyle(lineWidth: 0.6, dash: [2, 3])
                        )
                    }

                    // Secondary series behind primary
                    if let secPts = secondaryPoints, secPts.count >= 2 {
                        drawSeries(in: ctx, points: secPts, color: secondaryColor, canvasHeight: canvasSize.height, fillAlpha: 0.14)
                    }

                    // Primary series
                    drawSeries(in: ctx, points: primaryPoints, color: primaryColor, canvasHeight: canvasSize.height, fillAlpha: 0.22)

                    // Hover crosshair and exact point dots
                    if let idx = hoveredIndex, primaryPoints.indices.contains(idx) {
                        let pt = primaryPoints[idx]
                        var cursor = Path()
                        cursor.move(to: CGPoint(x: pt.x, y: 3))
                        cursor.addLine(to: CGPoint(x: pt.x, y: canvasSize.height - 3))
                        ctx.stroke(
                            cursor,
                            with: .color(theme.inkSecondary.opacity(0.45)),
                            style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5])
                        )

                        if let secPts = secondaryPoints, secPts.indices.contains(idx) {
                            let spt = secPts[idx]
                            ctx.fill(Path(ellipseIn: CGRect(x: spt.x - 4.5, y: spt.y - 4.5, width: 9, height: 9)), with: .color(secondaryColor.opacity(0.22)))
                            ctx.fill(Path(ellipseIn: CGRect(x: spt.x - 2.6, y: spt.y - 2.6, width: 5.2, height: 5.2)), with: .color(secondaryColor))
                        }

                        ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 5.2, y: pt.y - 5.2, width: 10.4, height: 10.4)), with: .color(primaryColor.opacity(0.24)))
                        ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 3.0, y: pt.y - 3.0, width: 6.0, height: 6.0)), with: .color(primaryColor))
                    }
                }
                .animation(suppressMotion ? nil : .easeOut(duration: 0.18), value: primaryValues)

                // Top-right max scale watermark
                Text(scaleFormatter(maxVal))
                    .font(.system(size: 8.8, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.inkTertiary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(
                        hudUsesLiquidGlass ? glass.elevatedChipFill : theme.card.opacity(0.82),
                        in: Capsule(style: .continuous)
                    )
                    .padding(4)
                    .allowsHitTesting(false)

                // Breathing terminal indicator when not scrubbing
                if hoveredIndex == nil, let last = primaryPoints.last {
                    PrismPulseIndicator(
                        color: primaryColor,
                        size: 5,
                        isActive: !suppressMotion
                    )
                    .position(x: last.x, y: last.y)
                    .allowsHitTesting(false)
                }
            }
            .background(
                hudUsesLiquidGlass ? glass.wellFill : theme.block.opacity(0.55),
                in: RoundedRectangle(cornerRadius: MeridianMetrics.blockRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: MeridianMetrics.blockRadius, style: .continuous)
                    .strokeBorder(glass.wellStroke, lineWidth: 0.67)
            )
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                guard count >= 2 else { return }
                switch phase {
                case .active(let location):
                    let usableW = max(1, size.width - 8)
                    let stepX = usableW / CGFloat(count - 1)
                    let raw = Int(((location.x - 4) / max(0.001, stepX)).rounded())
                    let idx = min(count - 1, max(0, raw))
                    if hoveredIndex != idx {
                        hoveredIndex = idx
                    }
                case .ended:
                    if hoveredIndex != nil {
                        hoveredIndex = nil
                    }
                }
            }
        }
        .frame(height: height)
    }

    private func mapPoints(_ values: [Double], maxVal: Double, in size: CGSize) -> [CGPoint] {
        guard size.width > 10, size.height > 10, values.count >= 2 else { return [] }
        let padX: CGFloat = 4
        let padY: CGFloat = 6
        let usableW = max(1, size.width - padX * 2)
        let usableH = max(1, size.height - padY * 2)
        let stepX = usableW / CGFloat(values.count - 1)

        return values.enumerated().map { idx, val in
            let norm = min(1.0, max(0.0, val / max(0.0001, maxVal)))
            return CGPoint(
                x: padX + CGFloat(idx) * stepX,
                y: padY + (1.0 - CGFloat(norm)) * usableH
            )
        }
    }

    private func drawSeries(
        in ctx: GraphicsContext,
        points: [CGPoint],
        color: Color,
        canvasHeight: CGFloat,
        fillAlpha: Double
    ) {
        let segments = MonotoneSpline.segments(through: points)
        var line = Path()
        line.move(to: points[0])
        for seg in segments {
            line.addCurve(to: seg.end, control1: seg.control1, control2: seg.control2)
        }

        var area = line
        area.addLine(to: CGPoint(x: points[points.count - 1].x, y: canvasHeight))
        area.addLine(to: CGPoint(x: points[0].x, y: canvasHeight))
        area.closeSubpath()

        ctx.fill(
            area,
            with: .linearGradient(
                Gradient(colors: [color.opacity(fillAlpha), color.opacity(0.01)]),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: 0, y: canvasHeight)
            )
        )
        ctx.stroke(
            line,
            with: .color(color),
            style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round)
        )
    }
}

// MARK: - Cached Process App Icon View

private struct HUDProcessIconView: View {
    @MainActor
    private final class ProcessIconCache {
        static let shared = ProcessIconCache()
        private let cache: NSCache<NSString, NSImage> = {
            let c = NSCache<NSString, NSImage>()
            c.countLimit = 64
            c.totalCostLimit = 8 * 1024 * 1024
            return c
        }()

        func icon(for path: String) -> NSImage? {
            if let hit = cache.object(forKey: path as NSString) {
                return hit
            }
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            let img = NSWorkspace.shared.icon(forFile: path)
            img.size = NSSize(width: 32, height: 32)
            cache.setObject(img, forKey: path as NSString)
            return img
        }
    }

    let iconPath: String?
    let processName: String
    let size: CGFloat

    @Environment(\.meridianTheme) private var theme

    var body: some View {
        if let iconPath, let img = ProcessIconCache.shared.icon(for: iconPath) {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            ZStack {
                Circle()
                    .fill(theme.inset)
                    .frame(width: size, height: size)
                Image(systemName: fallbackSymbol)
                    .font(.system(size: size * 0.50, weight: .medium))
                    .foregroundStyle(theme.inkSecondary)
            }
        }
    }

    private var fallbackSymbol: String {
        let lower = processName.lowercased()
        if lower.contains("chrome") || lower.contains("safari") || lower.contains("arc") || lower.contains("firefox") {
            return "globe"
        }
        if lower.contains("xcode") || lower.contains("swift") || lower.contains("clang") || lower.contains("node") || lower.contains("python") {
            return "chevron.left.forwardslash.chevron.right"
        }
        if lower.contains("windowserver") || lower.contains("kernel") {
            return "cpu"
        }
        return "app.fill"
    }
}
