import CoreGraphics
import Foundation

/// Pure geometry math for Fritsch-Carlson Monotone Cubic Hermite Splines and
/// optical pixel-bounds normalization used across MoleDesktop visualizations.
public struct CubicBezierSegment: Sendable, Equatable {
    public let start: CGPoint
    public let control1: CGPoint
    public let control2: CGPoint
    public let end: CGPoint

    public init(start: CGPoint, control1: CGPoint, control2: CGPoint, end: CGPoint) {
        self.start = start
        self.control1 = control1
        self.control2 = control2
        self.end = end
    }

    /// Evaluates the cubic Bézier curve at parameter `t` in `[0, 1]`.
    public func point(at t: CGFloat) -> CGPoint {
        let u = 1.0 - t
        let tt = t * t
        let uu = u * u
        let uuu = uu * u
        let ttt = tt * t
        let x = uuu * start.x
            + 3.0 * uu * t * control1.x
            + 3.0 * u * tt * control2.x
            + ttt * end.x
        let y = uuu * start.y
            + 3.0 * uu * t * control1.y
            + 3.0 * u * tt * control2.y
            + ttt * end.y
        return CGPoint(x: x, y: y)
    }
}

public enum MonotoneSpline {
    /// Computes Fritsch-Carlson monotone cubic Hermite Bézier segments through `points`.
    /// Points must be ordered with strictly increasing `x`. Guarantees zero overshoot
    /// beyond adjacent sample `y` values on ramps, steps, and local extrema.
    public static func segments(through points: [CGPoint]) -> [CubicBezierSegment] {
        let n = points.count
        guard n >= 2 else { return [] }
        if n == 2 {
            let p0 = points[0]
            let p1 = points[1]
            let dx = (p1.x - p0.x) / 3.0
            let dy = (p1.y - p0.y) / 3.0
            return [
                CubicBezierSegment(
                    start: p0,
                    control1: CGPoint(x: p0.x + dx, y: p0.y + dy),
                    control2: CGPoint(x: p1.x - dx, y: p1.y - dy),
                    end: p1
                )
            ]
        }

        // 1. Secant slopes delta_k and intervals h_k
        var h = [CGFloat](repeating: 0, count: n - 1)
        var delta = [CGFloat](repeating: 0, count: n - 1)
        for i in 0..<(n - 1) {
            let dx = max(1e-6, points[i + 1].x - points[i].x)
            h[i] = dx
            delta[i] = (points[i + 1].y - points[i].y) / dx
        }

        // 2. Initial tangents m_k
        var m = [CGFloat](repeating: 0, count: n)
        m[0] = delta[0]
        m[n - 1] = delta[n - 2]
        for i in 1..<(n - 1) {
            if delta[i - 1] * delta[i] <= 0 {
                m[i] = 0
            } else {
                // Weighted harmonic mean preserves monotonicity for non-uniform spacing too
                let w1 = 2.0 * h[i] + h[i - 1]
                let w2 = h[i] + 2.0 * h[i - 1]
                m[i] = (w1 + w2) / (w1 / delta[i - 1] + w2 / delta[i])
            }
        }

        // 3. Fritsch-Carlson overshoot clamping
        for i in 0..<(n - 1) {
            if abs(delta[i]) < 1e-9 {
                m[i] = 0
                m[i + 1] = 0
            } else {
                let alpha = m[i] / delta[i]
                let beta = m[i + 1] / delta[i]
                let normSq = alpha * alpha + beta * beta
                if normSq > 9.0 {
                    let tau = 3.0 / sqrt(normSq)
                    m[i] = tau * alpha * delta[i]
                    m[i + 1] = tau * beta * delta[i]
                }
            }
        }

        // 4. Convert Hermite tangents to cubic Bézier control points
        var result: [CubicBezierSegment] = []
        result.reserveCapacity(n - 1)
        for i in 0..<(n - 1) {
            let p0 = points[i]
            let p1 = points[i + 1]
            let dx = h[i] / 3.0
            let c1 = CGPoint(x: p0.x + dx, y: p0.y + m[i] * dx)
            let c2 = CGPoint(x: p1.x - dx, y: p1.y - m[i + 1] * dx)
            result.append(CubicBezierSegment(start: p0, control1: c1, control2: c2, end: p1))
        }
        return result
    }
}

/// Computes optical centered square crop rectangles from raw RGBA alpha planes
/// so macOS squircle icons with transparent padding + asymmetric drop shadows
/// render dead-center inside in-app `RoundedRectangle` frames without arbitrary `.scaleEffect`.
public enum ImageAlphaBounds {
    /// Returns a centered square pixel crop rect covering pixels with `alpha >= threshold`.
    /// Returns `nil` if the image is already effectively full-bleed (no meaningful transparent margin).
    public static func centeredOpaqueSquareRect(
        width: Int,
        height: Int,
        alphaAt: (_ x: Int, _ y: Int) -> UInt8,
        threshold: UInt8 = 128,
        insetPixels: Int = 0
    ) -> CGRect? {
        guard width > 0, height > 0 else { return nil }
        var minX = width
        var minY = height
        var maxX = -1
        var maxY = -1

        for y in 0..<height {
            for x in 0..<width {
                if alphaAt(x, y) >= threshold {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }

        guard maxX >= minX, maxY >= minY else { return nil }

        let inset = max(0, insetPixels)
        let left = min(maxX, minX + inset)
        let top = min(maxY, minY + inset)
        let right = max(left + 1, maxX + 1 - inset)
        let bottom = max(top + 1, maxY + 1 - inset)

        let bw = right - left
        let bh = bottom - top

        // If already full-bleed (within 2% of canvas dimensions), no cropping is needed.
        if bw >= Int(Double(width) * 0.98) && bh >= Int(Double(height) * 0.98) {
            return nil
        }

        // Center a square around the opaque bounding box's exact midpoint.
        let side = min(min(width, height), max(bw, bh))
        let midX = Double(left + right) * 0.5
        let midY = Double(top + bottom) * 0.5
        let x0 = min(max(0.0, (midX - Double(side) * 0.5).rounded()), Double(width - side))
        let y0 = min(max(0.0, (midY - Double(side) * 0.5).rounded()), Double(height - side))
        return CGRect(x: x0, y: y0, width: Double(side), height: Double(side))
    }
}
