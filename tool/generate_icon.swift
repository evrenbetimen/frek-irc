// Renders the Frek IRC app icon at 1024x1024.
//
// Usage: swift tool/generate_icon.swift <output.png>
//
// The mark is geometric on purpose: a prompt chevron and a cursor bar on a
// dark squircle, so the icon stays legible down to 16px where text would blur.
import AppKit
import CoreGraphics
import Foundation

let side = 1024.0
let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "assets/icon/frek_icon_1024.png"

func color(_ hex: UInt32, _ alpha: Double = 1) -> CGColor {
    CGColor(
        srgbRed: Double((hex >> 16) & 0xFF) / 255,
        green: Double((hex >> 8) & 0xFF) / 255,
        blue: Double(hex & 0xFF) / 255,
        alpha: alpha
    )
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(
    data: nil,
    width: Int(side),
    height: Int(side),
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: space,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
)!

context.setAllowsAntialiasing(true)
context.interpolationQuality = .high

// macOS leaves a margin around the artwork so icons line up in the Dock.
let inset = 86.0
let artwork = CGRect(x: inset, y: inset, width: side - inset * 2, height: side - inset * 2)
let radius = 188.0
let squircle = CGPath(roundedRect: artwork, cornerWidth: radius, cornerHeight: radius, transform: nil)

context.saveGState()
context.addPath(squircle)
context.clip()

let background = CGGradient(
    colorsSpace: space,
    colors: [color(0x191E28), color(0x0A0C10), color(0x05070A)] as CFArray,
    locations: [0, 0.55, 1]
)!
context.drawLinearGradient(
    background,
    start: CGPoint(x: artwork.minX, y: artwork.maxY),
    end: CGPoint(x: artwork.maxX, y: artwork.minY),
    options: []
)

// A soft teal bloom behind the prompt keeps the mark from looking flat.
let bloom = CGGradient(
    colorsSpace: space,
    colors: [color(0x5EEAD4, 0.30), color(0x5EEAD4, 0.0)] as CFArray,
    locations: [0, 1]
)!
context.drawRadialGradient(
    bloom,
    startCenter: CGPoint(x: side * 0.30, y: side * 0.62),
    startRadius: 0,
    endCenter: CGPoint(x: side * 0.30, y: side * 0.62),
    endRadius: side * 0.52,
    options: []
)

// Top-edge sheen, the way macOS icons pick up light.
let sheen = CGGradient(
    colorsSpace: space,
    colors: [color(0xFFFFFF, 0.10), color(0xFFFFFF, 0.0)] as CFArray,
    locations: [0, 1]
)!
context.drawLinearGradient(
    sheen,
    start: CGPoint(x: side / 2, y: artwork.maxY),
    end: CGPoint(x: side / 2, y: artwork.maxY - 300),
    options: []
)
context.restoreGState()

// Prompt chevron.
let chevron = CGMutablePath()
chevron.move(to: CGPoint(x: 352, y: 690))
chevron.addLine(to: CGPoint(x: 500, y: 512))
chevron.addLine(to: CGPoint(x: 352, y: 334))
context.addPath(chevron)
context.setStrokeColor(color(0xEAF0F7))
context.setLineWidth(72)
context.setLineCap(.round)
context.setLineJoin(.round)
context.strokePath()

// Cursor bar: the blink of an idle prompt.
let bar = CGPath(
    roundedRect: CGRect(x: 552, y: 340, width: 148, height: 72),
    cornerWidth: 36,
    cornerHeight: 36,
    transform: nil
)
context.addPath(bar)
context.setFillColor(color(0x5EEAD4))
context.fillPath()

// Hairline rim so the squircle reads against dark wallpapers.
context.addPath(squircle)
context.setStrokeColor(color(0xFFFFFF, 0.10))
context.setLineWidth(2.5)
context.strokePath()

let image = context.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
let data = rep.representation(using: .png, properties: [:])!

let url = URL(fileURLWithPath: outPath)
try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
try data.write(to: url)
print("wrote \(outPath) (\(data.count) bytes)")
