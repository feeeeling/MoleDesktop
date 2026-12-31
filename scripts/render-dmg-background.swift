#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Renders a minimalist, quiet-precision 660x420 @2x (1320x840) DMG installer background image.
// Designed for Finder icon placement:
//   - Left icon  (MoleDesktop.app): x = 175, y = 205 (in 660x420 pt coordinates)
//   - Right icon (Applications):    x = 485, y = 205 (in 660x420 pt coordinates)
//
// Usage: render-dmg-background.swift <output-png-path> [version]

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: render-dmg-background.swift <output-png-path> [version]\n", stderr)
    exit(1)
}
let outputPath = args[1]
let version = args.count >= 3 ? args[2] : "1.1.1"

let logicalWidth: CGFloat = 660
let logicalHeight: CGFloat = 420
let scale: CGFloat = 2.0
let pixelWidth = Int(logicalWidth * scale)
let pixelHeight = Int(logicalHeight * scale)

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: pixelWidth,
    pixelsHigh: pixelHeight,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
rep.size = NSSize(width: logicalWidth, height: logicalHeight)

NSGraphicsContext.saveGraphicsState()
guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else {
    fputs("Error: failed to create NSGraphicsContext\n", stderr)
    exit(1)
}
NSGraphicsContext.current = nsCtx
let cg = nsCtx.cgContext
cg.setAllowsAntialiasing(true)
cg.setShouldAntialias(true)
cg.setAllowsFontSmoothing(true)
cg.setShouldSmoothFonts(true)

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

// 1. Warm light paper-gray vertical gradient background (#F7F7F5 -> #ECECE8)
let bgColors = [
    CGColor(colorSpace: colorSpace, components: [0.969, 0.969, 0.961, 1.0])!,
    CGColor(colorSpace: colorSpace, components: [0.933, 0.933, 0.918, 1.0])!
] as CFArray
if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
    cg.drawLinearGradient(
        bgGradient,
        start: CGPoint(x: logicalWidth / 2, y: logicalHeight),
        end: CGPoint(x: logicalWidth / 2, y: 0),
        options: []
    )
}

// 2. Subtle top-center mineral emerald ambient radial glow (very quiet)
let glowColors = [
    CGColor(colorSpace: colorSpace, components: [0.16, 0.72, 0.52, 0.065])!,
    CGColor(colorSpace: colorSpace, components: [0.16, 0.72, 0.52, 0.0])!
] as CFArray
if let radial = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
    cg.drawRadialGradient(
        radial,
        startCenter: CGPoint(x: logicalWidth / 2, y: logicalHeight - 70),
        startRadius: 0,
        endCenter: CGPoint(x: logicalWidth / 2, y: logicalHeight - 70),
        endRadius: 280,
        options: []
    )
}

// Helper to draw centered attributed text (yFromTop uses Finder's top-down coordinates)
func drawCenteredText(
    _ text: String,
    yFromTop: CGFloat,
    font: NSFont,
    color: NSColor,
    kern: CGFloat = 0
) {
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color,
        .kern: kern
    ]
    let attrStr = NSAttributedString(string: text, attributes: attrs)
    let size = attrStr.size()
    let x = (logicalWidth - size.width) / 2.0
    let y = logicalHeight - yFromTop - size.height / 2.0
    attrStr.draw(at: NSPoint(x: x, y: y))
}

// 3. Minimalist header brand mark + subtle version subtitle
drawCenteredText(
    "MoleDesktop",
    yFromTop: 52,
    font: NSFont.systemFont(ofSize: 21, weight: .semibold),
    color: NSColor(srgbRed: 0.12, green: 0.13, blue: 0.14, alpha: 0.92),
    kern: -0.3
)

drawCenteredText(
    "v\(version)  ·  Self-Contained macOS Utility",
    yFromTop: 76,
    font: NSFont.systemFont(ofSize: 11.5, weight: .regular),
    color: NSColor(srgbRed: 0.36, green: 0.38, blue: 0.40, alpha: 0.78),
    kern: 0.15
)

// 4. Soft subtle target drop zone around Applications icon (right side: x=485, yFromTop=205)
let iconCenterYFromBottom = logicalHeight - 205
let dropZoneRect = CGRect(x: 485 - 66, y: iconCenterYFromBottom - 66, width: 132, height: 132)
let dropZonePath = CGPath(roundedRect: dropZoneRect, cornerWidth: 28, cornerHeight: 28, transform: nil)
cg.saveGState()
cg.addPath(dropZonePath)
cg.setFillColor(CGColor(colorSpace: colorSpace, components: [0.10, 0.12, 0.14, 0.028])!)
cg.fillPath()
cg.addPath(dropZonePath)
cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0.12, 0.62, 0.45, 0.24])!)
cg.setLineWidth(1.25)
cg.setLineDash(phase: 0, lengths: [5, 5])
cg.strokePath()
cg.restoreGState()

// 5. Refined minimalist horizontal arrow between x=175 and x=485 (centered at x=330)
let arrowY = iconCenterYFromBottom
let arrowStartX: CGFloat = 286
let arrowEndX: CGFloat = 374
let headLen: CGFloat = 9
let headSpread: CGFloat = 6.5

cg.saveGState()
cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0.12, 0.62, 0.45, 0.85])!)
cg.setLineWidth(2.0)
cg.setLineCap(.round)
cg.setLineJoin(.round)

// Subtle emerald pill capsule behind arrow
let pillRect = CGRect(x: 274, y: arrowY - 18, width: 112, height: 36)
let pillPath = CGPath(roundedRect: pillRect, cornerWidth: 18, cornerHeight: 18, transform: nil)
cg.addPath(pillPath)
cg.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.68])!)
cg.fillPath()
cg.addPath(pillPath)
cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0.10, 0.12, 0.14, 0.08])!)
cg.setLineWidth(1.0)
cg.strokePath()

// Arrow shaft + chevron
cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0.11, 0.58, 0.43, 0.90])!)
cg.setLineWidth(2.0)
cg.move(to: CGPoint(x: arrowStartX, y: arrowY))
cg.addLine(to: CGPoint(x: arrowEndX, y: arrowY))
cg.move(to: CGPoint(x: arrowEndX - headLen, y: arrowY + headSpread))
cg.addLine(to: CGPoint(x: arrowEndX, y: arrowY))
cg.addLine(to: CGPoint(x: arrowEndX - headLen, y: arrowY - headSpread))
cg.strokePath()
cg.restoreGState()

// 6. Clean bilingual drag-to-install instruction below icons
drawCenteredText(
    "拖入应用程序以完成安装  ·  Drag to Applications",
    yFromTop: 342,
    font: NSFont.systemFont(ofSize: 13, weight: .medium),
    color: NSColor(srgbRed: 0.20, green: 0.22, blue: 0.24, alpha: 0.85),
    kern: 0.1
)

drawCenteredText(
    "内置 Mole 引擎，开箱即用  ·  Built-in Mole Engine, Ready Out of the Box",
    yFromTop: 368,
    font: NSFont.systemFont(ofSize: 11, weight: .regular),
    color: NSColor(srgbRed: 0.42, green: 0.44, blue: 0.46, alpha: 0.72),
    kern: 0.1
)

NSGraphicsContext.restoreGraphicsState()

let outURL = URL(fileURLWithPath: outputPath)
try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
guard let data = rep.representation(using: .png, properties: [:]) else {
    fputs("Error: failed to encode DMG background PNG\n", stderr)
    exit(1)
}
try data.write(to: outURL)
print("Rendered DMG background (\(pixelWidth)x\(pixelHeight) @2x) -> \(outputPath)")
