import AppKit

let app = NSApplication.shared
func check(_ condition: Bool, _ note: String = "failed", line: UInt = #line) {
    if !condition {
        print("check \(line) \(note)")
        exit(1)
    }
}
let anchor = Anchor(
    screen: CGRect(x: 0, y: 0, width: 1512, height: 982), safe: 38,
    left: CGRect(x: 0, y: 0, width: 660, height: 38), right: CGRect(x: 852, y: 0, width: 660, height: 38), bar: 38,
    name: "Retina", id: 1, builtin: true)
let external = Anchor(
    screen: CGRect(x: 1512, y: 0, width: 1920, height: 1080), safe: 0, left: nil, right: nil, bar: 27, name: "Display",
    id: 2)
check(Anchor.targets([external, anchor], .notch) == [anchor])
check(Anchor.targets([external, anchor], .primary) == [external])
check(Anchor.targets([anchor, external], .external) == [external])
check(Anchor.targets([external, anchor], .all) == [external, anchor])
let prefs = Preferences(defaults: nil)
let state = BoardState(prefs)
let c = IslandController(anchor, state: state)
let root = URL(fileURLWithPath: "dist/snapshots")
c.animate = false
var opened = false
c.openURL = { _ in
    opened = true
    return false
}
func snap(_ name: String, on c: IslandController = c) {
    let anchor = c.anchor
    let state = c.state
    let view = c.view
    let rect = view.bounds
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(rect.width * 2), pixelsHigh: Int(rect.height * 2), bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    rep.size = rect.size
    view.cacheDisplay(in: rect, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent(name + ".png"))
    for z in view.zones {
        check(rect.contains(z.rect), "off panel \(name): \(z) \(rect)")
        check(!state.accessibility(z.action).isEmpty)
        if z.rect.minY < anchor.safe && state.stage != .mini {
            check(
                z.rect.maxX <= (rect.width - anchor.cutout) / 2 || z.rect.minX >= (rect.width + anchor.cutout) / 2,
                "occluded \(z)")
        }
    }
}
func click(_ action: Action, on c: IslandController = c) {
    guard let zone = c.view.zones.first(where: { $0.action == action }) else { fatalError("missing control") }
    let point = c.view.convert(CGPoint(x: zone.rect.midX, y: zone.rect.midY), to: nil)
    func event(_ kind: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(
            with: kind, location: point, modifierFlags: [], timestamp: 0, windowNumber: c.panel.windowNumber,
            context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    }
    c.view.mouseDown(with: event(.leftMouseDown))
    c.view.mouseUp(with: event(.leftMouseUp))
}

prefs.language = .zh
c.receive(.demo(prefs))
c.animate = true
c.pointer(true, now: 1)
c.pointer(true, now: 1.4)
check(state.stage == .glance)
snap("first-hover-start")
RunLoop.main.run(until: Date().addingTimeInterval(0.08))
snap("first-hover-middle")
RunLoop.main.run(until: Date().addingTimeInterval(0.25))
snap("first-hover-end")
check(c.view.reveal == 1 && c.view.zones.contains(where: { $0.action == .select("unread") }))
check(c.panel.frame == anchor.rect(state.size(anchor)))
c.animate = false
c.change(.mini)
for lang in [Language.en, .zh] {
    c.dispatch(.language(lang))
    let p = lang == .en ? "en-" : "zh-"
    let data = PulseSnapshot.demo(prefs)
    c.receive(data)
    check(state.tasks.count == 8 && state.unread == 3 && state.needs == 1 && state.active == 2)
    c.change(.mini)
    snap(p + "mini")
    c.dispatch(.expand)
    snap(p + "glance")
    click(.select("unread"))
    check(state.filtered.count == 3 && state.stage == .glance)
    snap(p + "glance-unread")
    c.dispatch(.expand)
    snap(p + "board-unread")
    check(state.filtered.count == 3 && state.stage == .board)
    check(state.filtered.first?.status == "done" && state.filtered.last?.status == "ask")
    click(.task(data.tasks[5].id))
    check(state.stage == .detail && state.item?.status == "done" && state.item?.unread == true)
    snap(p + "detail-complete")
    click(.back)
    check(state.stage == .board && state.category == "unread" && state.unread == 3)
    c.dispatch(.select("all"))
    snap(p + "board")
    check(state.counts["timer"] == 2 && state.counts["all"] == 8)
    click(.select("timer"))
    snap(p + "board-scheduled")
    let manual = data.tasks[5]
    let timer = data.tasks[6]
    check(manual.isManual && manual.ended && manual.stepPercent == nil)
    check(state.status(manual) == (lang == .en ? "Turn ended" : "本轮结束"))
    check(state.filtered.map(\.id) == [timer.id, data.tasks[7].id])
    check(timer.detailID(for: .web) == timer.id && timer.detailID(for: .codex) == manual.id)
    check(timer.threadId != timer.id && prefs.detailURL(for: timer) == nil)
    click(.task(timer.id))
    snap(p + "timer-detail")
    check(state.accessLabel.contains(lang == .en ? "Hourly" : "每小时"))
    c.dispatch(.privacy)
    snap(p + "timer-detail-hidden")
    check(!state.accessLabel.contains(timer.title))
    check(state.nextTime(timer).isEmpty && state.schedule(timer).isEmpty)
    click(.back)
    snap(p + "timer-hidden")
    c.dispatch(.privacy)
    c.dispatch(.select("all"))
    let id = data.tasks[0].id
    c.dispatch(.task(id))
    check(state.unread == 3 && state.item?.unread == true)
    snap(p + "detail")
    c.dispatch(.web)
    c.dispatch(.link(id))
    check(!opened)
    c.dispatch(.settings)
    snap(p + "settings")
    c.dispatch(.privacy)
    c.dispatch(.back)
    snap(p + "detail-privacy")
    check(!state.accessLabel.contains(data.tasks[0].title))
    check(!state.accessLabel.contains(state.event("edit")))
    c.dispatch(.back)
    snap(p + "board-privacy")
    c.dispatch(.privacy)
    c.receive(PulseSnapshot(now: data.now, readSupported: false, tasks: [], warning: ""))
    snap(p + "no-receipts")
    check(state.count("unread") == "–")
    c.receive(data)
    c.receive(PulseSnapshot(now: data.now, readSupported: false, tasks: [], warning: "offline"))
    check(state.tasks.count == data.tasks.count && state.warning == "offline")
    c.change(.mini)
    c.pointer(false, now: 0)
    c.pointer(true, now: 1)
    c.pointer(true, now: 1.6)
    check(state.stage == .glance)
    c.pointer(false, now: 2)
    c.pointer(false, now: 2.8)
    check(state.stage == .mini)
    c.dispatch(.hoverToggle)
    c.pointer(true, now: 4)
    c.pointer(true, now: 5)
    check(state.stage == .mini)
    c.dispatch(.hoverToggle)
}
let payload = """
    {"now":1700000000,"warning":"","readSupported":true,"tasks":[{"id":"00000000-0000-4000-8000-000000000000","title":"","project":"","summary":"","next":"","status":"run","updated":1690000000,"started":null,"percent":null,"minutes":{},"current":0,"total":0,"unit":"","events":[],"unread":null,"future":1}]}
    """
state.ingest(try! JSONDecoder().decode(PulseSnapshot.self, from: Data(payload.utf8)))
check(state.tasks.count == 1 && state.unread == 0 && state.title(state.tasks[0]) == "未命名任务")
check(prefs.detailURL(for: state.tasks[0]) == nil && prefs.webURL() == nil)
let feed = PulseFeed()  // No .start() and no network.
check(feed.tasksURL.absoluteString == "http://127.0.0.1:49481/api/tasks")
feed.privacy = true
check(feed.tasksURL.absoluteString == "http://127.0.0.1:49481/api/tasks?privacy=1")
let cleared = PulseSnapshot.demo(prefs).redacted
check(cleared.tasks.allSatisfy { $0.title.isEmpty && $0.events.isEmpty && $0.minutes.isEmpty })
check(cleared.tasks.filter(\.isTimer).count == 2)
check(cleared.tasks.allSatisfy { $0.lastRun == nil && $0.nextRun == nil && $0.frequency == nil })
let modern = payload.replacingOccurrences(of: "\"future\":1", with:
    "\"kind\":\"timer\",\"threadId\":\"00000000-0000-4000-8000-000000000099\",\"frequency\":\"daily\",\"lastRun\":1689999980,\"nextRun\":1700000060")
let active = try! JSONDecoder().decode(PulseSnapshot.self, from: Data(modern.utf8))
for actual in ["run", "timer", "ask", "open"] {
    let text = modern.replacingOccurrences(of: "\"status\":\"run\"", with: "\"status\":\"\(actual)\"")
    state.ingest(try! JSONDecoder().decode(PulseSnapshot.self, from: Data(text.utf8)))
    state.category = "timer"
    check(state.filtered.count == 1 && state.tasks.count == 1 && state.counts[actual] == 1)
    check(state.filtered.first?.status == actual && state.unread == 0)
}
var invalid = active.tasks[0]
invalid.threadId = nil
check(invalid.detailID(for: .codex) == nil && invalid.detailID(for: .web) == invalid.id)
invalid.threadId = "relative/path"
invalid.frequency = "unsupported-frequency"
check(invalid.detailID(for: .codex) == nil && !state.schedule(invalid).contains("unsupported-frequency"))
c.retire()
print("OK offline API + UI checks")

let air = checkUncutScreens(notched: anchor, external: external)
for lang: Language in [.en, .zh] {
    try overview(anchor, in: root, language: lang)
    try overview(air, in: root, language: lang)
}
