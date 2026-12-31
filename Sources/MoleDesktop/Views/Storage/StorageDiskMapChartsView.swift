import SwiftUI
import MoleDesktopCore

/// Visual space breakdown stage for `⌘3 磁盘 / Disk`:
/// - Default: Dual-Ring `ConcentricSunburstView` (inner top-5 + Other; outer focused folder children)
///   with radial hover/selection pop-out, crisp rim highlight, and live `.numericText()` center readout
/// - Toggleable: Squarified `Treemap` using the exact same harmonized `sunburstSwatches` palette
///   with zero-displacement optical rim + specular gloss on hover
/// - 100% bidirectional hover & focus sync with the directory ranking table
struct StorageDiskMapChartsView: View {
    let parent: DiskNode
    let canNavigateUp: Bool
    let chartMode: DiskMapChartMode
    let focusedPath: String?
    @Binding var hoveredID: String?
    let onFocusNode: (DiskNode) -> Void
    let onDrillDown: (DiskNode) -> Void
    let onNavigateUp: () -> Void

    @Environment(\.meridianTheme) private var theme
    @Environment(LocalizationStore.self) private var l10n
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.meridianIsOffscreenCapture) private var isOffscreenCapture
    @FocusState private var focusedTileID: String?
    @State private var hoveredOuterID: String?

    private var effectiveReduceMotion: Bool { reduceMotion || isOffscreenCapture }

    private var slices: [DiskMapSlice] {
        DiskMapLayoutEngine.buildSlices(
            for: parent,
            swatches: theme.sunburstSwatches,
            otherLabel: l10n.tr("其他", "Other"),
            maxItems: chartMode == .sunburst ? 5 : 8
        )
    }

    /// Maps an externally hovered row ID (even if it belongs to the tail "Other" bucket)
    /// to the corresponding inner slice ID so list ↔ Sunburst sync is 100% bidirectional.
    private var resolvedHoveredSliceID: String? {
        guard let hoveredID else { return nil }
        if slices.contains(where: { $0.id == hoveredID }) {
            return hoveredID
        }
        if parent.children.contains(where: { $0.id == hoveredID }) {
            return slices.first(where: { $0.id.hasPrefix("__other__::") })?.id
        }
        return nil
    }

    private var activeSlice: DiskMapSlice? {
        if let mapped = resolvedHoveredSliceID, let slice = slices.first(where: { $0.id == mapped }) {
            return slice
        }
        if let focusedPath {
            if let exact = slices.first(where: { $0.node?.path == focusedPath }) {
                return exact
            }
            if let ancestor = slices.first(where: { slice in
                guard let path = slice.node?.path else { return false }
                let prefix = path.hasSuffix("/") ? path : path + "/"
                return focusedPath.hasPrefix(prefix)
            }) {
                return ancestor
            }
        }
        return slices.first
    }

    var body: some View {
        PrismCard(padding: 16, cornerRadius: MeridianMetrics.cardRadius, fillHeight: true) {
            VStack(alignment: .leading, spacing: 10) {
                stageHeader

                if parent.isUnreadable {
                    WorkbenchEmptyState(
                        systemImage: "lock.slash",
                        title: l10n.tr("目录无法读取", "Directory Unreadable"),
                        message: parent.readState.errorSummary ?? l10n.tr("macOS 权限限制了此目录的扫描。", "macOS permissions prevented scanning this folder.")
                    )
                } else {
                    ZStack {
                        if chartMode == .sunburst {
                            concentricSunburstStage
                                .transition(
                                    effectiveReduceMotion
                                        ? .opacity
                                        : .scale(scale: 0.97).combined(with: .opacity)
                                )
                        } else {
                            treemapCanvas
                                .transition(
                                    effectiveReduceMotion
                                        ? .opacity
                                        : .scale(scale: 0.97).combined(with: .opacity)
                                )
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(
                        WorkbenchMotion.stageTransition(reduceMotion: effectiveReduceMotion),
                        value: chartMode
                    )
                }
            }
        }
        .onChange(of: parent.id) { _, _ in
            hoveredID = nil
            hoveredOuterID = nil
        }
        .onDisappear {
            hoveredID = nil
            hoveredOuterID = nil
        }
    }

    private var stageHeader: some View {
        let subtitle: String = {
            guard let focus = activeSlice else { return " " }
            return chartMode == .sunburst
                ? l10n.tr("内环：一级目录 · 外环：\(focus.name) 子项", "Inner: Top Folders · Outer: \(focus.name)")
                : l10n.tr("\(focus.name) · \(ByteFormatting.format(focus.sizeBytes)) (\(String(format: "%.1f%%", focus.fraction * 100)))", "\(focus.name) · \(ByteFormatting.format(focus.sizeBytes)) (\(String(format: "%.1f%%", focus.fraction * 100)))")
        }()

        return HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(
                    chartMode == .sunburst
                        ? l10n.tr("空间分布太阳环", "Space Sunburst")
                        : l10n.tr("空间矩形树图", "Space Treemap")
                )
                .font(.system(size: 13.5, weight: .bold))
                .foregroundStyle(theme.inkPrimary)
                .lineLimit(1)

                Text(subtitle)
                    .workbenchCaption(tint: theme.inkSecondary)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .opacity(activeSlice == nil ? 0 : 1)
            }
            Spacer(minLength: 4)
            SemanticStatusPill(ByteFormatting.format(parent.sizeBytes), systemImage: "internaldrive", tone: .primary)
        }
        .frame(height: 36, alignment: .top)
    }

    // MARK: - Dual-Ring Concentric Sunburst (Spec §2.3 Stage 3)

    private struct CenterReadout {
        let title: String
        let sizeText: String
        let subtitle: String
        let accentColor: Color?
        let isHoverPreview: Bool
    }

    private func centerReadout(outerArcs: [DiskMapArcSegment]) -> CenterReadout {
        if let hoveredOuterID, let outer = outerArcs.first(where: { $0.id == hoveredOuterID }) {
            let pct = String(format: "%.1f%%", outer.fraction * 100)
            return CenterReadout(
                title: outer.name,
                sizeText: ByteFormatting.format(outer.sizeBytes),
                subtitle: l10n.tr("子项占比 \(pct)", "\(pct) of folder"),
                accentColor: outer.color,
                isHoverPreview: true
            )
        }
        if let hoveredID {
            if let slice = slices.first(where: { $0.id == hoveredID }) {
                let pct = String(format: "%.1f%%", slice.fraction * 100)
                return CenterReadout(
                    title: slice.name,
                    sizeText: ByteFormatting.format(slice.sizeBytes),
                    subtitle: l10n.tr("占比 \(pct)", "\(pct) share"),
                    accentColor: slice.swatch.fill,
                    isHoverPreview: true
                )
            }
            if let child = parent.children.first(where: { $0.id == hoveredID }) {
                let pct = String(format: "%.1f%%", child.fraction(of: parent.sizeBytes) * 100)
                return CenterReadout(
                    title: child.name,
                    sizeText: child.isUnreadable ? "—" : ByteFormatting.format(child.sizeBytes),
                    subtitle: child.isUnreadable ? l10n.tr("无访问权限", "No Access") : l10n.tr("占比 \(pct)", "\(pct) share"),
                    accentColor: theme.sunburstSwatches.last?.fill,
                    isHoverPreview: true
                )
            }
        }
        return CenterReadout(
            title: parent.name,
            sizeText: ByteFormatting.format(parent.sizeBytes),
            subtitle: l10n.tr("共 \(ByteFormatting.formatCount(parent.itemCount)) 项", "\(ByteFormatting.formatCount(parent.itemCount)) items"),
            accentColor: nil,
            isHoverPreview: false
        )
    }

    private var concentricSunburstStage: some View {
        let innerArcs = DiskMapLayoutEngine.computeInnerRingArcs(slices: slices)
        let focusedArc = innerArcs.first(where: { $0.id == activeSlice?.id }) ?? innerArcs.first
        let focusedSwatch = activeSlice?.swatch ?? theme.sunburstSwatches[0]
        let outerArcs = focusedArc.map {
            DiskMapLayoutEngine.computeOuterRingArcs(for: $0, baseSwatch: focusedSwatch, cardRGB: theme.cardRGB, maxChildren: 5)
        } ?? []
        let readout = centerReadout(outerArcs: outerArcs)
        let hasInnerHover = resolvedHoveredSliceID != nil
        let hasOuterHover = hoveredOuterID != nil

        return VStack(spacing: 12) {
            Spacer(minLength: 0)

            ZStack {
                // Outer Track Ring
                Circle()
                    .stroke(theme.inset.opacity(0.65), lineWidth: 19)
                    .frame(width: 225, height: 225)

                // Outer Concentric Sub-Arcs (Focused Folder's Children)
                ForEach(outerArcs) { seg in
                    outerSectorView(seg, hasOuterHover: hasOuterHover)
                }

                // Inner Ring: Top 5 + Other with 1.2° angular gaps and radial pop-out
                ForEach(innerArcs) { seg in
                    innerSectorView(
                        seg,
                        focusedArcID: focusedArc?.id,
                        hasInnerHover: hasInnerHover,
                        hasOuterHover: hasOuterHover
                    )
                }

                // Center Disc Readout + Tactile Up Button (fixed-height slots for 0.0pt shift)
                VStack(spacing: 2.5) {
                    Capsule()
                        .fill(readout.accentColor ?? .clear)
                        .frame(width: 18, height: 3)
                        .padding(.bottom, 1)

                    Text(readout.title)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(readout.isHoverPreview ? theme.inkPrimary : theme.inkSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 116)
                        .frame(height: 15)

                    Text(readout.sizeText)
                        .font(.system(size: 19.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(theme.inkPrimary)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .frame(height: 24)

                    Text(readout.subtitle)
                        .font(.system(size: 9.8, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(readout.isHoverPreview ? theme.primaryInk : theme.inkTertiary)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .frame(height: 14)

                    Button(action: onNavigateUp) {
                        Text(l10n.tr("↑ 返回上级", "↑ Up"))
                            .font(.system(size: 10, weight: .semibold))
                            .lineLimit(1)
                    }
                    .buttonStyle(PrismSoftPillButtonStyle(tone: .primary, horizontalPadding: 8, verticalPadding: 2.5))
                    .frame(height: 22)
                    .opacity(canNavigateUp ? 1 : 0)
                    .allowsHitTesting(canNavigateUp)
                    .accessibilityHidden(!canNavigateUp)
                    .padding(.top, 2)
                }
                .frame(maxWidth: 120)
                .animation(WorkbenchMotion.dataMeter(reduceMotion: effectiveReduceMotion), value: readout.sizeText)
                .animation(WorkbenchMotion.hover(entering: readout.isHoverPreview, reduceMotion: effectiveReduceMotion), value: readout.title)
            }
            .frame(width: 258, height: 258)
            .frame(maxWidth: .infinity)

            Spacer(minLength: 0)

            HairlineDivider()

            // Focused Outer Arc Breakdown Legend (fixed-height container guarantees 0.0pt sunburst center shift)
            VStack(alignment: .leading, spacing: 6) {
                if let focus = activeSlice {
                    HStack(spacing: 6) {
                        Circle().fill(focus.swatch.fill).frame(width: 8, height: 8)
                        Text(l10n.tr("外环聚焦：\(focus.name)", "Focused Outer Arc: \(focus.name)"))
                            .font(.system(size: 11.2, weight: .bold))
                            .foregroundStyle(theme.primaryInk)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text("\(ByteFormatting.format(focus.sizeBytes)) (\(String(format: "%.1f%%", focus.fraction * 100)))")
                            .font(.system(size: 11, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(theme.inkPrimary)
                            .contentTransition(.numericText())
                            .lineLimit(1)
                    }
                    .frame(height: 18)
                    .animation(WorkbenchMotion.dataMeter(reduceMotion: effectiveReduceMotion), value: focus.id)

                    if !outerArcs.isEmpty {
                        VStack(spacing: 2) {
                            ForEach(outerArcs.prefix(4)) { sub in
                                let isSubSelected = sub.node?.path == focusedPath
                                let isSubHovered = hoveredOuterID == sub.id
                                Button {
                                    if let node = sub.node { onFocusNode(node) }
                                } label: {
                                    HStack(spacing: 7) {
                                        Circle().fill(sub.color).frame(width: 6, height: 6)
                                        Text(sub.name)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(theme.inkPrimary)
                                            .lineLimit(1)
                                        Spacer(minLength: 4)
                                        Text(String(format: "%.0f%%", sub.fraction * 100))
                                            .font(.system(size: 10.5))
                                            .monospacedDigit()
                                            .foregroundStyle(theme.inkTertiary)
                                            .frame(width: 34, alignment: .trailing)
                                        Text(ByteFormatting.format(sub.sizeBytes))
                                            .font(.system(size: 11, weight: .semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(theme.inkSecondary)
                                            .frame(width: 62, alignment: .trailing)
                                    }
                                    .padding(.horizontal, 6)
                                    .frame(height: 24)
                                    .prismHoverRow(
                                        isSelected: isSubSelected,
                                        isExternallyHovered: isSubHovered,
                                        cornerRadius: 6,
                                        onHoverChanged: { entering in
                                            withAnimation(WorkbenchMotion.hover(entering: entering, reduceMotion: effectiveReduceMotion)) {
                                                hoveredOuterID = entering ? sub.id : (hoveredOuterID == sub.id ? nil : hoveredOuterID)
                                            }
                                        }
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    } else {
                        Text(l10n.tr("双击右侧目录即可下钻查看更深层级。", "Double-click any folder on the right to drill deeper."))
                            .workbenchCaption()
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: 146, alignment: .topLeading)
        }
    }

    private func innerSectorView(
        _ seg: DiskMapArcSegment,
        focusedArcID: String?,
        hasInnerHover: Bool,
        hasOuterHover: Bool
    ) -> some View {
        let gap = 1.2 / 360.0 / 2.0
        let start = seg.startFrac + gap
        let end = max(start + 0.004, seg.endFrac - gap)
        let isHovered = resolvedHoveredSliceID == seg.id
        let isSelected = seg.node?.path == focusedPath
        let isFocusedParent = focusedArcID == seg.id
        let isPopped = isHovered || isSelected
        let popDistance: CGFloat = effectiveReduceMotion ? 0 : (isHovered ? 3.5 : (isSelected ? 2.0 : 0))
        let baseOuterR: CGFloat = 96.0
        let outerR: CGFloat = isHovered ? 98.5 : (isSelected ? 97.5 : baseOuterR)
        let popOffset = AnnularSectorShape.radialPopOffset(startFrac: start, endFrac: end, distance: popDistance)
        let shape = AnnularSectorShape(startFraction: start, endFraction: end, innerRadius: 67, outerRadius: outerR)
        let hitShape = AnnularSectorShape(startFraction: start, endFraction: end, innerRadius: 67, outerRadius: baseOuterR)

        let opacity: Double = {
            if hasOuterHover { return isFocusedParent ? 1.0 : 0.44 }
            if hasInnerHover { return isHovered ? 1.0 : 0.46 }
            return isSelected ? 1.0 : 0.90
        }()

        let strokeColor: Color = {
            if isHovered {
                return Color.white.opacity(theme.isDark ? 0.56 : 0.86)
            }
            if isSelected {
                return theme.inkPrimary.opacity(theme.isDark ? 0.40 : 0.28)
            }
            return .clear
        }()

        return ZStack {
            shape
                .fill(seg.color)
                .overlay(
                    shape.stroke(strokeColor, lineWidth: isHovered ? 1.35 : 1.0)
                )
                .shadow(
                    color: isPopped ? seg.color.opacity(theme.isDark ? 0.35 : 0.24) : .clear,
                    radius: isHovered ? 5 : 2.5,
                    x: 0,
                    y: 1
                )
                .opacity(opacity)
                .offset(popOffset)
                .allowsHitTesting(false)
                .animation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion), value: isPopped)
                .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: effectiveReduceMotion), value: opacity)

            Color.clear
                .contentShape(hitShape)
                .onHover { entering in
                    withAnimation(WorkbenchMotion.hover(entering: entering, reduceMotion: effectiveReduceMotion)) {
                        hoveredID = entering ? seg.id : (hoveredID == seg.id ? nil : hoveredID)
                    }
                }
                .onTapGesture(count: 1) {
                    if let node = seg.node {
                        onFocusNode(node)
                    }
                }
                .simultaneousGesture(
                    TapGesture(count: 2).onEnded {
                        if let node = seg.node, node.isDirectory && !node.isUnreadable {
                            onDrillDown(node)
                        }
                    }
                )
        }
        .zIndex(isHovered ? 3 : (isSelected ? 2 : 1))
    }

    private func outerSectorView(_ seg: DiskMapArcSegment, hasOuterHover: Bool) -> some View {
        let gap = 0.0022
        let start = seg.startFrac + gap
        let end = max(start + 0.003, seg.endFrac - gap)
        let isHovered = hoveredOuterID == seg.id
        let isSelected = seg.node?.path == focusedPath
        let isPopped = isHovered || isSelected
        let popDistance: CGFloat = effectiveReduceMotion ? 0 : (isHovered ? 3.5 : (isSelected ? 2.0 : 0))
        let baseOuterR: CGFloat = 122.0
        let outerR: CGFloat = isHovered ? 125.0 : (isSelected ? 123.5 : baseOuterR)
        let popOffset = AnnularSectorShape.radialPopOffset(startFrac: start, endFrac: end, distance: popDistance)
        let shape = AnnularSectorShape(startFraction: start, endFraction: end, innerRadius: 103, outerRadius: outerR)
        let hitShape = AnnularSectorShape(startFraction: start, endFraction: end, innerRadius: 103, outerRadius: baseOuterR)
        let opacity: Double = hasOuterHover ? (isHovered ? 1.0 : 0.44) : 1.0

        let strokeColor: Color = {
            if isHovered {
                return Color.white.opacity(theme.isDark ? 0.62 : 0.88)
            }
            if isSelected {
                return theme.inkPrimary.opacity(theme.isDark ? 0.36 : 0.25)
            }
            return .clear
        }()

        return ZStack {
            shape
                .fill(seg.color)
                .overlay(
                    shape.stroke(strokeColor, lineWidth: isHovered ? 1.25 : 0.9)
                )
                .shadow(
                    color: isHovered ? seg.color.opacity(theme.isDark ? 0.32 : 0.22) : .clear,
                    radius: 4.5,
                    x: 0,
                    y: 1
                )
                .opacity(opacity)
                .offset(popOffset)
                .allowsHitTesting(false)
                .animation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion), value: isPopped)
                .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: effectiveReduceMotion), value: opacity)

            Color.clear
                .contentShape(hitShape)
                .onHover { entering in
                    withAnimation(WorkbenchMotion.hover(entering: entering, reduceMotion: effectiveReduceMotion)) {
                        hoveredOuterID = entering ? seg.id : (hoveredOuterID == seg.id ? nil : hoveredOuterID)
                    }
                }
                .onTapGesture(count: 1) {
                    if let node = seg.node {
                        onFocusNode(node)
                    }
                }
                .simultaneousGesture(
                    TapGesture(count: 2).onEnded {
                        if let node = seg.node, node.isDirectory && !node.isUnreadable {
                            onDrillDown(node)
                        }
                    }
                )
        }
        .zIndex(isHovered ? 3 : (isSelected ? 2 : 1))
    }

    // MARK: - Squarified Superellipse Treemap (Spec §2.3 Stage 3)

    private var treemapCanvas: some View {
        GeometryReader { geo in
            let tiles = DiskMapLayoutEngine.computeTreemap(slices: slices, in: CGRect(origin: .zero, size: geo.size))
            let hasHover = hoveredID != nil && tiles.contains(where: { $0.slice.id == hoveredID })
            ZStack(alignment: .topLeading) {
                ForEach(tiles) { tile in
                    treemapTile(tile, hasAnyHover: hasHover)
                }
            }
        }
        .frame(minHeight: 240, maxHeight: .infinity)
    }

    private func treemapTile(_ tile: DiskMapTreemapTile, hasAnyHover: Bool) -> some View {
        let inset = tile.rect.insetBy(dx: 1.5, dy: 1.5)
        let w = max(0, inset.width), h = max(0, inset.height)
        let isFocused = tile.slice.node?.path == focusedPath || focusedTileID == tile.slice.id
        let isHovered = hoveredID == tile.slice.id
        let pctText = String(format: "%.0f%%", tile.slice.fraction * 100)
        let showHeader = w >= 48 && h >= 24
        let showSize = w >= 86 && h >= 44
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        let borderColor: Color = {
            if isFocused { return theme.inkPrimary }
            if isHovered { return Color.white.opacity(theme.isDark ? 0.62 : 0.85) }
            return Color.white.opacity(theme.isDark ? 0.08 : 0.14)
        }()

        return ZStack(alignment: .topLeading) {
            shape
                .fill(tile.slice.swatch.fill)
                .overlay {
                    if isHovered || isFocused {
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isHovered ? (theme.isDark ? 0.18 : 0.26) : 0.10),
                                    Color.white.opacity(0.01)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                }
                .overlay(
                    shape.strokeBorder(
                        borderColor,
                        lineWidth: isFocused ? 2.0 : (isHovered ? 1.4 : 0.6)
                    )
                )

            if showHeader {
                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 4) {
                        Text(tile.slice.name).font(.system(size: 11.2, weight: .semibold)).lineLimit(1)
                        if !showSize && w >= 70 {
                            Text(pctText).font(.system(size: 10, weight: .medium)).monospacedDigit()
                        }
                    }
                    if showSize {
                        Text("\(ByteFormatting.format(tile.slice.sizeBytes)) · \(pctText)")
                            .font(.system(size: 10, weight: .medium))
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(tile.slice.swatch.ink)
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
            }
        }
        .frame(width: w, height: h)
        .opacity(hasAnyHover && !isHovered && !isFocused ? 0.74 : 1.0)
        .offset(x: inset.minX, y: inset.minY)
        .contentShape(shape)
        .animation(WorkbenchMotion.hover(entering: isHovered, reduceMotion: effectiveReduceMotion), value: isHovered)
        .animation(WorkbenchMotion.tabSlide(reduceMotion: effectiveReduceMotion), value: isFocused)
        .animation(WorkbenchMotion.hover(entering: hasAnyHover, reduceMotion: effectiveReduceMotion), value: hasAnyHover)
        .focusable()
        .focusEffectDisabled()
        .focused($focusedTileID, equals: tile.slice.id)
        .onChange(of: focusedTileID) { _, newID in
            if newID == tile.slice.id, let node = tile.slice.node {
                onFocusNode(node)
            }
        }
        .onHover { hovering in
            withAnimation(WorkbenchMotion.hover(entering: hovering, reduceMotion: effectiveReduceMotion)) {
                hoveredID = hovering ? tile.slice.id : (hoveredID == tile.slice.id ? nil : hoveredID)
            }
        }
        .onTapGesture(count: 1) {
            focusedTileID = tile.slice.id
            if let node = tile.slice.node { onFocusNode(node) }
        }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                if let node = tile.slice.node, node.isDirectory && !node.isUnreadable {
                    onDrillDown(node)
                }
            }
        )
    }
}
