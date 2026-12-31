import AppKit
import CoreGraphics
import XCTest
@testable import MoleDesktopCore

final class Phase1MotionAndGeometryTests: XCTestCase {

    func testMonotoneSplineProducesZeroOvershootOnStepAndExtrema() {
        // Step-like telemetry spike: flat low -> abrupt jump -> flat high -> drop
        let samples: [CGPoint] = [
            CGPoint(x: 0, y: 10),
            CGPoint(x: 10, y: 10),
            CGPoint(x: 20, y: 90),
            CGPoint(x: 30, y: 90),
            CGPoint(x: 40, y: 20),
            CGPoint(x: 50, y: 20)
        ]

        let segments = MonotoneSpline.segments(through: samples)
        XCTAssertEqual(segments.count, samples.count - 1)

        for (idx, seg) in segments.enumerated() {
            let p0 = samples[idx]
            let p1 = samples[idx + 1]
            let lo = min(p0.y, p1.y) - 1e-4
            let hi = max(p0.y, p1.y) + 1e-4

            XCTAssertEqual(seg.start.x, p0.x, accuracy: 1e-5)
            XCTAssertEqual(seg.start.y, p0.y, accuracy: 1e-5)
            XCTAssertEqual(seg.end.x, p1.x, accuracy: 1e-5)
            XCTAssertEqual(seg.end.y, p1.y, accuracy: 1e-5)

            for step in 0...20 {
                let t = CGFloat(step) / 20.0
                let pt = seg.point(at: t)
                XCTAssertGreaterThanOrEqual(pt.y, lo, "Segment \(idx) undershot at t=\(t)")
                XCTAssertLessThanOrEqual(pt.y, hi, "Segment \(idx) overshot at t=\(t)")
            }
        }
    }

    func testMonotoneSplineHandlesSmallAndFlatPointSets() {
        XCTAssertTrue(MonotoneSpline.segments(through: []).isEmpty)
        XCTAssertTrue(MonotoneSpline.segments(through: [CGPoint(x: 0, y: 5)]).isEmpty)

        let two = [CGPoint(x: 0, y: 12), CGPoint(x: 20, y: 36)]
        let twoSegs = MonotoneSpline.segments(through: two)
        XCTAssertEqual(twoSegs.count, 1)
        XCTAssertEqual(twoSegs[0].point(at: 0.5).y, 24, accuracy: 1e-4)

        let flat = [CGPoint(x: 0, y: 42), CGPoint(x: 10, y: 42), CGPoint(x: 20, y: 42)]
        let flatSegs = MonotoneSpline.segments(through: flat)
        XCTAssertEqual(flatSegs.count, 2)
        for seg in flatSegs {
            XCTAssertEqual(seg.point(at: 0.5).y, 42, accuracy: 1e-4)
        }
    }

    func testImageAlphaBoundsCentersSquareAndIgnoresDropShadowAlpha() {
        // Simulated 100x100 macOS squircle icon:
        // Solid squircle in [10..90) x [10..90), plus soft bottom drop shadow (alpha=60) down to y=96.
        let rect = ImageAlphaBounds.centeredOpaqueSquareRect(
            width: 100,
            height: 100,
            alphaAt: { x, y in
                if (10..<90).contains(x) && (10..<90).contains(y) {
                    return 255
                }
                if (10..<90).contains(x) && (90..<96).contains(y) {
                    return 60
                }
                return 0
            },
            threshold: 128,
            insetPixels: 0
        )

        XCTAssertEqual(rect, CGRect(x: 10, y: 10, width: 80, height: 80))
    }

    func testImageAlphaBoundsReturnsNilForFullBleedImage() {
        let rect = ImageAlphaBounds.centeredOpaqueSquareRect(
            width: 64,
            height: 64,
            alphaAt: { _, _ in 255 },
            threshold: 128,
            insetPixels: 0
        )
        XCTAssertNil(rect)
    }
}
