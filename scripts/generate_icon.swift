#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output.icns>\n", stderr)
    exit(1)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

func renderIconPNG(size: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .calibratedRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        return nil
    }
    rep.size = NSSize(width: size, height: size)

    guard let graphicsContext = NSGraphicsContext(bitmapImageRep: rep) else {
        return nil
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = graphicsContext
    let ctx = graphicsContext.cgContext

    let s = CGFloat(size)
    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = rect.width * 0.225

    // Subtle drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.02), blur: s * 0.04, color: NSColor.black.withAlphaComponent(0.28).cgColor)
    let bgPath = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    ctx.addPath(bgPath)
    ctx.setFillColor(NSColor(calibratedRed: 0.14, green: 0.17, blue: 0.36, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to rounded icon silhouette
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    // Catppuccin Mocha backdrop: Crust (#11111B) -> Base (#1E1E2E) -> Surface0 (#313244)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let colors = [
        CGColor(red: 0x11 / 255.0, green: 0x11 / 255.0, blue: 0x1B / 255.0, alpha: 1.0),
        CGColor(red: 0x1E / 255.0, green: 0x1E / 255.0, blue: 0x2E / 255.0, alpha: 1.0),
        CGColor(red: 0x31 / 255.0, green: 0x32 / 255.0, blue: 0x44 / 255.0, alpha: 1.0),
    ] as CFArray
    let locations: [CGFloat] = [0.0, 0.55, 1.0]
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.minX, y: rect.minY),
            end: CGPoint(x: rect.maxX, y: rect.maxY),
            options: []
        )
    }

    // Soft Catppuccin Mauve (#CBA6F7) radial ambient glow
    let glowColors = [
        CGColor(red: 0xCB / 255.0, green: 0xA6 / 255.0, blue: 0xF7 / 255.0, alpha: 0.34),
        CGColor(red: 0x74 / 255.0, green: 0xC7 / 255.0, blue: 0xEC / 255.0, alpha: 0.0),
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: rect.midX, y: rect.maxY - rect.height * 0.18),
            startRadius: 0,
            endCenter: CGPoint(x: rect.midX, y: rect.maxY - rect.height * 0.18),
            endRadius: rect.width * 0.72,
            options: []
        )
    }

    // Catppuccin gradient waveform bars: Pink -> Mauve -> Lavender -> Blue -> Sapphire -> Teal
    let heights: [CGFloat] = [0.18, 0.36, 0.52, 0.66, 0.48, 0.32, 0.18]
    let barColors: [NSColor] = [
        NSColor(calibratedRed: 0xF5 / 255.0, green: 0xC2 / 255.0, blue: 0xE7 / 255.0, alpha: 1.0), // pink
        NSColor(calibratedRed: 0xCB / 255.0, green: 0xA6 / 255.0, blue: 0xF7 / 255.0, alpha: 1.0), // mauve
        NSColor(calibratedRed: 0xB4 / 255.0, green: 0xBE / 255.0, blue: 0xFE / 255.0, alpha: 1.0), // lavender
        NSColor(calibratedRed: 0x89 / 255.0, green: 0xB4 / 255.0, blue: 0xFA / 255.0, alpha: 1.0), // blue
        NSColor(calibratedRed: 0x74 / 255.0, green: 0xC7 / 255.0, blue: 0xEC / 255.0, alpha: 1.0), // sapphire
        NSColor(calibratedRed: 0x89 / 255.0, green: 0xDC / 255.0, blue: 0xEB / 255.0, alpha: 1.0), // sky
        NSColor(calibratedRed: 0x94 / 255.0, green: 0xE2 / 255.0, blue: 0xD5 / 255.0, alpha: 1.0), // teal
    ]
    let barCount = heights.count
    let barWidth = rect.width * 0.068
    let spacing = rect.width * 0.042
    let totalWidth = CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * spacing
    let startX = rect.midX - totalWidth / 2.0

    for (idx, hFactor) in heights.enumerated() {
        let barHeight = rect.height * hFactor
        let x = startX + CGFloat(idx) * (barWidth + spacing)
        let y = rect.midY - barHeight / 2.0
        let barRect = CGRect(x: x, y: y, width: barWidth, height: barHeight)
        let barPath = CGPath(roundedRect: barRect, cornerWidth: barWidth / 2.0, cornerHeight: barWidth / 2.0, transform: nil)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.008), blur: s * 0.03, color: barColors[idx].withAlphaComponent(0.35).cgColor)
        ctx.addPath(barPath)
        ctx.setFillColor(barColors[idx].cgColor)
        ctx.fillPath()
        ctx.restoreGState()
    }

    // Subtle Catppuccin Mauve rim highlight
    ctx.addPath(bgPath)
    ctx.setStrokeColor(NSColor(calibratedRed: 0xCB / 255.0, green: 0xA6 / 255.0, blue: 0xF7 / 255.0, alpha: 0.28).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.014))
    ctx.strokePath()

    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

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
        guard let rendered = renderIconPNG(size: px) else {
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
