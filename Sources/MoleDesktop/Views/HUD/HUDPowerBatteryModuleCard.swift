import SwiftUI
import MoleDesktopCore

// MARK: - HUD Power & Battery Main Card

/// System Triad (3/3): Strictly adapts between Desktop Macs (`hasBattery == false`, e.g. Mac mini / Studio)
/// and MacBooks (`hasBattery == true`). Never renders a bogus 0% battery on desktop hardware.
struct HUDPowerBatteryModuleCard: View {
    let state: AppState

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var isHovered = false

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var power: PowerBatterySnapshot { state.systemControls.power }
    private var isDetailOpen: Bool { state.hudTelemetry.activeDetailPage == .powerBattery }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: MeridianMetrics.cardRadius, style: .continuous)

        Button {
            state.hudTelemetry.toggleDetailPage(.powerBattery)
        } label: {
            Group {
                if power.hasBattery {
                    macBookBatteryBody
                } else {
                    desktopPowerBody
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    shape.fill(glass.cardFill)
                    if isHovered {
                        shape.fill(theme.hoverFill)
                    }
                }
            }
            .overlay {
                if isDetailOpen {
                    shape.strokeBorder(theme.primaryFill.opacity(0.42), lineWidth: 1.0)
                } else if hudUsesLiquidGlass && contrast != .increased {
                    shape.strokeBorder(glass.cardBorderGradient, lineWidth: 0.5)
                } else {
                    shape.strokeBorder(
                        contrast == .increased ? theme.controlBorder : theme.cardOpticalStroke,
                        lineWidth: contrast == .increased ? 1.0 : 0.75
                    )
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: suppressMotion), value: isHovered)
        .onHover { isHovered = $0 }
        .onDisappear { isHovered = false }
    }

    // MARK: Desktop Mac Compact Single-Row Summary (No Battery)

    private var desktopPowerBody: some View {
        let watts = power.systemPowerInWatts ?? state.thermalFan.snapshot.systemPowerWatts
        let thermalTone = thermalPressureTone(power.osThermalPressure)
        let dotColor: Color = {
            switch thermalTone {
            case .healthy: return theme.successFill.opacity(0.75)
            case .caution: return theme.warningFill
            case .danger: return theme.dangerFill
            default: return theme.inkTertiary
            }
        }()
        let textColor: Color = {
            switch thermalTone {
            case .caution: return theme.warningInk
            case .danger: return theme.dangerInk
            default: return glass.bareGlassSecondaryInk
            }
        }()

        return HStack(spacing: 8) {
            HUDNeutralIconPlate(systemImage: "powerplug", size: 24, iconSize: 11.2)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(l10n.tr("电源与运行状态", "Power & Runtime"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.inkPrimary)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Text(l10n.tr("外接电源", "AC Power"))
                        .font(.system(size: 9.8, weight: .regular))
                        .foregroundStyle(glass.bareGlassSecondaryInk)

                    if let watts, watts > 0.1 {
                        Text("·")
                            .foregroundStyle(theme.inkTertiary)
                        Text(String(format: "%.1f W", watts))
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(theme.inkPrimary)
                            .contentTransition(.numericText())
                    }

                    Text("·")
                        .foregroundStyle(theme.inkTertiary)
                    Text(l10n.tr("运行 \(power.formattedUptime)", "Up \(power.formattedUptime)"))
                        .font(.system(size: 9.8, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(glass.bareGlassSecondaryInk)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            HUDQuietStatusLabel(
                text: localizedThermalPressure(power.osThermalPressure),
                dotColor: dotColor,
                textColor: textColor,
                fontSize: 9.8
            )

            Image(systemName: isDetailOpen ? "chevron.down" : "chevron.right")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(isDetailOpen || isHovered ? theme.inkPrimary : theme.inkTertiary)
        }
    }

    // MARK: MacBook Battery Card

    private var macBookBatteryBody: some View {
        let pct = min(100, max(0, power.chargePercent ?? 0))
        let pctInt = Int(pct.rounded())
        let statusPill = batteryStatusDescriptor
        let barColor: Color = {
            if power.isCharging || power.isFullyCharged { return theme.primaryFill.opacity(0.80) }
            if pct <= 15 { return theme.dangerFill.opacity(0.88) }
            if pct <= 25 { return theme.warningFill.opacity(0.86) }
            return theme.inkPrimary.opacity(theme.isDark ? 0.65 : 0.55)
        }()
        let liveWatts = power.estimatedWatts ?? power.systemPowerInWatts
        let statusDotColor: Color = {
            switch statusPill.tone {
            case .healthy: return theme.successFill.opacity(0.80)
            case .danger: return theme.dangerFill
            case .caution: return theme.warningFill
            default: return theme.inkTertiary
            }
        }()

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                HUDNeutralIconPlate(systemImage: batteryIcon(percent: pct, charging: power.isCharging), size: 22, iconSize: 11)

                Text(l10n.tr("电池", "Battery"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.inkPrimary)

                HUDQuietStatusLabel(
                    text: statusPill.title,
                    dotColor: statusDotColor,
                    textColor: statusPill.tone == .danger ? theme.dangerInk : glass.bareGlassSecondaryInk,
                    fontSize: 9.8
                )

                Spacer(minLength: 4)

                Text("\(pctInt)%")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(theme.inkPrimary)
                    .contentTransition(.numericText())

                Image(systemName: isDetailOpen ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(isDetailOpen || isHovered ? theme.inkPrimary : theme.inkTertiary)
            }

            SegmentedCapacityBar(
                totalBytes: 1000,
                segments: [
                    CapacitySegment(id: "battery", label: "Battery", bytes: Int64((pct * 10).rounded()), tint: barColor)
                ],
                height: 5
            )

            HStack(spacing: 8) {
                if let mins = power.timeRemainingMinutes {
                    Text(
                        power.isCharging
                            ? l10n.tr("充满还需 \(formatMinutes(mins))", "\(formatMinutes(mins)) to full")
                            : l10n.tr("预计可用 \(formatMinutes(mins))", "\(formatMinutes(mins)) remaining")
                    )
                    .font(.system(size: 9.8, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(glass.bareGlassSecondaryInk)
                } else {
                    Text(l10n.tr("已运行 \(power.formattedUptime)", "Uptime \(power.formattedUptime)"))
                        .font(.system(size: 9.8, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(glass.bareGlassSecondaryInk)
                }

                Spacer(minLength: 4)

                if let liveWatts, liveWatts > 0.1 {
                    Text(String(format: "%.1f W", liveWatts))
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(glass.bareGlassSecondaryInk)
                }
            }
        }
    }

    private var batteryStatusDescriptor: (title: String, icon: String, tone: WorkbenchStatusTone) {
        if power.isFullyCharged {
            return (l10n.tr("已充满", "Charged"), "checkmark.circle.fill", .healthy)
        }
        if power.isCharging {
            return (l10n.tr("充电中", "Charging"), "bolt.fill", .healthy)
        }
        if power.isExternalPowerConnected {
            return (l10n.tr("电源供电", "AC Power"), "powerplug.fill", .primary)
        }
        if (power.chargePercent ?? 100) <= 20 {
            return (l10n.tr("低电量", "Low"), "exclamationmark.triangle.fill", .danger)
        }
        return (l10n.tr("放电中", "On Battery"), "battery.75percent", .neutral)
    }

    private func batteryIcon(percent: Double, charging: Bool) -> String {
        if charging { return "battery.100percent.bolt" }
        if percent >= 85 { return "battery.100percent" }
        if percent >= 60 { return "battery.75percent" }
        if percent >= 35 { return "battery.50percent" }
        if percent >= 15 { return "battery.25percent" }
        return "battery.0percent"
    }

    private func formatMinutes(_ minutes: Int) -> String {
        let h = minutes / 60
        let m = minutes % 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }

    private func localizedThermalPressure(_ raw: String) -> String {
        switch raw.lowercased() {
        case "nominal": return l10n.tr("散热正常", "Nominal")
        case "fair": return l10n.tr("轻度温升", "Fair")
        case "serious": return l10n.tr("热压力高", "Serious")
        case "critical": return l10n.tr("过热预警", "Critical")
        default: return raw
        }
    }

    private func thermalPressureIcon(_ raw: String) -> String {
        switch raw.lowercased() {
        case "nominal": return "checkmark.seal.fill"
        case "fair": return "thermometer.medium"
        case "serious", "critical": return "flame.fill"
        default: return "thermometer.medium"
        }
    }

    private func thermalPressureTone(_ raw: String) -> WorkbenchStatusTone {
        switch raw.lowercased() {
        case "nominal": return .healthy
        case "fair": return .caution
        case "serious", "critical": return .danger
        default: return .neutral
        }
    }
}

// MARK: - HUD Power & Battery Detail View

struct HUDPowerBatteryDetailView: View {
    let state: AppState

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @Environment(\.hudDetailHeaderHostedExternally) private var headerHostedExternally

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var power: PowerBatterySnapshot { state.systemControls.power }
    private var tempUnit: TemperatureUnit { state.hudPreferences.temperatureUnit }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !headerHostedExternally {
                detailHeader
            }
            if power.hasBattery {
                macBookDetailContent
            } else {
                desktopDetailContent
            }
            openPowerSettingsButton
        }
        .task {
            guard !isOffscreenCapture else { return }
            await state.systemControls.refreshAll()
        }
    }

    private var detailHeader: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(WorkbenchMotion.panelSpring(reduceMotion: suppressMotion)) {
                    state.hudTelemetry.selectDetailPage(nil)
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(PrismIconButtonStyle(size: 26, cornerRadius: 7))
            .accessibilityLabel(l10n.tr("返回", "Back"))

            VStack(alignment: .leading, spacing: 1) {
                Text(power.hasBattery ? l10n.tr("电池与电源详情", "Battery & Power") : l10n.tr("电源与运行详情", "Power & Runtime"))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(theme.inkPrimary)
                Text(power.hasBattery ? l10n.tr("健康度、循环次数与充放电遥测", "Health, cycles & charge telemetry") : l10n.tr("外接供电、整机功耗与热压力", "AC power, draw & thermal pressure"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(theme.inkTertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button {
                Task { await state.systemControls.refreshAll() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .buttonStyle(PrismIconButtonStyle(size: 26, cornerRadius: 7))
            .help(L10n.refresh(l10n.resolved))
        }
    }

    private var desktopDetailContent: some View {
        let watts = power.systemPowerInWatts ?? state.thermalFan.snapshot.systemPowerWatts

        return VStack(alignment: .leading, spacing: 10) {
            PrismCard(padding: 12, cornerRadius: MeridianMetrics.cardRadius) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        HUDNeutralIconPlate(systemImage: "powerplug", size: 30, iconSize: 14)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l10n.tr("外接交流电源供电", "External AC Power"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.inkPrimary)
                            Text(l10n.tr("当前桌面 Mac 无内置电池，由外接电源持续供电。", "Desktop Mac running directly on AC power."))
                                .font(.system(size: 10, weight: .regular))
                                .foregroundStyle(glass.bareGlassSecondaryInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Rectangle()
                        .fill(glass.hairlineSeparator)
                        .frame(height: 0.5)

                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                        spacing: 8
                    ) {
                        if let watts, watts > 0.1 {
                            metricCell(
                                title: l10n.tr("整机实时功耗", "System Power In"),
                                value: String(format: "%.1f W", watts)
                            )
                        }
                        metricCell(
                            title: l10n.tr("系统连续运行", "System Uptime"),
                            value: power.formattedUptime
                        )
                        metricCell(
                            title: l10n.tr("热压力状态", "Thermal Pressure"),
                            value: localizedThermalPressure(power.osThermalPressure)
                        )
                        metricCell(
                            title: l10n.tr("低电量模式", "Low Power Mode"),
                            value: power.isLowPowerModeEnabled ? l10n.tr("已开启", "Enabled") : l10n.tr("已关闭", "Off")
                        )
                    }
                }
            }

            PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(l10n.tr("热压力状态说明", "Thermal State Note"))
                        .font(.system(size: 11.2, weight: .semibold))
                        .foregroundStyle(theme.inkPrimary)
                    Text(thermalExplanation(power.osThermalPressure))
                        .workbenchCaption(tint: theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var macBookDetailContent: some View {
        let pct = min(100, max(0, power.chargePercent ?? 0))

        return VStack(alignment: .leading, spacing: 10) {
            PrismCard(padding: 12, cornerRadius: MeridianMetrics.cardRadius) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(Int(pct.rounded()))%")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(theme.inkPrimary)
                        Spacer()
                        if let mins = power.timeRemainingMinutes {
                            let h = mins / 60
                            let m = mins % 60
                            let dur = h > 0 ? "\(h)h \(m)m" : "\(m)m"
                            Text(power.isCharging ? l10n.tr("约 \(dur) 充满", "\(dur) to full") : l10n.tr("预计剩余 \(dur)", "\(dur) left"))
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(theme.primaryInk)
                        }
                    }

                    SegmentedCapacityBar(
                        totalBytes: 1000,
                        segments: [
                            CapacitySegment(
                                id: "batt",
                                label: "Battery",
                                bytes: Int64((pct * 10).rounded()),
                                tint: power.isCharging || power.isFullyCharged ? theme.successFill : (pct <= 20 ? theme.dangerFill : theme.primaryFill)
                            )
                        ],
                        height: 7
                    )

                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                        spacing: 6
                    ) {
                        if let cond = power.healthCondition {
                            metricCell(title: l10n.tr("电池健康", "Health"), value: cond)
                        }
                        if let cycles = power.cycleCount {
                            metricCell(title: l10n.tr("循环计数", "Cycle Count"), value: "\(cycles)")
                        }
                        if let maxCap = power.maxCapacityPercent {
                            let capDetail: String = {
                                if let raw = power.rawMaxCapacityMah, let design = power.designCapacityMah {
                                    return String(format: "%.0f%% (%d/%d mAh)", maxCap, raw, design)
                                }
                                return String(format: "%.1f%%", maxCap)
                            }()
                            metricCell(title: l10n.tr("最大容量", "Max Capacity"), value: capDetail)
                        }
                        if let tempC = power.temperatureC {
                            metricCell(title: l10n.tr("电池温度", "Battery Temp"), value: tempUnit.format(tempC, decimals: 1))
                        }
                        if let v = power.voltageVolts, let a = power.amperageAmps {
                            metricCell(
                                title: l10n.tr("电压 / 电流", "Voltage / Current"),
                                value: String(format: "%.2fV · %+.2fA", v, a)
                            )
                        }
                        if let watts = power.estimatedWatts {
                            metricCell(title: l10n.tr("估算功率", "Est. Power"), value: String(format: "%.1f W", watts))
                        }
                        if let adapter = power.adapterWatts {
                            metricCell(title: l10n.tr("适配器功率", "Adapter"), value: "\(adapter) W")
                        }
                        metricCell(title: l10n.tr("连续运行", "Uptime"), value: power.formattedUptime)
                    }
                }
            }
        }
    }

    private var openPowerSettingsButton: some View {
        Button {
            state.systemControls.openBatterySettings()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "gearshape")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(theme.inkSecondary)
                Text(power.hasBattery ? l10n.tr("打开系统电池设置", "Open Battery Settings") : l10n.tr("打开系统能源设置", "Open Energy Settings"))
                    .font(.system(size: 11.2, weight: .medium))
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(theme.inkTertiary)
            }
        }
        .buttonStyle(HUDGlassActionButtonStyle(emphasis: .neutral, cornerRadius: 9, horizontalPadding: 11, height: 30))
    }

    private func metricCell(title: String, value: String, accent: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9.5, weight: .regular))
                .foregroundStyle(glass.bareGlassSecondaryInk)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 11.2, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(accent ?? theme.inkPrimary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }

    private func localizedThermalPressure(_ raw: String) -> String {
        switch raw.lowercased() {
        case "nominal": return l10n.tr("正常", "Nominal")
        case "fair": return l10n.tr("轻度温升", "Fair")
        case "serious": return l10n.tr("较高", "Serious")
        case "critical": return l10n.tr("严重", "Critical")
        default: return raw
        }
    }

    private func thermalExplanation(_ raw: String) -> String {
        switch raw.lowercased() {
        case "nominal":
            return l10n.tr("系统温度处于理想区间，处理器与外设运行在全性能状态。", "Thermals are within normal range; CPU and peripherals operate at full speed.")
        case "fair":
            return l10n.tr("负载略有上升，系统已轻微提升散热策略，整体表现平稳。", "Moderate thermal load; macOS is gently adjusting cooling headroom.")
        case "serious", "critical":
            return l10n.tr("热压力偏高，建议前往「温度与风扇控制」模块检查传感器温度或提升风扇转速。", "Elevated thermal pressure; inspect sensors or increase fan speed in Thermal & Fan.")
        default:
            return l10n.tr("实时读取自 macOS ProcessInfo 热压力接口。", "Reported live by macOS ProcessInfo thermal state.")
        }
    }
}
