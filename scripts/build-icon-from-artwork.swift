#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation
import SwiftUI

// Builds a macOS Big Sur / Sequoia / Tahoe compliant App Icon (.icns and/or transparent PNG)
// from a 1:1 full-bleed source artwork image using Apple's native continuous superellipse squircle.
//
// Usage:
//   build-icon-from-artwork.swift --input <artwork.png|jpg> [--icns <AppIcon.icns>] [--png <preview.png>] [--png-size 512]
//   build-icon-from-artwork.swift <artwork.png|jpg> <AppIcon.icns> [preview.png]

struct CLIOptions {
    var inputPath: String = ""
    var icnsPath: String?
    var pngPath: String?
    var pngSize: Int = 512
}

func parseArgs() -> CLIOptions {
    let args = Array(CommandLine.arguments.dropFirst())
    var opts = CLIOptions()
    var positionals: [String] = []

    var i = 0
    while i < args.count {
        switch args[i] {
        case "--input", "-i":
            i += 1
            if i < args.count { opts.inputPath = args[i] }
        case "--icns", "-o":
            i += 1
            if i < args.count { opts.icnsPath = args[i] }
        case "--png", "-p":
            i += 1
            if i < args.count { opts.pngPath = args[i] }
        case "--png-size":
            i += 1
            if i < args.count, let v = Int(args[i]), v >= 16, v <= 2048 {
                opts.pngSize = v
            }
        case "--help", "-h":
            print("""
            Usage:
              build-icon-from-artwork.swift --input <artwork> [--icns <out.icns>] [--png <out.png>] [--png-size <px>]
              build-icon-from-artwork.swift <artwork> <out.icns> [out.png]
            """)
            exit(0)
        default:
            positionals.append(args[i])
        }
        i += 1
    }

    if opts.inputPath.isEmpty, positionals.count >= 1 {
        opts.inputPath = positionals[0]
    }
    if opts.icnsPath == nil, positionals.count >= 2 {
        opts.icnsPath = positionals[1]
    }
    if opts.pngPath == nil, positionals.count >= 3 {
        opts.pngPath = positionals[2]
    }

    guard !opts.inputPath.isEmpty, (opts.icnsPath != nil || opts.pngPath != nil) else {
        fputs("Error: provide --input and at least one of --icns or --png.\n", stderr)
        exit(1)
    }
    return opts
}

func loadCGImage(at path: String) -> CGImage {
    let url = URL(fileURLWithPath: path)
    guard let data = try? Data(contentsOf: url),
          let rep = NSBitmapImageRep(data: data),
          let cgImage = rep.cgImage
    else {
        fputs("Error: failed to load artwork image at \(path)\n", stderr)
        exit(1)
    }
    return cgImage
}

/// Constructs Apple's native macOS continuous superellipse squircle path via SwiftUI RoundedRectangle(.continuous).
func makeAppleSquirclePath(in rect: CGRect, cornerRatio: CGFloat = 0.2237) -> CGPath {
    let radius = rect.width * cornerRatio
    return RoundedRectangle(cornerRadius: radius, style: .continuous)
        .path(in: rect)
        .cgPath
}

/// Renders the 1024x1024 master macOS icon following Apple's Big Sur–Sequoia Icon Grid:
/// - 1024x1024 transparent canvas
/// - 824x824 centered continuous squircle (~100px optical margin)
/// - Natural two-layer ambient + contact bottom shadow
/// - Cleanly clipped 1:1 full-bleed artwork (zero white halo)
/// - Subtle top inner specular highlight + refined bottom edge bevel
func renderMaster1024(artwork: CGImage) -> CGImage {
    let canvasSize = 1024
    let s = CGFloat(canvasSize)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    guard let ctx = CGContext(
        data: nil,
        width: canvasSize,
        height: canvasSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fputs("Error: unable to create CGContext for master icon\n", stderr)
        exit(1)
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high
    ctx.clear(CGRect(x: 0, y: 0, width: s, height: s))

    // Apple macOS Icon Grid: 824x824 squircle centered on 1024x1024 canvas (100px margin on all sides)
    let iconSide: CGFloat = 824.0
    let originOffset: CGFloat = (s - iconSide) / 2.0
    let iconRect = CGRect(x: originOffset, y: originOffset, width: iconSide, height: iconSide)
    let squircle = makeAppleSquirclePath(in: iconRect, cornerRatio: 0.2237)

    // 1. Soft ambient + contact drop shadows underneath the squircle (in CG space +y is up, so negative y casts downward)
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -14),
        blur: 28,
        color: CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.30])
    )
    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.05, 0.05, 0.06, 1.0])!)
    ctx.addPath(squircle)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -4),
        blur: 8,
        color: CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.18])
    )
    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.05, 0.05, 0.06, 1.0])!)
    ctx.addPath(squircle)
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Clip to the continuous squircle and draw the source artwork with subtle 2px overscan to avoid edge fringing
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let overscan: CGFloat = 2.0
    let drawRect = iconRect.insetBy(dx: -overscan, dy: -overscan)
    ctx.draw(artwork, in: drawRect)

    // 3. Delicate top-edge inner specular highlight + bottom grounding rim inside the clip
    // Build a 1.5px inset inner path so the stroke sits strictly inside the squircle edge
    let innerRect = iconRect.insetBy(dx: 1.5, dy: 1.5)
    let innerSquircle = makeAppleSquirclePath(in: innerRect, cornerRatio: 0.2237)

    // Draw stroke masked to a vertical gradient: bright top highlight -> transparent middle -> subtle dark bottom rim
    ctx.saveGState()
    ctx.addPath(innerSquircle)
    ctx.setLineWidth(3.0)
    ctx.replacePathWithStrokedPath()
    ctx.clip()

    let rimColors = [
        CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.30])!,
        CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.08])!,
        CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.00])!,
        CGColor(colorSpace: colorSpace, components: [0.0, 0.0, 0.0, 0.14])!
    ] as CFArray
    if let rimGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: rimColors,
        locations: [0.0, 0.18, 0.58, 1.0]
    ) {
        ctx.drawLinearGradient(
            rimGradient,
            start: CGPoint(x: iconRect.midX, y: iconRect.maxY),
            end: CGPoint(x: iconRect.midX, y: iconRect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    // Fine outer hairline to keep light and dark wallpaper contrast razor sharp
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0.0, 0.0, 0.0, 0.12])!)
    ctx.setLineWidth(2.0)
    ctx.strokePath()
    ctx.restoreGState()

    ctx.restoreGState() // end squircle clip

    guard let result = ctx.makeImage() else {
        fputs("Error: failed to extract rendered master CGImage\n", stderr)
        exit(1)
    }
    return result
}

func pngData(from master: CGImage, targetPixels: Int) -> Data {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: targetPixels,
        height: targetPixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fputs("Error: failed to create resize context (\(targetPixels)px)\n", stderr)
        exit(1)
    }
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high
    let rect = CGRect(x: 0, y: 0, width: targetPixels, height: targetPixels)
    ctx.clear(rect)
    ctx.draw(master, in: rect)

    guard let scaled = ctx.makeImage() else {
        fputs("Error: failed to extract scaled CGImage (\(targetPixels)px)\n", stderr)
        exit(1)
    }
    let rep = NSBitmapImageRep(cgImage: scaled)
    rep.size = NSSize(width: targetPixels, height: targetPixels)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        fputs("Error: failed to encode PNG (\(targetPixels)px)\n", stderr)
        exit(1)
    }
    return data
}

let options = parseArgs()
let artwork = loadCGImage(at: options.inputPath)
let master = renderMaster1024(artwork: artwork)

if let pngOut = options.pngPath {
    let outURL = URL(fileURLWithPath: pngOut)
    try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    let data = pngData(from: master, targetPixels: options.pngSize)
    try data.write(to: outURL)
    print("Exported \(options.pngSize)x\(options.pngSize) PNG -> \(pngOut)")
}

if let icnsOut = options.icnsPath {
    let outURL = URL(fileURLWithPath: icnsOut)
    try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)

    let iconsetDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("MoleDesktopArtwork-\(UUID().uuidString).iconset", isDirectory: true)
    try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: iconsetDir) }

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
        let data = pngData(from: master, targetPixels: spec.pixels)
        try data.write(to: iconsetDir.appendingPathComponent(spec.name))
    }

    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    proc.arguments = ["-c", "icns", iconsetDir.path, "-o", icnsOut]
    try proc.run()
    proc.waitUntilExit()
    guard proc.terminationStatus == 0 else {
        fputs("Error: iconutil failed with exit status \(proc.terminationStatus)\n", stderr)
        exit(proc.terminationStatus)
    }
    print("Generated macOS icon bundle -> \(icnsOut)")
}
