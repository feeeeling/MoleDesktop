import SwiftUI
import MoleDesktopCore

/// Primary capacity overview ribbon with strictly closed accounting (Used / Reclaimable / Available)
/// paired with the live System Health score summary.
struct HomeCapacityOverviewBand: View {
    let snapshot: StatusSnapshot
    let reclaimableBytes: Int64
    let hasScannedClean: Bool
    let onOpenCaches: () -> Void
    let onOpenDiskMap: () -> Void

    private var healthTone: WorkbenchStatusTone {
        if snapshot.healthScore >= 80 { return .healthy }
        if snapshot.healthScore >= 65 { return .caution }
        return .danger
    }

    private var healthIcon: String {
        if snapshot.healthScore >= 80 { return "checkmark.circle.fill" }
        if snapshot.healthScore >= 65 { return "exclamationmark.triangle.fill" }
        return "xmark.octagon.fill"
    }

    private var healthPillLabel: String {
        if reclaimableBytes > 0 {
            return "\(ByteFormatting.format(reclaimableBytes)) Reclaimable"
        }
        if snapshot.healthScore >= 80 { return "Healthy" }
        if snapshot.healthScore >= 65 { return "Attention" }
        return "Needs Action"
    }

    var body: some View {
        WorkbenchSurfaceCard(padding: 13, fill: WorkbenchPalette.surface) {
            HStack(alignment: .center, spacing: 18) {
                capacitySection
                    .frame(maxWidth: .infinity, alignment: .leading)

                HairlineDivider(.vertical)
                    .frame(height: 58)

                healthSummarySection
                    .frame(width: 248, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private var capacitySection: some View {
        if let disk = snapshot.primaryDisk {
            let safeReclaimable = min(disk.used, max(0, reclaimableBytes))
            let activeUsed = max(0, disk.used - safeReclaimable)
            let segments: [CapacitySegment] = [
                CapacitySegment(id: "used", label: "Used \(ByteFormatting.format(activeUsed))", bytes: activeUsed, tint: WorkbenchPalette.slate),
                CapacitySegment(id: "reclaim", label: "Safely Reclaimable \(ByteFormatting.format(safeReclaimable))", bytes: safeReclaimable, tint: WorkbenchPalette.accent)
            ]

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 8) {
                    Text(disk.displayName).workbenchSection()
                    Text(disk.fstype.uppercased()).workbenchCaption()
                    if let smart = disk.smartStatus, !smart.isEmpty {
                        SemanticStatusPill("SMART \(smart)", systemImage: "checkmark.shield", tone: .healthy)
                    }
                    Text("· \(ByteFormatting.format(disk.free)) free of \(ByteFormatting.format(disk.total))")
                        .workbenchCaption(weight: .medium, tint: WorkbenchPalette.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button(action: onOpenDiskMap) {
                        Label("Disk Map", systemImage: "chart.pie")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(WorkbenchPalette.accentText)
                    }
                    .buttonStyle(.plain)
                }

                SegmentedCapacityBar(totalBytes: disk.total, segments: segments, height: 9)

                HStack(spacing: 14) {
                    legendDot(color: WorkbenchPalette.slate, label: "Used", value: ByteFormatting.format(activeUsed))
                    if safeReclaimable > 0 {
                        Button(action: onOpenCaches) {
                            legendDot(color: WorkbenchPalette.accent, label: "Reclaimable", value: ByteFormatting.format(safeReclaimable))
                        }
                        .buttonStyle(.plain)
                    } else if !hasScannedClean {
                        Button(action: onOpenCaches) {
                            Text("Preview Clean to measure caches")
                                .workbenchCaption(weight: .medium, tint: WorkbenchPalette.accentText)
                        }
                        .buttonStyle(.plain)
                    }
                    legendDot(color: WorkbenchPalette.inset, label: "Available", value: ByteFormatting.format(disk.free), bordered: true)
                    Spacer(minLength: 4)
                    if let trash = snapshot.trashSize, trash > 0 {
                        Text("Trash \(ByteFormatting.format(trash))").workbenchCaption()
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("Primary Volume").workbenchSection()
                Text("Volume capacity telemetry is currently unavailable.").workbenchCaption()
            }
        }
    }

    private var healthSummarySection: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text("Health Score").workbenchCaption(weight: .medium, tint: WorkbenchPalette.secondary).lineLimit(1)
                Spacer(minLength: 4)
                SemanticStatusPill(healthPillLabel, systemImage: healthIcon, tone: healthTone)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(snapshot.healthScore)").workbenchMonoMetric(.hero, tint: WorkbenchPalette.ink)
                Text("/ 100").workbenchCaption(weight: .medium)
                Text("·").workbenchCaption()
                Text(snapshot.healthScore >= 80 ? "Healthy" : "Attention")
                    .workbenchCaption(weight: .semibold, tint: healthTone == .healthy ? WorkbenchPalette.accentText : WorkbenchPalette.amber)
                Spacer(minLength: 0)
            }
            Text(snapshot.procs > 0 ? "\(snapshot.host) · \(ByteFormatting.formatCount(snapshot.procs)) processes" : snapshot.host)
                .workbenchCaption()
                .lineLimit(1)
        }
    }

    private func legendDot(color: Color, label: String, value: String, bordered: Bool = false) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(color)
                .overlay(
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .strokeBorder(bordered ? WorkbenchPalette.outline.opacity(0.6) : .clear, lineWidth: 1)
                )
                .frame(width: 9, height: 9)
            Text(label).workbenchCaption()
            Text(value).workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink)
        }
    }
}
