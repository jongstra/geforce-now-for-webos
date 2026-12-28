import AppKit
let folder = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories:true)
for side in [16,32,128,256,512] {
    for scale in [1,2] {
        let size = CGFloat(side*scale)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(size),pixelsHigh:Int(size),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let ctx = NSGraphicsContext(bitmapImageRep:bitmap)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=ctx
        ctx.cgContext.scaleBy(x:size/1024,y:size/1024)
        let tile = NSBezierPath(roundedRect:NSRect(x:100,y:100,width:824,height:824),xRadius:194,yRadius:194)
        let shadow=NSShadow()
        shadow.shadowOffset=NSSize(width:0,height:-12)
        shadow.shadowBlurRadius=24
        shadow.shadowColor=NSColor.black.withAlphaComponent(0.35)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        NSColor.black.setFill()
        tile.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting:NSColor(srgbRed:0.08,green:0.27,blue:0.22,alpha:1),ending:NSColor(srgbRed:0.035,green:0.105,blue:0.10,alpha:1))!.draw(in:tile,angle:-75)
        NSColor(srgbRed:0.72,green:0.97,blue:0.43,alpha:1).set()
        let box=NSBezierPath(roundedRect:NSRect(x:230,y:369,width:564,height:365),xRadius:61,yRadius:61)
        box.lineWidth=44
        box.stroke()
        NSBezierPath(roundedRect:NSRect(x:370,y:255,width:284,height:43),xRadius:21,yRadius:21).fill()
        let play=NSBezierPath()
        play.move(to:NSPoint(x:462,y:630))
        play.line(to:NSPoint(x:462,y:474))
        play.line(to:NSPoint(x:600,y:552))
        play.close()
        play.lineJoinStyle = .round
        play.lineWidth=18
        play.fill()
        play.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let name=folder+"/icon_\(side)x\(side)"+(scale==1 ? "" : "@2x")+".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:name))
    }
}
