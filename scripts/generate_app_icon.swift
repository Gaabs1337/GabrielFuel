#!/usr/bin/env swift

// Generates a 1024x1024 opaque PNG app icon for GabrielFuel.
// Sea Glass Teal vertical gradient background with a centered white "F" glyph
// in SF Pro Rounded heavy. Run from the repo root:
//
//     swift scripts/generate_app_icon.swift
//
// Output is written to GabrielFuel/GabrielFuel/Assets.xcassets/AppIcon.appiconset/AppIcon.png

import AppKit
import CoreGraphics
import Foundation

let size: CGFloat = 1024
let outputPath = "GabrielFuel/GabrielFuel/Assets.xcassets/AppIcon.appiconset/AppIcon.png"

// Sea Glass Teal — top (deeper) → bottom (slightly lighter)
let topColor = NSColor(red: 0x0E / 255.0, green: 0x9F / 255.0, blue: 0x8A / 255.0, alpha: 1.0)
let bottomColor = NSColor(red: 0x1F / 255.0, green: 0xB8 / 255.0, blue: 0x9F / 255.0, alpha: 1.0)

guard let context = CGContext(
    data: nil,
    width: Int(size),
    height: Int(size),
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
) else {
    fputs("Failed to create CGContext\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)

// 1) Fill vertical gradient background.
//    NSGradient angle 270° draws top → bottom in non-flipped coords.
if let gradient = NSGradient(colors: [topColor, bottomColor]) {
    gradient.draw(in: NSRect(x: 0, y: 0, width: size, height: size), angle: 270)
} else {
    // Fallback: solid fill if NSGradient init returns nil.
    context.setFillColor(topColor.cgColor)
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))
}

// 2) Draw centered "F" glyph in SF Pro Rounded heavy weight.
let glyphSize: CGFloat = 600
let baseFont = NSFont.systemFont(ofSize: glyphSize, weight: .heavy)
let roundedFont: NSFont
if let descriptor = baseFont.fontDescriptor.withDesign(.rounded) {
    roundedFont = NSFont(descriptor: descriptor, size: glyphSize) ?? baseFont
} else {
    roundedFont = baseFont
}

let paragraph = NSMutableParagraphStyle()
paragraph.alignment = .center

let attrs: [NSAttributedString.Key: Any] = [
    .font: roundedFont,
    .foregroundColor: NSColor.white,
    .paragraphStyle: paragraph
]
let text = NSAttributedString(string: "F", attributes: attrs)
let textSize = text.size()
let drawRect = NSRect(
    x: (size - textSize.width) / 2,
    y: (size - textSize.height) / 2 - glyphSize * 0.04, // small optical centering tweak
    width: textSize.width,
    height: textSize.height
)
text.draw(in: drawRect)

// 3) Subtle top highlight for glass-like depth.
context.setBlendMode(.softLight)
if let highlight = NSGradient(colors: [
    NSColor.white.withAlphaComponent(0.10),
    NSColor.clear
]) {
    highlight.draw(in: NSRect(x: 0, y: size * 0.5, width: size, height: size * 0.5), angle: 270)
}
context.setBlendMode(.normal)

// 4) Hairline white-15% rim — clipped by iOS rounded-corner mask.
context.setStrokeColor(NSColor.white.withAlphaComponent(0.15).cgColor)
context.setLineWidth(2)
context.stroke(CGRect(x: 1, y: 1, width: size - 2, height: size - 2))

NSGraphicsContext.restoreGraphicsState()

guard let image = context.makeImage() else {
    fputs("Failed to create CGImage\n", stderr)
    exit(1)
}

let bitmap = NSBitmapImageRep(cgImage: image)
guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}

let url = URL(fileURLWithPath: outputPath)
do {
    try pngData.write(to: url)
} catch {
    fputs("Failed to write PNG to \(outputPath): \(error)\n", stderr)
    exit(1)
}

print("Wrote app icon: \(outputPath) (\(pngData.count) bytes)")
