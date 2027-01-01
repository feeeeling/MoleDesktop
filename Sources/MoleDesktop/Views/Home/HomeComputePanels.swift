import SwiftUI
import MoleDesktopCore

/// Center hero card: Apple Silicon Processor & GPU telemetry with 8P+4E dual-tier equalizer.
struct HomeCPUCard: View {
    let snapshot: StatusSnapshot
    let cpuHistory: [Double]

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    @State private var hoveredCore: CoreLoadSample?
    @State private var hoveredCoreRow: Int?
    @State private var scrubbedCPUIndex: Int?
    @State private var scrubbedCPUValue: Double?

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }

    var body: some View {
        let cpu = snapshot.cpu
        let samples = buildCoreSamples(from: cpu)
        let pAvg = averageLoad(samples.filter { !$0.isEfficiency })
        let eAvg = averageLoad(samples.filter(\.isEfficiency))
        let series = normalizedSeries(cpuHistory, fallback: cpu.usage)
        let displayedUsage = scrubbedCPUValue ?? cpu.usage

        PrismCard(
            padding: 16,
            cornerRadius: MeridianMetrics.heroCardRadius,
            shadow: .elevatedCard,
            fillHeight: true
        ) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(l10n.tr("处理器与图形", "Processor & GPU"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.inkPrimary)
                    Spacer(minLength: 4)
                    Text(String(format: "%.1f%%", displayedUsage))
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(scrubbedCPUValue != nil ? theme.primaryInk : cpuUsageTint(displayedUsage))
                        .contentTransition(.numericText(value: displayedUsage))
                        .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: displayedUsage)
                        .frame(minWidth: 78, alignment: .trailing)
                }
                .frame(height: 28)

                Group {
                    if let idx = scrubbedCPUIndex {
                        Text(
                            l10n.tr(
                                "历史回看 · 第 \(idx + 1)/\(series.count) 采样点",
                                "History · Sample \(idx + 1)/\(series.count)"
                            )
                        )
                        .foregroundStyle(theme.primaryInk)
                    } else {
                        Text(
                            snapshot.hardware.cpuModel.isEmpty
                                ? cpuCoreSummary(cpu)
                                : L10n.cpuModel(snapshot.hardware.cpuModel, l10n.resolved)
                        )
                        .foregroundStyle(theme.inkTertiary)
                    }
                }
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(height: 15, alignment: .leading)
                .animation(WorkbenchMotion.hover(entering: scrubbedCPUIndex != nil, reduceMotion: suppressMotion), value: scrubbedCPUIndex != nil)

                CompactSparkline(
                    values: series,
                    tint: theme.primaryInk,
                    height: 38,
                    interactiveUnit: "%",
                    onHoverSample: { index, value in
                        withAnimation(WorkbenchMotion.hover(entering: value != nil, reduceMotion: suppressMotion)) {
                            scrubbedCPUIndex = index
                            scrubbedCPUValue = value
                        }
                    }
                )

                if !samples.isEmpty {
                    coreLoadSection(samples)
                }

                Spacer(minLength: 0)

                HairlineDivider()

                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 6) {
                        if let core = hoveredCore {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(core.isEfficiency ? theme.series2 : theme.primaryFill)
                                    .frame(width: 5.5, height: 5.5)
                                Text(singleCoreDetailLabel(core))
                                    .fontWeight(.semibold)
                                    .foregroundStyle(theme.inkPrimary)
                                    .contentTransition(.numericText(value: core.utilization))
                                    .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: core.utilization)
                            }
                            .transition(.opacity)
                        } else if let pAvg, let eAvg {
                            Text(
                                l10n.tr(
                                    String(format: "性能核 %.0f%% · 能效核 %.0f%%", pAvg, eAvg),
                                    String(format: "P-Cores %.0f%% · E-Cores %.0f%%", pAvg, eAvg)
                                )
                            )
                            .foregroundStyle(theme.inkSecondary)
                            .contentTransition(.numericText())
                            .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: "\(Int(pAvg.rounded()))-\(Int(eAvg.rounded()))")
                            .transition(.opacity)
                        } else {
                            Text(cpuCoreSummary(cpu))
                                .foregroundStyle(theme.inkSecondary)
                                .transition(.opacity)
                        }
                        Spacer(minLength: 4)
                        if let gpuUsage = snapshot.primaryValidGPUUsage {
                            Text(
                                l10n.tr(
                                    String(format: "图形 %.1f%%", gpuUsage),
                                    String(format: "GPU %.1f%%", gpuUsage)
                                )
                            )
                            .fontWeight(.semibold)
                            .foregroundStyle(theme.primaryInk)
                            .contentTransition(.numericText(value: gpuUsage))
                            .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: gpuUsage)
                            .frame(minWidth: 66, alignment: .trailing)
                        }
                    }
                    .frame(height: 16, alignment: .leading)
                    .animation(WorkbenchMotion.hover(entering: hoveredCore != nil, reduceMotion: suppressMotion), value: hoveredCore?.id)

                    Text(
                        l10n.tr(
                            String(format: "系统负载 %.2f · %.2f · %.2f", cpu.load1, cpu.load5, cpu.load15),
                            String(format: "Load Avg %.2f · %.2f · %.2f", cpu.load1, cpu.load5, cpu.load15)
                        )
                    )
                    .foregroundStyle(theme.inkTertiary)
                    .contentTransition(.numericText())
                    .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: "\(cpu.load1)-\(cpu.load5)-\(cpu.load15)")
                    .frame(height: 14, alignment: .leading)
                }
                .font(.system(size: 10.2, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private func coreLoadSection(_ samples: [CoreLoadSample]) -> some View {
        if samples.count <= 12 {
            CoreLoadGrid(
                cores: samples,
                barHeight: 32,
                onHoverCore: { handleCoreHover($0, rowID: 0) }
            )
        } else {
            let split = (samples.count + 1) / 2
            VStack(spacing: 4) {
                CoreLoadGrid(
                    cores: Array(samples.prefix(split)),
                    barHeight: 16,
                    onHoverCore: { handleCoreHover($0, rowID: 0) }
                )
                CoreLoadGrid(
                    cores: Array(samples.dropFirst(split)),
                    barHeight: 16,
                    onHoverCore: { handleCoreHover($0, rowID: 1) }
                )
            }
        }
    }

    private func handleCoreHover(_ sample: CoreLoadSample?, rowID: Int) {
        withAnimation(WorkbenchMotion.hover(entering: sample != nil, reduceMotion: suppressMotion)) {
            if let sample {
                hoveredCore = sample
                hoveredCoreRow = rowID
            } else if hoveredCoreRow == rowID {
                hoveredCore = nil
                hoveredCoreRow = nil
            }
        }
    }

    private func singleCoreDetailLabel(_ core: CoreLoadSample) -> String {
        let pct = Int(core.utilization.rounded())
        if core.id.hasPrefix("P") {
            return l10n.tr("\(core.id) 性能核 · \(pct)%", "\(core.id) P-Core · \(pct)%")
        }
        if core.id.hasPrefix("E") {
            return l10n.tr("\(core.id) 能效核 · \(pct)%", "\(core.id) E-Core · \(pct)%")
        }
        return l10n.tr("\(core.id) 核心 · \(pct)%", "\(core.id) Core · \(pct)%")
    }

    private func buildCoreSamples(from cpu: CPUMetrics) -> [CoreLoadSample] {
        guard let perCore = cpu.perCore, !perCore.isEmpty else { return [] }
        let eCount = cpu.eCoreCount ?? 0
        let pCount = cpu.pCoreCount ?? 0
        if eCount > 0 && pCount > 0 && (eCount + pCount) == perCore.count {
            let eSamples = (0..<eCount).map { idx in
                CoreLoadSample(id: "E\(idx + 1)", isEfficiency: true, utilization: perCore[idx])
            }
            let pSamples = (0..<pCount).map { idx in
                CoreLoadSample(id: "P\(idx + 1)", isEfficiency: false, utilization: perCore[eCount + idx])
            }
            return pSamples + eSamples
        }
        return perCore.enumerated().map { idx, val in
            CoreLoadSample(id: "C\(idx + 1)", isEfficiency: false, utilization: val)
        }
    }

    private func averageLoad(_ list: [CoreLoadSample]) -> Double? {
        guard !list.isEmpty else { return nil }
        return list.reduce(0.0) { $0 + $1.utilization } / Double(list.count)
    }

    private func cpuCoreSummary(_ cpu: CPUMetrics) -> String {
        if let p = cpu.pCoreCount, let e = cpu.eCoreCount, p > 0 || e > 0 {
            let total = cpu.logicalCPU > 0 ? cpu.logicalCPU : (p + e)
            return "\(total)C (\(p)P + \(e)E)"
        }
        return "\(max(1, cpu.logicalCPU))C"
    }

    private func cpuUsageTint(_ usage: Double) -> Color {
        if usage >= 85 { return theme.dangerInk }
        if usage >= 65 { return theme.warningInk }
        return theme.inkPrimary
    }

    private func normalizedSeries(_ history: [Double], fallback: Double) -> [Double] {
        if history.count >= 2 { return history }
        let v = history.first ?? fallback
        return [v, v]
    }
}

/// Right hero card: Unified Memory ledger with trend sparkline and nested SurfaceLevel.block well.
struct HomeMemoryCard: View {
    let snapshot: StatusSnapshot
    let memoryHistory: [Double]

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    @State private var scrubbedMemValue: Double?

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }

    var body: some View {
        let mem = snapshot.memory
        let pressure = memoryPressureStyle(mem.pressure)
        let displayedPercent = scrubbedMemValue ?? mem.usedPercent
        let displayedUsedBytes: Int64 = {
            if let scrubbed = scrubbedMemValue {
                return Int64((Double(mem.total) * max(0, min(100, scrubbed)) / 100.0).rounded())
            }
            return mem.used
        }()

        PrismCard(
            padding: 16,
            cornerRadius: MeridianMetrics.heroCardRadius,
            shadow: .elevatedCard,
            fillHeight: true
        ) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center) {
                    Text(l10n.tr("统一内存", "Unified Memory"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.inkPrimary)
                    Spacer(minLength: 4)
                    SemanticStatusPill(pressure.label, systemImage: pressure.icon, tone: pressure.tone)
                }
                .frame(height: 22)

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(String(format: "%.0f%%", displayedPercent))
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(scrubbedMemValue != nil ? theme.series2 : theme.inkPrimary)
                        .contentTransition(.numericText(value: displayedPercent))
                        .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: displayedPercent)
                        .frame(minWidth: 62, alignment: .leading)
                    Spacer(minLength: 4)
                    Text("\(ByteFormatting.format(displayedUsedBytes)) / \(ByteFormatting.format(mem.total))")
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(theme.inkSecondary)
                        .contentTransition(.numericText())
                        .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: displayedUsedBytes)
                        .lineLimit(1)
                }
                .frame(height: 28)

                CompactSparkline(
                    values: normalizedSeries(memoryHistory, fallback: mem.usedPercent),
                    tint: theme.series2,
                    height: 44,
                    interactiveUnit: "%",
                    onHoverSample: { _, value in
                        withAnimation(WorkbenchMotion.hover(entering: value != nil, reduceMotion: suppressMotion)) {
                            scrubbedMemValue = value
                        }
                    }
                )

                Spacer(minLength: 0)

                PrismBlock(padding: 10, cornerRadius: MeridianMetrics.blockRadius) {
                    VStack(spacing: 5.5) {
                        kvRow(l10n.tr("可用内存", "Available"), ByteFormatting.format(mem.available))
                        kvRow(
                            l10n.tr("文件缓存", "File Cache"),
                            mem.cached.map(ByteFormatting.format) ?? "—"
                        )
                        kvRow(
                            l10n.tr("交换空间", "Swap Used"),
                            mem.swapUsed.map(ByteFormatting.format) ?? "0 B"
                        )
                    }
                }
            }
        }
    }

    private func kvRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 10.8, weight: .medium))
                .foregroundStyle(theme.inkSecondary)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(theme.inkPrimary)
                .contentTransition(.numericText())
                .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: value)
        }
    }

    private func memoryPressureStyle(_ raw: String) -> (label: String, icon: String, tone: WorkbenchStatusTone) {
        switch raw.lowercased() {
        case "critical", "red":
            return (l10n.tr("紧张", "Critical"), "exclamationmark.octagon.fill", .danger)
        case "warn", "warning", "yellow":
            return (l10n.tr("偏高", "Elevated"), "exclamationmark.triangle.fill", .caution)
        default:
            return (l10n.tr("正常", "Normal"), "checkmark.circle.fill", .healthy)
        }
    }

    private func normalizedSeries(_ history: [Double], fallback: Double) -> [Double] {
        if history.count >= 2 { return history }
        let v = history.first ?? fallback
        return [v, v]
    }
}
