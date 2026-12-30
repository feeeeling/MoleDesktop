#!/usr/bin/env swift
import AppKit
import Foundation

// Generates a crisp, Quiet & Native macOS app icon (.icns) for MoleDesktop
let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: generate-icon.swift <output-icns-path>\n", stderr)
    exit(1)
}
let outputICNS = args[1]

let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("MoleDesktopIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tempDir) }

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: s, height: s)

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext

    // Transparent canvas with standard macOS squircle inset (~8.5%)
    let inset = s * 0.085
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.225
    let squircle = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Subtle deep slate gradient background
    cg.saveGState()
    cg.addPath(squircle)
    cg.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let colors = [
        CGColor(colorSpace: colorSpace, components: [0.11, 0.14, 0.16, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.06, 0.08, 0.10, 1.0])!
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0]) {
        cg.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.midX, y: rect.maxY),
            end: CGPoint(x: rect.midX, y: rect.minY),
            options: []
        )
    }

    // Soft radial emerald ambient glow at center
    let glowColors = [
        CGColor(colorSpace: colorSpace, components: [0.18, 0.72, 0.50, 0.24])!,
        CGColor(colorSpace: colorSpace, components: [0.18, 0.72, 0.50, 0.0])!
    ] as CFArray
    if let radial = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        cg.drawRadialGradient(
            radial,
            startCenter: CGPoint(x: rect.midX, y: rect.midY),
            startRadius: 0,
            endCenter: CGPoint(x: rect.midX, y: rect.midY),
            endRadius: rect.width * 0.48,
            options: []
        )
    }
    cg.restoreGState()

    // Crisp hairline inner highlight
    cg.saveGState()
    cg.addPath(squircle)
    cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.14])!)
    cg.setLineWidth(max(1.0, s * 0.008))
    cg.strokePath()
    cg.restoreGState()

    // Geometric concentric storage/clean ring + clean emerald four-point star
    let center = CGPoint(x: s / 2, y: s / 2)
    let outerR = rect.width * 0.30
    cg.saveGState()
    cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.16])!)
    cg.setLineWidth(max(1.5, s * 0.032))
    cg.addArc(center: center, radius: outerR, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    cg.strokePath()

    // Active emerald arc (~72%)
    cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0.24, 0.80, 0.56, 1.0])!)
    cg.setLineCap(.round)
    cg.addArc(center: center, radius: outerR, startAngle: .pi * 0.5, endAngle: -.pi * 0.92, clockwise: true)
    cg.strokePath()

    // Center quiet 4-point sparkle
    let starR = rect.width * 0.145
    let innerR = starR * 0.32
    let star = CGMutablePath()
    for i in 0..<8 {
        let angle = (CGFloat(i) * .pi / 4.0) + (.pi / 2.0)
        let r = (i % 2 == 0) ? starR : innerR
        let pt = CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r)
        if i == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
    }
    star.closeSubpath()
    cg.addPath(star)
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: [0.93, 0.97, 0.95, 0.96])!)
    cg.fillPath()
    cg.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let specs: [(name: String, pixels: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for spec in specs {
    if let data = renderIcon(size: spec.pixels) {
        try data.write(to: tempDir.appendingPathComponent(spec.name))
    }
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tempDir.path, "-o", outputICNS]
try proc.run()
proc.waitUntilExit()
if proc.terminationStatus != 0 {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(proc.terminationStatus)
}
print("Generated icon at \(outputICNS)")
