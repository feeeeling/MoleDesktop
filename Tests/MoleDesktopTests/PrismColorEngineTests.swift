import XCTest
@testable import MoleDesktopCore

final class PrismColorEngineTests: XCTestCase {
    func testAll48ThemePalettesMeetWCAGContrastGuardrails() {
        let engine = PrismColorEngine()
        engine.clearCache()

        var testedCount = 0
        for seed in MeridianThemeSeed.allCases {
            for style in PrismColorStyle.allCases {
                for isDark in [false, true] {
                    let tokens = engine.tokens(seed: seed, style: style, isDark: isDark, elevatedSheet: false)
                    testedCount += 1
                    let tag = "\(seed.rawValue)/\(style.rawValue)/\(isDark ? "dark" : "light")"

                    // 1. All 3 ink tiers vs all 4 surface tiers >= 4.5:1
                    let surfaces = [
                        ("page", tokens.pageRGB),
                        ("card", tokens.cardRGB),
                        ("block", tokens.blockRGB),
                        ("inset", tokens.insetRGB)
                    ]
                    for (surfName, surfRGB) in surfaces {
                        XCTAssertGreaterThanOrEqual(
                            tokens.inkPrimaryRGB.contrastRatio(against: surfRGB), 4.5,
                            "\(tag) inkPrimary vs \(surfName)"
                        )
                        XCTAssertGreaterThanOrEqual(
                            tokens.inkSecondaryRGB.contrastRatio(against: surfRGB), 4.5,
                            "\(tag) inkSecondary vs \(surfName)"
                        )
                        XCTAssertGreaterThanOrEqual(
                            tokens.inkTertiaryRGB.contrastRatio(against: surfRGB), 4.5,
                            "\(tag) inkTertiary vs \(surfName)"
                        )
                    }

                    // 2. Primary action button text >= 4.5:1 and fill vs card >= 3.0:1
                    XCTAssertGreaterThanOrEqual(
                        tokens.onPrimaryFillRGB.contrastRatio(against: tokens.primaryFillRGB), 4.5,
                        "\(tag) onPrimaryFill vs primaryFill"
                    )
                    XCTAssertGreaterThanOrEqual(
                        tokens.primaryFillRGB.contrastRatio(against: tokens.cardRGB), 3.0,
                        "\(tag) primaryFill vs card"
                    )

                    // 3. Primary accent ink >= 4.5:1 against card and inset
                    XCTAssertGreaterThanOrEqual(
                        tokens.primaryInkRGB.contrastRatio(against: tokens.cardRGB), 4.5,
                        "\(tag) primaryInk vs card"
                    )
                    XCTAssertGreaterThanOrEqual(
                        tokens.primaryInkRGB.contrastRatio(against: tokens.insetRGB), 4.5,
                        "\(tag) primaryInk vs inset"
                    )

                    // 4. Control border >= 3.0:1 against card
                    XCTAssertGreaterThanOrEqual(
                        tokens.controlBorderRGB.contrastRatio(against: tokens.cardRGB), 3.0,
                        "\(tag) controlBorder vs card"
                    )

                    // 5. Status colors & danger button >= 4.5:1
                    XCTAssertGreaterThanOrEqual(
                        tokens.successInkRGB.contrastRatio(against: tokens.successSoftRGB), 4.5,
                        "\(tag) successInk vs successSoft"
                    )
                    XCTAssertGreaterThanOrEqual(
                        tokens.warningInkRGB.contrastRatio(against: tokens.warningSoftRGB), 4.5,
                        "\(tag) warningInk vs warningSoft"
                    )
                    XCTAssertGreaterThanOrEqual(
                        tokens.dangerInkRGB.contrastRatio(against: tokens.dangerSoftRGB), 4.5,
                        "\(tag) dangerInk vs dangerSoft"
                    )
                    XCTAssertGreaterThanOrEqual(
                        tokens.onDangerFillRGB.contrastRatio(against: tokens.dangerFillRGB), 4.5,
                        "\(tag) onDangerFill vs dangerFill"
                    )

                    // 6. All 6 Sunburst / Treemap swatches have >= 4.5:1 local ink contrast
                    XCTAssertEqual(tokens.sunburstSwatches.count, 6, "\(tag) sunburst swatch count")
                    for (idx, swatch) in tokens.sunburstSwatches.enumerated() {
                        XCTAssertGreaterThanOrEqual(
                            swatch.inkRGB.contrastRatio(against: swatch.fillRGB), 4.5,
                            "\(tag) sunburst[\(idx)] ink vs fill"
                        )
                    }
                }
            }
        }

        XCTAssertEqual(testedCount, 48)
        XCTAssertEqual(engine.cachedCount, 48)
    }

    func testCacheCapacityCappedAt64AndDeterministic() {
        let engine = PrismColorEngine()
        engine.clearCache()

        // Generate 96 unique keys (48 normal + 48 elevatedSheet) to exercise 64-slot eviction
        for elevated in [false, true] {
            for seed in MeridianThemeSeed.allCases {
                for style in PrismColorStyle.allCases {
                    for isDark in [false, true] {
                        _ = engine.tokens(seed: seed, style: style, isDark: isDark, elevatedSheet: elevated)
                    }
                }
            }
        }
        XCTAssertLessThanOrEqual(engine.cachedCount, 64)

        let a = engine.tokens(seed: .emerald, style: .tinted, isDark: false)
        let b = engine.tokens(seed: .emerald, style: .tinted, isDark: false)
        XCTAssertEqual(a, b)
    }

    func testSurfaceHierarchyAndStyleDifferentiation() {
        let engine = PrismColorEngine()
        let tintedLight = engine.tokens(seed: .emerald, style: .tinted, isDark: false)
        let monoLight = engine.tokens(seed: .emerald, style: .monochrome, isDark: false)
        let tintedDark = engine.tokens(seed: .emerald, style: .tinted, isDark: true)

        // Light card is brighter than page, and never harsh pure #FFFFFF
        XCTAssertGreaterThan(tintedLight.cardRGB.relativeLuminance, tintedLight.pageRGB.relativeLuminance)
        XCTAssertNotEqual(tintedLight.cardRGB, RGBTriplet.pureWhite)

        // Dark surfaces strictly ascend: page < card < block < inset
        XCTAssertLessThan(tintedDark.pageRGB.relativeLuminance, tintedDark.cardRGB.relativeLuminance)
        XCTAssertLessThan(tintedDark.cardRGB.relativeLuminance, tintedDark.blockRGB.relativeLuminance)
        XCTAssertLessThan(tintedDark.blockRGB.relativeLuminance, tintedDark.insetRGB.relativeLuminance)

        // Tinted surface carries subtle hue distinct from pure monochrome
        XCTAssertNotEqual(tintedLight.pageRGB, monoLight.pageRGB)
        XCTAssertEqual(monoLight.pageRGB.r, monoLight.pageRGB.g, accuracy: 0.005)
        XCTAssertEqual(monoLight.pageRGB.g, monoLight.pageRGB.b, accuracy: 0.005)
    }

    func testAmberWarningHueAvoidanceAndMonochromeDarkSeriesContrast() {
        let engine = PrismColorEngine()
        let amberSeedOK = OKLCHMath.rgbToOKLCH(RGBTriplet.fromHex(MeridianThemeSeed.amber.seedHex))

        // P1-2: Amber theme warning shifts away from seed hue (~66.8°) toward tangerine-coral (~44°)
        for style in [PrismColorStyle.tinted, .vivid, .soft] {
            for isDark in [false, true] {
                let tokens = engine.tokens(seed: .amber, style: style, isDark: isDark)
                let warningOK = OKLCHMath.rgbToOKLCH(tokens.warningFillRGB)
                let deltaH = min(abs(warningOK.H - amberSeedOK.H), 360.0 - abs(warningOK.H - amberSeedOK.H))
                XCTAssertGreaterThanOrEqual(
                    deltaH, 18.0,
                    "Expected amber/\(style.rawValue)/\(isDark ? "dark" : "light") warning hue separation >= 18°, got \(deltaH)°"
                )
                XCTAssertGreaterThanOrEqual(
                    tokens.warningInkRGB.contrastRatio(against: tokens.warningSoftRGB), 4.5,
                    "Expected amber warningInk vs warningSoft >= 4.5:1"
                )
            }
        }

        // P2-5: Monochrome dark E-core series2 sits clearly above inset track and below P-core primaryFill
        let monoDark = engine.tokens(seed: .emerald, style: .monochrome, isDark: true)
        XCTAssertGreaterThan(monoDark.series2RGB.relativeLuminance, monoDark.insetRGB.relativeLuminance)
        XCTAssertLessThan(monoDark.series2RGB.relativeLuminance, monoDark.primaryFillRGB.relativeLuminance)
        XCTAssertGreaterThanOrEqual(monoDark.series2RGB.contrastRatio(against: monoDark.insetRGB), 2.5)
    }
}
