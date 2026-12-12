#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: generate_icon.swift <source.png> <output.icns> [optional-squircle-png]\n", stderr)
    exit(1)
}

let sourceURL = URL(fileURLWithPath: CommandLine.arguments[1])
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])
let optionalPNGURL = CommandLine.arguments.count >= 4 ? URL(fileURLWithPath: CommandLine.arguments[3]) : nil

guard let srcImage = NSImage(contentsOf: sourceURL),
      let cgSource = srcImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Failed to load source image at \(sourceURL.path)\n", stderr)
    exit(1)
}

try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

func renderMacSquirclePNG(size: Int, source: CGImage) -> Data? {
    guard let rep = NSBitmapImageRep(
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
    ) else {
        return nil
    }
    rep.size = NSSize(width: size, height: size)

    guard let gc = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = gc
    let ctx = gc.cgContext
    ctx.interpolationQuality = .high

    let s = CGFloat(size)
    let inset = s * 0.085
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = rect.width * 0.225
    let squirclePath = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Soft macOS icon drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.018),
        blur: s * 0.036,
        color: NSColor.black.withAlphaComponent(0.30).cgColor
    )
    ctx.addPath(squirclePath)
    ctx.setFillColor(NSColor.black.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip source artwork into the macOS squircle
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()
    ctx.draw(source, in: rect)

    // Subtle rim highlight so dark icons separate cleanly on dark Docks
    ctx.addPath(squirclePath)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.16).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.010))
    ctx.strokePath()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

if let pngOut = optionalPNGURL {
    try FileManager.default.createDirectory(at: pngOut.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let png512 = renderMacSquirclePNG(size: 512, source: cgSource) else {
        fputs("Failed to render 512px squircle PNG\n", stderr)
        exit(1)
    }
    try png512.write(to: pngOut)
    print("Generated squircle PNG at \(pngOut.path)")
}

if outputURL.path != "/dev/null" {
    let icnsChunks: [(String, Int)] = [
        ("icp4", 16),
        ("icp5", 32),
        ("ic11", 32),
        ("ic12", 64),
        ("ic07", 128),
        ("ic13", 256),
        ("ic08", 256),
        ("ic14", 512),
        ("ic09", 512),
        ("ic10", 1024),
    ]

    var body = Data()
    var cache: [Int: Data] = [:]

    for (tag, px) in icnsChunks {
        let png: Data
        if let existing = cache[px] {
            png = existing
        } else {
            guard let rendered = renderMacSquirclePNG(size: px, source: cgSource) else {
                fputs("Failed to render \(px)px icon\n", stderr)
                exit(1)
            }
            cache[px] = rendered
            png = rendered
        }
        guard let tagData = tag.data(using: .ascii), tagData.count == 4 else { exit(1) }
        var chunkLength = UInt32(8 + png.count).bigEndian
        body.append(tagData)
        withUnsafeBytes(of: &chunkLength) { body.append(contentsOf: $0) }
        body.append(png)
    }

    var icns = Data("icns".utf8)
    var totalLength = UInt32(8 + body.count).bigEndian
    withUnsafeBytes(of: &totalLength) { icns.append(contentsOf: $0) }
    icns.append(body)

    try icns.write(to: outputURL)
    print("Generated \(outputURL.path) (\(icns.count) bytes)")
}
