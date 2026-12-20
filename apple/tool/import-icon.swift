// Imports a rendered icon: trims the transparent margin around the squircle,
// fills the corners with the artwork's own background, and writes the 1024 pt
// master used by the app icon set and the in-app mark.
//
//     swift apple/tool/import-icon.swift "<source.png>" apple/Slowglot/Assets.xcassets
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let sourcePath = CommandLine.arguments[1]
let assets = CommandLine.arguments[2]
let side = 1024

guard
    let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: sourcePath) as CFURL, nil),
    let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
else {
    fatalError("cannot read \(sourcePath)")
}

let width = image.width
let height = image.height

// Read the pixels once, as straight RGBA, so alpha can be measured.
var pixels = [UInt8](repeating: 0, count: width * height * 4)
guard let read = CGContext(
    data: &pixels,
    width: width, height: height,
    bitsPerComponent: 8, bytesPerRow: width * 4,
    space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fatalError("cannot allocate a reading context")
}
read.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

var minX = width, minY = height, maxX = 0, maxY = 0
for y in 0..<height {
    for x in 0..<width {
        // The context draws bottom-up, which does not matter for bounds.
        if pixels[(y * width + x) * 4 + 3] > 5 {
            minX = min(minX, x)
            maxX = max(maxX, x)
            minY = min(minY, y)
            maxY = max(maxY, y)
        }
    }
}
precondition(maxX > minX && maxY > minY, "the image is empty")

// A square crop centred on the art: the alpha bounds can be a few pixels off
// square when the artwork has a soft edge, and stretching by 3% is visible in
// the glyphs.
let artSide = CGFloat(max(maxX - minX + 1, maxY - minY + 1))
let box = CGRect(
    x: CGFloat(minX) - (artSide - CGFloat(maxX - minX + 1)) / 2,
    y: CGFloat(minY) - (artSide - CGFloat(maxY - minY + 1)) / 2,
    width: artSide,
    height: artSide
)
guard let art = image.cropping(to: box) else { fatalError("cannot crop") }

// The flat background just inside the top edge, sampled from the artwork.
let probeIndex = ((minY + 4) * width + (minX + maxX) / 2) * 4
let background = CGColor(
    srgbRed: CGFloat(pixels[probeIndex]) / 255,
    green: CGFloat(pixels[probeIndex + 1]) / 255,
    blue: CGFloat(pixels[probeIndex + 2]) / 255,
    alpha: 1
)

guard let output = CGContext(
    data: nil,
    width: side, height: side,
    bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
) else {
    fatalError("cannot allocate an output context")
}
output.setFillColor(background)
output.fill(CGRect(x: 0, y: 0, width: side, height: side))
output.interpolationQuality = .high
output.draw(art, in: CGRect(x: 0, y: 0, width: side, height: side))

guard let flattened = output.makeImage() else { fatalError("cannot render") }

func write(_ image: CGImage, to path: String) {
    let url = URL(fileURLWithPath: path) as CFURL
    guard let destination = CGImageDestinationCreateWithURL(url, UTType.png.identifier as CFString, 1, nil) else {
        fatalError("cannot write \(path)")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("cannot finish \(path)") }
}

write(flattened, to: assets + "/AppIcon.appiconset/icon-1024.png")
write(flattened, to: assets + "/AppMark.imageset/appmark.png")
print("wrote icon-1024.png and appmark.png from \(Int(box.width))x\(Int(box.height)) art")
