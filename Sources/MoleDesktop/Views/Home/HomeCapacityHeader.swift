import SwiftUI
import MoleDesktopCore

/// Quiet top header bar for the Home workbench: hardware identity + lightweight primary actions.
struct HomeHeaderBar: View {
    let hardware: HardwareInfo
    let uptime: String
    let lastUpdatedAt: Date?
    let isBasicTelemetryMode: Bool
    let isRefreshing: Bool
    let onPreviewClean: () -> Void
    let onRefresh: () -> Void
    let onOpenPalette: () -> Void

    init(
        hardware: HardwareInfo,
        uptime: String,
        lastUpdatedAt: Date? = nil,
        isBasicTelemetryMode: Bool,
        isRefreshing: Bool,
        onPreviewClean: @escaping () -> Void,
        onRefresh: @escaping () -> Void,
        onOpenPalette: @escaping () -> Void
    ) {
        self.hardware = hardware
        self.uptime = uptime
        self.lastUpdatedAt = lastUpdatedAt
        self.isBasicTelemetryMode = isBasicTelemetryMode
        self.isRefreshing = isRefreshing
        self.onPreviewClean = onPreviewClean
        self.onRefresh = onRefresh
        self.onOpenPalette = onOpenPalette
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("System Overview").workbenchTitle()
                    if isBasicTelemetryMode {
                        SemanticStatusPill("Basic Telemetry", systemImage: "waveform.path.ecg", tone: .neutral)
                            .help("Native Mach/sysctl fallback telemetry; install Mole CLI for full hardware sensors.")
                    }
                }
                Text(compactHardwareSummary)
                    .workbenchCaption(tint: WorkbenchPalette.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Button(action: onRefresh) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .medium))
                        Text("Refresh").font(.system(size: 12, weight: .medium))
                        KeycapHint("⌘R")
                    }
                    .foregroundStyle(WorkbenchPalette.ink)
                    .padding(.horizontal, 9).frame(height: 28)
                    .background(WorkbenchPalette.inset, in: RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isRefreshing)
                .help("Refresh system telemetry (⌘R)")
                .accessibilityLabel("Refresh system telemetry")

                Button(action: onPreviewClean) {
                    Label("Preview Clean", systemImage: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(WorkbenchPalette.onAction)
                        .padding(.horizontal, 11).frame(height: 28)
                        .background(
                            WorkbenchPalette.actionFill,
                            in: RoundedRectangle(cornerRadius: WorkbenchMetrics.controlRadius, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .help("Preview safely reclaimable caches")

                WorkbenchGlobalToolbarCluster(onOpenPalette: onOpenPalette)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(WorkbenchPalette.surface)
    }

    private static let sampleTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private var compactHardwareSummary: String {
        let model = hardware.model
            .replacingOccurrences(of: ", M4 Pro,", with: ",")
            .replacingOccurrences(of: ", M3 Pro,", with: ",")
            .replacingOccurrences(of: ", M4 Max,", with: ",")
        let cpu = hardware.cpuModel
            .replacingOccurrences(of: "-core CPU", with: "C CPU")
            .replacingOccurrences(of: "-core GPU", with: "C GPU")
        let os = hardware.osVersion.components(separatedBy: " (").first ?? hardware.osVersion
        let sampleSuffix = lastUpdatedAt.map { " · Sampled \(Self.sampleTimeFormatter.string(from: $0))" } ?? ""
        return "\(model) · \(cpu) · \(os) · Uptime \(uptime)\(sampleSuffix)"
    }
}
