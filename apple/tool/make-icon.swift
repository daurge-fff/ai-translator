// Renders the app icon and the in-app mark at 1024 pt.
//
//     swift apple/tool/make-icon.swift apple/Slowglot/Assets.xcassets
//
// Drawing it here keeps the artwork reproducible: the same file produces the
// icon set and the mark the login screen shows, so the two can never drift.
import AppKit

let size: CGFloat = 1024

func color(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

/// A speech bubble: a rounded rectangle with a tail cut from its lower-left
/// corner. Drawn as one path so the tail never shows a seam.
func bubble(in rect: NSRect, radius: CGFloat, tail: CGFloat) -> NSBezierPath {
    // No tail: two rounded plates read as a conversation at every size, while
    // a drawn tail turns into a spike at 60 pt and a seam where it meets the
    // body. The overlap does the talking.
    _ = tail
    return NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
}

func glyph(_ text: String, size fontSize: CGFloat, weight: NSFont.Weight, color: NSColor) -> NSAttributedString {
    let font = NSFont.systemFont(ofSize: fontSize, weight: weight)
    return NSAttributedString(
        string: text,
        attributes: [.font: font, .foregroundColor: color]
    )
}

func drawCentered(_ string: NSAttributedString, in rect: NSRect) {
    let bounds = string.boundingRect(
        with: NSSize(width: rect.width, height: rect.height),
        options: [.usesLineFragmentOrigin, .usesFontLeading]
    )
    let target = NSRect(
        x: rect.midX - bounds.width / 2 - bounds.origin.x,
        y: rect.midY - bounds.height / 2 - bounds.origin.y,
        width: bounds.width,
        height: bounds.height
    )
    string.draw(in: target)
}

func render(_ body: (CGFloat) -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(size), pixelsHigh: Int(size),
        bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    body(size)
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

// MARK: - Icon

let icon = render { side in
    // Deep blue, lit from the top left. One gradient, no outline: the system
    // applies the mask, so the artwork stays full bleed.
    let background = NSGradient(colors: [
        color(0x2F6BFF),
        color(0x1B2F9B),
        color(0x0B1033),
    ])!
    background.draw(
        in: NSRect(x: 0, y: 0, width: side, height: side),
        angle: -70
    )

    let glow = NSGradient(colors: [
        NSColor.white.withAlphaComponent(0.12),
        NSColor.white.withAlphaComponent(0),
    ])!
    glow.draw(in: NSBezierPath(ovalIn: NSRect(
        x: -side * 0.15, y: side * 0.15, width: side * 1.1, height: side * 1.1
    )), relativeCenterPosition: .zero)

    // Back bubble: the character, held back so the Latin letter leads.
    let back = bubble(
        in: NSRect(x: side * 0.11, y: side * 0.46, width: side * 0.50, height: side * 0.32),
        radius: side * 0.10,
        tail: side * 0.055
    )
    color(0xFFFFFF, alpha: 0.24).setFill()
    back.fill()

    drawCentered(
        glyph("文", size: side * 0.185, weight: .semibold, color: color(0xFFFFFF, alpha: 0.94)),
        in: NSRect(x: side * 0.11, y: side * 0.46, width: side * 0.50, height: side * 0.32)
    )

    // Front bubble: the Latin letter, in the background's own blue.
    let front = bubble(
        in: NSRect(x: side * 0.41, y: side * 0.22, width: side * 0.40, height: side * 0.27),
        radius: side * 0.092,
        tail: side * 0.05
    )
    NSColor.white.setFill()
    front.fill()

    drawCentered(
        glyph("A", size: side * 0.17, weight: .bold, color: color(0x1B2F9B)),
        in: NSRect(x: side * 0.41, y: side * 0.22, width: side * 0.40, height: side * 0.27)
    )
}

let data = icon.representation(using: .png, properties: [:])!
try data.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/AppIcon.appiconset/icon-1024.png"))

// The mark on the login screen is the same drawing, so it carries the same
// gradient and the same bubbles.
try data.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/AppMark.imageset/appmark.png"))
print("wrote icon-1024.png and appmark.png")
