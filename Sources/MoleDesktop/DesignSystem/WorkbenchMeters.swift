import SwiftUI

public struct CapacitySegment: Identifiable, Sendable {
    public let id: String, label: String, bytes: Int64, tint: Color
    public init(id: String, label: String, bytes: Int64, tint: Color) {
        self.id = id; self.label = label; self.bytes = bytes; self.tint = tint
    }
}

/// Proportional capacity ribbon drawn via Canvas (zero GeometryReader layout churn).
public struct SegmentedCapacityBar: View {
    private let totalBytes: Int64, segments: [CapacitySegment], height: CGFloat
    public init(totalBytes: Int64, segments: [CapacitySegment], height: CGFloat = 10) {
        self.totalBytes = max(1, totalBytes); self.segments = segments; self.height = height
    }

    public var body: some View {
        Canvas { ctx, size in
            let r = min(4, size.height * 0.4)
            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: r), with: .color(WorkbenchPalette.inset))
            let active = segments.filter { $0.bytes > 0 }
            let gap: CGFloat = 2
            let usable = max(0, size.width - CGFloat(max(0, active.count - 1)) * gap)
            var x: CGFloat = 0
            for (i, seg) in active.enumerated() {
                let frac = min(1.0, max(0.0, Double(seg.bytes) / Double(totalBytes)))
                let w = min(max(2, usable * CGFloat(frac)), max(0, size.width - x))
                if w > 0 {
                    ctx.fill(Path(roundedRect: CGRect(x: x, y: 0, width: w, height: size.height), cornerRadius: r * 0.75), with: .color(seg.tint))
                    x += w + (i < active.count - 1 ? gap : 0)
                }
            }
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(segments.map(\.label).joined(separator: ", "))
    }
}

/// Straight-segment telemetry sparkline without fabricated spline peaks.
public struct CompactSparkline: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let values: [Double], tint: Color, fillTint: Color, height: CGFloat
    public init(values: [Double], tint: Color = WorkbenchPalette.accent, fillTint: Color = WorkbenchPalette.selection, height: CGFloat = 28) {
        self.values = values; self.tint = tint; self.fillTint = fillTint; self.height = height
    }

    public var body: some View {
        Canvas { ctx, size in
            guard size.width > 4, size.height > 4, values.count >= 2 else { return }
            let lo = values.min() ?? 0, span = max(0.001, (values.max() ?? 1) - lo)
            let padY: CGFloat = 3, usableH = max(1, size.height - padY * 2)
            let stepX = (size.width - 4) / CGFloat(values.count - 1)
            let pts = values.enumerated().map { i, v in CGPoint(x: CGFloat(i) * stepX, y: padY + (1 - CGFloat((v - lo) / span)) * usableH) }
            var line = Path(); line.move(to: pts[0]); pts.dropFirst().forEach { line.addLine(to: $0) }
            var area = line
            area.addLine(to: CGPoint(x: pts[pts.count - 1].x, y: size.height))
            area.addLine(to: CGPoint(x: pts[0].x, y: size.height)); area.closeSubpath()
            ctx.fill(area, with: .color(fillTint.opacity(0.6)))
            ctx.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            let end = pts[pts.count - 1]
            ctx.fill(Path(ellipseIn: CGRect(x: end.x - 2, y: end.y - 2, width: 4, height: 4)), with: .color(tint))
        }
        .frame(height: height)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: values)
        .accessibilityHidden(true)
    }
}

public struct CoreLoadSample: Identifiable, Sendable {
    public let id: String, isEfficiency: Bool, utilization: Double
    public init(id: String, isEfficiency: Bool, utilization: Double) {
        self.id = id; self.isEfficiency = isEfficiency; self.utilization = min(100, max(0, utilization))
    }
}

/// Hardware-order Apple Silicon P-Core / E-Core vertical load bar grid.
public struct CoreLoadGrid: View {
    private let cores: [CoreLoadSample], barHeight: CGFloat
    public init(cores: [CoreLoadSample], barHeight: CGFloat = 34) { self.cores = cores; self.barHeight = barHeight }

    public var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(cores) { core in
                VStack(spacing: 3) {
                    Canvas { ctx, size in
                        ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 2.5), with: .color(WorkbenchPalette.inset))
                        let h = max(2, size.height * CGFloat(core.utilization / 100.0))
                        let color = core.isEfficiency ? WorkbenchPalette.slate : WorkbenchPalette.accent
                        ctx.fill(Path(roundedRect: CGRect(x: 0, y: size.height - h, width: size.width, height: h), cornerRadius: 2.5), with: .color(color))
                    }
                    .frame(height: barHeight)
                    Text(core.id).font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(WorkbenchPalette.muted)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(core.id) \(Int(core.utilization.rounded())) percent")
            }
        }
    }
}

/// Dual-segment ratio bar contrasting Application Bundle vs. Library Leftovers.
/// Pass `scaleTotalBytes` (e.g. max total bytes in table) to scale bars proportionally across rows.
public struct ResidualRatioBar: View {
    private let appBytes: Int64, leftoverBytes: Int64, scaleTotalBytes: Int64?, height: CGFloat
    public init(appBytes: Int64, leftoverBytes: Int64, scaleTotalBytes: Int64? = nil, height: CGFloat = 6) {
        self.appBytes = max(0, appBytes)
        self.leftoverBytes = max(0, leftoverBytes)
        self.scaleTotalBytes = scaleTotalBytes
        self.height = height
    }

    public var body: some View {
        let total = max(1, appBytes + leftoverBytes)
        let denominator = max(total, scaleTotalBytes ?? total)
        let ratio = Double(leftoverBytes) / Double(total)
        let leftoverTint = ratio >= 0.65 ? WorkbenchPalette.amber : WorkbenchPalette.accent
        SegmentedCapacityBar(totalBytes: denominator, segments: [
            CapacitySegment(id: "app", label: "Application Bundle", bytes: appBytes, tint: WorkbenchPalette.slate),
            CapacitySegment(id: "leftovers", label: "Library Leftovers", bytes: leftoverBytes, tint: leftoverTint)
        ], height: height)
        .accessibilityLabel("Leftovers \(Int((ratio * 100).rounded())) percent of total size")
    }
}

/// D3 protected directory banner: lock reason + neutral high-contrast drill-in guidance
/// (preserves single solid Emerald primary action per viewport).
public struct ProtectedDirectoryBanner: View {
    private let directoryName: String, reason: String
    private let drillInLabel: String
    private let onDrillIn: (() -> Void)?, onRevealInFinder: (() -> Void)?
    public init(
        directoryName: String,
        reason: String,
        drillInLabel: String = "Drill Into Subdirectories",
        onDrillIn: (() -> Void)? = nil,
        onRevealInFinder: (() -> Void)? = nil
    ) {
        self.directoryName = directoryName
        self.reason = reason
        self.drillInLabel = drillInLabel
        self.onDrillIn = onDrillIn
        self.onRevealInFinder = onRevealInFinder
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let buttonShape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "lock.fill").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(WorkbenchPalette.amber)
                Text("\(directoryName) · Protected").workbenchSection().lineLimit(1)
                Spacer()
            }
            Text(reason).workbenchCaption(tint: WorkbenchPalette.secondary).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 6) {
                if let onDrillIn {
                    Button(action: onDrillIn) {
                        Label(drillInLabel, systemImage: "folder")
                            .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            .foregroundStyle(WorkbenchPalette.ink)
                            .frame(maxWidth: .infinity).padding(.horizontal, 10).padding(.vertical, 6)
                            .background(WorkbenchPalette.canvas, in: buttonShape)
                            .overlay(buttonShape.strokeBorder(WorkbenchPalette.outline, lineWidth: 1))
                    }.buttonStyle(.plain)
                }
                if let onRevealInFinder {
                    Button(action: onRevealInFinder) {
                        Label("Reveal in Finder", systemImage: "arrow.up.forward.square")
                            .font(.system(size: 12, weight: .medium)).lineLimit(1)
                            .foregroundStyle(WorkbenchPalette.ink)
                            .frame(maxWidth: .infinity).padding(.horizontal, 10).padding(.vertical, 6)
                            .background(WorkbenchPalette.inset, in: buttonShape)
                    }.buttonStyle(.plain)
                }
            }
        }
        .padding(11)
        .background(WorkbenchPalette.amberSoft, in: shape)
        .overlay(shape.strokeBorder(WorkbenchPalette.amber.opacity(0.35), lineWidth: 1))
    }
}

#Preview("Workbench Meters") {
    VStack(spacing: 12) {
        SegmentedCapacityBar(totalBytes: 512, segments: [
            CapacitySegment(id: "used", label: "Used", bytes: 369, tint: WorkbenchPalette.slate),
            CapacitySegment(id: "reclaim", label: "Reclaimable", bytes: 15, tint: WorkbenchPalette.accent)
        ])
        CompactSparkline(values: [28, 31, 35, 33, 39, 34])
        CoreLoadGrid(cores: [CoreLoadSample(id: "P1", isEfficiency: false, utilization: 62), CoreLoadSample(id: "E1", isEfficiency: true, utilization: 24)])
        ResidualRatioBar(appBytes: 165, leftoverBytes: 835)
        ProtectedDirectoryBanner(directoryName: "Library", reason: "System-managed directory cannot be trashed as a whole.", onDrillIn: {}, onRevealInFinder: {})
    }
    .padding(16).frame(width: 380).background(WorkbenchPalette.canvas)
}
