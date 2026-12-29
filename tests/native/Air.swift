import AppKit

// Exercise the real window and its hit targets with simulated display metrics.
// These controllers are never ordered on screen and never read the user's data.
func checkUncutScreens(notched: Anchor, external: Anchor) -> Anchor {
    func laptop(_ w: CGFloat, _ h: CGFloat, _ bar: CGFloat, _ x: CGFloat = 0, _ y: CGFloat = 0) -> Anchor {
        Anchor(
            screen: CGRect(x: x, y: y, width: w, height: h), safe: 0, left: nil, right: nil,
            bar: bar, name: "MacBook Air", id: 3, builtin: true)
    }
    let air = laptop(1366, 768, 24)
    check(air.topInset > air.bar && !air.hasCutout && air.cutout == 0)
    check(notched.topInset == 0 && notched.hasCutout && notched.cutout == 192)
    check(external.topInset == 0 && !external.hasCutout)
    check(Anchor.targets([], .notch).isEmpty)
    check(Anchor.targets([external, air], .notch) == [air])
    check(Anchor.targets([external], .notch) == [external])
    check(Anchor.targets([air], .external) == [air])
    check(Anchor.targets([air, external], .external) == [external])
    check(Anchor.targets([external, air], .primary) == [external])
    check(Anchor.targets([external, air], .all) == [external, air])
    for screen in [air, external, notched] {
        let preview = Anchor(
            screen: screen.screen, safe: screen.safe, left: nil, right: nil, bar: screen.bar,
            name: screen.name, id: screen.id, builtin: screen.builtin, preview: true)
        check(!preview.hasCutout && preview.topInset == max(32, screen.safe, screen.bar) + 10)
    }
    for display in [
        air, laptop(1280, 800, 22), laptop(1440, 900, 26), laptop(1024, 640, 0, -1024, 230),
        laptop(1280, 720, 38, 1440, -720), laptop(800, 540, 24),
    ] {
        let model = BoardState(Preferences(defaults: nil))
        model.ingest(.demo(model.prefs))
        for stage: Stage in [.mini, .glance, .board, .settings, .detail] {
            model.open(stage)
            let frame = display.rect(model.size(display))
            check(display.screen.contains(frame))
            check(abs(frame.midX - display.screen.midX) <= 0.5)
            check(display.screen.maxY - frame.maxY >= max(28, display.bar) + 4)
            if stage == .board {
                check(frame.height >= display.header + 98 + 59 * CGFloat(model.boardLimit))
            }
            if stage == .settings { check(frame.height >= display.header + 430) }
        }
    }
    for lang: Language in [.en, .zh] {
        let prefs = Preferences(defaults: nil)
        prefs.language = lang
        let model = BoardState(prefs)
        let window = IslandController(air, state: model)
        window.animate = false
        window.receive(.demo(prefs))
        let prefix = lang == .en ? "air-en-" : "air-zh-"
        check(model.displayNames.first == (lang == .en ? "Built-in" : "内置优先"))
        func shot(_ name: String) {
            snap(prefix + name, on: window)
            check(window.panel.frame == air.rect(model.size(air)))
            check(!window.contains(CGPoint(x: air.center, y: air.screen.maxY - 10)))
        }
        shot("mini")
        window.pointer(true, now: 1)
        window.pointer(true, now: 1.6)
        check(model.stage == .glance && model.openedByHover)
        shot("glance")
        click(.expand, on: window)
        check(model.stage == .board && !model.openedByHover)
        shot("board")
        click(.page(1), on: window)
        check(model.offset > 0)
        shot("page2")
        click(.select("unread"), on: window)
        shot("unread")
        click(.task(model.filtered[0].id), on: window)
        check(model.stage == .detail)
        shot("detail")
        click(.settings, on: window)
        check(model.stage == .settings)
        shot("settings")
        click(.back, on: window)
        check(model.stage == .detail)
        window.outsideClick(CGPoint(x: air.center, y: air.screen.maxY - 10))
        check(model.stage == .mini)
        window.retire()
    }
    print("OK simulated uncut screens, menu auto-hide, lid closed, preview, paging and controls")
    return air
}
