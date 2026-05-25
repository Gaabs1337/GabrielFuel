#!/usr/bin/env swift

// Generates the 1024x1024 opaque PNG app icon for GabrielFuel using the premium
// family recipe (shared with GabrielLift — only the letter + accent hue differ):
//   - diagonal linear gradient: light (top-left) → deep (bottom-right)
//   - subtle radial sheen near upper-center for glossy depth
//   - single bold white letter, SF Rounded Heavy, ~55% canvas height, optically centered
//   - barely-there soft contact shadow under the glyph
//   - flat & clean: no bevel, no outline
//
// Also writes a side-by-side family-comparison PNG to ~/Desktop/icon-family-comparison.png
// (GabrielLift "L" amber + GabrielFuel "F" sea-glass) with iOS-style rounded-corner masks,
// so the family can be eyeballed as one set.
//
// Run from repo root:  swift scripts/generate_app_icon.swift

import AppKit
import CoreGraphics
import Foundation

func hex(_ s: String) -> NSColor {
    var int: UInt64 = 0
    Scanner(string: s).scanHexInt64(&int)
    return NSColor(red: CGFloat((int >> 16) & 0xFF) / 255.0,
                   green: CGFloat((int >> 8) & 0xFF) / 255.0,
                   blue: CGFloat(int & 0xFF) / 255.0, alpha: 1.0)
}

/// Renders one icon to a CGImage following the premium recipe.
func makeIcon(letter: String, topLeftHex: String, bottomRightHex: String, size: CGFloat) -> CGImage {
    let light = hex(topLeftHex)
    let deep = hex(bottomRightHex)

    guard let ctx = CGContext(data: nil, width: Int(size), height: Int(size),
                              bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
        fputs("CGContext failed\n", stderr); exit(1)
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    let rect = NSRect(x: 0, y: 0, width: size, height: size)

    // 1) Diagonal gradient. angle 315° → light at top-left, deep at bottom-right.
    if let g = NSGradient(colors: [light, deep]) {
        g.draw(in: rect, angle: 315)
    } else {
        ctx.setFillColor(deep.cgColor); ctx.fill(rect)
    }

    // 2) Radial sheen near upper-center (~30% from top) for glossy depth.
    if let sheen = NSGradient(starting: NSColor.white.withAlphaComponent(0.20),
                              ending: NSColor.white.withAlphaComponent(0.0)) {
        // relativeCenterPosition: (0,0) = center; +y is up. Upper-center ≈ +0.4.
        sheen.draw(in: rect, relativeCenterPosition: NSPoint(x: 0.0, y: 0.40))
    }

    // 3) Bold white letter, SF Rounded Heavy, ~55% canvas height, with a soft contact shadow.
    let glyphPt: CGFloat = size * 0.74   // tuned so cap height ≈ 55% of canvas
    let base = NSFont.systemFont(ofSize: glyphPt, weight: .heavy)
    let font: NSFont = base.fontDescriptor.withDesign(.rounded)
        .flatMap { NSFont(descriptor: $0, size: glyphPt) } ?? base

    let para = NSMutableParagraphStyle(); para.alignment = .center

    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.12)
    shadow.shadowBlurRadius = size * 0.03
    shadow.shadowOffset = NSSize(width: 0, height: -size * 0.012) // downward (non-flipped)

    let attrs: [NSAttributedString.Key: Any] = [
        .font: font, .foregroundColor: NSColor.white, .paragraphStyle: para, .shadow: shadow
    ]
    let text = NSAttributedString(string: letter, attributes: attrs)
    let ts = text.size()
    let drawRect = NSRect(x: (size - ts.width) / 2,
                          y: (size - ts.height) / 2 - glyphPt * 0.035, // optical centering
                          width: ts.width, height: ts.height)
    text.draw(in: drawRect)

    NSGraphicsContext.restoreGraphicsState()
    guard let img = ctx.makeImage() else { fputs("makeImage failed\n", stderr); exit(1) }
    return img
}

func writePNG(_ image: CGImage, to path: String) {
    let bitmap = NSBitmapImageRep(cgImage: image)
    guard let data = bitmap.representation(using: .png, properties: [:]) else {
        fputs("PNG encode failed\n", stderr); exit(1)
    }
    do { try data.write(to: URL(fileURLWithPath: (path as NSString).expandingTildeInPath)) }
    catch { fputs("write failed \(path): \(error)\n", stderr); exit(1) }
    print("Wrote \(path) (\(data.count) bytes)")
}

// ---- 1. The real GabrielFuel app icon (sea-glass "F") ----
let fuel = makeIcon(letter: "F", topLeftHex: "45D4B2", bottomRightHex: "0A8C74", size: 1024)
writePNG(fuel, to: "GabrielFuel/GabrielFuel/Assets.xcassets/AppIcon.appiconset/AppIcon.png")

// ---- 2. Family comparison canvas (Lift amber "L" + Fuel sea-glass "F") ----
let tile: CGFloat = 360
let pad: CGFloat = 64
let labelH: CGFloat = 56
let canvasW = pad * 3 + tile * 2
let canvasH = pad * 2 + tile + labelH
guard let cc = CGContext(data: nil, width: Int(canvasW), height: Int(canvasH),
                         bitsPerComponent: 8, bytesPerRow: 0,
                         space: CGColorSpaceCreateDeviceRGB(),
                         bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { exit(1) }
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: cc, flipped: false)
// neutral home-screen-ish backdrop
hex("11202E").setFill()
NSRect(x: 0, y: 0, width: canvasW, height: canvasH).fill()

func placeTile(_ image: CGImage, x: CGFloat, label: String) {
    let y = pad + labelH
    let r = NSRect(x: x, y: y, width: tile, height: tile)
    let mask = NSBezierPath(roundedRect: r, xRadius: tile * 0.2237, yRadius: tile * 0.2237)
    NSGraphicsContext.current?.saveGraphicsState()
    mask.addClip()
    NSImage(cgImage: image, size: NSSize(width: tile, height: tile))
        .draw(in: r, from: .zero, operation: .copy, fraction: 1.0)
    NSGraphicsContext.current?.restoreGraphicsState()
    // label
    let p = NSMutableParagraphStyle(); p.alignment = .center
    let a: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 30, weight: .semibold),
        .foregroundColor: NSColor.white, .paragraphStyle: p
    ]
    NSAttributedString(string: label, attributes: a)
        .draw(in: NSRect(x: x, y: pad * 0.4, width: tile, height: labelH))
}

let lift = makeIcon(letter: "L", topLeftHex: "FFC25C", bottomRightHex: "EC6E1C", size: 1024)
placeTile(lift, x: pad, label: "GabrielLift")
placeTile(fuel, x: pad * 2 + tile, label: "GabrielFuel")

NSGraphicsContext.restoreGraphicsState()
if let cmp = cc.makeImage() { writePNG(cmp, to: "~/Desktop/icon-family-comparison.png") }
