#!/usr/bin/env swift
// Draws the 1024×1024 app icon: a two-tone gradient tile with a speech bubble
// whose tail is the translation arrow. Run from apple/: `swift tool/make-icon.swift`
import AppKit

let size = 1024
let space = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil, width: size, height: size,
    bitsPerComponent: 8, bytesPerRow: 0,
    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else { fatalError("no context") }

let rect = CGRect(x: 0, y: 0, width: size, height: size)

// Background: a diagonal gradient from a deep blue to a lighter one. iOS masks
// the corners itself; the macOS icon is the same square.
let gradient = CGGradient(
    colorsSpace: space,
    colors: [
        CGColor(red: 0.13, green: 0.36, blue: 0.95, alpha: 1),
        CGColor(red: 0.36, green: 0.30, blue: 0.92, alpha: 1),
    ] as CFArray,
    locations: [0, 1]
)!
ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size, y: size), options: [])

// The bubble: two rounded rectangles offset like two languages facing each other.
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.96))
let back = CGPath(roundedRect: CGRect(x: 200, y: 560, width: 470, height: 280), cornerWidth: 90, cornerHeight: 90, transform: nil)
ctx.addPath(back)
ctx.fillPath()

ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.62))
let front = CGPath(roundedRect: CGRect(x: 340, y: 330, width: 470, height: 280), cornerWidth: 90, cornerHeight: 90, transform: nil)
ctx.addPath(front)
ctx.fillPath()

// The tail sits under the front bubble, pointing down-left.
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.62))
ctx.move(to: CGPoint(x: 430, y: 340))
ctx.addLine(to: CGPoint(x: 380, y: 240))
ctx.addLine(to: CGPoint(x: 540, y: 340))
ctx.closePath()
ctx.fillPath()

guard let image = ctx.makeImage() else { fatalError("no image") }
let bitmap = NSBitmapImageRep(cgImage: image)
guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("no png") }

let out = URL(fileURLWithPath: "Slowglot/Assets.xcassets/AppIcon.appiconset/icon-1024.png")
try png.write(to: out)
print("wrote \(out.path)")
