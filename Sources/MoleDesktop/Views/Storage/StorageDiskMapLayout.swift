import SwiftUI
import MoleDesktopCore

enum DiskMapChartMode: String, CaseIterable, Identifiable {
    case sunburst
    case treemap

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .sunburst: return "circle.hexagongrid"
        case .treemap: return "square.split.bottomrightquarter"
        }
    }

    func title(_ lang: ResolvedLanguage) -> String {
        switch self {
        case .sunburst: return lang == .zhHans ? "太阳环" : "Sunburst"
        case .treemap: return lang == .zhHans ? "矩形树图" : "Treemap"
        }
    }
}

struct DiskMapSlice: Identifiable {
    let id: String
    let name: String
    let sizeBytes: Int64
    let fraction: Double
    let swatch: SunburstSwatch
    let node: DiskNode?
}

struct DiskMapTreemapTile: Identifiable {
    let slice: DiskMapSlice
    let rect: CGRect
    var id: String { slice.id }
}

struct DiskMapArcSegment: Identifiable {
    let id: String
    let name: String
    let sizeBytes: Int64
    let fraction: Double
    let startFrac: Double
    let endFrac: Double
    let color: Color
    let node: DiskNode?
}

/// Precision annular sector shape for Sunburst rings with pixel-accurate hit-testing
/// and animatable inner/outer radii for smooth radial micro-expansion.
struct AnnularSectorShape: Shape {
    var startFraction: Double
    var endFraction: Double
    var innerRadius: CGFloat
    var outerRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(innerRadius, outerRadius) }
        set {
            innerRadius = newValue.first
            outerRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let clampedSweep = min(0.9992, max(0.002, endFraction - startFraction))
        let startAngle = Angle.degrees(-90.0 + startFraction * 360.0)
        let endAngle = Angle.degrees(-90.0 + (startFraction + clampedSweep) * 360.0)
        let safeOuter = max(0, outerRadius)
        let safeInner = max(0, min(innerRadius, safeOuter))

        var path = Path()
        path.addArc(
            center: center,
            radius: safeOuter,
            startAngle: startAngle,
            endAngle: endAngle,
            clockwise: false
        )
        path.addArc(
            center: center,
            radius: safeInner,
            startAngle: endAngle,
            endAngle: startAngle,
            clockwise: true
        )
        path.closeSubpath()
        return path
    }

    /// Outward radial bisector offset for smooth sector pop-out on hover/selection.
    static func radialPopOffset(startFrac: Double, endFrac: Double, distance: CGFloat) -> CGSize {
        guard distance != 0 else { return .zero }
        let sweep = endFrac - startFrac
        // A full-circle single sector has no meaningful radial direction to shift toward.
        guard sweep < 0.99 else { return .zero }
        let midAngle = -Double.pi / 2.0 + ((startFrac + endFrac) * 0.5) * 2.0 * Double.pi
        return CGSize(
            width: CGFloat(cos(midAngle)) * distance,
            height: CGFloat(sin(midAngle)) * distance
        )
    }
}

/// Pure layout math using dynamic theme-harmonized `sunburstSwatches` (Spec §3.2).
enum DiskMapLayoutEngine {
    static func buildSlices(
        for parent: DiskNode,
        swatches: [SunburstSwatch],
        otherLabel: String = "Other",
        maxItems: Int = 5
    ) -> [DiskMapSlice] {
        guard parent.sizeBytes > 0, !swatches.isEmpty else { return [] }
        let top = Array(parent.children.prefix(maxItems))
        var result: [DiskMapSlice] = top.enumerated().compactMap { idx, node in
            guard node.sizeBytes > 0 else { return nil }
            let swatch = swatches[min(idx, swatches.count - 1)]
            return DiskMapSlice(
                id: node.id,
                name: node.name,
                sizeBytes: node.sizeBytes,
                fraction: node.fraction(of: parent.sizeBytes),
                swatch: swatch,
                node: node
            )
        }
        let topSum = top.reduce(Int64(0)) { $0 + $1.sizeBytes }
        let rest = max(0, parent.sizeBytes - topSum)
        if rest > 0 && parent.children.count > maxItems {
            result.append(DiskMapSlice(
                id: "__other__::\(parent.id)",
                name: "\(otherLabel) (\(parent.children.count - maxItems))",
                sizeBytes: rest,
                fraction: min(1.0, Double(rest) / Double(parent.sizeBytes)),
                swatch: swatches[swatches.count - 1],
                node: nil
            ))
        }
        return result
    }

    static func computeTreemap(slices: [DiskMapSlice], in rect: CGRect) -> [DiskMapTreemapTile] {
        guard !slices.isEmpty, rect.width > 2, rect.height > 2 else { return [] }
        if slices.count == 1 { return [DiskMapTreemapTile(slice: slices[0], rect: rect)] }
        let total = slices.reduce(0.0) { $0 + max(0, Double($1.sizeBytes)) }
        guard total > 0 else { return [] }

        var split = 1
        var run = Double(slices[0].sizeBytes)
        let half = total * 0.5
        while split < slices.count - 1 && run < half {
            let next = run + Double(slices[split].sizeBytes)
            if abs(next - half) <= abs(run - half) {
                run = next
                split += 1
            } else {
                break
            }
        }
        let ratio = CGFloat(max(0.06, min(0.94, run / total)))
        let r1: CGRect
        let r2: CGRect
        if rect.width >= rect.height {
            let w1 = rect.width * ratio
            r1 = CGRect(x: rect.minX, y: rect.minY, width: w1, height: rect.height)
            r2 = CGRect(x: rect.minX + w1, y: rect.minY, width: rect.width - w1, height: rect.height)
        } else {
            let h1 = rect.height * ratio
            r1 = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: h1)
            r2 = CGRect(x: rect.minX, y: rect.minY + h1, width: rect.width, height: rect.height - h1)
        }
        return computeTreemap(slices: Array(slices[..<split]), in: r1)
            + computeTreemap(slices: Array(slices[split...]), in: r2)
    }

    static func computeInnerRingArcs(slices: [DiskMapSlice]) -> [DiskMapArcSegment] {
        let total = slices.reduce(0.0) { $0 + max(0, $1.fraction) }
        guard total > 0 else { return [] }
        var cursor = 0.0
        return slices.map { s in
            let w = max(0, s.fraction) / total
            let seg = DiskMapArcSegment(
                id: s.id,
                name: s.name,
                sizeBytes: s.sizeBytes,
                fraction: s.fraction,
                startFrac: cursor,
                endFrac: cursor + w,
                color: s.swatch.fill,
                node: s.node
            )
            cursor += w
            return seg
        }
    }

    /// Computes outer concentric sub-arcs aligned angularly to the focused parent slice's span.
    static func computeOuterRingArcs(
        for focusedArc: DiskMapArcSegment,
        baseSwatch: SunburstSwatch,
        cardRGB: RGBTriplet,
        maxChildren: Int = 5
    ) -> [DiskMapArcSegment] {
        guard let node = focusedArc.node, !node.children.isEmpty else { return [] }
        let children = Array(node.children.prefix(maxChildren)).filter { $0.sizeBytes > 0 }
        let childSum = children.reduce(Int64(0)) { $0 + $1.sizeBytes }
        guard childSum > 0 else { return [] }

        // Give the outer ring a visually generous arc aligned to focusedArc's span (at least 0.28 full turn so small folders still read cleanly)
        let span = max(focusedArc.endFrac - focusedArc.startFrac, 0.28)
        let start = focusedArc.startFrac
        var cursor = start
        return children.enumerated().map { idx, child in
            let weight = Double(child.sizeBytes) / Double(childSum)
            let w = weight * span
            let alpha = max(0.32, 1.0 - Double(idx) * 0.15)
            let tone = baseSwatch.fillRGB.blended(over: cardRGB, alpha: alpha).color
            let seg = DiskMapArcSegment(
                id: child.id,
                name: child.name,
                sizeBytes: child.sizeBytes,
                fraction: child.fraction(of: max(1, node.sizeBytes)),
                startFrac: cursor,
                endFrac: cursor + w,
                color: tone,
                node: child
            )
            cursor += w
            return seg
        }
    }
}
