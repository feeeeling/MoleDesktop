import AppKit
import Observation
import SwiftUI
import MoleDesktopCore

/// Window-local coordinator isolating Disk Map hover & scroll-suppression state from `AnalyzeView`.
/// - Direct Sunburst/Treemap hover updates immediately (0ms latency) and highlights the matching list row.
/// - List row hover is suppressed during active `NSScrollView` live scrolling and coalesced (~70ms)
///   when sweeping across rows so the Sunburst never stutters or churns numbers while scrolling.
@Observable
@MainActor
final class DiskMapHoverCoordinator {
    /// Set ONLY when hovering directly on a Sunburst slice or Treemap tile (drives list row highlight).
    var chartHoveredID: String?
    /// Coalesced target ID rendered by the Sunburst/Treemap preview.
    var chartPreviewID: String?

    @ObservationIgnored private var rawListHoveredID: String?
    @ObservationIgnored private var isListScrolling = false
    @ObservationIgnored private var listDebounceTask: Task<Void, Never>?
    @ObservationIgnored private var scrollSettleTask: Task<Void, Never>?

    let enterDebounceNanoseconds: UInt64
    let exitDebounceNanoseconds: UInt64
    let scrollSettleNanoseconds: UInt64

    init(
        enterDebounceMs: UInt64 = 70,
        exitDebounceMs: UInt64 = 45,
        scrollSettleMs: UInt64 = 110
    ) {
        self.enterDebounceNanoseconds = enterDebounceMs * 1_000_000
        self.exitDebounceNanoseconds = exitDebounceMs * 1_000_000
        self.scrollSettleNanoseconds = scrollSettleMs * 1_000_000
    }

    deinit {
        listDebounceTask?.cancel()
        scrollSettleTask?.cancel()
    }

    func setChartHover(_ id: String?) {
        listDebounceTask?.cancel()
        listDebounceTask = nil
        if chartHoveredID != id {
            chartHoveredID = id
        }
        let target = id ?? (isListScrolling ? nil : rawListHoveredID)
        if chartPreviewID != target {
            chartPreviewID = target
        }
    }

    func setListHover(_ id: String?) {
        rawListHoveredID = id
        guard chartHoveredID == nil else { return }

        listDebounceTask?.cancel()
        listDebounceTask = nil

        guard !isListScrolling else {
            return
        }

        let delay = (id != nil) ? enterDebounceNanoseconds : exitDebounceNanoseconds
        let candidate = id
        listDebounceTask = Task { @MainActor [weak self] in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: delay)
            }
            guard !Task.isCancelled, let self else { return }
            guard !self.isListScrolling, self.chartHoveredID == nil, self.rawListHoveredID == candidate else { return }
            if self.chartPreviewID != candidate {
                self.chartPreviewID = candidate
            }
        }
    }

    func clearListHover(ifMatching id: String) {
        guard rawListHoveredID == id || (rawListHoveredID == nil && chartPreviewID == id) else { return }
        setListHover(nil)
    }

    func setListScrolling(_ scrolling: Bool) {
        if scrolling {
            scrollSettleTask?.cancel()
            scrollSettleTask = nil
            listDebounceTask?.cancel()
            listDebounceTask = nil
            isListScrolling = true
            rawListHoveredID = nil
            if chartHoveredID == nil && chartPreviewID != nil {
                chartPreviewID = nil
            }
        } else {
            scrollSettleTask?.cancel()
            let settleDelay = scrollSettleNanoseconds
            scrollSettleTask = Task { @MainActor [weak self] in
                if settleDelay > 0 {
                    try? await Task.sleep(nanoseconds: settleDelay)
                }
                guard !Task.isCancelled, let self else { return }
                self.isListScrolling = false
                if self.chartHoveredID == nil, let pending = self.rawListHoveredID, self.chartPreviewID != pending {
                    self.chartPreviewID = pending
                }
            }
        }
    }

    func reset() {
        listDebounceTask?.cancel()
        listDebounceTask = nil
        scrollSettleTask?.cancel()
        scrollSettleTask = nil
        rawListHoveredID = nil
        isListScrolling = false
        if chartHoveredID != nil { chartHoveredID = nil }
        if chartPreviewID != nil { chartPreviewID = nil }
    }
}

/// Zero-hit-test AppKit bridge that observes enclosing `NSScrollView` live scroll start/end
/// so list scroll momentum smoothly pauses transient hover-preview updates on the Sunburst.
struct DiskMapScrollActivityObserver: NSViewRepresentable {
    let onScrollingChanged: (Bool) -> Void

    func makeNSView(context: Context) -> ObserverNSView {
        ObserverNSView(onScrollingChanged: onScrollingChanged)
    }

    func updateNSView(_ nsView: ObserverNSView, context: Context) {
        nsView.onScrollingChanged = onScrollingChanged
        nsView.attachIfNeeded()
    }

    static func dismantleNSView(_ nsView: ObserverNSView, coordinator: ()) {
        nsView.detach()
    }

    final class ObserverNSView: NSView {
        var onScrollingChanged: ((Bool) -> Void)?
        private weak var observedScrollView: NSScrollView?
        private var observers: [NSObjectProtocol] = []

        init(onScrollingChanged: @escaping (Bool) -> Void) {
            self.onScrollingChanged = onScrollingChanged
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override var isOpaque: Bool { false }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            attachIfNeeded()
        }

        func attachIfNeeded() {
            let currentScrollView = enclosingScrollView
            guard currentScrollView !== observedScrollView else { return }
            detach()
            guard let scrollView = currentScrollView else { return }
            observedScrollView = scrollView
            let center = NotificationCenter.default
            let startObs = center.addObserver(
                forName: NSScrollView.willStartLiveScrollNotification,
                object: scrollView,
                queue: .main
            ) { [weak self] _ in
                self?.onScrollingChanged?(true)
            }
            let endObs = center.addObserver(
                forName: NSScrollView.didEndLiveScrollNotification,
                object: scrollView,
                queue: .main
            ) { [weak self] _ in
                self?.onScrollingChanged?(false)
            }
            observers = [startObs, endObs]
        }

        func detach() {
            let center = NotificationCenter.default
            for obs in observers {
                center.removeObserver(obs)
            }
            observers.removeAll()
            observedScrollView = nil
        }

        deinit {
            detach()
        }
    }
}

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
