import AppKit

let size = 1024
let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-source.png"

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: size,
    pixelsHigh: size,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fatalError("Cannot create bitmap")
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)

let full = NSRect(x: 0, y: 0, width: size, height: size)
let iconRect = full.insetBy(dx: 34, dy: 34)
let squircle = NSBezierPath(roundedRect: iconRect, xRadius: 218, yRadius: 218)

squircle.addClip()

// Base gradient
let baseGradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.20, green: 0.10, blue: 0.46, alpha: 1),
    NSColor(calibratedRed: 0.08, green: 0.06, blue: 0.24, alpha: 1),
    NSColor(calibratedRed: 0.03, green: 0.08, blue: 0.19, alpha: 1)
], atLocations: [0, 0.55, 1], colorSpace: .deviceRGB)!
baseGradient.draw(in: iconRect, angle: -72)

// Central glow
func radialGlow(center: CGPoint, radius: CGFloat, color: NSColor, innerAlpha: CGFloat) {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let colors = [
        color.withAlphaComponent(innerAlpha).cgColor,
        color.withAlphaComponent(innerAlpha * 0.28).cgColor,
        color.withAlphaComponent(0).cgColor
    ] as CFArray
    let locations: [CGFloat] = [0, 0.55, 1]
    guard let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations) else { return }
    ctx.drawRadialGradient(
        gradient,
        startCenter: center,
        startRadius: 0,
        endCenter: center,
        endRadius: radius,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
}

radialGlow(
    center: CGPoint(x: 500, y: 500),
    radius: 520,
    color: NSColor(calibratedRed: 0.36, green: 0.22, blue: 0.98, alpha: 1),
    innerAlpha: 0.50
)

// Star field (deterministic)
var seed: UInt64 = 0x9E3779B97F4A7C15
func random() -> CGFloat {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return CGFloat((seed >> 33) & 0xFFFF) / 65535.0
}

for _ in 0..<90 {
    let x = random() * 980 + 20
    let y = random() * 980 + 20
    let r = 0.7 + random() * 2.1
    let alpha = 0.18 + random() * 0.55
    NSColor.white.withAlphaComponent(alpha).setFill()
    NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: r * 2, height: r * 2)).fill()
}

// Planet glow
let planetCenter = NSPoint(x: 322, y: 746)
let planetRadius: CGFloat = 100
radialGlow(
    center: planetCenter,
    radius: 220,
    color: NSColor(calibratedRed: 1.0, green: 0.45, blue: 0.55, alpha: 1),
    innerAlpha: 0.45
)

// Planet body
let planetPath = NSBezierPath(ovalIn: NSRect(
    x: planetCenter.x - planetRadius,
    y: planetCenter.y - planetRadius,
    width: planetRadius * 2,
    height: planetRadius * 2
))
let planetGradient = NSGradient(colors: [
    NSColor(calibratedRed: 1.0, green: 0.78, blue: 0.45, alpha: 1),
    NSColor(calibratedRed: 1.0, green: 0.45, blue: 0.42, alpha: 1),
    NSColor(calibratedRed: 0.77, green: 0.24, blue: 0.52, alpha: 1)
], atLocations: [0, 0.55, 1], colorSpace: .deviceRGB)!
planetGradient.draw(in: planetPath, angle: -55)

// Planet highlight
let highlight = NSBezierPath(ovalIn: NSRect(
    x: planetCenter.x - 70,
    y: planetCenter.y + 10,
    width: 74,
    height: 52
))
NSColor.white.withAlphaComponent(0.35).setFill()
highlight.fill()

// Planet ring (in front, Saturn style)
ctx.saveGState()
ctx.translateBy(x: planetCenter.x, y: planetCenter.y)
ctx.rotate(by: -0.38)
let ringRect = NSRect(x: -174, y: -48, width: 348, height: 96)
let ringPath = NSBezierPath(ovalIn: ringRect)
ringPath.lineWidth = 12
NSColor(calibratedRed: 1.0, green: 0.82, blue: 0.62, alpha: 0.78).setStroke()
ringPath.stroke()
ringPath.lineWidth = 3
NSColor.white.withAlphaComponent(0.55).setStroke()
ringPath.stroke()
ctx.restoreGState()

// Vacuum nozzle (rotated)
ctx.saveGState()
ctx.translateBy(x: 710, y: 480)
ctx.rotate(by: -0.72)
ctx.scaleBy(x: 0.85, y: 0.85)

let funnel = NSBezierPath()
funnel.move(to: NSPoint(x: -238, y: 128))
funnel.curve(to: NSPoint(x: 238, y: 54),
             controlPoint1: NSPoint(x: -62, y: 112),
             controlPoint2: NSPoint(x: 96, y: 72))
funnel.line(to: NSPoint(x: 238, y: -54))
funnel.curve(to: NSPoint(x: -238, y: -128),
             controlPoint1: NSPoint(x: 96, y: -72),
             controlPoint2: NSPoint(x: -62, y: -112))
funnel.close()

let funnelGradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.48, green: 0.93, blue: 1.0, alpha: 1),
    NSColor(calibratedRed: 0.34, green: 0.52, blue: 1.0, alpha: 1),
    NSColor(calibratedRed: 0.57, green: 0.33, blue: 0.95, alpha: 1)
], atLocations: [0, 0.55, 1], colorSpace: .deviceRGB)!
funnelGradient.draw(in: funnel, angle: 0)

// Tube
let tube = NSBezierPath(roundedRect: NSRect(x: 214, y: -62, width: 150, height: 124), xRadius: 58, yRadius: 58)
funnelGradient.draw(in: tube, angle: 4)

// Tube highlight
let tubeHighlight = NSBezierPath(roundedRect: NSRect(x: 238, y: 8, width: 104, height: 22), xRadius: 11, yRadius: 11)
NSColor.white.withAlphaComponent(0.30).setFill()
tubeHighlight.fill()

// Funnel outline
funnel.lineWidth = 4
NSColor.white.withAlphaComponent(0.42).setStroke()
funnel.stroke()

// Nozzle mouth
ctx.saveGState()
ctx.translateBy(x: -238, y: 0)
let mouthHole = NSBezierPath(ovalIn: NSRect(x: -30, y: -104, width: 60, height: 208))
NSColor(calibratedRed: 0.03, green: 0.08, blue: 0.16, alpha: 0.92).setFill()
mouthHole.fill()

let mouth = NSBezierPath(ovalIn: NSRect(x: -40, y: -132, width: 80, height: 264))
mouth.lineWidth = 9
NSColor(calibratedRed: 0.86, green: 0.99, blue: 1.0, alpha: 0.95).setStroke()
mouth.stroke()
let mouthGlow = NSBezierPath(ovalIn: NSRect(x: -52, y: -146, width: 104, height: 292))
mouthGlow.lineWidth = 3
NSColor(calibratedRed: 0.55, green: 0.95, blue: 1.0, alpha: 0.55).setStroke()
mouthGlow.stroke()
ctx.restoreGState()

ctx.restoreGState()

// Suction streaks (on top of the nozzle mouth)
ctx.setLineCap(.round)
let overlayStreaks = [
    (NSPoint(x: 400, y: 720), NSPoint(x: 500, y: 690), NSPoint(x: 562, y: 626), CGFloat(7), CGFloat(0.55)),
    (NSPoint(x: 392, y: 762), NSPoint(x: 486, y: 732), NSPoint(x: 566, y: 648), CGFloat(5), CGFloat(0.42)),
    (NSPoint(x: 424, y: 682), NSPoint(x: 502, y: 668), NSPoint(x: 570, y: 610), CGFloat(3.5), CGFloat(0.32))
]
for streak in overlayStreaks {
    let path = NSBezierPath()
    path.move(to: streak.0)
    path.curve(to: streak.2, controlPoint1: streak.1, controlPoint2: NSPoint(x: (streak.1.x + streak.2.x) / 2, y: (streak.1.y + streak.2.y) / 2))
    path.lineWidth = streak.3
    NSColor(calibratedRed: 0.72, green: 0.97, blue: 1.0, alpha: streak.4).setStroke()
    path.stroke()
}

// Suction glow near mouth
radialGlow(
    center: CGPoint(x: 558, y: 613),
    radius: 170,
    color: NSColor(calibratedRed: 0.55, green: 0.96, blue: 1.0, alpha: 1),
    innerAlpha: 0.42
)

// Sparkles
func sparkle(_ center: NSPoint, _ radius: CGFloat, _ alpha: CGFloat) {
    let path = NSBezierPath()
    path.move(to: NSPoint(x: center.x, y: center.y + radius))
    path.curve(to: NSPoint(x: center.x + radius, y: center.y),
               controlPoint1: NSPoint(x: center.x + radius * 0.18, y: center.y + radius * 0.18),
               controlPoint2: NSPoint(x: center.x + radius * 0.18, y: center.y + radius * 0.18))
    path.curve(to: NSPoint(x: center.x, y: center.y - radius),
               controlPoint1: NSPoint(x: center.x + radius * 0.18, y: center.y - radius * 0.18),
               controlPoint2: NSPoint(x: center.x + radius * 0.18, y: center.y - radius * 0.18))
    path.curve(to: NSPoint(x: center.x - radius, y: center.y),
               controlPoint1: NSPoint(x: center.x - radius * 0.18, y: center.y - radius * 0.18),
               controlPoint2: NSPoint(x: center.x - radius * 0.18, y: center.y - radius * 0.18))
    path.curve(to: NSPoint(x: center.x, y: center.y + radius),
               controlPoint1: NSPoint(x: center.x - radius * 0.18, y: center.y + radius * 0.18),
               controlPoint2: NSPoint(x: center.x - radius * 0.18, y: center.y + radius * 0.18))
    path.close()
    NSColor.white.withAlphaComponent(alpha).setFill()
    path.fill()
}

sparkle(NSPoint(x: 800, y: 812), 20, 0.85)
sparkle(NSPoint(x: 862, y: 690), 11, 0.6)
sparkle(NSPoint(x: 236, y: 512), 8, 0.5)
sparkle(NSPoint(x: 420, y: 902), 12, 0.55)
sparkle(NSPoint(x: 150, y: 356), 6, 0.4)

// Vignette
let vignette = NSGradient(colors: [
    NSColor.clear,
    NSColor.black.withAlphaComponent(0.28)
])!
vignette.draw(in: iconRect, relativeCenterPosition: .zero)

// Inner border
squircle.lineWidth = 2
NSColor.white.withAlphaComponent(0.16).setStroke()
squircle.stroke()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fatalError("Cannot encode PNG")
}
try png.write(to: URL(fileURLWithPath: outPath))
print("Wrote \(outPath)")
