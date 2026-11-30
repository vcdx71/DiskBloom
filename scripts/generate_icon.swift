#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

/// Generates a crisp vector-rendered macOS AppIcon.iconset for DiskBloom.
/// Usage: swift scripts/generate_icon.swift /path/to/AppIcon.iconset

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate_icon.swift <output.iconset>\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1])
let fm = FileManager.default
try? fm.removeItem(at: outputDir)
try fm.createDirectory(at: outputDir, withIntermediateDirectories: true)

struct PetalSpec {
    let startDeg: CGFloat
    let endDeg: CGFloat
    let r: CGFloat
    let g: CGFloat
    let b: CGFloat
}

// Ring 1 (Innermost jewel petals)
let ring1: [PetalSpec] = [
    PetalSpec(startDeg: -90, endDeg: -10, r: 0.96, g: 0.31, b: 0.44), // Coral Rose
    PetalSpec(startDeg: -8,  endDeg: 58,  r: 0.97, g: 0.64, b: 0.14), // Amber
    PetalSpec(startDeg: 60,  endDeg: 118, r: 0.12, g: 0.78, b: 0.56), // Emerald
    PetalSpec(startDeg: 120, endDeg: 196, r: 0.13, g: 0.66, b: 0.97), // Sky
    PetalSpec(startDeg: 198, endDeg: 268, r: 0.65, g: 0.38, b: 0.98)  // Violet
]

// Ring 2 (Middle layered bloom petals)
let ring2: [PetalSpec] = [
    PetalSpec(startDeg: -90, endDeg: -42, r: 0.98, g: 0.42, b: 0.52),
    PetalSpec(startDeg: -40, endDeg: -10, r: 0.95, g: 0.25, b: 0.48),
    PetalSpec(startDeg: -8,  endDeg: 32,  r: 0.99, g: 0.72, b: 0.24),
    PetalSpec(startDeg: 34,  endDeg: 58,  r: 0.95, g: 0.54, b: 0.16),
    PetalSpec(startDeg: 60,  endDeg: 95,  r: 0.10, g: 0.76, b: 0.70),
    PetalSpec(startDeg: 97,  endDeg: 118, r: 0.18, g: 0.84, b: 0.62),
    PetalSpec(startDeg: 120, endDeg: 162, r: 0.22, g: 0.74, b: 0.99),
    PetalSpec(startDeg: 164, endDeg: 196, r: 0.36, g: 0.46, b: 0.98),
    PetalSpec(startDeg: 198, endDeg: 236, r: 0.74, g: 0.46, b: 0.99),
    PetalSpec(startDeg: 238, endDeg: 268, r: 0.52, g: 0.34, b: 0.96)
]

// Ring 3 (Outer delicate accent arcs)
let ring3: [PetalSpec] = [
    PetalSpec(startDeg: -90, endDeg: -42, r: 1.00, g: 0.56, b: 0.65),
    PetalSpec(startDeg: -8,  endDeg: 32,  r: 1.00, g: 0.81, b: 0.42),
    PetalSpec(startDeg: 60,  endDeg: 95,  r: 0.28, g: 0.86, b: 0.80),
    PetalSpec(startDeg: 120, endDeg: 162, r: 0.42, g: 0.82, b: 1.00),
    PetalSpec(startDeg: 198, endDeg: 236, r: 0.82, g: 0.60, b: 1.00)
]

func drawWedge(
    in ctx: CGContext,
    center: CGPoint,
    innerR: CGFloat,
    outerR: CGFloat,
    startDeg: CGFloat,
    endDeg: CGFloat,
    color: NSColor,
    gapPx: CGFloat
) {
    let startRad = startDeg * .pi / 180.0
    let endRad = endDeg * .pi / 180.0
    let path = CGMutablePath()
    path.addArc(center: center, radius: outerR, startAngle: startRad, endAngle: endRad, clockwise: false)
    path.addArc(center: center, radius: innerR, startAngle: endRad, endAngle: startRad, clockwise: true)
    path.closeSubpath()

    ctx.saveGState()
    ctx.addPath(path)
    ctx.setFillColor(color.cgColor)
    ctx.fillPath()

    ctx.addPath(path)
    ctx.setStrokeColor(NSColor(red: 0.06, green: 0.07, blue: 0.13, alpha: 0.95).cgColor)
    ctx.setLineWidth(gapPx)
    ctx.strokePath()
    ctx.restoreGState()
}

func renderIcon(pixelSize: Int) -> Data {
    let s = CGFloat(pixelSize)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    ) else {
        fatalError("Failed to create CGContext")
    }

    // Flip to top-left origin for intuitive geometry.
    ctx.translateBy(x: 0, y: s)
    ctx.scaleBy(x: 1, y: -1)
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    let inset = s * 0.095
    let squircleRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerR = squircleRect.width * 0.225
    let squirclePath = CGPath(roundedRect: squircleRect, cornerWidth: cornerR, cornerHeight: cornerR, transform: nil)

    // Soft outer drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.018),
        blur: s * 0.036,
        color: NSColor(white: 0, alpha: 0.42).cgColor
    )
    ctx.addPath(squirclePath)
    ctx.setFillColor(NSColor(red: 0.07, green: 0.08, blue: 0.15, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip inside squircle for background gradient and inner glow
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    let bgColors = [
        NSColor(red: 0.12, green: 0.13, blue: 0.23, alpha: 1.0).cgColor,
        NSColor(red: 0.06, green: 0.07, blue: 0.13, alpha: 1.0).cgColor
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: s * 0.5, y: squircleRect.minY),
            end: CGPoint(x: s * 0.5, y: squircleRect.maxY),
            options: []
        )
    }

    let center = CGPoint(x: s * 0.5, y: s * 0.5)

    // Soft ambient bloom halo behind petals
    let haloColors = [
        NSColor(red: 0.52, green: 0.34, blue: 0.96, alpha: 0.26).cgColor,
        NSColor(red: 0.13, green: 0.66, blue: 0.97, alpha: 0.10).cgColor,
        NSColor(white: 0, alpha: 0).cgColor
    ] as CFArray
    if let halo = CGGradient(colorsSpace: colorSpace, colors: haloColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawRadialGradient(
            halo,
            startCenter: center,
            startRadius: s * 0.05,
            endCenter: center,
            endRadius: s * 0.42,
            options: []
        )
    }

    let gapPx = max(1.0, s * 0.0085)

    // Draw 3 layered Sunburst petal rings
    for petal in ring1 {
        drawWedge(
            in: ctx,
            center: center,
            innerR: s * 0.115,
            outerR: s * 0.215,
            startDeg: petal.startDeg,
            endDeg: petal.endDeg,
            color: NSColor(red: petal.r, green: petal.g, blue: petal.b, alpha: 1.0),
            gapPx: gapPx
        )
    }
    for petal in ring2 {
        drawWedge(
            in: ctx,
            center: center,
            innerR: s * 0.222,
            outerR: s * 0.305,
            startDeg: petal.startDeg,
            endDeg: petal.endDeg,
            color: NSColor(red: petal.r, green: petal.g, blue: petal.b, alpha: 0.95),
            gapPx: gapPx
        )
    }
    for petal in ring3 {
        drawWedge(
            in: ctx,
            center: center,
            innerR: s * 0.312,
            outerR: s * 0.360,
            startDeg: petal.startDeg,
            endDeg: petal.endDeg,
            color: NSColor(red: petal.r, green: petal.g, blue: petal.b, alpha: 0.85),
            gapPx: gapPx
        )
    }

    // Center hub jewel glass
    let hubR = s * 0.108
    let hubRect = CGRect(x: center.x - hubR, y: center.y - hubR, width: hubR * 2, height: hubR * 2)
    ctx.setFillColor(NSColor(red: 0.08, green: 0.09, blue: 0.16, alpha: 1.0).cgColor)
    ctx.fillEllipse(in: hubRect)
    ctx.setStrokeColor(NSColor(white: 1.0, alpha: 0.22).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.006))
    ctx.strokeEllipse(in: hubRect)

    // Glowing inner core dot
    let dotR = s * 0.036
    let dotRect = CGRect(x: center.x - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2)
    let dotColors = [
        NSColor(white: 1.0, alpha: 0.95).cgColor,
        NSColor(red: 0.65, green: 0.78, blue: 1.0, alpha: 0.85).cgColor
    ] as CFArray
    ctx.saveGState()
    ctx.addEllipse(in: dotRect)
    ctx.clip()
    if let dotGrad = CGGradient(colorsSpace: colorSpace, colors: dotColors, locations: [0, 1]) {
        ctx.drawLinearGradient(
            dotGrad,
            start: CGPoint(x: center.x, y: dotRect.minY),
            end: CGPoint(x: center.x, y: dotRect.maxY),
            options: []
        )
    }
    ctx.restoreGState()

    // Subtle upper glass specular sheen
    let sheenColors = [
        NSColor(white: 1.0, alpha: 0.13).cgColor,
        NSColor(white: 1.0, alpha: 0.0).cgColor
    ] as CFArray
    if let sheen = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            sheen,
            start: CGPoint(x: s * 0.5, y: squircleRect.minY),
            end: CGPoint(x: s * 0.5, y: squircleRect.minY + squircleRect.height * 0.45),
            options: []
        )
    }

    ctx.restoreGState()

    // Crisp rim highlight stroke around squircle
    ctx.addPath(squirclePath)
    ctx.setStrokeColor(NSColor(white: 1.0, alpha: 0.16).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.004))
    ctx.strokePath()

    guard let cgImage = ctx.makeImage() else {
        fatalError("Failed to create CGImage")
    }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        fatalError("Failed to encode PNG")
    }
    return png
}

let sizes: [(String, Int)] = [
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

for (filename, px) in sizes {
    let data = renderIcon(pixelSize: px)
    try data.write(to: outputDir.appendingPathComponent(filename))
}

print("Generated iconset at \(outputDir.path)")
