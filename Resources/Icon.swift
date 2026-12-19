import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let destination = URL(fileURLWithPath: CommandLine.arguments[2])
let resources = destination.deletingLastPathComponent()

// All artwork uses a top-left origin. Draw the menu at both display scales.
func render(_ url: URL, width: Int, height: Int, scale: Int, draw: (CGContext) -> Void) throws {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width * scale, pixelsHigh: height * scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = ctx
    ctx.cgContext.translateBy(x: 0, y: CGFloat(height * scale))
    ctx.cgContext.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
    draw(ctx.cgContext)
    try rep.representation(using: .png, properties: [:])!.write(to: url)
}

func color(_ hex: Int, alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

// A sideways B forms the two arches. The status item uses the same silhouette.
func drawBridge(template: Bool, healthy: Bool = true) {
    let bridge = NSBezierPath()
    bridge.windingRule = .evenOdd
    bridge.move(to: NSPoint(x: 12, y: 77))
    bridge.line(to: NSPoint(x: 12, y: 57))
    bridge.curve(to: NSPoint(x: 32, y: 34), controlPoint1: NSPoint(x: 12, y: 42), controlPoint2: NSPoint(x: 20, y: 34))
    bridge.curve(to: NSPoint(x: 50, y: 45), controlPoint1: NSPoint(x: 41, y: 34), controlPoint2: NSPoint(x: 47, y: 38))
    bridge.curve(to: NSPoint(x: 68, y: 34), controlPoint1: NSPoint(x: 53, y: 38), controlPoint2: NSPoint(x: 59, y: 34))
    bridge.curve(to: NSPoint(x: 88, y: 57), controlPoint1: NSPoint(x: 80, y: 34), controlPoint2: NSPoint(x: 88, y: 42))
    bridge.line(to: NSPoint(x: 88, y: 77))
    bridge.close()
    for x: CGFloat in [34, 66] {
        bridge.move(to: NSPoint(x: x-8, y: 64))
        bridge.line(to: NSPoint(x: x-8, y: 56))
        bridge.curve(to: NSPoint(x: x, y: 47), controlPoint1: NSPoint(x: x-8, y: 50), controlPoint2: NSPoint(x: x-5, y: 47))
        bridge.curve(to: NSPoint(x: x+8, y: 56), controlPoint1: NSPoint(x: x+5, y: 47), controlPoint2: NSPoint(x: x+8, y: 50))
        bridge.line(to: NSPoint(x: x+8, y: 64))
        bridge.close()
    }
    (template ? NSColor.black : color(0x191a18)).setFill()
    bridge.fill()
    let light = NSBezierPath(ovalIn: NSRect(x: 44, y: 18, width: 12, height: 12))
    if healthy {
        (template ? NSColor.black : color(0xff560d)).setFill()
        light.fill()
    } else {
        NSColor.black.setStroke()
        light.lineWidth = 4
        light.stroke()
    }
}

func drawIcon(_ ctx: CGContext, size: CGFloat) {
    ctx.scaleBy(x: size / 128, y: size / 128)
    ctx.translateBy(x: 10, y: 10)
    ctx.scaleBy(x: 1.08, y: 1.08)
    let tile = NSBezierPath()
    tile.move(to: NSPoint(x: 32, y: 0))
    tile.line(to: NSPoint(x: 68, y: 0))
    tile.curve(to: NSPoint(x: 94, y: 6), controlPoint1: NSPoint(x: 82, y: 0), controlPoint2: NSPoint(x: 88, y: 0.5))
    tile.curve(to: NSPoint(x: 100, y: 32), controlPoint1: NSPoint(x: 99.5, y: 12), controlPoint2: NSPoint(x: 100, y: 18))
    tile.line(to: NSPoint(x: 100, y: 68))
    tile.curve(to: NSPoint(x: 94, y: 94), controlPoint1: NSPoint(x: 100, y: 82), controlPoint2: NSPoint(x: 99.5, y: 88))
    tile.curve(to: NSPoint(x: 68, y: 100), controlPoint1: NSPoint(x: 88, y: 99.5), controlPoint2: NSPoint(x: 82, y: 100))
    tile.line(to: NSPoint(x: 32, y: 100))
    tile.curve(to: NSPoint(x: 6, y: 94), controlPoint1: NSPoint(x: 18, y: 100), controlPoint2: NSPoint(x: 12, y: 99.5))
    tile.curve(to: NSPoint(x: 0, y: 68), controlPoint1: NSPoint(x: 0.5, y: 88), controlPoint2: NSPoint(x: 0, y: 82))
    tile.line(to: NSPoint(x: 0, y: 32))
    tile.curve(to: NSPoint(x: 6, y: 6), controlPoint1: NSPoint(x: 0, y: 18), controlPoint2: NSPoint(x: 0.5, y: 12))
    tile.curve(to: NSPoint(x: 32, y: 0), controlPoint1: NSPoint(x: 12, y: 0.5), controlPoint2: NSPoint(x: 18, y: 0))
    tile.close()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size/64), blur: size/32, color: color(0x14253e, alpha: 0.21).cgColor)
    color(0xd6d5d0).setFill()
    tile.fill()
    ctx.restoreGState()
    tile.addClip()
    NSGradient(colors: [color(0xfbfaf5), color(0xedece6), color(0xdbdbd5)])!.draw(in: tile, angle: 72)
    drawBridge(template: false)
    NSColor.white.withAlphaComponent(0.27).setStroke()
    tile.lineWidth = 1.75
    tile.stroke()
}

for scale in [1, 2] {
    let suffix = scale == 2 ? "@2x" : ""
    for base in [16, 32, 128, 256, 512] {
        let file = root.appendingPathComponent("icon_\(base)x\(base)\(suffix).png")
        try render(file, width: base, height: base, scale: scale) { drawIcon($0, size: CGFloat(base)) }
    }
    for healthy in [true, false] {
        let name = healthy ? "BridgeTemplate" : "BridgeIdleTemplate"
        try render(resources.appendingPathComponent("\(name)\(suffix).png"), width: 26, height: 20, scale: scale) { ctx in
            ctx.translateBy(x: 0, y: -3)
            ctx.scaleBy(x: 0.26, y: 0.26)
            drawBridge(template: true, healthy: healthy)
        }
    }
}

// Pack the PNG representations into an ICNS family without external tools.
func word(_ value:Int) -> Data {
    var n = UInt32(value).bigEndian
    return withUnsafeBytes(of:&n) {Data($0)}
}
var images=Data()
for (type,file) in [("icp4","16x16"),("ic11","16x16@2x"),("icp5","32x32"),("ic12","32x32@2x"),
                    ("ic07","128x128"),("ic13","128x128@2x"),("ic08","256x256"),("ic14","256x256@2x"),
                    ("ic09","512x512"),("ic10","512x512@2x")] {
    let png=try Data(contentsOf:root.appendingPathComponent("icon_\(file).png"))
    images.append(Data(type.utf8))
    images.append(word(png.count+8))
    images.append(png)
}
try (Data("icns".utf8)+word(images.count+8)+images).write(to:destination)
