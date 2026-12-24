#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "TranscodeApp/Resources/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let specs: [(size: Int, scale: Int, filename: String)] = [
    (16, 1, "icon_16x16.png"),
    (16, 2, "icon_16x16@2x.png"),
    (32, 1, "icon_32x32.png"),
    (32, 2, "icon_32x32@2x.png"),
    (128, 1, "icon_128x128.png"),
    (128, 2, "icon_128x128@2x.png"),
    (256, 1, "icon_256x256.png"),
    (256, 2, "icon_256x256@2x.png"),
    (512, 1, "icon_512x512.png"),
    (512, 2, "icon_512x512@2x.png")
]

func renderIcon(pixels: Int) -> Data {
    let s = CGFloat(pixels)
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    // Rounded macOS icon squircle background
    let pad = s * 0.08
    let rect = CGRect(x: pad, y: pad, width: s - 2 * pad, height: s - 2 * pad)
    let radius = (s - 2 * pad) * 0.22
    let bgPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.addPath(bgPath)
    ctx.clip()

    let gradColors = [
        CGColor(red: 0.08, green: 0.11, blue: 0.16, alpha: 1.0),
        CGColor(red: 0.13, green: 0.18, blue: 0.26, alpha: 1.0)
    ] as CFArray
    let bgGrad = CGGradient(colorsSpace: cs, colors: gradColors, locations: [0.0, 1.0])!
    ctx.drawLinearGradient(bgGrad, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])

    // Subtle outer acoustic ring
    let center = CGPoint(x: s * 0.5, y: s * 0.5)
    let ringRadius = s * 0.30
    ctx.setLineWidth(max(1.5, s * 0.032))
    ctx.setStrokeColor(CGColor(red: 0.16, green: 0.78, blue: 0.74, alpha: 0.85))
    ctx.addArc(center: center, radius: ringRadius, startAngle: 0.25, endAngle: .pi * 1.65, clockwise: false)
    ctx.strokePath()

    ctx.setStrokeColor(CGColor(red: 0.96, green: 0.65, blue: 0.24, alpha: 0.90))
    ctx.addArc(center: center, radius: ringRadius, startAngle: .pi * 1.75, endAngle: .pi * 2.15, clockwise: false)
    ctx.strokePath()

    // Central symmetrical waveform bars
    let barHeights: [CGFloat] = [0.16, 0.28, 0.40, 0.24, 0.34, 0.18]
    let barCount = barHeights.count
    let barWidth = max(1.0, s * 0.038)
    let gap = max(1.0, s * 0.026)
    let totalW = CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * gap
    let startX = center.x - totalW * 0.5

    for (i, hRatio) in barHeights.enumerated() {
        let h = s * hRatio
        let x = startX + CGFloat(i) * (barWidth + gap)
        let y = center.y - h * 0.5
        let barRect = CGRect(x: x, y: y, width: barWidth, height: h)
        let barPath = CGPath(roundedRect: barRect, cornerWidth: barWidth * 0.5, cornerHeight: barWidth * 0.5, transform: nil)
        ctx.addPath(barPath)
        let isAccent = (i == 2 || i == 4)
        ctx.setFillColor(
            isAccent
                ? CGColor(red: 0.96, green: 0.68, blue: 0.26, alpha: 1.0)
                : CGColor(red: 0.22, green: 0.85, blue: 0.80, alpha: 1.0)
        )
        ctx.fillPath()
    }

    let image = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: image)
    return rep.representation(using: .png, properties: [:])!
}

var imagesJSON: [[String: Any]] = []
for spec in specs {
    let px = spec.size * spec.scale
    let data = renderIcon(pixels: px)
    try data.write(to: outDir.appendingPathComponent(spec.filename))
    imagesJSON.append([
        "filename": spec.filename,
        "idiom": "mac",
        "scale": "\(spec.scale)x",
        "size": "\(spec.size)x\(spec.size)"
    ])
}

let contents: [String: Any] = [
    "images": imagesJSON,
    "info": ["author": "xcode", "version": 1]
]
let jsonData = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
try jsonData.write(to: outDir.appendingPathComponent("Contents.json"))
print("Generated AppIcon.appiconset in \(outDir.path)")
