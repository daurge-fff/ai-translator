#!/usr/bin/env swift
// Draws the 1024×1024 app icon: two speech bubbles, one saying "A" and one
// saying "文", on a deep indigo-to-azure tile. The two glyphs are the product:
// this is a translator, not another chat app. Run from apple/:
//   swift tool/make-icon.swift
import AppKit

let size = 1024
let space = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil, width: size, height: size,
    bitsPerComponent: 8, bytesPerRow: 0,
    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else { fatalError("no context") }

let rect = CGRect(x: 0, y: 0, width: size, height: size)

// Background: a deep indigo that lifts into azure at the top right. iOS masks
// the corners; the Mac icon is the same square.
let gradient = CGGradient(
    colorsSpace: space,
    colors: [
        CGColor(red: 0.055, green: 0.075, blue: 0.16, alpha: 1),
        CGColor(red: 0.12, green: 0.30, blue: 0.92, alpha: 1),
    ] as CFArray,
    locations: [0, 1]
)!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: size, y: size), options: [])

// A soft light from the top left, so the tile is not flat.
let glow = CGGradient(
    colorsSpace: space,
    colors: [
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.16),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0),
    ] as CFArray,
    locations: [0, 1]
)!
ctx.drawRadialGradient(
    glow,
    startCenter: CGPoint(x: 260, y: 860), startRadius: 0,
    endCenter: CGPoint(x: 260, y: 860), endRadius: 620,
    options: []
)

let navy = CGColor(red: 0.045, green: 0.065, blue: 0.14, alpha: 1)
let paper = CGColor(red: 0.97, green: 0.98, blue: 1, alpha: 1)

// Back bubble: the source language.
let back = CGRect(x: 130, y: 590, width: 500, height: 285)
let backPath = CGPath(roundedRect: back, cornerWidth: 88, cornerHeight: 88, transform: nil)
ctx.setFillColor(paper)
ctx.addPath(backPath)
ctx.fillPath()

// Front bubble: the target language, darker so the two read as a pair rather
// than one blob.
let front = CGRect(x: 380, y: 300, width: 500, height: 285)
let frontPath = CGPath(roundedRect: front, cornerWidth: 88, cornerHeight: 88, transform: nil)
ctx.setFillColor(navy)
ctx.addPath(frontPath)
ctx.fillPath()

// The tail sits under the front bubble, pointing down-left.
ctx.setFillColor(navy)
ctx.move(to: CGPoint(x: 470, y: 330))
ctx.addLine(to: CGPoint(x: 405, y: 200))
ctx.addLine(to: CGPoint(x: 610, y: 330))
ctx.closePath()
ctx.fillPath()

// A hairline edge keeps the dark bubble from melting into the tile.
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.28))
ctx.setLineWidth(3)
ctx.addPath(frontPath)
ctx.strokePath()

// Glyphs.
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

func draw(_ text: String, font: NSFont, color: NSColor, in area: CGRect) {
    let attributes: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color,
    ]
    let string = NSAttributedString(string: text, attributes: attributes)
    let bounds = string.size()
    let point = CGPoint(
        x: area.midX - bounds.width / 2,
        y: area.midY - bounds.height / 2
    )
    string.draw(at: point)
}

let aFont = NSFont.systemFont(ofSize: 178, weight: .heavy)
let hanFont = NSFont(name: "PingFangSC-Semibold", size: 168) ?? NSFont.systemFont(ofSize: 168, weight: .semibold)

draw("A", font: aFont, color: NSColor(cgColor: navy) ?? .black, in: back)
draw("文", font: hanFont, color: NSColor(cgColor: paper) ?? .white, in: front)

NSGraphicsContext.restoreGraphicsState()

guard let image = ctx.makeImage() else { fatalError("no image") }
let bitmap = NSBitmapImageRep(cgImage: image)
guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("no png") }

let out = URL(fileURLWithPath: "Slowglot/Assets.xcassets/AppIcon.appiconset/icon-1024.png")
try png.write(to: out)
print("wrote \(out.path)")
