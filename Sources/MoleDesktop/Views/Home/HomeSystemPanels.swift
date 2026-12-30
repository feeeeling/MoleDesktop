import SwiftUI
import MoleDesktopCore

/// Compact equal-height telemetry row: Network & Disk I/O paired with Power & Thermal.
/// Honestly degrades missing telemetry fields to `—` / `Unavailable` via Core's `TelemetryFieldAvailability`
/// instead of spoofing `0 KB/s` or `"Thermal nominal"` (`R3-20`).
struct HomeSystemRow: View {
    let snapshot: StatusSnapshot

    private var secondaryVolumes: [DiskMetric] {
        let primaryID = snapshot.primaryDisk?.id
        return snapshot.disks.filter { $0.id != primaryID }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 11) {
                networkAndIOPanel.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                powerAndThermalPanel.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .fixedSize(horizontal: false, vertical: true)

            if !secondaryVolumes.isEmpty {
                extraVolumesBar
            }
        }
    }

    private var networkAndIOPanel: some View {
        let netAvail = snapshot.networkThroughputAvailability
        let ioAvail = snapshot.diskIOAvailability

        return WorkbenchSurfaceCard(padding: 12, fill: WorkbenchPalette.surface) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Label("Network & Disk I/O", systemImage: "arrow.up.arrow.down.circle").workbenchSection()
                    Spacer(minLength: 4)
                    if let proxy = snapshot.proxy, proxy.enabled {
                        SemanticStatusPill("\(proxy.type) Proxy", systemImage: "network.badge.shield.half.filled", tone: .neutral)
                    } else if !netAvail.isAvailable && !ioAvail.isAvailable {
                        Text("Unavailable").workbenchCaption(tint: WorkbenchPalette.muted)
                    }
                }

                HStack(spacing: 16) {
                    switch netAvail {
                    case .available(let summary):
                        rateBlock(label: "Net Down", value: ByteFormatting.formatRateMBs(summary.rxRateMBs), icon: "arrow.down")
                        rateBlock(label: "Net Up", value: ByteFormatting.formatRateMBs(summary.txRateMBs), icon: "arrow.up")
                    case .unavailable:
                        rateBlock(label: "Net Down", value: "—", icon: "arrow.down", isUnavailable: true)
                        rateBlock(label: "Net Up", value: "—", icon: "arrow.up", isUnavailable: true)
                    }

                    switch ioAvail {
                    case .available(let io):
                        rateBlock(
                            label: "Disk R / W",
                            value: "\(ByteFormatting.formatRateMBs(io.readRate)) / \(ByteFormatting.formatRateMBs(io.writeRate))",
                            icon: "internaldrive"
                        )
                    case .unavailable:
                        rateBlock(label: "Disk R / W", value: "—", icon: "internaldrive", isUnavailable: true)
                    }
                    Spacer(minLength: 0)
                }

                if let activeNet = snapshot.network?.first(where: { !$0.ip.isEmpty }) {
                    Text("Interface \(activeNet.name) · \(activeNet.ip)")
                        .workbenchCaption(tint: WorkbenchPalette.secondary)
                        .lineLimit(1)
                } else if let reason = netAvail.unavailableReason ?? ioAvail.unavailableReason {
                    Text(reason)
                        .workbenchCaption(tint: WorkbenchPalette.muted)
                        .lineLimit(1)
                        .help(reason)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var powerAndThermalPanel: some View {
        let thermalAvail = snapshot.thermalAvailability

        return WorkbenchSurfaceCard(padding: 12, fill: WorkbenchPalette.surface) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Label("Power & Thermal", systemImage: "bolt.fill").workbenchSection()
                    Spacer(minLength: 4)
                    if let watts = snapshot.thermal?.systemPower, watts > 0 {
                        SemanticStatusPill(String(format: "%.1f W", watts), systemImage: "bolt", tone: .neutral)
                    }
                }

                HStack(spacing: 8) {
                    if let battery = snapshot.batteries?.first {
                        Image(systemName: "battery.100").font(.system(size: 12, weight: .medium)).foregroundStyle(WorkbenchPalette.accent)
                        Text(battery.status ?? "Battery").workbenchBody(weight: .medium)
                        if let left = battery.timeLeft, !left.isEmpty { Text("· \(left)").workbenchCaption() }
                        Spacer()
                        if let pct = battery.percent {
                            Text(String(format: "%.0f%%", pct)).workbenchMonoMetric(.section, tint: WorkbenchPalette.ink)
                        }
                    } else {
                        Image(systemName: "powerplug").font(.system(size: 12, weight: .medium)).foregroundStyle(WorkbenchPalette.secondary)
                        Text("AC Power").workbenchBody(weight: .medium)
                        Spacer()
                    }
                }

                HStack(spacing: 10) {
                    switch thermalAvail {
                    case .available(let thermal):
                        if let cpuTemp = thermal.cpuTemp, cpuTemp > 0 {
                            Text(String(format: "CPU %.0f°C", cpuTemp))
                        } else if let pressure = thermal.thermalPressure, !pressure.isEmpty {
                            Text("Thermal \(pressure)")
                        } else {
                            Text("CPU —")
                        }
                        if let gpuTemp = thermal.gpuTemp, gpuTemp > 0 {
                            Text(String(format: "GPU %.1f°C", gpuTemp))
                        }
                        if let fan = thermal.fanSpeed {
                            Text(fan > 0 ? String(format: "Fan %.0f RPM", fan) : "Fans Silent")
                        }
                    case .unavailable(let reason):
                        Text("Thermal sensors unavailable (—)")
                            .foregroundStyle(WorkbenchPalette.muted)
                            .help(reason)
                    }
                    Spacer(minLength: 4)
                    if let cycles = snapshot.batteries?.first?.cycleCount, cycles > 0 {
                        Text("\(cycles) cycles")
                    }
                }
                .workbenchCaption()
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var extraVolumesBar: some View {
        WorkbenchSurfaceCard(padding: 10, fill: WorkbenchPalette.surface) {
            HStack(spacing: 14) {
                Label("External Volumes", systemImage: "externaldrive").workbenchCaption(weight: .semibold, tint: WorkbenchPalette.secondary)
                ForEach(secondaryVolumes) { disk in
                    HStack(spacing: 6) {
                        Text(disk.displayName).workbenchCaption(weight: .medium, tint: WorkbenchPalette.ink)
                        Text("\(ByteFormatting.format(disk.free)) free").workbenchCaption()
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func rateBlock(label: String, value: String, icon: String, isUnavailable: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 9.5, weight: .medium))
                Text(label)
            }
            .workbenchCaption()
            Text(value)
                .workbenchMonoMetric(.compact, tint: isUnavailable ? WorkbenchPalette.muted : WorkbenchPalette.ink)
                .lineLimit(1)
        }
    }
}
