import AppKit

// Render the same AppKit views used by the app with in-memory demo tasks.
func overview(_ anchor: Anchor, in root: URL, language: Language) throws {
    let floating = anchor.topInset > 0
    let width=1160, height=floating ? 654 : 606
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
        st.ingest(floating ? snapshot : PulseSnapshot(now: snapshot.now, readSupported: true, tasks: shared, warning: ""))
        st.open(stage)
        if floating && stage == .glance { st.category = "unread" }
        st.selected=snapshot.tasks.first(where:{$0.unread == true && $0.status == "done"})!.id
        let v=IslandView(state:st,anchor:anchor)
        let size=v.bounds.size
        let frame=NSRect(x:r.midX-size.width/2,y:r.minY+anchor.topInset,width:size.width,height:size.height)
        NSGraphicsContext.saveGraphicsState()
        defer {NSGraphicsContext.restoreGraphicsState()}
        NSBezierPath(roundedRect:r,xRadius:18,yRadius:18).addClip()
        NSGradient(starting:NSColor(srgbRed:0.75,green:0.87,blue:0.89,alpha:1),
                   ending:NSColor(srgbRed:0.84,green:0.89,blue:0.94,alpha:1))!.draw(in:r,angle:25)
        NSColor.white.withAlphaComponent(floating ? 0.48 : 0.22).setFill()
        NSRect(x:r.minX,y:r.minY,width:r.width,height:floating ? anchor.bar : anchor.safe).fill()
        if floating {
            text(cn ? "访达" : "Finder", r.minX+21, r.minY+4, 12.5, ink, .bold)
            text(cn ? "文件     编辑     显示     前往     窗口     帮助" : "File     Edit     View     Go     Window     Help",
                 r.minX+(cn ? 68 : 83), r.minY+4, 12.5, ink, .regular)
            text("14:30", r.maxX-55, r.minY+4, 12.5, ink, .medium)
        }
        let native=NSImage(size:size,flipped:true){ _ in v.draw(v.bounds); return true }
        let shadow=NSShadow()
        shadow.shadowColor=NSColor.black.withAlphaComponent(0.18)
        shadow.shadowBlurRadius=14
        shadow.shadowOffset=NSSize(width:0,height:-5)
        shadow.set()
        native.draw(in:frame,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
    }
    text("Pulse Island Open",35,20,29,ink,.bold)
    if floating {
        text(cn ? "MacBook Air   /   无刘海屏幕模拟演示" : "MacBook Air   /   Simulated display without a notch",
             cn ? 850 : 760,31,15,muted,.medium)
        panel(.mini, NSRect(x:36,y:77,width:1088,height:84))
        text(cn ? "悬停展开，选择「未读」" : "Hover to expand and select Unread",36,184,20,ink,.semibold)
        text(cn ? "点开任务查看详情" : "Click a task to see the details",560,184,20,ink,.semibold)
        panel(.glance, NSRect(x:36,y:221,width:506,height:406))
        panel(.detail, NSRect(x:560,y:221,width:564,height:406))
    } else {
        text(cn ? "虚构数据   /   中文演示" : "Demo data   /   English",950,31,15,muted,.medium)
        panel(.mini, NSRect(x:36,y:77,width:1088,height:66))
        text(cn ? "同一对话中的手动与定时任务" : "One conversation, three tasks",36,172,20,ink,.semibold)
        text(cn ? "手动任务已结束，结果未读" : "Manual turn ended, result unread",560,172,20,ink,.semibold)
        panel(.glance, NSRect(x:36,y:209,width:506,height:370))
        panel(.detail, NSRect(x:560,y:209,width:564,height:370))
    }
    let filename = (floating ? "air-" : "") + (cn ? "zh.png" : "en.png")
    try rep.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent(filename))
}

