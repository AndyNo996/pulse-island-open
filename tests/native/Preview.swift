import AppKit

// Render the same AppKit views used by the app with in-memory demo tasks.
func overview(_ anchor: Anchor, in root: URL, language: Language) throws {
    let width=1160, height=606
    let cn = language == .zh
    let prefs = Preferences(defaults:nil)
    prefs.language = language
    let rep = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:width*2, pixelsHigh:height*2,
        bitsPerSample:8, samplesPerPixel:4, hasAlpha:true, isPlanar:false, colorSpaceName:.deviceRGB,
        bytesPerRow:0,bitsPerPixel:0)!
    rep.size = NSSize(width:width,height:height)
    let context = NSGraphicsContext(bitmapImageRep:rep)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let ctx = context.cgContext
    ctx.translateBy(x:0,y:CGFloat(height))
    ctx.scaleBy(x:1,y:-1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext:ctx,flipped:true)
    let ink = NSColor(srgbRed:0.07,green:0.13,blue:0.17,alpha:1)
    let muted = NSColor(srgbRed:0.29,green:0.37,blue:0.42,alpha:1)
    NSColor(srgbRed:0.95,green:0.966,blue:0.971,alpha:1).setFill()
    NSRect(x:0,y:0,width:width,height:height).fill()
    func text(_ value:String, _ x:CGFloat, _ y:CGFloat, _ size:CGFloat, _ color:NSColor, _ weight:NSFont.Weight) {
        (value as NSString).draw(at:.init(x:x,y:y),withAttributes:[
            .font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:color])
    }
    func panel(_ stage: Stage, _ r:NSRect) {
        let st=BoardState(prefs)
        let clock = Calendar(identifier: .gregorian).date(
            from: DateComponents(year: 2024, month: 2, day: 9, hour: 14, minute: 30))!
        let snapshot=PulseSnapshot.demo(prefs, now: Int(clock.timeIntervalSince1970))
        let shared = snapshot.tasks.filter { $0.isManual || $0.isTimer }
        st.ingest(PulseSnapshot(now: snapshot.now, readSupported: true, tasks: shared, warning: ""))
        st.open(stage)
        st.selected=snapshot.tasks.first(where:{$0.unread == true && $0.status == "done"})!.id
        let v=IslandView(state:st,anchor:anchor)
        let size=v.bounds.size
        let frame=NSRect(x:r.midX-size.width/2,y:r.minY,width:size.width,height:size.height)
        NSGraphicsContext.saveGraphicsState()
        defer {NSGraphicsContext.restoreGraphicsState()}
        NSBezierPath(roundedRect:r,xRadius:18,yRadius:18).addClip()
        NSGradient(starting:NSColor(srgbRed:0.75,green:0.87,blue:0.89,alpha:1),
                   ending:NSColor(srgbRed:0.84,green:0.89,blue:0.94,alpha:1))!.draw(in:r,angle:25)
        NSColor.white.withAlphaComponent(0.22).setFill()
        NSRect(x:r.minX,y:r.minY,width:r.width,height:anchor.safe).fill()
        let native=NSImage(size:size,flipped:true){ _ in v.draw(v.bounds); return true }
        let shadow=NSShadow()
        shadow.shadowColor=NSColor.black.withAlphaComponent(0.18)
        shadow.shadowBlurRadius=14
        shadow.shadowOffset=NSSize(width:0,height:-5)
        shadow.set()
        native.draw(in:frame,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
    }
    text("Pulse Island Open",35,20,29,ink,.bold)
    text(cn ? "虚构数据   /   中文演示" : "Demo data   /   English",950,31,15,muted,.medium)
    panel(.mini, NSRect(x:36,y:77,width:1088,height:66))
    text(cn ? "同一对话中的手动与定时任务" : "One conversation, three tasks",36,172,20,ink,.semibold)
    text(cn ? "手动任务已结束，结果未读" : "Manual turn ended, result unread",560,172,20,ink,.semibold)
    panel(.glance, NSRect(x:36,y:209,width:506,height:370))
    panel(.detail, NSRect(x:560,y:209,width:564,height:370))
    try rep.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent(cn ? "zh.png":"en.png"))
}

