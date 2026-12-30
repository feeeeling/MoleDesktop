import SwiftUI
import MoleDesktopCore

enum DiskMapChartMode: String, CaseIterable, Identifiable {
    case treemap = "Treemap"
    case donut = "Donut"
    var id: String { rawValue }
}

struct DiskMapSlice: Identifiable {
    let id: String
    let name: String
    let sizeBytes: Int64
    let fraction: Double
    let swatch: WorkbenchPalette.TreemapSwatch
    let node: DiskNode?
}

struct DiskMapTreemapTile: Identifiable {
    let slice: DiskMapSlice
    let rect: CGRect
    var id: String { slice.id }
}

struct DiskMapDonutArc: Identifiable {
    let slice: DiskMapSlice
    let startDeg: Double
    let endDeg: Double
    var id: String { slice.id }
}

/// Pure layout math and 6-step frozen palette slice builder for Disk Map visualizations.
enum DiskMapLayoutEngine {
    static func buildSlices(for parent: DiskNode, maxItems: Int = 8) -> [DiskMapSlice] {
        guard parent.sizeBytes > 0 else { return [] }
        let swatches = WorkbenchPalette.treemapSwatches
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
                name: "Other (\(parent.children.count - maxItems))",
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

    static func computeDonutArcs(slices: [DiskMapSlice]) -> [DiskMapDonutArc] {
        let total = slices.reduce(0.0) { $0 + max(0, $1.fraction) }
        guard total > 0 else { return [] }
        var deg = 0.0
        return slices.map { s in
            let sweep = (s.fraction / total) * 360.0
            let arc = DiskMapDonutArc(slice: s, startDeg: deg, endDeg: deg + sweep)
            deg += sweep
            return arc
        }
    }
}
