import AppKit
let folder = CommandLine.arguments[1]
guard let art = NSImage(contentsOfFile: CommandLine.arguments[2]) else {
    fatalError("Missing G launcher artwork")
}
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
        tile.addClip()
        ctx.imageInterpolation = .high
        art.draw(in:tile.bounds)
        NSGraphicsContext.restoreGraphicsState()
        let name=folder+"/icon_\(side)x\(side)"+(scale==1 ? "" : "@2x")+".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:name))
    }
}
