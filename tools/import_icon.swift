// Generates the macOS app icon set from a square source image.
// Usage: swift tools/import_icon.swift <source.png> [AppIcon.appiconset]

import AppKit
import CoreGraphics
import Foundation

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    fputs("Usage: swift tools/import_icon.swift <source.png> [AppIcon.appiconset]\n", stderr)
    exit(1)
}

let sourceURL = URL(fileURLWithPath: arguments[1])
let outputURL = URL(fileURLWithPath: arguments.count > 2
                     ? arguments[2]
                     : "SpaceAspire/Resources/Assets.xcassets/AppIcon.appiconset")

guard let source = NSImage(contentsOf: sourceURL),
      let sourceImage = source.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Cannot read source image: \(sourceURL.path)\n", stderr)
    exit(1)
}

let canvasSize = 1024
let margin: CGFloat = 100
let iconSize = CGFloat(canvasSize) - margin * 2
let iconRect = CGRect(x: margin, y: margin, width: iconSize, height: iconSize)
let cornerRadius = iconSize * 0.225

guard let canvas = CGContext(
    data: nil,
    width: canvasSize,
    height: canvasSize,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fputs("Cannot create icon canvas\n", stderr)
    exit(1)
}

canvas.clear(CGRect(x: 0, y: 0, width: canvasSize, height: canvasSize))
canvas.addPath(CGPath(
    roundedRect: iconRect,
    cornerWidth: cornerRadius,
    cornerHeight: cornerRadius,
    transform: nil
))
canvas.clip()
canvas.interpolationQuality = .high
canvas.draw(sourceImage, in: iconRect)

guard let master = canvas.makeImage() else {
    fputs("Cannot render icon\n", stderr)
    exit(1)
}

try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)

for size in [16, 32, 64, 128, 256, 512, 1024] {
    guard let context = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { continue }

    context.clear(CGRect(x: 0, y: 0, width: size, height: size))
    context.interpolationQuality = .high
    context.draw(master, in: CGRect(x: 0, y: 0, width: size, height: size))

    guard let scaled = context.makeImage() else { continue }
    let representation = NSBitmapImageRep(cgImage: scaled)
    guard let data = representation.representation(using: .png, properties: [:]) else { continue }
    try data.write(to: outputURL.appendingPathComponent("icon_\(size).png"))
}

print("Wrote icon set to \(outputURL.path)")
