import SwiftUI
import MoleDesktopCore

/// 372pt Floating Control Center Thermal & Fan module card (iFan-inspired compact cockpit):
/// - Multi-channel thermal summary respecting `hudPreferences.temperatureUnit` (°C / °F)
/// - Live fan RPM with speed-responsive blade micro-animation (disabled under reduceMotion / offscreenCapture)
/// - Graceful passive-cooling presentation on fanless Macs
/// - Compact 4-mode quick segmented strip (Auto / Max / Manual / Curve) when controllable
struct HUDThermalAndFanModuleCard: View {
    let state: AppState

    init(state: AppState) {
        self.state = state
    }

    private enum QuickFanMode: String, CaseIterable, Identifiable {
        case auto
        case max
        case manual
        case curve

        var id: String { rawValue }

        func label(_ lang: ResolvedLanguage) -> String {
            switch self {
            case .auto: return lang == .zhHans ? "系统" : "Auto"
            case .max: return lang == .zhHans ? "最大" : "Max"
            case .manual: return lang == .zhHans ? "手动" : "Manual"
            case .curve: return lang == .zhHans ? "温控" : "Curve"
            }
        }

        static func from(_ mode: FanControlMode) -> QuickFanMode {
            switch mode {
            case .systemAuto: return .auto
            case .maxSpeed: return .max
            case .manual: return .manual
            case .customCurve: return .curve
            }
        }
    }

    @Environment(\.meridianTheme) private var theme
    @Environment(\.hudUsesLiquidGlassSurface) private var hudUsesLiquidGlass
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    @Namespace private var quickModeNamespace
    @State private var isHeaderHovered = false

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }
    private var glass: HUDGlassSurfacePalette {
        HUDGlassSurfacePalette(theme: theme, isLiquidGlass: hudUsesLiquidGlass)
    }
    private var thermalSnap: ThermalAndFanSnapshot { state.thermalFan.snapshot }
    private var unit: TemperatureUnit { state.hudPreferences.temperatureUnit }
    private var isDetailSelected: Bool { state.hudTelemetry.activeDetailPage == .thermalAndFan }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: MeridianMetrics.cardRadius, style: .continuous)

        PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius) {
            VStack(alignment: .leading, spacing: 9) {
                Button {
                    state.hudTelemetry.toggleDetailPage(.thermalAndFan)
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        headerRow
                        mainStatusRow
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { entering in
                    withAnimation(WorkbenchMotion.hover(entering: entering, reduceMotion: suppressMotion)) {
                        isHeaderHovered = entering
                    }
                }
                .onDisappear { isHeaderHovered = false }

                if thermalSnap.capability.supportsControl {
                    quickModeSegmentedStrip
                }
            }
        }
        .overlay(
            shape.strokeBorder(
                isDetailSelected ? theme.primaryFill.opacity(0.68) : .clear,
                lineWidth: isDetailSelected ? 1.15 : 0
            )
            .allowsHitTesting(false)
        )
        .animation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion), value: isDetailSelected)
    }

    // MARK: - Header Row

    private var headerRow: some View {
        let pressure = thermalPressureMeta(thermalSnap.osThermalPressure)
        let iconTint: Color = {
            if isDetailSelected { return theme.primaryInk }
            switch pressure.tone {
            case .caution: return theme.warningInk
            case .danger: return theme.dangerInk
            default: return theme.inkSecondary
            }
        }()

        return HStack(spacing: 6) {
            Image(systemName: "thermometer.medium")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(iconTint)

            Text(l10n.tr("温度与风扇", "Thermal & Fan"))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(theme.inkPrimary)
                .lineLimit(1)

            if state.thermalFan.isApplyingControl {
                PrismScanningRing(size: 12, lineWidth: 1.5)
            }

            Spacer(minLength: 4)

            HUDQuietStatusLabel(
                text: pressure.label,
                dotColor: pressure.dotColor,
                textColor: pressure.textColor,
                fontSize: 10
            )

            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(isDetailSelected || isHeaderHovered ? theme.inkPrimary : theme.inkTertiary)
                .offset(x: isHeaderHovered && !suppressMotion ? 2 : 0)
        }
        .frame(height: 18)
    }

    // MARK: - Main Status Row (Thermal Summary + Fan RPM)

    private var mainStatusRow: some View {
        let primaryTemp = thermalSnap.peakCPUTempC ?? thermalSnap.peakOverallTempC

        return HStack(alignment: .center, spacing: 10) {
            // Left: Peak CPU Temp + Inline Secondary GPU/SSD Metadata (no nested box/chips)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(primaryTemp.map { unit.format($0, decimals: 0) } ?? "—")
                        .font(.system(size: 21, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(tempTint(primaryTemp))
                        .contentTransition(.numericText())
                        .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: primaryTemp.map { Int($0.rounded()) } ?? -1)

                    Text(
                        thermalSnap.peakCPUTempC != nil
                            ? l10n.tr("CPU 峰值", "CPU Peak")
                            : l10n.tr("整机峰值", "Peak")
                    )
                    .font(.system(size: 9.8, weight: .regular))
                    .foregroundStyle(glass.bareGlassSecondaryInk)
                    .lineLimit(1)
                }

                Text(secondaryThermalReadout)
                    .font(.system(size: 9.8, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(glass.bareGlassSecondaryInk)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle()
                .fill(glass.hairlineSeparator)
                .frame(width: 0.5, height: 32)

            // Right: Clean Fan RPM & Blade Micro-Animation (or Fanless Passive Cooling)
            fanStatusWell
        }
        .padding(.vertical, 2)
    }

    private var secondaryThermalReadout: String {
        var parts: [String] = []
        if let gpu = thermalSnap.peakGPUTempC {
            parts.append("GPU \(unit.format(gpu, decimals: 0))")
        }
        if let ssd = thermalSnap.ssdTempC {
            parts.append("SSD \(unit.format(ssd, decimals: 0))")
        }
        if parts.isEmpty, let watts = thermalSnap.systemPowerWatts, watts > 0 {
            parts.append("\(l10n.tr("功耗", "Power")) \(String(format: "%.1fW", watts))")
        }
        if parts.isEmpty {
            return l10n.tr("\(thermalSnap.sensors.count) 路传感器", "\(thermalSnap.sensors.count) sensors")
        }
        return parts.joined(separator: "  ·  ")
    }

    @ViewBuilder
    private var fanStatusWell: some View {
        switch thermalSnap.capability {
        case .fanless:
            HStack(spacing: 6) {
                Image(systemName: "leaf")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.inkSecondary)
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(l10n.tr("被动散热", "Passive"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.inkPrimary)
                    Text(l10n.tr("无风扇机型", "Fanless Mac"))
                        .font(.system(size: 9.5, weight: .regular))
                        .foregroundStyle(glass.bareGlassSecondaryInk)
                }
            }

        case .unavailable where thermalSnap.fans.isEmpty:
            HStack(spacing: 5) {
                Image(systemName: "fanblades")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.inkTertiary)
                Text(l10n.tr("暂无风扇读数", "No Fan Data"))
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(glass.bareGlassSecondaryInk)
            }

        default:
            let fans = thermalSnap.fans
            let peakRPM = fans.map(\.currentRPM).max() ?? 0
            let avgRPM = fans.isEmpty ? 0 : (fans.reduce(0.0) { $0 + $1.currentRPM } / Double(fans.count))
            let modeBadge = currentModeBadgeText()

            HStack(spacing: 7) {
                HUDAnimatedFanIcon(
                    rpm: peakRPM,
                    size: 14,
                    tint: state.thermalFan.mode.isAutomatic ? theme.inkSecondary : theme.primaryInk,
                    suppressMotion: suppressMotion
                )

                VStack(alignment: .trailing, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 2.5) {
                        Text("\(Int(peakRPM.rounded()))")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(theme.inkPrimary)
                            .contentTransition(.numericText(value: peakRPM))
                            .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: Int(peakRPM.rounded()))
                        Text("RPM")
                            .font(.system(size: 8.8, weight: .medium))
                            .foregroundStyle(glass.bareGlassSecondaryInk)
                    }

                    HStack(spacing: 4) {
                        if fans.count > 1 {
                            Text(l10n.tr("均 \(Int(avgRPM.rounded()))", "Avg \(Int(avgRPM.rounded()))"))
                                .font(.system(size: 9.2, weight: .regular))
                                .monospacedDigit()
                                .foregroundStyle(glass.bareGlassSecondaryInk)
                        }
                        Text(modeBadge.text)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(modeBadge.tint)
                    }
                }
            }
        }
    }

    // MARK: - 4-Mode Quick Segmented Strip

    private var quickModeSegmentedStrip: some View {
        let activeMode = QuickFanMode.from(state.thermalFan.mode)
        let trackShape = Capsule(style: .continuous)

        return HStack(spacing: 2) {
            ForEach(QuickFanMode.allCases) { item in
                let selected = activeMode == item
                let pill = Capsule(style: .continuous)
                let title = item.label(l10n.resolved)
                let isMaxSelected = selected && item == .max

                Button {
                    triggerQuickMode(item)
                } label: {
                    Text(title)
                        .font(.system(size: 10.4, weight: selected ? .semibold : .regular))
                        .foregroundStyle(
                            isMaxSelected
                                ? theme.warningInk
                                : (selected ? theme.inkPrimary : glass.bareGlassSecondaryInk)
                        )
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background {
                            if selected {
                                pill
                                    .fill(isMaxSelected ? theme.warningFill.opacity(theme.isDark ? 0.18 : 0.14) : glass.elevatedChipFill)
                                    .overlay(
                                        pill.strokeBorder(
                                            isMaxSelected
                                                ? theme.warningInk.opacity(0.28)
                                                : (contrast == .increased ? theme.controlBorder : glass.wellStroke),
                                            lineWidth: contrast == .increased ? 1.0 : 0.5
                                        )
                                    )
                                    .matchedGeometryEffect(id: "hudQuickFanMode", in: quickModeNamespace)
                            }
                        }
                        .contentShape(pill)
                }
                .buttonStyle(.plain)
                .disabled(state.thermalFan.isApplyingControl)
            }
        }
        .padding(2)
        .background(glass.recessedTrackFill, in: trackShape)
        .overlay(
            trackShape.strokeBorder(
                contrast == .increased ? theme.controlBorder : .clear,
                lineWidth: contrast == .increased ? 1.0 : 0
            )
        )
        .opacity(state.thermalFan.isApplyingControl ? 0.75 : 1.0)
        .animation(WorkbenchMotion.tabSlide(reduceMotion: suppressMotion), value: activeMode)
    }

    private func triggerQuickMode(_ target: QuickFanMode) {
        switch target {
        case .auto:
            Task { await state.thermalFan.setSystemAuto() }
        case .max:
            Task { await state.thermalFan.setMaxSpeed() }
        case .manual:
            state.hudTelemetry.selectDetailPage(.thermalAndFan)
            if case .manual = state.thermalFan.mode {
                return
            }
            let currentPct = thermalSnap.fans.first?.percentOfRange ?? 35.0
            Task { await state.thermalFan.setManualPercent(currentPct, synchronized: true) }
        case .curve:
            Task { await state.thermalFan.setCustomCurve(state.thermalFan.curveRule) }
        }
    }

    // MARK: - Helpers

    private func tempTint(_ celsius: Double?) -> Color {
        guard let c = celsius else { return theme.inkTertiary }
        if c >= 86 { return theme.dangerInk }
        if c >= 72 { return theme.warningInk }
        return theme.inkPrimary
    }

    private func thermalPressureMeta(_ raw: String) -> (label: String, tone: WorkbenchStatusTone, dotColor: Color, textColor: Color) {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "fair", "moderate":
            return (l10n.tr("温热", "Fair"), .caution, theme.warningFill, theme.warningInk)
        case "serious", "heavy":
            return (l10n.tr("高热", "Serious"), .danger, theme.dangerFill, theme.dangerInk)
        case "critical", "trapping":
            return (l10n.tr("过热", "Critical"), .danger, theme.dangerFill, theme.dangerInk)
        default:
            return (l10n.tr("正常", "Nominal"), .healthy, theme.successFill.opacity(0.75), glass.bareGlassSecondaryInk)
        }
    }

    private func currentModeBadgeText() -> (text: String, tint: Color) {
        if case .readOnly = thermalSnap.capability {
            return (l10n.tr("只读", "Read-Only"), glass.bareGlassSecondaryInk)
        }
        switch state.thermalFan.mode {
        case .systemAuto:
            return (l10n.tr("系统", "Auto"), glass.bareGlassSecondaryInk)
        case .maxSpeed:
            return (l10n.tr("强冷", "Max"), theme.warningInk)
        case .manual:
            return (l10n.tr("手动", "Manual"), theme.primaryInk)
        case .customCurve:
            return (l10n.tr("温控", "Curve"), theme.primaryInk)
        }
    }
}

// MARK: - Speed-Responsive Rotating Fan Icon (Zero wakeups when paused or reduced motion)

private struct HUDAnimatedFanIcon: View {
    let rpm: Double
    let size: CGFloat
    let tint: Color
    let suppressMotion: Bool

    var body: some View {
        if suppressMotion || rpm <= 10 {
            Image(systemName: "fanblades.fill")
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(tint)
        } else {
            let degreesPerSecond = min(540.0, max(90.0, (rpm / 1000.0) * 110.0))
            TimelineView(.periodic(from: .now, by: 1.0 / 30.0)) { context in
                let angle = (context.date.timeIntervalSinceReferenceDate * degreesPerSecond)
                    .truncatingRemainder(dividingBy: 360.0)
                Image(systemName: "fanblades.fill")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(tint)
                    .rotationEffect(.degrees(angle))
            }
        }
    }
}
