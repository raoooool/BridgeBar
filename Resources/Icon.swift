import AppKit
let root = URL(fileURLWithPath: CommandLine.arguments[1])
for base in [16,32,128,256,512] {
    for scale in [1,2] {
        let side = base * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:side,pixelsHigh:side,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let ctx = NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.cgContext.scaleBy(x:CGFloat(side)/1024,y:CGFloat(side)/1024)
        let tile = NSBezierPath(roundedRect:NSRect(x:80,y:80,width:864,height:864),xRadius:198,yRadius:198)
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 28
        shadow.shadowOffset = NSSize(width:0,height:-16)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        NSColor.black.setFill()
        tile.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(colors:[
            NSColor(srgbRed:0.05,green:0.18,blue:0.32,alpha:1),
            NSColor(srgbRed:0.03,green:0.37,blue:0.49,alpha:1),
            NSColor(srgbRed:0.0,green:0.69,blue:0.61,alpha:1)
        ])!.draw(in:tile,angle:65)
        func stroke(_ path:NSBezierPath,_ width:CGFloat,_ color:NSColor) {
            color.setStroke()
            path.lineWidth=width
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
        }
        let arch = NSBezierPath()
        arch.move(to:NSPoint(x:240,y:308))
        arch.curve(to:NSPoint(x:784,y:308),controlPoint1:NSPoint(x:350,y:568),controlPoint2:NSPoint(x:674,y:568))
        stroke(arch,69,.white)
        let mint = NSColor(srgbRed:0.55,green:1,blue:0.87,alpha:1)
        for radius:CGFloat in [120,236] {
            let wave = NSBezierPath()
            wave.appendArc(withCenter:NSPoint(x:512,y:524),radius:radius,startAngle:43,endAngle:137)
            stroke(wave,58,mint)
        }
        for x in [240,784] {
            NSColor.white.setFill()
            NSBezierPath(ovalIn:NSRect(x:x-67,y:241,width:134,height:134)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let suffix=scale == 2 ? "@2x" : ""
        try rep.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent("icon_\(base)x\(base)\(suffix).png"))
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
try (Data("icns".utf8)+word(images.count+8)+images).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
