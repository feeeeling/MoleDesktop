import SwiftUI
import MoleDesktopCore

public struct CapacitySegment: Identifiable, Sendable {
    public let id: String
    public let label: String
    public let bytes: Int64
    public let tint: Color

    public init(id: String, label: String, bytes: Int64, tint: Color) {
        self.id = id
        self.label = label
        self.bytes = bytes
        self.tint = tint
    }
}

/// 240° Meridian Health Arc Gauge (Spec §2.3 Stage 1) with spring entrance sweep,
/// rolling `.numericText` score, 13 reactive precision ticks, and delicate specular gloss.
public struct HealthMeridianGauge: View {
    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    private let score: Int
    private let size: CGFloat
    private let strokeWidth: CGFloat

    @State private var displayedScore: Double = 0
    @State private var hasAppeared = false

    public init(score: Int, size: CGFloat = 110, strokeWidth: CGFloat = 9.5) {
        self.score = min(100, max(0, score))
        self.size = size
        self.strokeWidth = strokeWidth
    }

    private var effectiveScore: Double {
        (reduceMotion || isOffscreenCapture) ? Double(score) : displayedScore
    }

    private var arcColor: Color {
        if score >= 80 { return theme.primaryFill }
        if score >= 60 { return theme.warningFill }
        return theme.dangerFill
    }

    private var labelColor: Color {
        if score >= 80 { return theme.primaryInk }
        if score >= 60 { return theme.warningInk }
        return theme.dangerInk
    }

    public var body: some View {
        let fraction = max(0, min(1, effectiveScore / 100.0))
        let activeTicks = Int((fraction * 12.0).rounded())

        ZStack {
            // Track Arc
            Circle()
                .trim(from: 0, to: 240.0 / 360.0)
                .stroke(theme.inset, style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round))
                .rotationEffect(.degrees(150))

            // Primary Value Arc
            Circle()
                .trim(from: 0, to: (240.0 / 360.0) * fraction)
                .stroke(arcColor, style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round))
                .rotationEffect(.degrees(150))

            // Restrained Specular Highlight Sheen (optical polish, zero neon bloom)
            if fraction > 0.02 {
                Circle()
                    .trim(from: 0.008, to: max(0.008, (240.0 / 360.0) * fraction - 0.008))
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(theme.isDark ? 0.24 : 0.30),
                                Color.white.opacity(0.04)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        style: StrokeStyle(lineWidth: max(1.5, strokeWidth * 0.34), lineCap: .round)
                    )
                    .rotationEffect(.degrees(150))
            }

            // 13 Precision Radial Ticks
            if size >= 84 {
                ForEach(0..<13, id: \.self) { tick in
                    let isActive = tick <= activeTicks
                    Rectangle()
                        .fill(isActive ? arcColor.opacity(0.62) : theme.inkTertiary.opacity(0.26))
                        .frame(width: 1.5, height: tick % 3 == 0 ? 5 : 3)
                        .offset(y: -(size / 2 - strokeWidth - 5))
                        .rotationEffect(.degrees(-120 + Double(tick) * 20))
                        .animation(
                            WorkbenchMotion.dataMeter(reduceMotion: reduceMotion),
                            value: isActive
                        )
                }
            }

            VStack(spacing: 1) {
                Text("\(score)")
                    .font(.system(size: size * 0.31, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(theme.inkPrimary)
                    .contentTransition(.numericText(value: Double(score)))
                    .animation(WorkbenchMotion.dataMeter(reduceMotion: reduceMotion), value: score)
                if size >= 78 {
                    Text(l10n.tr("健康分", "HEALTH"))
                        .font(.system(size: max(8, size * 0.085), weight: .bold))
                        .tracking(l10n.isChinese ? 0.2 : 0.7)
                        .foregroundStyle(labelColor)
                }
            }
            .offset(y: size >= 78 ? 2 : 0)
        }
        .frame(width: size, height: size)
        .onAppear {
            guard !hasAppeared else { return }
            hasAppeared = true
            if reduceMotion || isOffscreenCapture {
                displayedScore = Double(score)
            } else {
                displayedScore = 0
                withAnimation(WorkbenchMotion.dataMeter(reduceMotion: false)) {
                    displayedScore = Double(score)
                }
            }
        }
        .onChange(of: score) { _, newValue in
            withAnimation(WorkbenchMotion.dataMeter(reduceMotion: reduceMotion)) {
                displayedScore = Double(newValue)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(l10n.tr("系统健康分 \(score) / 100", "System Health Score \(score) out of 100"))
    }
}

/// Smoothly interpolated proportional capacity ribbon with optional segment hover highlighting
/// and parent legend synchronization. Preserves 100% backward compatibility with `init(totalBytes:segments:height:)`.
public struct SegmentedCapacityBar: View {
    @Environment(\.meridianTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let totalBytes: Int64
    private let segments: [CapacitySegment]
    private let height: CGFloat
    private let hoveredSegmentIDBinding: Binding<String?>?
    private let onHoverSegment: ((CapacitySegment?) -> Void)?

    @State private var localHoveredID: String?

    public init(
        totalBytes: Int64,
        segments: [CapacitySegment],
        height: CGFloat = 10,
        hoveredSegmentID: Binding<String?>? = nil,
        onHoverSegment: ((CapacitySegment?) -> Void)? = nil
    ) {
        self.totalBytes = max(1, totalBytes)
        self.segments = segments
        self.height = height
        self.hoveredSegmentIDBinding = hoveredSegmentID
        self.onHoverSegment = onHoverSegment
    }

    private var activeHoverID: String? {
        hoveredSegmentIDBinding?.wrappedValue ?? localHoveredID
    }

    public var body: some View {
        let activeSegments = segments.filter { $0.bytes > 0 }
        let radius = min(height * 0.5, 5)
        let signature = "\(totalBytes):" + activeSegments.map { "\($0.id)=\($0.bytes)" }.joined(separator: ",")

        GeometryReader { proxy in
            let width = proxy.size.width
            let gap: CGFloat = 2
            let totalGap = CGFloat(max(0, activeSegments.count - 1)) * gap
            let usable = max(0, width - totalGap)
            let widths = computeSegmentWidths(activeSegments: activeSegments, usableWidth: usable)

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(theme.inset)

                HStack(spacing: gap) {
                    ForEach(Array(activeSegments.enumerated()), id: \.element.id) { index, seg in
                        let segWidth = widths[index]
                        let isHovered = (activeHoverID == seg.id)
                        let hasAnyHover = (activeHoverID != nil)
                        let segShape = RoundedRectangle(cornerRadius: radius * 0.8, style: .continuous)

                        segShape
                            .fill(seg.tint)
                            .overlay(
                                segShape.fill(Color.white.opacity(isHovered ? 0.22 : 0))
                            )
                            .frame(width: segWidth, height: proxy.size.height)
                            .opacity(hasAnyHover && !isHovered ? 0.44 : 1.0)
                            .animation(
                                WorkbenchMotion.hover(entering: isHovered, reduceMotion: reduceMotion),
                                value: activeHoverID
                            )
                            .onHover { entering in
                                let nextID: String? = entering ? seg.id : (localHoveredID == seg.id ? nil : localHoveredID)
                                localHoveredID = nextID
                                if let binding = hoveredSegmentIDBinding {
                                    binding.wrappedValue = entering ? seg.id : (binding.wrappedValue == seg.id ? nil : binding.wrappedValue)
                                }
                                onHoverSegment?(entering ? seg : nil)
                            }
                            .help(seg.label)
                    }
                }
                .animation(WorkbenchMotion.dataMeter(reduceMotion: reduceMotion), value: signature)
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(segments.map(\.label).joined(separator: ", "))
    }

    private func computeSegmentWidths(activeSegments: [CapacitySegment], usableWidth: CGFloat) -> [CGFloat] {
        guard !activeSegments.isEmpty, usableWidth > 0 else { return [] }
        var remaining = usableWidth
        var result: [CGFloat] = []
        result.reserveCapacity(activeSegments.count)
        for seg in activeSegments {
            let frac = min(1.0, max(0.0, Double(seg.bytes) / Double(totalBytes)))
            let raw = max(3, usableWidth * CGFloat(frac))
            let clamped = min(raw, max(0, remaining))
            result.append(clamped)
            remaining = max(0, remaining - clamped)
        }
        return result
    }
}

/// Smooth Fritsch-Carlson monotone cubic Hermite sparkline with gradient area fill,
/// breathing terminal dot, and interactive mouse-hover scrubbing readout.
public struct CompactSparkline: View {
    @Environment(\.meridianTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture

    private let values: [Double]
    private let tint: Color?
    private let fillTint: Color?
    private let height: CGFloat
    private let interactiveUnit: String?
    private let onHoverSample: ((Int?, Double?) -> Void)?

    @State private var hoveredIndex: Int?

    public init(
        values: [Double],
        tint: Color? = nil,
        fillTint: Color? = nil,
        height: CGFloat = 36,
        interactiveUnit: String? = "%",
        onHoverSample: ((Int?, Double?) -> Void)? = nil
    ) {
        self.values = values
        self.tint = tint
        self.fillTint = fillTint
        self.height = height
        self.interactiveUnit = interactiveUnit
        self.onHoverSample = onHoverSample
    }

    public var body: some View {
        let lineColor = tint ?? theme.primaryInk
        let areaColor = fillTint ?? lineColor

        GeometryReader { proxy in
            let size = proxy.size
            let points = computePoints(in: size)
            let segments = MonotoneSpline.segments(through: points)

            ZStack(alignment: .topLeading) {
                Canvas { ctx, canvasSize in
                    guard canvasSize.width > 6, canvasSize.height > 6, points.count >= 2 else { return }

                    var line = Path()
                    line.move(to: points[0])
                    for seg in segments {
                        line.addCurve(to: seg.end, control1: seg.control1, control2: seg.control2)
                    }

                    var area = line
                    area.addLine(to: CGPoint(x: points[points.count - 1].x, y: canvasSize.height))
                    area.addLine(to: CGPoint(x: points[0].x, y: canvasSize.height))
                    area.closeSubpath()

                    ctx.fill(
                        area,
                        with: .linearGradient(
                            Gradient(colors: [areaColor.opacity(0.22), areaColor.opacity(0.01)]),
                            startPoint: CGPoint(x: 0, y: 0),
                            endPoint: CGPoint(x: 0, y: canvasSize.height)
                        )
                    )
                    ctx.stroke(
                        line,
                        with: .color(lineColor),
                        style: StrokeStyle(lineWidth: 1.85, lineCap: .round, lineJoin: .round)
                    )

                    if let idx = hoveredIndex, points.indices.contains(idx) {
                        let pt = points[idx]
                        var cursor = Path()
                        cursor.move(to: CGPoint(x: pt.x, y: 2))
                        cursor.addLine(to: CGPoint(x: pt.x, y: canvasSize.height - 2))
                        ctx.stroke(
                            cursor,
                            with: .color(lineColor.opacity(0.42)),
                            style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5])
                        )

                        // Active scrubbed dot with halo
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: pt.x - 5.5, y: pt.y - 5.5, width: 11, height: 11)),
                            with: .color(lineColor.opacity(0.20))
                        )
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: pt.x - 3.2, y: pt.y - 3.2, width: 6.4, height: 6.4)),
                            with: .color(lineColor)
                        )
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: values)

                // Terminal Dot with Subtle Breathing Pulse Ring (hidden while actively scrubbing)
                if let terminal = points.last, hoveredIndex == nil {
                    PrismPulseIndicator(
                        color: lineColor,
                        size: 5.5,
                        isActive: !reduceMotion && !isOffscreenCapture
                    )
                    .position(x: terminal.x, y: terminal.y)
                    .allowsHitTesting(false)
                }

                // Compact Scrubbed Value Readout Pill
                if let idx = hoveredIndex,
                   let unit = interactiveUnit,
                   points.indices.contains(idx),
                   values.indices.contains(idx) {
                    let pt = points[idx]
                    let formatted = formatSampleValue(values[idx], unit: unit)
                    let pillHalfW: CGFloat = 24
                    let clampedX = min(max(pillHalfW + 2, pt.x), max(pillHalfW + 2, size.width - pillHalfW - 2))
                    let pillY: CGFloat = pt.y > size.height * 0.52 ? 10 : max(10, size.height - 10)

                    Text(formatted)
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(theme.inkPrimary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(theme.floating, in: Capsule(style: .continuous))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(lineColor.opacity(0.45), lineWidth: 0.75)
                        )
                        .shadow(color: .black.opacity(theme.isDark ? 0.28 : 0.08), radius: 3, y: 1)
                        .position(x: clampedX, y: pillY)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                guard points.count >= 2 else { return }
                switch phase {
                case .active(let location):
                    let idx = nearestSampleIndex(forX: location.x, in: size.width, count: points.count)
                    if hoveredIndex != idx {
                        withAnimation(WorkbenchMotion.hover(entering: true, reduceMotion: reduceMotion)) {
                            hoveredIndex = idx
                        }
                        onHoverSample?(idx, values[idx])
                    }
                case .ended:
                    if hoveredIndex != nil {
                        withAnimation(WorkbenchMotion.hover(entering: false, reduceMotion: reduceMotion)) {
                            hoveredIndex = nil
                        }
                        onHoverSample?(nil, nil)
                    }
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    private func computePoints(in size: CGSize) -> [CGPoint] {
        guard size.width > 6, size.height > 6, values.count >= 2 else { return [] }
        let lo = (values.min() ?? 0) * 0.92
        let hi = max(lo + 4.0, (values.max() ?? 1) * 1.05)
        let span = max(0.001, hi - lo)
        let padY: CGFloat = 5
        let usableH = max(1, size.height - padY * 2)
        let stepX = (size.width - 8) / CGFloat(values.count - 1)

        return values.enumerated().map { i, v in
            CGPoint(
                x: 4 + CGFloat(i) * stepX,
                y: padY + (1 - CGFloat((v - lo) / span)) * usableH
            )
        }
    }

    private func nearestSampleIndex(forX x: CGFloat, in width: CGFloat, count: Int) -> Int {
        guard count > 1, width > 8 else { return 0 }
        let stepX = (width - 8) / CGFloat(count - 1)
        let raw = Int(((x - 4) / max(0.001, stepX)).rounded())
        return min(count - 1, max(0, raw))
    }

    private func formatSampleValue(_ value: Double, unit: String) -> String {
        if unit == "%" {
            return String(format: "%.1f%%", value)
        }
        return String(format: "%.1f %@", value, unit)
    }
}

public struct CoreLoadSample: Identifiable, Sendable {
    public let id: String
    public let isEfficiency: Bool
    public let utilization: Double

    public init(id: String, isEfficiency: Bool, utilization: Double) {
        self.id = id
        self.isEfficiency = isEfficiency
        self.utilization = min(100, max(0, utilization))
    }
}

/// Apple Silicon dual-tier P-Core (`primaryFill`) + E-Core (`series2`) equalizer grid (Spec §2.3 Stage 1)
/// with smooth spring-animated column heights and per-core hover inspection readout.
public struct CoreLoadGrid: View {
    @Environment(\.meridianTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let cores: [CoreLoadSample]
    private let barHeight: CGFloat
    private let onHoverCore: ((CoreLoadSample?) -> Void)?

    @State private var hoveredCoreID: String?

    public init(
        cores: [CoreLoadSample],
        barHeight: CGFloat = 32,
        onHoverCore: ((CoreLoadSample?) -> Void)? = nil
    ) {
        self.cores = cores
        self.barHeight = barHeight
        self.onHoverCore = onHoverCore
    }

    public var body: some View {
        let pCores = cores.filter { !$0.isEfficiency }
        let eCores = cores.filter { $0.isEfficiency }
        let hasSplit = !pCores.isEmpty && !eCores.isEmpty
        let hoveredSample = cores.first { $0.id == hoveredCoreID }

        HStack(alignment: .bottom, spacing: 5) {
            if hasSplit {
                ForEach(pCores) { core in
                    coreColumn(core, color: theme.primaryFill)
                }
                Rectangle()
                    .fill(theme.hairline)
                    .frame(width: 1, height: barHeight)
                    .padding(.bottom, 13)
                    .padding(.horizontal, 1)
                ForEach(eCores) { core in
                    coreColumn(core, color: theme.series2)
                }
            } else {
                ForEach(cores) { core in
                    coreColumn(core, color: core.isEfficiency ? theme.series2 : theme.primaryFill)
                }
            }
        }
        .overlay(alignment: .top) {
            if let hoveredSample {
                Text("\(hoveredSample.id) \(Int(hoveredSample.utilization.rounded()))%")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(theme.inkPrimary)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2)
                    .background(theme.floating, in: Capsule(style: .continuous))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(
                                (hoveredSample.isEfficiency ? theme.series2 : theme.primaryFill).opacity(0.45),
                                lineWidth: 0.75
                            )
                    )
                    .shadow(color: .black.opacity(theme.isDark ? 0.28 : 0.08), radius: 3, y: 1)
                    .offset(y: -14)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
    }

    private func coreColumn(_ core: CoreLoadSample, color: Color) -> some View {
        let isHovered = (hoveredCoreID == core.id)
        let hasAnyHover = (hoveredCoreID != nil)
        let addMonoEfficiencyEdge = core.isEfficiency && theme.style == .monochrome && theme.isDark
        let filledHeight = max(3, barHeight * CGFloat(core.utilization / 100.0))
        let barShape = RoundedRectangle(cornerRadius: 3, style: .continuous)

        return VStack(spacing: 3) {
            ZStack(alignment: .bottom) {
                barShape
                    .fill(theme.inset)
                    .frame(height: barHeight)

                ZStack(alignment: .top) {
                    barShape
                        .fill(color)
                    if isHovered {
                        barShape.fill(Color.white.opacity(theme.isDark ? 0.16 : 0.18))
                    }
                    if addMonoEfficiencyEdge {
                        RoundedRectangle(cornerRadius: 0.75, style: .continuous)
                            .fill(Color.white.opacity(0.42))
                            .frame(height: 1.5)
                            .padding(.horizontal, 1)
                    }
                }
                .frame(height: filledHeight)
                .animation(WorkbenchMotion.dataMeter(reduceMotion: reduceMotion), value: filledHeight)
            }
            .frame(height: barHeight)
            .clipShape(barShape)

            Text(core.id)
                .font(.system(size: 8.8, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(isHovered ? theme.inkPrimary : theme.inkTertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .opacity(hasAnyHover && !isHovered ? 0.66 : 1.0)
        .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: reduceMotion), value: hoveredCoreID)
        .contentShape(Rectangle())
        .onHover { entering in
            withAnimation(WorkbenchMotion.hover(entering: entering, reduceMotion: reduceMotion)) {
                hoveredCoreID = entering ? core.id : (hoveredCoreID == core.id ? nil : hoveredCoreID)
            }
            onHoverCore?(entering ? core : nil)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(core.id) \(Int(core.utilization.rounded())) percent")
    }
}

/// Dual-segment ratio gauge contrasting Application Bundle (`series2`) vs Library Leftovers (`primaryFill`/`warningFill`).
public struct ResidualRatioBar: View {
    @Environment(\.meridianTheme) private var theme
    private let appBytes: Int64
    private let leftoverBytes: Int64
    private let scaleTotalBytes: Int64?
    private let height: CGFloat

    public init(appBytes: Int64, leftoverBytes: Int64, scaleTotalBytes: Int64? = nil, height: CGFloat = 8) {
        self.appBytes = max(0, appBytes)
        self.leftoverBytes = max(0, leftoverBytes)
        self.scaleTotalBytes = scaleTotalBytes
        self.height = height
    }

    public var body: some View {
        let total = max(1, appBytes + leftoverBytes)
        let denominator = max(total, scaleTotalBytes ?? total)
        let ratio = Double(leftoverBytes) / Double(total)
        let leftoverTint = ratio >= 0.65 ? theme.warningFill : theme.primaryFill

        SegmentedCapacityBar(
            totalBytes: denominator,
            segments: [
                CapacitySegment(id: "app", label: "App Bundle", bytes: appBytes, tint: theme.series2),
                CapacitySegment(id: "leftovers", label: "Library Leftovers", bytes: leftoverBytes, tint: leftoverTint)
            ],
            height: height
        )
    }
}

/// D3 protected directory banner with bilingual guidance and non-destructive drill-in CTA.
public struct ProtectedDirectoryBanner: View {
    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n

    private let directoryName: String
    private let reason: String
    private let drillInLabel: String?
    private let onDrillIn: (() -> Void)?
    private let onRevealInFinder: (() -> Void)?

    public init(
        directoryName: String,
        reason: String,
        drillInLabel: String? = nil,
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
        let shape = RoundedRectangle(cornerRadius: MeridianMetrics.blockRadius, style: .continuous)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.warningInk)
                Text(l10n.tr("\(directoryName) · 受保护目录", "\(directoryName) · Protected"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.inkPrimary)
                    .lineLimit(1)
                Spacer()
            }

            Text(reason)
                .workbenchCaption(tint: theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 6) {
                if let onDrillIn {
                    Button(action: onDrillIn) {
                        Label(
                            drillInLabel ?? l10n.tr("进入子目录排查", "Drill Down into Folder"),
                            systemImage: "folder.badge.magnifyingglass"
                        )
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(
                        PrismSecondaryButtonStyle(
                            cornerRadius: MeridianMetrics.controlRadius,
                            horizontalPadding: 10,
                            height: 30,
                            surface: .card
                        )
                    )
                }

                if let onRevealInFinder {
                    Button(action: onRevealInFinder) {
                        Label(L10n.revealInFinder(l10n.resolved), systemImage: "arrow.up.forward.square")
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(
                        PrismSecondaryButtonStyle(
                            cornerRadius: MeridianMetrics.controlRadius,
                            horizontalPadding: 10,
                            height: 29,
                            surface: .block
                        )
                    )
                }
            }
        }
        .padding(12)
        .background(theme.warningSoft, in: shape)
        .overlay(shape.strokeBorder(theme.warningInk.opacity(0.28), lineWidth: 1))
    }
}
