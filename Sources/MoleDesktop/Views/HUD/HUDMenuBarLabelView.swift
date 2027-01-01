import SwiftUI
import AppKit
import MoleDesktopCore

/// Multi-style macOS Menu Bar status label supporting all 5 `MenuBarDisplayLayout` modes:
/// `.legacySingleLine`, `.dualLineCompact`, `.thermalAndFan`, `.microRing`, and `.iconOnly`,
/// with threshold severity colorization, Keep-Awake / System-Awake micro-badges, and jitter-free monospaced digits.
struct HUDMenuBarLabelView: View {
    let telemetry: TelemetryStore
    let thermalFan: ThermalFanStore
    let keepAwake: KeepAwakeStore
    let preferences: HUDPreferencesStore

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    init(
        telemetry: TelemetryStore,
        thermalFan: ThermalFanStore,
        keepAwake: KeepAwakeStore,
        preferences: HUDPreferencesStore
    ) {
        self.telemetry = telemetry
        self.thermalFan = thermalFan
        self.keepAwake = keepAwake
        self.preferences = preferences
    }

    init(state: AppState) {
        self.telemetry = state.telemetry
        self.thermalFan = state.thermalFan
        self.keepAwake = state.keepAwake
        self.preferences = state.hudPreferences
    }

    private var config: MenuBarDisplayConfig { preferences.menuBarConfig }
    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }

    var body: some View {
        let display = telemetry.menuBarDisplayContent(
            config: config,
            thermal: thermalFan.snapshot,
            unit: preferences.temperatureUnit
        )
        let severityColor = color(for: display.severity)

        HStack(spacing: 4.5) {
            switch config.layout {
            case .iconOnly:
                iconOnlyContent(severityColor: severityColor)

            case .legacySingleLine:
                legacySingleLineContent(
                    text: display.topLine,
                    severityColor: severityColor
                )

            case .dualLineCompact:
                dualLineCompactContent(
                    topLine: display.topLine,
                    bottomLine: display.bottomLine ?? "RAM —%",
                    severityColor: severityColor
                )

            case .thermalAndFan:
                thermalAndFanContent(
                    tempLine: display.topLine,
                    fanLine: display.bottomLine,
                    severityColor: severityColor
                )

            case .microRing:
                microRingContent(
                    topLine: display.topLine,
                    severityColor: severityColor
                )
            }
        }
        .padding(.horizontal, 4)
        .frame(height: 22, alignment: .center)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary(display: display))
    }

    // MARK: - 1. Icon Only

    private func iconOnlyContent(severityColor: Color) -> some View {
        let awakeActive = keepAwake.isAnyAwakeActive
        return ZStack(alignment: .topTrailing) {
            Image(systemName: leadingIconName(defaultSymbol: "sparkle"))
                .font(.system(size: 12.5, weight: awakeActive ? .semibold : .medium))
                .foregroundStyle(awakeActive ? awakeTint : severityColor)

            if config.showKeepAwakeBadge && awakeActive {
                Circle()
                    .fill(awakeTint)
                    .frame(width: 4.5, height: 4.5)
                    .offset(x: 2.5, y: -1.5)
            }
        }
    }

    // MARK: - 2. Legacy Single Line

    private func legacySingleLineContent(text: String, severityColor: Color) -> some View {
        HStack(spacing: 4) {
            leadingStatusGlyph(defaultSymbol: "sparkle", severityColor: severityColor)
            if !text.isEmpty {
                Text(text)
                    .font(.system(size: 11.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(severityColor)
                    .lineLimit(1)
            }
            awakeMicroBadgeIfNeeded()
        }
    }

    // MARK: - 3. Dual-Line Compact (Centered cleanly within 22pt menu bar height)

    private func dualLineCompactContent(
        topLine: String,
        bottomLine: String,
        severityColor: Color
    ) -> some View {
        let cpuSev = config.colorizeByThreshold
            ? config.thresholds.severityForCPU(telemetry.snapshot.cpu.usage)
            : .normal
        let ramSev = config.colorizeByThreshold
            ? config.thresholds.severityForMemory(telemetry.snapshot.memory.usedPercent)
            : .normal

        return HStack(spacing: 4.5) {
            leadingStatusGlyph(defaultSymbol: "sparkle", severityColor: severityColor)

            VStack(alignment: .leading, spacing: -1.0) {
                Text(topLine)
                    .font(.system(size: 8.6, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(color(for: cpuSev))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Text(bottomLine)
                    .font(.system(size: 8.6, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ramSev == .normal ? Color.primary.opacity(0.76) : color(for: ramSev))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .frame(height: 19, alignment: .center)

            awakeMicroBadgeIfNeeded()
        }
    }

    // MARK: - 4. Thermal & Fan RPM

    private func thermalAndFanContent(
        tempLine: String,
        fanLine: String?,
        severityColor: Color
    ) -> some View {
        let isManualFan = !thermalFan.mode.isAutomatic
        let hasFan = fanLine != nil && !(fanLine?.isEmpty ?? true)

        return HStack(spacing: 4.5) {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: hasFan ? "fanblades.fill" : "thermometer.medium")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isManualFan ? Color(nsColor: .systemTeal) : severityColor)

                if isManualFan {
                    Circle()
                        .fill(Color(nsColor: .systemOrange))
                        .frame(width: 4, height: 4)
                        .offset(x: 1.5, y: 1.5)
                }
            }

            if let fanLine, !fanLine.isEmpty {
                VStack(alignment: .leading, spacing: -1.0) {
                    Text(tempLine)
                        .font(.system(size: 8.8, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(severityColor)
                        .lineLimit(1)

                    Text(fanLine)
                        .font(.system(size: 8.4, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isManualFan ? Color(nsColor: .systemTeal) : Color.primary.opacity(0.74))
                        .lineLimit(1)
                }
                .frame(height: 19, alignment: .center)
            } else {
                Text(tempLine)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(severityColor)
                    .lineLimit(1)
            }

            awakeMicroBadgeIfNeeded()
        }
    }

    // MARK: - 5. Micro Ring Gauge (Status Trio inspired concentric dual-arc indicator)

    private func microRingContent(topLine: String, severityColor: Color) -> some View {
        let cpuFraction = min(1.0, max(0.0, telemetry.snapshot.cpu.usage / 100.0))
        let ramFraction = min(1.0, max(0.0, telemetry.snapshot.memory.usedPercent / 100.0))
        let cpuSev = config.colorizeByThreshold
            ? config.thresholds.severityForCPU(telemetry.snapshot.cpu.usage)
            : .normal
        let ramSev = config.colorizeByThreshold
            ? config.thresholds.severityForMemory(telemetry.snapshot.memory.usedPercent)
            : .normal

        return HStack(spacing: 4) {
            MenuBarMicroRingGauge(
                outerFraction: cpuFraction,
                innerFraction: ramFraction,
                outerColor: color(for: cpuSev),
                innerColor: ramSev == .normal ? Color.primary.opacity(0.68) : color(for: ramSev),
                suppressMotion: suppressMotion
            )

            Text(topLine)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(severityColor)
                .lineLimit(1)

            awakeMicroBadgeIfNeeded()
        }
    }

    // MARK: - Shared Glyphs & Severity Helpers

    private func leadingIconName(defaultSymbol: String) -> String {
        if config.showKeepAwakeBadge {
            if keepAwake.isActive { return "sun.max.fill" }
            if keepAwake.isSystemAwakeActive { return "cup.and.saucer.fill" }
        }
        return defaultSymbol
    }

    private func leadingStatusGlyph(defaultSymbol: String, severityColor: Color) -> some View {
        let showAwake = config.showKeepAwakeBadge && keepAwake.isAnyAwakeActive
        return Image(systemName: showAwake ? leadingIconName(defaultSymbol: defaultSymbol) : defaultSymbol)
            .font(.system(size: 11, weight: showAwake ? .semibold : .regular))
            .foregroundStyle(showAwake ? awakeTint : severityColor)
    }

    @ViewBuilder
    private func awakeMicroBadgeIfNeeded() -> some View {
        if config.showKeepAwakeBadge
            && keepAwake.isAnyAwakeActive
            && (config.layout == .thermalAndFan || config.layout == .microRing)
        {
            Image(systemName: keepAwake.isActive ? "sun.max.fill" : "cup.and.saucer.fill")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(awakeTint)
        }
    }

    private var awakeTint: Color {
        Color(nsColor: .systemOrange)
    }

    private func color(for severity: MenuBarMetricSeverity) -> Color {
        guard config.colorizeByThreshold else { return .primary }
        switch severity {
        case .normal:
            return .primary
        case .warning:
            return Color(nsColor: .systemOrange)
        case .critical:
            return Color(nsColor: .systemRed)
        }
    }

    private func accessibilitySummary(
        display: (topLine: String, bottomLine: String?, severity: MenuBarMetricSeverity)
    ) -> String {
        var parts = ["MoleDesktop"]
        if !display.topLine.isEmpty {
            parts.append(display.topLine)
        }
        if let bottom = display.bottomLine, !bottom.isEmpty {
            parts.append(bottom)
        }
        if keepAwake.isActive {
            parts.append("Keep Screen On")
        } else if keepAwake.isSystemAwakeActive {
            parts.append("Keep System Awake")
        }
        return parts.joined(separator: ", ")
    }
}

/// Precision 16×16 dual-arc micro gauge for `.microRing` menu bar layout:
/// - Outer 270° arc tracks CPU utilization
/// - Inner 270° arc tracks Unified Memory utilization
private struct MenuBarMicroRingGauge: View {
    let outerFraction: Double
    let innerFraction: Double
    let outerColor: Color
    let innerColor: Color
    let suppressMotion: Bool

    var body: some View {
        let arcSpan: Double = 270.0 / 360.0
        let outerTrim = max(0.03, arcSpan * min(1.0, max(0.0, outerFraction)))
        let innerTrim = max(0.03, arcSpan * min(1.0, max(0.0, innerFraction)))

        ZStack {
            // Outer CPU track & fill
            Circle()
                .trim(from: 0, to: arcSpan)
                .stroke(Color.primary.opacity(0.20), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                .rotationEffect(.degrees(135))
                .frame(width: 15, height: 15)

            Circle()
                .trim(from: 0, to: outerTrim)
                .stroke(outerColor, style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                .rotationEffect(.degrees(135))
                .frame(width: 15, height: 15)

            // Inner Memory track & fill
            Circle()
                .trim(from: 0, to: arcSpan)
                .stroke(Color.primary.opacity(0.16), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                .rotationEffect(.degrees(135))
                .frame(width: 9.5, height: 9.5)

            Circle()
                .trim(from: 0, to: innerTrim)
                .stroke(innerColor, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                .rotationEffect(.degrees(135))
                .frame(width: 9.5, height: 9.5)
        }
        .frame(width: 17, height: 17)
        .animation(suppressMotion ? nil : .easeOut(duration: 0.25), value: outerFraction)
        .animation(suppressMotion ? nil : .easeOut(duration: 0.25), value: innerFraction)
        .accessibilityHidden(true)
    }
}
