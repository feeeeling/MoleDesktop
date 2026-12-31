import SwiftUI
import MoleDesktopCore

/// Row 2: 4-card equal-width Environment Telemetry Ribbon (Disk I/O, Network & Proxy, Battery & Power, Thermal & Fan).
/// Honestly degrades unavailable telemetry fields to `—` via `TelemetryFieldAvailability` (`R3-20`).
struct HomeSystemRow: View {
    let snapshot: StatusSnapshot

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }

    private var secondaryVolumes: [DiskMetric] {
        let primaryID = snapshot.primaryDisk?.id
        return snapshot.disks.filter { $0.id != primaryID }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                diskIOCard
                networkProxyCard
                batteryPowerCard
                thermalFanCard
            }
            .frame(height: 78)

            if !secondaryVolumes.isEmpty {
                extraVolumesBar
            }
        }
    }

    private var diskIOCard: some View {
        let ioAvail = snapshot.diskIOAvailability
        return metricStripCard(
            title: l10n.tr("磁盘读写", "Disk I/O"),
            icon: "internaldrive",
            tone: .data,
            primaryValue: {
                switch ioAvail {
                case .available(let io):
                    return "R \(ByteFormatting.formatRateMBs(io.readRate)) · W \(ByteFormatting.formatRateMBs(io.writeRate))"
                case .unavailable:
                    return "—"
                }
            }(),
            subtitle: {
                if let smart = snapshot.primaryDisk?.smartStatus, !smart.isEmpty {
                    return "APFS · SMART \(L10n.smartStatus(smart, l10n.resolved))"
                }
                return ioAvail.unavailableReason ?? "APFS SSD"
            }(),
            badgeText: nil
        )
    }

    private var networkProxyCard: some View {
        let netAvail = snapshot.networkThroughputAvailability
        let activeNet = snapshot.network?.first(where: { !$0.ip.isEmpty })
        let proxyBadge: String? = {
            if let proxy = snapshot.proxy, proxy.enabled {
                return l10n.tr("代理已开启", "\(proxy.type) Proxy")
            }
            return l10n.tr("直连", "Direct")
        }()

        return metricStripCard(
            title: l10n.tr("网络与代理", "Network & Proxy"),
            icon: "network",
            tone: .connection,
            primaryValue: {
                switch netAvail {
                case .available(let net):
                    return "↓ \(ByteFormatting.formatRateMBs(net.rxRateMBs)) · ↑ \(ByteFormatting.formatRateMBs(net.txRateMBs))"
                case .unavailable:
                    return "—"
                }
            }(),
            subtitle: activeNet.map { "\($0.name) · \($0.ip)" } ?? (netAvail.unavailableReason ?? "—"),
            badgeText: proxyBadge
        )
    }

    private var batteryPowerCard: some View {
        let battery = snapshot.batteries?.first
        let primaryVal: String = {
            if let pct = battery?.percent {
                let statusText: String = {
                    let raw = (battery?.status ?? "").lowercased()
                    if raw.contains("charg") { return l10n.tr("充电中", "Charging") }
                    if raw.contains("full") { return l10n.tr("已充满", "Full") }
                    return l10n.tr("使用电池", "On Battery")
                }()
                return String(format: "%.0f%% · %@", pct, statusText)
            }
            return l10n.tr("外接电源", "AC Power")
        }()
        let subtitle: String = {
            var parts: [String] = []
            if let cycles = battery?.cycleCount, cycles > 0 {
                parts.append(l10n.tr("\(cycles) 次循环", "\(cycles) cycles"))
            }
            if let health = battery?.health, !health.isEmpty {
                let localizedHealth = l10n.isChinese
                    ? health.replacingOccurrences(of: "Normal", with: "健康").replacingOccurrences(of: "Good", with: "良好")
                    : health
                parts.append(localizedHealth)
            }
            return parts.isEmpty ? l10n.tr("电源状态正常", "Power nominal") : parts.joined(separator: " · ")
        }()

        return metricStripCard(
            title: l10n.tr("电池与电源", "Battery & Power"),
            icon: "bolt.batteryblock.fill",
            tone: .settings,
            primaryValue: primaryVal,
            subtitle: subtitle,
            badgeText: nil
        )
    }

    private var thermalFanCard: some View {
        let thermalAvail = snapshot.thermalAvailability
        let primaryVal: String = {
            switch thermalAvail {
            case .available(let t):
                var parts: [String] = []
                if let cpu = t.cpuTemp, cpu > 0 {
                    parts.append(String(format: "SoC %.0f°C", cpu))
                }
                if let watts = t.systemPower, watts > 0 {
                    parts.append(String(format: "%.1f W", watts))
                }
                return parts.isEmpty ? "—" : parts.joined(separator: " · ")
            case .unavailable:
                return "—"
            }
        }()
        let subtitle: String = {
            switch thermalAvail {
            case .available(let t):
                if let fan = t.fanSpeed {
                    return fan > 0
                        ? l10n.tr(String(format: "风扇 %.0f RPM", fan), String(format: "Fan %.0f RPM", fan))
                        : l10n.tr("风扇静音 · 散热良好", "Fans silent · Cool")
                }
                return l10n.tr("散热正常", "Thermal nominal")
            case .unavailable(let reason):
                return reason
            }
        }()

        return metricStripCard(
            title: l10n.tr("温度与散热", "Thermal & Fan"),
            icon: "thermometer.medium",
            tone: .system,
            primaryValue: primaryVal,
            subtitle: subtitle,
            badgeText: nil
        )
    }

    private func metricStripCard(
        title: String,
        icon: String,
        tone: PrismGlyphTone,
        primaryValue: String,
        subtitle: String,
        badgeText: String?
    ) -> some View {
        TelemetryStripCard(
            title: title,
            icon: icon,
            tone: tone,
            primaryValue: primaryValue,
            subtitle: subtitle,
            badgeText: badgeText
        )
    }

    private var extraVolumesBar: some View {
        PrismCard(padding: 10, cornerRadius: MeridianMetrics.blockRadius) {
            HStack(spacing: 14) {
                Label(l10n.tr("外置磁盘卷", "External Volumes"), systemImage: "externaldrive")
                    .workbenchCaption(weight: .semibold, tint: theme.inkSecondary)
                ForEach(secondaryVolumes) { disk in
                    HStack(spacing: 6) {
                        Text(disk.displayName).workbenchCaption(weight: .semibold, tint: theme.inkPrimary)
                        Text(l10n.tr("可用 \(ByteFormatting.format(disk.free))", "\(ByteFormatting.format(disk.free)) free"))
                            .workbenchCaption()
                            .contentTransition(.numericText())
                            .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: disk.free)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

/// Individual environment telemetry card with rolling numeric figures and a restrained
/// optical rim hover highlight (zero scaling, zero layout shift).
private struct TelemetryStripCard: View {
    let title: String
    let icon: String
    let tone: PrismGlyphTone
    let primaryValue: String
    let subtitle: String
    let badgeText: String?

    @Environment(\.meridianTheme) private var theme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @State private var isHovered = false

    private var suppressMotion: Bool { reduceMotion || isOffscreenCapture }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: MeridianMetrics.cardRadius, style: .continuous)
        let strokeWidth: CGFloat = contrast == .increased ? 1.0 : max(0.75, 1.0 / max(displayScale, 1.0))
        let hoverBorder: Color = contrast == .increased
            ? theme.primaryFill.opacity(0.72)
            : (theme.isDark ? Color.white.opacity(0.18) : theme.controlBorder.opacity(0.58))

        PrismCard(padding: 11, cornerRadius: MeridianMetrics.cardRadius, fillHeight: true) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.primaryInk)
                    Text(title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isHovered ? theme.inkPrimary : theme.inkSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let badgeText {
                        Text(badgeText)
                            .font(.system(size: 9.8, weight: .semibold))
                            .foregroundStyle(theme.primaryInk)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(theme.primarySoft, in: Capsule(style: .continuous))
                            .lineLimit(1)
                    }
                }
                .frame(height: 17, alignment: .leading)

                Text(primaryValue)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(primaryValue == "—" ? theme.inkTertiary : theme.inkPrimary)
                    .contentTransition(.numericText())
                    .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: primaryValue)
                    .lineLimit(1)
                    .minimumScaleFactor(0.86)
                    .frame(height: 18, alignment: .leading)

                Text(subtitle)
                    .font(.system(size: 10.2, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.inkTertiary)
                    .contentTransition(.numericText())
                    .animation(WorkbenchMotion.dataMeter(reduceMotion: suppressMotion), value: subtitle)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(height: 14, alignment: .leading)
            }
        }
        .overlay(
            shape.strokeBorder(isHovered ? hoverBorder : .clear, lineWidth: strokeWidth)
        )
        .frame(maxWidth: .infinity)
        .contentShape(shape)
        .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: suppressMotion), value: isHovered)
        .onHover { entering in
            isHovered = entering
        }
    }
}
