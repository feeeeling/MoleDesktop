import SwiftUI
import MoleDesktopCore

/// Visual space breakdown column (Treemap & Donut) using the frozen 6-step dual-mode constant palette.
/// - Secondary size labels render at full 1.0 local ink contrast (>= 5.71:1 across all swatches, `R3-24`).
/// - Accessible VoiceOver summaries and keyboard activation on every tile and Donut slice (`R3-22`).
struct StorageDiskMapChartsView: View {
    let parent: DiskNode
    let chartMode: DiskMapChartMode
    let focusedPath: String?
    @Binding var hoveredID: String?
    let onFocusNode: (DiskNode) -> Void
    let onDrillDown: (DiskNode) -> Void

    @FocusState private var focusedTileID: String?

    private var slices: [DiskMapSlice] { DiskMapLayoutEngine.buildSlices(for: parent, maxItems: 8) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            proportionalHeader
            if parent.isUnreadable {
                WorkbenchEmptyState(
                    systemImage: "lock.slash",
                    title: "Directory Unreadable",
                    message: parent.readState.errorSummary ?? "macOS permissions prevented scanning this folder."
                )
            } else if chartMode == .treemap {
                treemapCanvas
            } else {
                donutCanvas
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(WorkbenchPalette.canvas)
    }

    private var proportionalHeader: some View {
        let active = slices.first(where: { $0.id == hoveredID })
            ?? slices.first(where: { $0.node?.path == focusedPath })
        return HStack(spacing: 6) {
            if let slice = active {
                Circle().fill(slice.swatch.fill).frame(width: 8, height: 8)
                Text(slice.name).workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(ByteFormatting.format(slice.sizeBytes)) (\(String(format: "%.1f%%", slice.fraction * 100)))")
                    .workbenchCaption(weight: .medium, tint: WorkbenchPalette.secondary)
            } else {
                Text("Space Breakdown").workbenchCaption(weight: .semibold, tint: WorkbenchPalette.secondary)
                Spacer()
                Text(ByteFormatting.format(parent.sizeBytes)).workbenchCaption(weight: .semibold, tint: WorkbenchPalette.ink)
            }
        }
    }

    private var treemapCanvas: some View {
        GeometryReader { geo in
            let tiles = DiskMapLayoutEngine.computeTreemap(slices: slices, in: CGRect(origin: .zero, size: geo.size))
            ZStack(alignment: .topLeading) {
                ForEach(tiles) { tile in treemapTile(tile) }
            }
        }
        .frame(minHeight: 170, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Disk Space Treemap for \(parent.name), total \(ByteFormatting.format(parent.sizeBytes)), \(ByteFormatting.pluralized(slices.count, singular: "segment"))")
    }

    private func treemapTile(_ tile: DiskMapTreemapTile) -> some View {
        let inset = tile.rect.insetBy(dx: 1.5, dy: 1.5)
        let w = max(0, inset.width), h = max(0, inset.height)
        let isFocused = tile.slice.node?.path == focusedPath || focusedTileID == tile.slice.id
        let isHovered = hoveredID == tile.slice.id
        let pctText = String(format: "%.0f%%", tile.slice.fraction * 100)
        let showHeader = w >= 48 && h >= 22
        let showSize = w >= 86 && h >= 44
        let spokenSummary = "\(tile.slice.name), \(ByteFormatting.format(tile.slice.sizeBytes)), \(String(format: "%.1f%%", tile.slice.fraction * 100))"

        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(tile.slice.swatch.fill)
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(
                            isFocused ? WorkbenchPalette.ink : (isHovered ? tile.slice.swatch.ink.opacity(0.65) : .clear),
                            lineWidth: isFocused ? 2 : 1
                        )
                )

            if showHeader {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(tile.slice.name).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                        if !showSize && w >= 70 {
                            Text(pctText).font(.system(size: 10, weight: .medium)).monospacedDigit()
                        }
                    }
                    if showSize {
                        // Full 1.0 local ink polarity (no 0.88 opacity fade) guarantees WCAG >= 4.5:1 (`R3-24`).
                        Text("\(ByteFormatting.format(tile.slice.sizeBytes)) · \(pctText)")
                            .font(.system(size: 10, weight: .medium))
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(tile.slice.swatch.ink)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
        }
        .frame(width: w, height: h)
        .offset(x: inset.minX, y: inset.minY)
        .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .focusable()
        .focused($focusedTileID, equals: tile.slice.id)
        .onChange(of: focusedTileID) { _, newID in
            if newID == tile.slice.id, let node = tile.slice.node {
                onFocusNode(node)
            }
        }
        .onKeyPress(.return) {
            if let node = tile.slice.node {
                if node.isDirectory && !node.isUnreadable { onDrillDown(node) } else { onFocusNode(node) }
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.rightArrow) {
            moveTreemapFocus(from: tile.slice.id, delta: 1)
            return .handled
        }
        .onKeyPress(.leftArrow) {
            moveTreemapFocus(from: tile.slice.id, delta: -1)
            return .handled
        }
        .onKeyPress(.downArrow) {
            moveTreemapFocus(from: tile.slice.id, delta: 1)
            return .handled
        }
        .onKeyPress(.upArrow) {
            moveTreemapFocus(from: tile.slice.id, delta: -1)
            return .handled
        }
        .onHover { hovering in hoveredID = hovering ? tile.slice.id : nil }
        .onTapGesture(count: 2) { if let node = tile.slice.node { onDrillDown(node) } }
        .onTapGesture(count: 1) { if let node = tile.slice.node { onFocusNode(node) } }
        .help("\(tile.slice.name) · \(ByteFormatting.format(tile.slice.sizeBytes)) (\(String(format: "%.1f%%", tile.slice.fraction * 100)))")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenSummary)
        .accessibilityHint(tile.slice.node?.isDirectory == true ? "Select to inspect, or open to drill into folder" : "Select to inspect")
        .accessibilityAddTraits(isFocused ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction {
            if let node = tile.slice.node { onFocusNode(node) }
        }
        .accessibilityAction(named: Text("Drill Into Folder")) {
            if let node = tile.slice.node, node.isDirectory { onDrillDown(node) }
        }
    }

    private func moveTreemapFocus(from currentID: String, delta: Int) {
        guard !slices.isEmpty, let idx = slices.firstIndex(where: { $0.id == currentID }) else { return }
        let nextIdx = (idx + delta + slices.count) % slices.count
        let nextSlice = slices[nextIdx]
        focusedTileID = nextSlice.id
        if let node = nextSlice.node {
            onFocusNode(node)
        }
    }

    private var donutCanvas: some View {
        let arcs = DiskMapLayoutEngine.computeDonutArcs(slices: slices)
        return VStack(spacing: 10) {
            ZStack {
                Canvas { ctx, size in
                    let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                    let outerR = min(size.width, size.height) * 0.44
                    let innerR = outerR * 0.60
                    let gap = arcs.count > 1 ? 1.4 : 0.0
                    for arc in arcs {
                        let span = arc.endDeg - arc.startDeg
                        guard span > 0.3 else { continue }
                        let pad = min(gap * 0.5, span * 0.25)
                        var p = Path()
                        p.addArc(center: center, radius: outerR, startAngle: .degrees(arc.startDeg + pad - 90), endAngle: .degrees(arc.endDeg - pad - 90), clockwise: false)
                        p.addArc(center: center, radius: innerR, startAngle: .degrees(arc.endDeg - pad - 90), endAngle: .degrees(arc.startDeg + pad - 90), clockwise: true)
                        p.closeSubpath()
                        let active = arc.slice.node?.path == focusedPath || hoveredID == arc.id
                        ctx.fill(p, with: .color(arc.slice.swatch.fill.opacity(hoveredID == nil || active ? 1.0 : 0.55)))
                    }
                }
                .frame(width: 160, height: 160)
                .accessibilityHidden(true)

                VStack(spacing: 2) {
                    Text(parent.name).workbenchCaption(weight: .medium, tint: WorkbenchPalette.secondary).lineLimit(1).frame(maxWidth: 82)
                    Text(ByteFormatting.format(parent.sizeBytes)).workbenchMonoMetric(.compact, tint: WorkbenchPalette.ink)
                    Text("\(parent.children.count) items").workbenchCaption()
                }
            }

            ScrollView {
                VStack(spacing: 4) {
                    ForEach(slices) { slice in
                        Button { if let node = slice.node { onFocusNode(node) } } label: {
                            HStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 2, style: .continuous).fill(slice.swatch.fill).frame(width: 10, height: 10)
                                Text(slice.name).workbenchCaption(weight: .medium, tint: WorkbenchPalette.ink).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(ByteFormatting.format(slice.sizeBytes)).workbenchCaption(tint: WorkbenchPalette.secondary)
                                Text(String(format: "%.1f%%", slice.fraction * 100)).workbenchCaption()
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(slice.node?.path == focusedPath ? WorkbenchPalette.selection : .clear, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(slice.name), \(ByteFormatting.format(slice.sizeBytes)), \(String(format: "%.1f%%", slice.fraction * 100))")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}
