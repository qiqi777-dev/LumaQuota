import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift make_icon.swift <output_png_path>\n", stderr)
    exit(1)
}

let outputPath = CommandLine.arguments[1]
let size = 1024
let width = CGFloat(size)
let height = CGFloat(size)

let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    exit(1)
}

ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)

// Apple macOS squircle inset
let inset: CGFloat = 92
let cardRect = CGRect(x: inset, y: inset, width: width - inset * 2, height: height - inset * 2)
let cornerRadius: CGFloat = cardRect.width * 0.225
let squirclePath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

// Outer soft shadow
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45))
ctx.addPath(squirclePath)
ctx.setFillColor(CGColor(red: 0.05, green: 0.07, blue: 0.12, alpha: 1.0))
ctx.fillPath()
ctx.restoreGState()

// Clip to squircle for obsidian glass surface
ctx.saveGState()
ctx.addPath(squirclePath)
ctx.clip()

// Deep obsidian radial-linear background
if let bgGrad = CGGradient(
    colorsSpace: colorSpace,
    colors: [
        CGColor(red: 0.11, green: 0.14, blue: 0.23, alpha: 1.0),
        CGColor(red: 0.05, green: 0.07, blue: 0.12, alpha: 1.0),
        CGColor(red: 0.03, green: 0.04, blue: 0.08, alpha: 1.0)
    ] as CFArray,
    locations: [0.0, 0.55, 1.0]
) {
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: cardRect.minX, y: cardRect.maxY),
        end: CGPoint(x: cardRect.maxX, y: cardRect.minY),
        options: []
    )
}

// Top-left subtle aurora glass highlight
if let glowGrad = CGGradient(
    colorsSpace: colorSpace,
    colors: [
        CGColor(red: 0.18, green: 0.78, blue: 0.96, alpha: 0.22),
        CGColor(red: 0.18, green: 0.78, blue: 0.96, alpha: 0.0)
    ] as CFArray,
    locations: [0.0, 1.0]
) {
    ctx.drawRadialGradient(
        glowGrad,
        startCenter: CGPoint(x: width * 0.30, y: height * 0.78),
        startRadius: 10,
        endCenter: CGPoint(x: width * 0.30, y: height * 0.78),
        endRadius: 420,
        options: []
    )
}

let center = CGPoint(x: width / 2, y: height / 2)

struct RingSpec {
    let radius: CGFloat
    let fiveHour: CGFloat
    let weekly: CGFloat
    let r: CGFloat
    let g: CGFloat
    let b: CGFloat
}

// 4 concentric signature rings: Antigravity Cyan, Claude Orange, GPT Pearl White, OpenCode Indigo
let rings: [RingSpec] = [
    RingSpec(radius: 318, fiveHour: 0.84, weekly: 0.94, r: 0.13, g: 0.83, b: 0.93),
    RingSpec(radius: 254, fiveHour: 0.68, weekly: 0.86, r: 0.98, g: 0.48, b: 0.12),
    RingSpec(radius: 190, fiveHour: 0.52, weekly: 0.80, r: 0.96, g: 0.98, b: 1.00),
    RingSpec(radius: 126, fiveHour: 0.90, weekly: 0.64, r: 0.63, g: 0.52, b: 0.98)
]

let lineWidth: CGFloat = 38
let startAngle: CGFloat = .pi / 2.0 // 12 o'clock in CG bottom-left coordinates

for ring in rings {
    // Base recessed track
    ctx.saveGState()
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.085))
    ctx.setLineWidth(lineWidth)
    ctx.setLineCap(.round)
    ctx.addArc(center: center, radius: ring.radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.strokePath()
    ctx.restoreGState()

    // Weekly translucent backing arc (clockwise from 12 o'clock)
    ctx.saveGState()
    ctx.setStrokeColor(CGColor(red: ring.r, green: ring.g, blue: ring.b, alpha: 0.32))
    ctx.setLineWidth(lineWidth)
    ctx.setLineCap(.round)
    let wkEnd = startAngle - ring.weekly * .pi * 2
    ctx.addArc(center: center, radius: ring.radius, startAngle: startAngle, endAngle: wkEnd, clockwise: true)
    ctx.strokePath()
    ctx.restoreGState()

    // 5-hour solid luminous arc
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 18, color: CGColor(red: ring.r, green: ring.g, blue: ring.b, alpha: 0.50))
    ctx.setStrokeColor(CGColor(red: ring.r, green: ring.g, blue: ring.b, alpha: 1.0))
    ctx.setLineWidth(lineWidth)
    ctx.setLineCap(.round)
    let fhEnd = startAngle - ring.fiveHour * .pi * 2
    ctx.addArc(center: center, radius: ring.radius, startAngle: startAngle, endAngle: fhEnd, clockwise: true)
    ctx.strokePath()
    ctx.restoreGState()

    // Crisp weekly radial tick mark
    ctx.saveGState()
    let tickAngle = wkEnd
    let innerR = ring.radius - lineWidth * 0.58
    let outerR = ring.radius + lineWidth * 0.58
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
    ctx.setLineWidth(8)
    ctx.setLineCap(.round)
    ctx.move(to: CGPoint(x: center.x + cos(tickAngle) * innerR, y: center.y + sin(tickAngle) * innerR))
    ctx.addLine(to: CGPoint(x: center.x + cos(tickAngle) * outerR, y: center.y + sin(tickAngle) * outerR))
    ctx.strokePath()
    ctx.restoreGState()
}

// Center glowing core dot
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 20, color: CGColor(red: 0.13, green: 0.83, blue: 0.93, alpha: 0.55))
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
ctx.fillEllipse(in: CGRect(x: center.x - 24, y: center.y - 24, width: 48, height: 48))
ctx.restoreGState()

ctx.restoreGState() // End squircle clip

// Specular rim border
ctx.saveGState()
ctx.addPath(squirclePath)
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.24))
ctx.setLineWidth(4)
ctx.strokePath()
ctx.restoreGState()

guard let cgImage = ctx.makeImage() else { exit(1) }
let rep = NSBitmapImageRep(cgImage: cgImage)
guard let pngData = rep.representation(using: .png, properties: [:]) else { exit(1) }
try pngData.write(to: URL(fileURLWithPath: outputPath))
