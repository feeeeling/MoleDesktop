import SwiftUI
import MoleDesktopCore

/// Compact 372pt Floating Control Center hardware overview card:
/// - 4 equal-width micro ring gauges (CPU / GPU-or-Temp / Memory / Disk) — never shows `-1.0%` GPU sentinel
/// - Bottom dual-column embedded throughput strip (live Network ↓/↑ & Disk I/O Read/Write)
/// - Tabular monospaced figures with fixed slots for zero jitter, hover highlight, and active-page outline
struct HUDHardwareMetricsModuleCard: View {
    let state: AppState

    init(state: AppState) {
        self.state = state
    }

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }
    private var snap: SystemStatusSnapshot { state.telemetry.snapshot }
    private var activePage: HUDDetailPage? { state.hudTelemetry.activeDetailPage }

    var body: some View {
        PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 8) {
                headerRow
                ringGaugeGrid
                Rectangle()
                    .fill(glass.hairlineSeparator)
                    .frame(height: 0.5)
                    .padding(.horizontal, 2)
                throughputStrip
            }
        }
    }

    // MARK: - Header Row

    private var headerRow: some View {
        let score = snap.healthScore
        let dotColor: Color = score >= 80
            ? theme.successFill.opacity(0.78)
            : (score >= 65 ? theme.warningFill : theme.dangerFill)
        let uptimeText = normalizedUptimeText(snap.uptime)

        return HStack(spacing: 6) {
            Image(systemName: "cpu")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.inkSecondary)

            Text(l10n.tr("硬件监控", "Hardware"))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(theme.inkPrimary)
                .lineLimit(1)

            Spacer(minLength: 4)

            if let uptimeText {
                HStack(spacing: 3) {
                    Image(systemName: "clock")
                        .font(.system(size: 8.8, weight: .medium))
                    Text(uptimeText)
                        .font(.system(size: 10, weight: .regular))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .foregroundStyle(glass.bareGlassSecondaryInk)
                .fixedSize()
                .help(l10n.tr("系统已连续运行时间", "System Uptime"))
            }

            HStack(spacing: 3.5) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 4.5, height: 4.5)
                Text("\(score)")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(score)))
                    .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: score)
            }
            .foregroundStyle(score >= 80 ? glass.bareGlassSecondaryInk : (score >= 65 ? theme.warningInk : theme.dangerInk))
            .fixedSize()
            .help(l10n.tr("系统健康分 \(score) / 100", "System Health Score \(score) / 100"))
        }
        .frame(height: 18)
    }

    // MARK: - 4 Equal-Width Micro Ring Gauges

    private var ringGaugeGrid: some View {
        HStack(spacing: 4) {
            cpuRingTile
            gpuOrThermalRingTile
            memoryRingTile
            diskRingTile
        }
    }

    private var cpuRingTile: some View {
        let usage = min(100.0, max(0.0, snap.cpu.usage))
        let cpuTemp = state.thermalFan.snapshot.peakCPUTempC ?? snap.thermal?.cpuTemp
        let subtitle: String = {
            if let temp = cpuTemp, temp > 0 {
                return state.hudPreferences.temperatureUnit.format(temp, decimals: 0)
            }
            let cores = max(1, snap.cpu.logicalCPU > 0 ? snap.cpu.logicalCPU : snap.cpu.coreCount)
            return "\(cores)C"
        }()

        return HUDMicroRingTile(
            label: "CPU",
            centerText: String(format: "%.0f%%", usage),
            subtitle: subtitle,
            progress: usage / 100.0,
            tint: utilizationColor(usage, defaultColor: theme.primaryFill.opacity(theme.isDark ? 0.78 : 0.74)),
            isSelected: activePage == .cpuAndProcesses,
            suppressMotion: suppressMotion
        ) {
            state.hudTelemetry.toggleDetailPage(.cpuAndProcesses)
        }
    }

    @ViewBuilder
    private var gpuOrThermalRingTile: some View {
        if let gpuUsage = snap.primaryValidGPUUsage {
            let clamped = min(100.0, max(0.0, gpuUsage))
            let subtitle: String = {
                if let cores = snap.gpu?.first?.coreCount, cores > 0 {
                    return "\(cores)C"
                }
                if let gpuTemp = state.thermalFan.snapshot.peakGPUTempC ?? snap.thermal?.gpuTemp, gpuTemp > 0 {
                    return state.hudPreferences.temperatureUnit.format(gpuTemp, decimals: 0)
                }
                return l10n.tr("图形", "GPU")
            }()

            HUDMicroRingTile(
                label: "GPU",
                centerText: String(format: "%.0f%%", clamped),
                subtitle: subtitle,
                progress: clamped / 100.0,
                tint: utilizationColor(clamped, defaultColor: theme.inkPrimary.opacity(theme.isDark ? 0.56 : 0.46)),
                isSelected: false,
                suppressMotion: suppressMotion
            ) {
                state.hudTelemetry.toggleDetailPage(.cpuAndProcesses)
            }
        } else {
            let peakTemp = state.thermalFan.snapshot.peakCPUTempC
                ?? state.thermalFan.snapshot.peakOverallTempC
                ?? snap.thermal?.cpuTemp
            let unit = state.hudPreferences.temperatureUnit
            let progress: Double = {
                guard let t = peakTemp, t > 0 else { return 0 }
                return min(1.0, max(0.06, (t - 25.0) / 75.0))
            }()
            let centerText = peakTemp.map { unit.format($0, decimals: 0) } ?? "—"
            let subtitle: String = {
                if let watts = state.thermalFan.snapshot.systemPowerWatts ?? snap.thermal?.systemPower, watts > 0 {
                    return String(format: "%.0f W", watts)
                }
                return shortThermalPressureLabel(state.thermalFan.snapshot.osThermalPressure)
            }()

            HUDMicroRingTile(
                label: l10n.tr("温度", "Temp"),
                centerText: centerText,
                subtitle: subtitle,
                progress: progress,
                tint: thermalColor(peakTemp),
                isSelected: activePage == .thermalAndFan,
                suppressMotion: suppressMotion
            ) {
                state.hudTelemetry.toggleDetailPage(.thermalAndFan)
            }
        }
    }

    private var memoryRingTile: some View {
        let pct = min(100.0, max(0.0, snap.memory.usedPercent))
        let usedText = ByteFormatting.formatCompactGB(snap.memory.used)

        return HUDMicroRingTile(
            label: l10n.tr("内存", "RAM"),
            centerText: String(format: "%.0f%%", pct),
            subtitle: usedText,
            progress: pct / 100.0,
            tint: utilizationColor(pct, warnThreshold: 78, critThreshold: 90, defaultColor: theme.inkPrimary.opacity(theme.isDark ? 0.52 : 0.44)),
            isSelected: activePage == .memory,
            suppressMotion: suppressMotion
        ) {
            state.hudTelemetry.toggleDetailPage(.memory)
        }
    }

    private var diskRingTile: some View {
        let disk = snap.primaryDisk
        let pct = min(100.0, max(0.0, disk?.usedPercent ?? 0))
        let freeText: String = {
            guard let disk else { return "—" }
            let compact = ByteFormatting.formatCompactGB(disk.free)
            return l10n.tr("余\(compact)", "\(compact)")
        }()

        return HUDMicroRingTile(
            label: l10n.tr("磁盘", "Disk"),
            centerText: disk != nil ? String(format: "%.0f%%", pct) : "—",
            subtitle: freeText,
            progress: disk != nil ? pct / 100.0 : 0,
            tint: utilizationColor(pct, warnThreshold: 82, critThreshold: 92, defaultColor: theme.inkPrimary.opacity(theme.isDark ? 0.42 : 0.34)),
            isSelected: activePage == .diskIO,
            suppressMotion: suppressMotion
        ) {
            state.hudTelemetry.toggleDetailPage(.diskIO)
        }
    }

    // MARK: - Bottom Dual-Column Throughput Strip

    private var throughputStrip: some View {
        let net = state.hudTelemetry.networkTraffic
        let rxMBs = net?.rxMBs ?? snap.totalRxMBsIfAvailable
        let txMBs = net?.txMBs ?? snap.totalTxMBsIfAvailable

        let io = state.hudTelemetry.diskIO
        let readMBs = io?.readMBs ?? snap.diskIO?.readRate
        let writeMBs = io?.writeMBs ?? snap.diskIO?.writeRate

        return HStack(spacing: 6) {
            HUDThroughputWellButton(
                title: l10n.tr("网络", "Network"),
                systemImage: "arrow.up.arrow.down",
                primaryPrefix: "↓",
                primaryValue: rxMBs.map(compactRateString) ?? "—",
                primaryTint: theme.inkTertiary,
                secondaryPrefix: "↑",
                secondaryValue: txMBs.map(compactRateString) ?? "—",
                secondaryTint: theme.inkTertiary,
                isSelected: activePage == .network,
                suppressMotion: suppressMotion
            ) {
                state.hudTelemetry.toggleDetailPage(.network)
            }

            Rectangle()
                .fill(glass.hairlineSeparator)
                .frame(width: 0.5, height: 26)

            HUDThroughputWellButton(
                title: l10n.tr("磁盘 I/O", "Disk I/O"),
                systemImage: "internaldrive",
                primaryPrefix: l10n.tr("读", "R"),
                primaryValue: readMBs.map(compactRateString) ?? "—",
                primaryTint: theme.inkTertiary,
                secondaryPrefix: l10n.tr("写", "W"),
                secondaryValue: writeMBs.map(compactRateString) ?? "—",
                secondaryTint: theme.inkTertiary,
                isSelected: activePage == .diskIO,
                suppressMotion: suppressMotion
            ) {
                state.hudTelemetry.toggleDetailPage(.diskIO)
            }
        }
    }

    // MARK: - Helpers

    private func normalizedUptimeText(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "—" else { return nil }
        return trimmed
    }

    private func utilizationColor(
        _ pct: Double,
        warnThreshold: Double = 72,
        critThreshold: Double = 88,
        defaultColor: Color
    ) -> Color {
        if pct >= critThreshold { return theme.dangerFill.opacity(0.88) }
        if pct >= warnThreshold { return theme.warningFill.opacity(0.86) }
        return defaultColor
    }

    private func thermalColor(_ celsius: Double?) -> Color {
        guard let c = celsius else { return theme.inkTertiary }
        if c >= 86 { return theme.dangerFill.opacity(0.88) }
        if c >= 72 { return theme.warningFill.opacity(0.86) }
        return theme.inkPrimary.opacity(theme.isDark ? 0.56 : 0.46)
    }

    private func shortThermalPressureLabel(_ raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "nominal", "normal", "":
            return l10n.tr("温控正常", "Nominal")
        case "fair", "moderate":
            return l10n.tr("轻微温升", "Fair")
        case "serious", "heavy":
            return l10n.tr("高热压力", "Serious")
        case "critical", "trapping":
            return l10n.tr("临界过热", "Critical")
        default:
            return raw
        }
    }

    private func compactRateString(_ mbs: Double) -> String {
        let v = max(0, mbs)
        if v < 0.001 { return "0 K/s" }
        if v < 1.0 { return String(format: "%.0f K/s", v * 1024.0) }
        if v < 100.0 { return String(format: "%.1f M/s", v) }
        return String(format: "%.0f M/s", v)
    }
}

// MARK: - Micro Ring Gauge Tile

private struct HUDMicroRingTile: View {
    let label: String
    let centerText: String
    let subtitle: String
    let progress: Double
    let tint: Color
    let isSelected: Bool
    let suppressMotion: Bool
    let action: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var isHovered = false

    var body: some View {
        let clamped = min(1.0, max(0.0, progress))
        let shape = RoundedRectangle(cornerRadius: MeridianMetrics.blockRadius, style: .continuous)
        let glass = HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)

        Button(action: action) {
            VStack(spacing: 4) {
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(isSelected ? theme.primaryInk : glass.bareGlassSecondaryInk)
                    .lineLimit(1)

                ZStack {
                    // 260° precision track
                    Circle()
                        .trim(from: 0, to: 260.0 / 360.0)
                        .stroke(glass.meterTrackFill, style: StrokeStyle(lineWidth: 3.8, lineCap: .round))
                        .rotationEffect(.degrees(140))

                    // Clean active value arc (no extra highlight/outline stroke)
                    Circle()
                        .trim(from: 0, to: (260.0 / 360.0) * clamped)
                        .stroke(tint, style: StrokeStyle(lineWidth: 3.8, lineCap: .round))
                        .rotationEffect(.degrees(140))
                        .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: clamped)

                    Text(centerText)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(theme.inkPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .contentTransition(.numericText())
                        .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: centerText)
                        .frame(width: 34, alignment: .center)
                }
                .frame(width: 44, height: 44)

                Text(subtitle)
                    .font(.system(size: 9.5, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(glass.bareGlassSecondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .frame(height: 12)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity)
            .background {
                if isSelected {
                    shape.fill(theme.primaryFill.opacity(theme.isDark ? 0.14 : 0.10))
                } else if isHovered {
                    shape.fill(theme.hoverFill)
                }
            }
            .overlay(
                shape.strokeBorder(
                    isSelected
                        ? theme.primaryFill.opacity(0.42)
                        : (contrast == .increased
                            ? theme.controlBorder
                            : (isHovered ? glass.wellStroke : .clear)),
                    lineWidth: isSelected ? 0.85 : (contrast == .increased ? 1.0 : 0.5)
                )
            )
            .contentShape(shape)
        }
        .buttonStyle(HUDHardwareTactilePressStyle(suppressMotion: suppressMotion))
        .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: suppressMotion), value: isHovered)
        .animation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion), value: isSelected)
        .onHover { entering in
            isHovered = entering
        }
        .onDisappear { isHovered = false }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(centerText), \(subtitle)")
    }
}

// MARK: - Embedded Dual-Column Throughput Well

private struct HUDThroughputWellButton: View {
    let title: String
    let systemImage: String
    let primaryPrefix: String
    let primaryValue: String
    let primaryTint: Color
    let secondaryPrefix: String
    let secondaryValue: String
    let secondaryTint: Color
    let isSelected: Bool
    let suppressMotion: Bool
    let action: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: MeridianMetrics.controlRadius, style: .continuous)
        let glass = HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)

        Button(action: action) {
            VStack(alignment: .leading, spacing: 3.5) {
                HStack(spacing: 4) {
                    Image(systemName: systemImage)
                        .font(.system(size: 9.2, weight: .medium))
                        .foregroundStyle(isSelected ? theme.primaryInk : theme.inkTertiary)
                    Text(title)
                        .font(.system(size: 9.8, weight: .medium))
                        .foregroundStyle(isSelected ? theme.primaryInk : glass.bareGlassSecondaryInk)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.2, weight: .medium))
                        .foregroundStyle(isSelected || isHovered ? theme.inkPrimary : theme.inkTertiary)
                        .offset(x: isHovered && !suppressMotion ? 1.5 : 0)
                }

                HStack(spacing: 6) {
                    HStack(spacing: 2.5) {
                        Text(primaryPrefix)
                            .font(.system(size: 9.2, weight: .medium))
                            .foregroundStyle(primaryTint)
                        Text(primaryValue)
                            .font(.system(size: 10.2, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(theme.inkPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 2.5) {
                        Text(secondaryPrefix)
                            .font(.system(size: 9.2, weight: .medium))
                            .foregroundStyle(secondaryTint)
                        Text(secondaryValue)
                            .font(.system(size: 10.2, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(theme.inkPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 14)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if isSelected {
                    shape.fill(theme.primaryFill.opacity(theme.isDark ? 0.14 : 0.10))
                } else if isHovered {
                    shape.fill(theme.hoverFill)
                }
            }
            .overlay(
                shape.strokeBorder(
                    isSelected
                        ? theme.primaryFill.opacity(0.42)
                        : (contrast == .increased ? theme.controlBorder : .clear),
                    lineWidth: isSelected ? 0.85 : (contrast == .increased ? 1.0 : 0)
                )
            )
            .contentShape(shape)
        }
        .buttonStyle(HUDHardwareTactilePressStyle(suppressMotion: suppressMotion))
        .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: suppressMotion), value: isHovered)
        .animation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion), value: isSelected)
        .onHover { entering in
            isHovered = entering
        }
        .onDisappear { isHovered = false }
    }
}

private struct HUDHardwareTactilePressStyle: ButtonStyle {
    let suppressMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !suppressMotion ? 0.975 : 1.0)
            .animation(WorkbenchMotion.press(reduceMotion: suppressMotion), value: configuration.isPressed)
    }
}
