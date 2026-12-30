import SwiftUI
import MoleDesktopCore

/// Equal-height two-column compute workspace: CPU (with P/E CoreLoadGrid & Sparkline) and Memory.
struct HomeComputeRow: View {
    let snapshot: StatusSnapshot
    let cpuHistory: [Double]
    let memoryHistory: [Double]

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            cpuPanel
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            memoryPanel
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var cpuPanel: some View {
        let cpu = snapshot.cpu
        let samples = buildCoreSamples(from: cpu)

        return WorkbenchSurfaceCard(padding: 12, fill: WorkbenchPalette.surface) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Label("CPU", systemImage: "cpu")
                        .workbenchSection()
                    Spacer()
                    Text(String(format: "%.1f%%", cpu.usage))
                        .workbenchMonoMetric(.hero, tint: cpuUsageTint(cpu.usage))
                }

                CompactSparkline(
                    values: normalizedSeries(cpuHistory, fallback: cpu.usage),
                    tint: WorkbenchPalette.accent,
                    fillTint: WorkbenchPalette.selection,
                    height: 22
                )

                if !samples.isEmpty {
                    coreLoadSection(samples)
                }

                HairlineDivider()

                HStack(spacing: 10) {
                    Text(String(format: "Load %.2f · %.2f · %.2f", cpu.load1, cpu.load5, cpu.load15))
                        .workbenchCaption(tint: WorkbenchPalette.secondary)
                    Spacer()
                    if let gpu = snapshot.gpu?.first {
                        Text(String(format: "GPU %.0f%%", gpu.usage))
                            .workbenchCaption(weight: .medium, tint: WorkbenchPalette.secondary)
                        Text("·").workbenchCaption()
                    }
                    Text(cpuCoreSummary(cpu))
                        .workbenchCaption()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func coreLoadSection(_ samples: [CoreLoadSample]) -> some View {
        if samples.count <= 12 {
            CoreLoadGrid(cores: samples, barHeight: 24)
        } else {
            let split = (samples.count + 1) / 2
            VStack(spacing: 6) {
                CoreLoadGrid(cores: Array(samples.prefix(split)), barHeight: 18)
                CoreLoadGrid(cores: Array(samples.dropFirst(split)), barHeight: 18)
            }
        }
    }

    private var memoryPanel: some View {
        let mem = snapshot.memory
        let pressure = memoryPressureStyle(mem.pressure)

        return WorkbenchSurfaceCard(padding: 12, fill: WorkbenchPalette.surface) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center) {
                    Label("Memory", systemImage: "memorychip")
                        .workbenchSection()
                    Spacer()
                    SemanticStatusPill(pressure.label, systemImage: pressure.icon, tone: pressure.tone)
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(String(format: "%.0f%%", mem.usedPercent))
                        .workbenchMonoMetric(.hero, tint: WorkbenchPalette.ink)
                    Text("\(ByteFormatting.format(mem.used)) / \(ByteFormatting.format(mem.total))")
                        .workbenchBody(tint: WorkbenchPalette.secondary)
                    Spacer()
                }

                SegmentedCapacityBar(
                    totalBytes: max(1, mem.total),
                    segments: [
                        CapacitySegment(
                            id: "mem-used",
                            label: "Used \(ByteFormatting.format(mem.used))",
                            bytes: mem.used,
                            tint: pressure.barTint
                        )
                    ],
                    height: 7
                )

                CompactSparkline(
                    values: normalizedSeries(memoryHistory, fallback: mem.usedPercent),
                    tint: WorkbenchPalette.slate,
                    fillTint: WorkbenchPalette.inset,
                    height: 28
                )

                Spacer(minLength: 0)

                HairlineDivider()

                HStack(spacing: 12) {
                    metricPair(label: "Available", value: ByteFormatting.format(mem.available))
                    if let cached = mem.cached, cached > 0 {
                        metricPair(label: "Cached", value: ByteFormatting.format(cached))
                    }
                    if let swap = mem.swapUsed, swap > 0 {
                        metricPair(label: "Swap", value: ByteFormatting.format(swap))
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func metricPair(label: String, value: String) -> some View {
        HStack(spacing: 4) {
            Text(label).workbenchCaption()
            Text(value).workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink)
        }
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

    private func cpuCoreSummary(_ cpu: CPUMetrics) -> String {
        if let p = cpu.pCoreCount, let e = cpu.eCoreCount, p > 0 || e > 0 {
            let total = cpu.logicalCPU > 0 ? cpu.logicalCPU : (p + e)
            return "\(total) cores (\(p)P + \(e)E)"
        }
        return "\(max(1, cpu.logicalCPU)) cores"
    }

    private func cpuUsageTint(_ usage: Double) -> Color {
        if usage >= 85 { return WorkbenchPalette.coral }
        if usage >= 65 { return WorkbenchPalette.amber }
        return WorkbenchPalette.ink
    }

    private func memoryPressureStyle(_ raw: String) -> (label: String, icon: String, tone: WorkbenchStatusTone, barTint: Color) {
        switch raw.lowercased() {
        case "critical", "red":
            return ("Critical", "exclamationmark.octagon.fill", .danger, WorkbenchPalette.coral)
        case "warn", "warning", "yellow":
            return ("Elevated", "exclamationmark.triangle.fill", .caution, WorkbenchPalette.amber)
        default:
            return ("Normal", "checkmark.circle.fill", .healthy, WorkbenchPalette.slate)
        }
    }

    private func normalizedSeries(_ history: [Double], fallback: Double) -> [Double] {
        if history.count >= 2 { return history }
        let v = history.first ?? fallback
        return [v, v]
    }
}
