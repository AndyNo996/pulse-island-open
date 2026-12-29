import AppKit

func drawIcon(_ px: Int, to url: URL) throws {
    let rep=NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:px,pixelsHigh:px,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    rep.size=NSSize(width:px,height:px)
    let ctx=NSGraphicsContext(bitmapImageRep:rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=ctx
    defer{NSGraphicsContext.restoreGraphicsState()}
    let c=ctx.cgContext
    c.clear(CGRect(x:0,y:0,width:px,height:px))
    c.scaleBy(x:CGFloat(px)/1024,y:CGFloat(px)/1024)
    c.setShouldAntialias(true)
    let surf=NSBezierPath()
    func point(_ x:CGFloat,_ y:CGFloat,_ i:Int)->CGPoint{
        switch i%4 {
        case 0:return CGPoint(x:x,y:y)
        case 1:return CGPoint(x:1024-y,y:x)
        case 2:return CGPoint(x:1024-x,y:1024-y)
        default:return CGPoint(x:y,y:1024-x)
        }
    }
    surf.move(to:point(384,100,0))
    for i in 0..<4 {
        surf.line(to:point(640,100,i))
        surf.curve(to:point(872,152,i),controlPoint1:point(766,100,i),controlPoint2:point(826,106,i))
        surf.curve(to:point(924,384,i),controlPoint1:point(918,198,i),controlPoint2:point(924,258,i))
    }
    surf.close()
    c.saveGState()
    c.setShadow(offset:CGSize(width:0,height:-CGFloat(px)*0.011),blur:CGFloat(px)*0.02,color:NSColor.black.withAlphaComponent(0.26).cgColor)
    NSColor.black.setFill()
    surf.fill()
    c.restoreGState()
    c.saveGState()
    surf.addClip()
    NSGradient(starting:NSColor(srgbRed:0.015,green:0.020,blue:0.024,alpha:1),ending:NSColor(srgbRed:0.098,green:0.114,blue:0.12,alpha:1))!.draw(in:surf.bounds,angle:90)
    NSColor.white.withAlphaComponent(0.10).setStroke()
    surf.lineWidth=7
    surf.stroke()
    c.restoreGState()
    let symbol=NSBezierPath()
    let scale:CGFloat = px<64 ? 21.25 : 20.0
    func dot(_ x:CGFloat,_ y:CGFloat)->CGPoint{
        CGPoint(x:512+(x-16)*scale,y:512+(16-y)*scale)
    }
    symbol.move(to:dot(4,22));symbol.line(to:dot(9,10))
    symbol.move(to:dot(12,27));symbol.line(to:dot(20,5))
    symbol.move(to:dot(23,22));symbol.line(to:dot(28,10))
    symbol.lineCapStyle = .round
    symbol.lineWidth = 5.5 * scale
    NSColor(srgbRed:97/255,green:233/255,blue:195/255,alpha:1).setStroke()
    symbol.stroke()
    try rep.representation(using:.png,properties:[:])!.write(to:url)
}
for n in [16,32,128,256,512] {
    for k in [1,2] {
        let name="Pulse.iconset/icon_\(n)x\(n)"+(k==2 ? "@2x":"")+".png"
        try drawIcon(n*k,to:URL(fileURLWithPath:name))
    }
}
