import AppKit

private func rgb(_ code: Int) -> NSColor {
    NSColor(
        srgbRed: CGFloat((code >> 16) & 255) / 255, green: CGFloat((code >> 8) & 255) / 255,
        blue: CGFloat(code & 255) / 255, alpha: 1)
}
enum Ink {
    static let unread = rgb(0x70B7FF), live = rgb(0x61E9C3), ask = rgb(0xFFCB72), text = rgb(0xF9FBFB),
        dim = rgb(0xA3ABAE)
    static let hover = rgb(0x1D2021), line = rgb(0x232729), active = rgb(0x243832), pad = rgb(0x151718)
    static func tone(_ status: String) -> NSColor {
        switch status {
        case "unread": return unread
        case "timer": return rgb(0xB9B5FF)
        case "run": return live
        case "ask": return ask
        case "done": return rgb(0x9DD4AE)
        default: return dim
        }
    }
}
struct HotSpot {
    let rect: CGRect
    let action: Action
}
final class IslandView: NSView {
    let state: BoardState
    var anchor: Anchor
    var zones: [HotSpot] = []
    var invoke: ((Action) -> Void)?
    var moveHandler: (() -> Void)?
    var wheelHandler: ((Int) -> Void)?
    var reveal: CGFloat = 1
    var hot: Action?
    var down: Action?
    var wave = 0.0
    var scrollAccum: CGFloat = 0
    var tracking: NSTrackingArea?
    var prefs: Preferences { state.prefs }
    func tr(_ en: String, _ zh: String) -> String { state.tr(en, zh) }
    var contentWidth: CGFloat { bounds.width }
    private var contentHeight: CGFloat = 0
    var header: CGFloat { anchor.header }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    init(state: BoardState, anchor: Anchor) {
        self.state = state
        self.anchor = anchor
        super.init(frame: CGRect(origin: .zero, size: state.size(anchor)))
        autoresizingMask = [.width, .height]
        appearance = NSAppearance(named: .darkAqua)
        setAccessibilityElement(true)
        updateAccessibility()
    }
    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityPerformPress() -> Bool {
        invoke?(.expand)
        return true
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let a = NSTrackingArea(
            rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited, .mouseMoved], owner: self,
            userInfo: nil)
        tracking = a
        addTrackingArea(a)
    }
    func mark(_ rect: CGRect, _ action: Action, _ radius: CGFloat = 9, hilite: Bool = true) {
        guard reveal >= 1 else { return }
        zones.append(HotSpot(rect: rect, action: action))
        if hot == action && hilite { box(rect, radius, down == action ? Ink.line : Ink.hover) }
    }
    func target(_ p: CGPoint) -> Action? { zones.reversed().first(where: { $0.rect.contains(p) })?.action }
    func hoverPoint(_ p: CGPoint?) {
        let a = p.flatMap(target)
        if a != hot {
            hot = a
            needsDisplay = true
        }
    }
    override func mouseEntered(with event: NSEvent) { moveHandler?() }
    override func mouseExited(with event: NSEvent) {
        hoverPoint(nil)
        moveHandler?()
    }
    override func mouseMoved(with event: NSEvent) {
        hoverPoint(convert(event.locationInWindow, from: nil))
        moveHandler?()
    }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if event.modifierFlags.contains(.control) {
            invoke?(.settings)
            return
        }
        if state.stage == .mini { down = .expand } else { down = target(p) }
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let press = down
        down = nil
        needsDisplay = true
        if let press, press == target(p) || (state.stage == .mini && bounds.contains(p)) { invoke?(press) }
    }
    override func rightMouseDown(with event: NSEvent) { invoke?(.settings) }
    override func scrollWheel(with event: NSEvent) {
        guard state.stage == .board else { return }
        let dy = event.scrollingDeltaY
        if !event.hasPreciseScrollingDeltas {
            if abs(dy) > 0 { wheelHandler?(dy < 0 ? 1 : -1) }
            return
        }
        if event.phase == .began { scrollAccum = 0 }
        scrollAccum -= dy
        if abs(scrollAccum) >= 31 {
            let delta = Int(scrollAccum / 31)
            scrollAccum -= CGFloat(delta) * 31
            wheelHandler?(delta)
        }
    }

    func box(_ r: CGRect, _ radius: CGFloat, _ c: NSColor) {
        c.setFill()
        NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
    }
    func rule(_ y: CGFloat, _ x: CGFloat = 22) {
        box(CGRect(x: x, y: y, width: bounds.width - 2 * x, height: 1), 0, Ink.line)
    }
    func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular, mono: Bool = false) -> NSFont {
        mono
            ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
            : NSFont.systemFont(ofSize: size, weight: weight)
    }
    func label(
        _ text: String, _ r: CGRect, _ size: CGFloat = 13, _ color: NSColor = Ink.text,
        _ weight: NSFont.Weight = .regular,
        _ alignment: NSTextAlignment = .left, mono: Bool = false, lines: Bool = false
    ) {
        guard r.width > 0 && r.height > 0 else { return }
        let f = font(size, weight, mono: mono)
        let p = NSMutableParagraphStyle()
        p.alignment = alignment
        p.lineBreakMode = lines ? .byWordWrapping : .byTruncatingTail
        if lines { p.lineSpacing = 2 }
        let attrs: [NSAttributedString.Key: Any] = [.foregroundColor: color, .font: f, .paragraphStyle: p]
        let lineH = ceil(f.ascender - f.descender + f.leading) + 1
        let rect = lines ? r : CGRect(x: r.minX, y: floor(r.midY - lineH / 2), width: r.width, height: lineH + 1)
        let string = (lines ? text : text.replacingOccurrences(of: "\n", with: " ")) as NSString
        string.draw(
            with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine],
            attributes: attrs)
    }
    func symbol(
        _ name: String, _ r: CGRect, _ size: CGFloat = 13, _ color: NSColor = Ink.dim, _ weight: NSFont.Weight = .medium
    ) {
        guard #available(macOS 12.0, *), !CommandLine.arguments.contains("--classic-icons") else {
            LegacyIcons.draw(name, in: r, size: size, color: color)
            return
        }
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: weight).applying(
            .init(paletteColors: [color]))
        guard
            let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        else {
            LegacyIcons.draw(name, in: r, size: size, color: color)
            return
        }
        let d = image.size
        let target = CGRect(
            x: round(r.midX - d.width / 2), y: round(r.midY - d.height / 2), width: d.width, height: d.height)
        image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
    func glyph(_ name: String, _ action: Action, _ x: CGFloat, _ y: CGFloat, _ col: NSColor = Ink.dim) {
        let r = CGRect(x: x, y: y, width: 29, height: 28)
        mark(r, action, 8)
        symbol(name, r, 13, hot == action ? Ink.text : col)
    }
    func shape() -> NSBezierPath {
        let w = bounds.width
        let h = bounds.height
        if anchor.topInset > 0 {
            return NSBezierPath(roundedRect: bounds, xRadius: min(22, h / 2), yRadius: min(22, h / 2))
        }
        let shoulder: CGFloat = state.stage == .mini ? 6 : 10
        let corner: CGFloat = min((h - shoulder) / 2, state.stage == .mini ? 13 : 24)
        let path = NSBezierPath()
        path.move(to: .zero)
        path.line(to: CGPoint(x: w, y: 0))
        path.curve(
            to: CGPoint(x: w - shoulder, y: shoulder), controlPoint1: CGPoint(x: w - shoulder * 0.6, y: 0),
            controlPoint2: CGPoint(x: w - shoulder, y: shoulder * 0.38))
        path.line(to: CGPoint(x: w - shoulder, y: h - corner))
        let cr: CGFloat = corner * 0.55
        path.curve(
            to: CGPoint(x: w - shoulder - corner, y: h), controlPoint1: CGPoint(x: w - shoulder, y: h - corner + cr),
            controlPoint2: CGPoint(x: w - shoulder - corner + cr, y: h))
        path.line(to: CGPoint(x: shoulder + corner, y: h))
        path.curve(
            to: CGPoint(x: shoulder, y: h - corner), controlPoint1: CGPoint(x: shoulder + corner - cr, y: h),
            controlPoint2: CGPoint(x: shoulder, y: h - corner + cr))
        path.line(to: CGPoint(x: shoulder, y: shoulder))
        path.curve(
            to: .zero, controlPoint1: CGPoint(x: shoulder, y: shoulder * 0.38),
            controlPoint2: CGPoint(x: shoulder * 0.6, y: 0))
        path.close()
        return path
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let cx = NSGraphicsContext.current?.cgContext else { return }
        cx.clear(bounds)
        // Reveal the list by clipping to the moving edge. Keep the footer
        // below the last row, even in intermediate animation frames.
        contentHeight = reveal < 1 ? max(bounds.height, state.size(anchor).height) : bounds.height
        let path = shape()
        NSColor.black.setFill()
        path.fill()
        zones.removeAll(keepingCapacity: true)
        cx.saveGState()
        path.addClip()
        if state.stage == .mini {
            mini()
        } else if contentWidth < anchor.cutout + 244 && reveal < 1 {
            // Keep status visible while the camera margins are still narrow.
            mini(interactive: false)
        } else {
            top()
            if reveal < 0.04 {
                cx.restoreGState()
                return
            }
            cx.setAlpha(reveal)
            switch state.stage {
            case .glance: glance()
            case .board: board()
            case .detail: detail()
            case .settings: settings()
            default: break
            }
        }
        cx.restoreGState()
    }
    func equalizer(_ x: CGFloat, _ cy: CGFloat, _ on: Bool) {
        for i in 0..<4 {
            let heights: [CGFloat] = [6, 12, 16, 9]
            let varying = CGFloat(0.5 + 0.5 * sin(wave + Double(i) * 1.67))
            let h: CGFloat = on ? round(heights[i] * (0.64 + 0.52 * varying)) : [4, 7, 7, 4][i]
            box(
                CGRect(x: x + CGFloat(i) * 4, y: (cy - h / 2).rounded(), width: 2.6, height: h), 1.3,
                on ? Ink.live : Ink.dim)
        }
    }
    func mini(interactive: Bool = true) {
        if interactive { mark(bounds, .expand, 0, hilite: false) }
        let height = min(bounds.height, anchor.compactHeight)
        let mid = height / 2
        let wing = (bounds.width - anchor.cutout) / 2
        let right = contentWidth - wing
        let active = state.fresh && state.active > 0
        equalizer(20, mid, active)
        let run = state.fresh ? state.count("run") : "–"
        label(
            run, CGRect(x: 40, y: 0, width: wing - 48, height: height), 14, active ? Ink.live : Ink.dim, .semibold,
            .center, mono: true)
        if !anchor.hasCutout { box(CGRect(x: floor(bounds.midX), y: mid - 6, width: 1, height: 12), 0, Ink.line) }
        let warn = !state.warning.isEmpty
        let hue = state.needs > 0 || warn ? Ink.ask : Ink.dim
        let countWidth = CGFloat(max(1, String(state.needs).count) * 9 + 4)
        let bell = CGRect(x: right + 6, y: 0, width: 16, height: height)
        symbol(warn ? "exclamationmark.triangle.fill" : "bell.fill", bell, 10.5, hue)
        label(
            state.fresh ? state.count("ask") : "–", CGRect(x: bell.maxX + 1, y: 0, width: countWidth, height: height),
            13, hue, .semibold, .center, mono: true)
        let blue = bell.maxX + countWidth + 11
        box(CGRect(x: blue, y: mid - 3.5, width: 7, height: 7), 3.5, Ink.unread)
        label(
            state.fresh ? state.count("unread") : "–",
            CGRect(x: blue + 11, y: 0, width: contentWidth - blue - 23, height: height),
            13, Ink.unread, .semibold, .left, mono: true)
    }
    func top() {
        let y = round(header / 2 - 14)
        let isSub = state.stage == .settings || state.stage == .detail
        if isSub {
            glyph("chevron.left", .back, 19, y)
            label(
                state.stage == .settings ? tr("Settings", "设置") : tr("Details", "任务详情"),
                CGRect(x: 51, y: 0, width: 68, height: header), 14, Ink.text, .semibold)
        } else {
            if state.stage == .board {
                symbol(
                    "chevron.left", CGRect(x: 19, y: y, width: 29, height: 28), 13, hot == .expand ? Ink.text : Ink.dim)
            } else {
                equalizer(29, header / 2, state.active > 0)
            }
            label(
                state.stage == .glance ? "Pulse" : tr("Board", "任务看板"), CGRect(x: 52, y: 0, width: 68, height: header),
                15, Ink.text, .semibold)
            mark(CGRect(x: 15, y: 0, width: 102, height: header), .expand, 0, hilite: false)
        }
        if state.stage != .settings {
            glyph(state.pinned ? "pin.fill" : "pin", .pin, contentWidth - 112, y, state.pinned ? Ink.live : Ink.dim)
            glyph("gearshape", .settings, contentWidth - 80, y)
        }
        glyph("chevron.up", .shrink, contentWidth - 48, y)
    }

    func bottom(_ rightText: String, _ action: Action, _ symbolName: String) {
        let h = contentHeight
        let w = bounds.width
        rule(h - 46, 26)
        let limit = state.stage == .board ? w / 2 - 108 : w - 182
        let region = CGRect(x: 23, y: h - 39, width: limit, height: 29)
        mark(region, .refresh, 8, hilite: false)
        let live = state.fresh && state.warning.isEmpty && !state.linkFailed
        box(CGRect(x: 31, y: h - 28, width: 6, height: 6), 3, live ? Ink.live : Ink.ask)
        label(
            state.statusMessage, CGRect(x: 45, y: h - 39, width: limit - 24, height: 29), 11.5,
            hot == .refresh ? Ink.text : Ink.dim)
        let target = CGRect(x: w - 156, y: h - 40, width: 133, height: 30)
        let disabled = prefs.demo && action != .expand && action != .back
        if !disabled { mark(target, action) }
        let color = disabled ? Ink.dim.withAlphaComponent(0.7) : Ink.live
        label(
            rightText, CGRect(x: target.minX, y: target.minY, width: target.width - 26, height: 30), 12.5, color,
            .medium, .right)
        symbol(disabled ? "lock" : symbolName, CGRect(x: w - 46, y: h - 40, width: 20, height: 30), 11, color)
    }
    func empty(_ y: CGFloat, _ height: CGFloat) {
        let text =
            state.loading || !state.warning.isEmpty || (!state.readSupported && state.category == "unread")
            ? state.statusMessage : tr("No matching tasks", "当前没有匹配的任务")
        label(text, CGRect(x: 30, y: y, width: bounds.width - 60, height: height), 13, Ink.dim, .regular, .center)
    }
    func filters(_ keys: [String]) {
        let w = bounds.width
        let gap: CGFloat = 5
        let room = w - 50 - CGFloat(keys.count - 1) * gap
        let point: CGFloat = w < 650 && keys.count > 4 ? 11 : 12
        let names = keys.map { key in
            if key == "unread" && !state.readSupported && !state.loading { return tr("Unread N/A", "未读不可用") }
            return state.name(key) + "  " + state.count(key)
        }
        let widths = names.map {
            ceil(($0 as NSString).size(withAttributes: [.font: font(point, .medium, mono: true)]).width)
        }
        let sum = widths.reduce(0, +)
        var x: CGFloat = 25
        for (i, key) in keys.enumerated() {
            let width = sum <= room ? widths[i] + (room - sum) / CGFloat(keys.count) : widths[i] * room / sum
            let r = CGRect(x: x, y: header, width: width, height: 29)
            let color = key == "all" ? Ink.live : Ink.tone(key)
            let selected = state.category == key
            let disabled = key == "unread" && !state.readSupported
            if selected {
                box(r, 9, color.withAlphaComponent(0.17))
            } else if state.stage == .glance {
                box(r, 9, color.withAlphaComponent(0.075))
            }
            if !disabled { mark(r, .select(key), 9, hilite: !selected) }
            let emphasized = selected || key == "unread" || key == "timer" || state.stage == .glance
            label(names[i], r, point, disabled ? Ink.dim : (emphasized ? color : Ink.dim), .medium, .center, mono: true)
            x += width + gap
        }
    }
    func taskTitle(_ task: PulseTask, _ rect: CGRect, size: CGFloat = 14) {
        var frame = rect
        if let source = state.source(task) {
            let width = ceil((source as NSString).size(withAttributes: [.font: font(10.5, .semibold)]).width) + 14
            let badge = CGRect(x: rect.minX, y: floor(rect.midY - 9), width: width, height: 18)
            let color = task.isTimer ? Ink.tone("timer") : Ink.live
            box(badge, 6, color.withAlphaComponent(0.15))
            label(source, badge, 10.5, color, .semibold, .center)
            frame.origin.x += width + 8
            frame.size.width -= width + 8
        }
        label(state.title(task), frame, size, Ink.text, .semibold)
    }
    func glance() {
        let w = bounds.width
        filters(["run", "ask", "unread", "timer", "all"])
        let list = state.filtered
        if list.isEmpty { empty(header + 38, 56) }
        for (i, t) in list.prefix(state.previewLimit).enumerated() {
            let y = header + 38 + CGFloat(i) * 56
            mark(CGRect(x: 20, y: y, width: w - 40, height: 54), .task(t.id), 11)
            let hue = Ink.tone(t.status)
            if t.unread == true { box(CGRect(x: 31, y: y + 14, width: 7, height: 7), 3.5, Ink.unread) }
            taskTitle(t, CGRect(x: 48, y: y + 6, width: w - 163, height: 20))
            label(state.subtitle(t), CGRect(x: 48, y: y + 28, width: w - 82, height: 18), 12, Ink.dim)
            let info = t.status == "run" && !t.isTimer ? (t.percent.map { "\($0)%" } ?? t.duration) : state.status(t)
            label(info, CGRect(x: w - 113, y: y + 6, width: 81, height: 20), 12, hue, .medium, .right, mono: true)
            if let value = t.percent, t.status == "run", !(t.isTimer && prefs.privacy) {
                bar(CGRect(x: 48, y: y + 50, width: w - 84, height: 3), value, hue)
            }
        }
        bottom(tr("Full board", "展开看板"), .expand, "arrow.up.left.and.arrow.down.right")
    }
    func bar(_ rect: CGRect, _ value: Int, _ c: NSColor) {
        box(rect, rect.height / 2, Ink.line)
        let width = rect.width * CGFloat(min(100, max(0, value))) / 100
        if width > 0 { box(CGRect(x: rect.minX, y: rect.minY, width: width, height: rect.height), rect.height / 2, c) }
    }
    func histogram(_ t: PulseTask, _ r: CGRect) {
        let minute = Int(Date().timeIntervalSince1970) / 60
        let values = (0..<30).map { t.minutes[String(minute - 29 + $0)] ?? 0 }
        let peak = CGFloat(max(1, values.max() ?? 0))
        for (index, v) in values.enumerated() {
            let h = v > 0 ? max(3, (r.height * CGFloat(v) / peak).rounded()) : 2
            box(
                CGRect(x: r.minX + CGFloat(index) * 4, y: r.maxY - h, width: 2.55, height: h), 1,
                v > 0 ? Ink.live : Ink.line)
        }
    }
    func board() {
        let w = bounds.width
        filters(BoardState.filters)
        let list = state.filtered
        if list.isEmpty { empty(header + 44, contentHeight - header - 99) }
        for (i, t) in list.dropFirst(state.offset).prefix(state.boardLimit).enumerated() {
            let y = header + 40 + CGFloat(i) * 59
            mark(CGRect(x: 20, y: y, width: w - 40, height: 57), .task(t.id), 11)
            let hue = Ink.tone(t.status)
            if t.unread == true { box(CGRect(x: 31, y: y + 24, width: 7, height: 7), 3.5, Ink.unread) }
            label(state.status(t), CGRect(x: 47, y: y, width: 80, height: 56), 12, hue, .medium)
            taskTitle(t, CGRect(x: 134, y: y + 6, width: w - 322, height: 21))
            let pending = t.isTimer && t.status == "timer" && !prefs.privacy && t.frequency != "hidden"
            let secondary = pending ? state.schedule(t, showLast: true) : state.subtitle(t)
            label(secondary, CGRect(x: 134, y: y + 29, width: w - 322, height: 19), 12, Ink.dim)
            if t.isTimer && (prefs.privacy || t.frequency == "hidden") { continue }
            if pending {
                label(state.nextTime(t), CGRect(x: w - 185, y: y + 17, width: 151, height: 20), 12, hue, .medium, .right, mono: true)
                continue
            }
            let line = CGRect(x: w - 162, y: y + 33, width: 120, height: 13)
            if t.status == "run" && t.percent == nil && !prefs.privacy {
                histogram(t, line)
            } else if let pct = t.percent, t.status == "run" {
                bar(CGRect(x: line.minX, y: y + 36, width: 120, height: 4), pct, hue)
            }
            let information = t.status == "run" ? t.progress : t.duration
            label(
                information, CGRect(x: w - 170, y: t.status == "run" ? y + 7 : y + 17, width: 128, height: 20), 12,
                t.status == "run" ? hue : Ink.dim, .medium, .right, mono: true)
        }
        if list.count > state.boardLimit {
            let h = contentHeight - header - 103
            let trackY = header + 44
            let length = max(16, h * CGFloat(state.boardLimit) / CGFloat(list.count))
            let pos = (h - length) * CGFloat(state.offset) / CGFloat(list.count - state.boardLimit)
            box(CGRect(x: w - 23, y: trackY, width: 3, height: h), 1.5, Ink.pad)
            box(CGRect(x: w - 23, y: trackY + pos, width: 3, height: length), 1.5, Ink.dim)
        }
        bottom(tr("Web board", "网页版"), .web, "arrow.up.right")
        let cy = contentHeight - 39
        if !list.isEmpty {
            let mid = w / 2
            label(
                "\(state.offset+1)–\(min(state.offset+state.boardLimit,list.count)) / \(list.count)",
                CGRect(x: mid - 47, y: cy, width: 94, height: 28), 12, Ink.dim, .medium, .center, mono: true)
            if state.offset > 0 { glyph("chevron.left", .page(-1), mid - 79, cy) }
            if state.offset + state.boardLimit < list.count { glyph("chevron.right", .page(1), mid + 50, cy) }
        }
    }

    func segments(_ frame: CGRect, _ titles: [String], _ actions: [Action], _ index: Int, enabled: Bool = true) {
        box(frame, 10, Ink.pad)
        let width = (frame.width - 6) / CGFloat(titles.count)
        for i in titles.indices {
            let r = CGRect(
                x: frame.minX + 3 + CGFloat(i) * width, y: frame.minY + 3, width: width, height: frame.height - 6)
            if i == index { box(r, 8, enabled ? Ink.active : Ink.line) }
            if enabled { mark(r, actions[i], 8, hilite: i != index) }
            label(
                titles[i], r, 12, enabled ? (i == index ? Ink.live : Ink.dim) : Ink.dim.withAlphaComponent(0.58),
                .medium, .center)
        }
    }
    func toggle(
        _ title: String, _ action: Action, _ enabled: Bool, y: CGFloat, note: String = "", disabled: Bool = false
    ) {
        let w = bounds.width
        let row = CGRect(x: 22, y: y, width: w - 44, height: 36)
        if !disabled { mark(row, action) }
        let color = disabled ? Ink.dim : Ink.text
        label(title, CGRect(x: 31, y: y, width: w - 107, height: 36), 13.5, color, .medium)
        if !note.isEmpty {
            label(
                note, CGRect(x: 155, y: y, width: w - 236, height: 36), 11.5, disabled ? Ink.dim : Ink.ask, .regular,
                .right)
        }
        let r = CGRect(x: w - 68, y: y + 8, width: 36, height: 20)
        box(r, 10, enabled ? Ink.live : rgb(0x515456))
        box(CGRect(x: r.minX + (enabled ? 18 : 2), y: r.minY + 2, width: 16, height: 16), 8, enabled ? .black : color)
    }

    func settings() {
        let w = bounds.width
        let h = contentHeight
        let on = prefs.hoverEnabled
        toggle(state.hoverLabel, .hoverToggle, on, y: header)
        let titles = [
            tr("Show", "展开到"), tr("Hover delay", "悬停时间"), tr("Open details in", "详情打开方式"),
            tr("Display", "显示位置"), tr("Language", "语言"),
        ]
        for (i, title) in titles.enumerated() {
            let y = header + 41 + CGFloat(i) * 41
            label(
                title, CGRect(x: 31, y: y, width: 108, height: 34), 13,
                i >= 2 || on ? Ink.dim : Ink.dim.withAlphaComponent(0.58))
            let r = CGRect(x: 144, y: y, width: w - 174, height: 34)
            switch i {
            case 0:
                segments(
                    r, [tr("Quick view", "任务速览"), tr("Full board", "完整看板")], [.hoverLevel(false), .hoverLevel(true)],
                    prefs.hoverFull ? 1 : 0, enabled: on)
            case 1:
                segments(
                    r, ["0.15", "0.32", "0.65"].map { $0 + tr(" s", " 秒") }, [.delay(0), .delay(1), .delay(2)],
                    prefs.delay, enabled: on)
            case 2:
                segments(
                    r, ["Codex", tr("Web", "网页版")], [.destination(.codex), .destination(.web)],
                    prefs.destination.rawValue)
            case 3: segments(r, state.displayNames, Placement.allCases.map(Action.display), prefs.placement.rawValue)
            default: segments(r, state.languageNames, Language.allCases.map(Action.language), prefs.language.rawValue)
            }
        }
        rule(header + 251, 31)
        toggle(state.privacyLabel, .privacy, prefs.privacy, y: header + 259)
        toggle(
            state.loginLabel, .login, prefs.loginEnabled, y: header + 298, note: state.loginNote, disabled: !prefs.loginAvailable)
        let position = anchor.hasCutout ? tr("Around the notch", "摄像头两侧") :
            (anchor.topInset > 0 ? tr("Below menu bar", "菜单栏下方") : tr("Top center", "屏幕顶部中央"))
        let whereText = state.linkFailed ? state.statusMessage : anchor.name + "  ·  " + position
        symbol(
            anchor.builtin ? "laptopcomputer" : "display", CGRect(x: 28, y: h - 95, width: 20, height: 33), 12, Ink.dim)
        label(whereText, CGRect(x: 55, y: h - 95, width: w - 87, height: 33), 12, Ink.dim)
        rule(h - 51, 30)
        let quit = CGRect(x: 23, y: h - 42, width: 108, height: 30)
        mark(quit, .quit)
        symbol("power", CGRect(x: 29, y: quit.minY, width: 17, height: 30), 12)
        label(tr("Quit Pulse", "退出 Pulse"), CGRect(x: 51, y: quit.minY, width: 79, height: 30), 12, Ink.dim)
        let web = CGRect(x: w - 156, y: h - 42, width: 134, height: 30)
        if !prefs.demo { mark(web, .web) }
        let hue = prefs.demo ? Ink.dim : Ink.live
        label(
            tr("Web board", "打开网页版"), CGRect(x: web.minX, y: web.minY, width: 105, height: 30), 12.5, hue, .medium,
            .right)
        symbol(prefs.demo ? "lock" : "arrow.up.right", CGRect(x: w - 46, y: web.minY, width: 20, height: 30), 11, hue)
    }
    func detail() {
        let w = bounds.width
        guard let t = state.item else {
            label(
                tr("This task has left the list", "该任务已移出列表"), CGRect(x: 30, y: header, width: w - 60, height: 227), 14,
                Ink.dim, .regular, .center)
            bottom(tr("Back", "返回"), .back, "chevron.left")
            return
        }
        let color = Ink.tone(t.status)
        let titleX: CGFloat = t.unread == true ? 48 : 31
        if t.unread == true { box(CGRect(x: 31, y: header + 9, width: 8, height: 8), 4, Ink.unread) }
        taskTitle(t, CGRect(x: titleX, y: header, width: w - titleX - 121, height: 26), size: 17)
        label(state.status(t), CGRect(x: w - 116, y: header, width: 84, height: 26), 13, color, .medium, .right)
        let strip = CGRect(x: w - 152, y: header + 44, width: 120, height: 16)
        var info = (t.status == "run" ? tr("Elapsed ", "已运行 ") : tr("Updated ", "更新于 ")) + t.duration
        if t.isTimer {
            info = state.schedule(t)
            if t.status == "run", !prefs.privacy, t.frequency != "hidden" {
                info = t.duration + "  ·  " + info
                histogram(t, strip)
            }
        } else if let pct = t.stepPercent {
            info += "   ·   " + t.progress
            bar(CGRect(x: strip.minX, y: strip.minY + 6, width: strip.width, height: 4), pct, color)
        } else if t.status == "run" && !prefs.privacy {
            info += tr("   ·   Last 30 min", "   ·   近 30 分钟活动")
            histogram(t, strip)
        }
        label(info, CGRect(x: 31, y: header + 39, width: w - 190, height: 26), 12, color, .medium, .left, mono: true)
        rule(header + 79, 31)
        label(
            tr("Recent activity", "最近动态"), CGRect(x: 31, y: header + 88, width: w - 62, height: 24), 12, Ink.text,
            .semibold)
        if t.unread == true {
            label(
                tr("Local receipt · Unread", "本机回执 · 未读"), CGRect(x: w - 185, y: header + 88, width: 154, height: 24), 12,
                Ink.unread, .medium, .right)
        }
        if !prefs.privacy, t.isTimer {
            label(state.schedule(t, showLast: true), CGRect(x: 31, y: header + 119, width: w - 62, height: 24), 13, Ink.dim)
        }
        if prefs.privacy || t.frequency == "hidden" || (t.events.isEmpty && !t.isTimer) {
            label(
                state.subtitle(t), CGRect(x: 31, y: header + 131, width: w - 62, height: 90), 13, Ink.dim, .regular,
                .center)
        } else {
            let events = t.events.prefix(t.isTimer ? 3 : 4)
            for (i, e) in events.enumerated() {
                let y = header + (t.isTimer ? 153 : 121) + CGFloat(i) * 32
                label(
                    timeText(e.ts), CGRect(x: 31, y: y, width: 49, height: 24), 12, Ink.dim, .medium, .left, mono: true)
                box(CGRect(x: 92, y: y + 9, width: 6, height: 6), 3, i == 0 ? color : rgb(0x50585B))
                if i + 1 < events.count { box(CGRect(x: 94.5, y: y + 18, width: 1, height: 20), 0, Ink.line) }
                label(state.event(e.text), CGRect(x: 114, y: y, width: w - 145, height: 24), 13, Ink.text)
            }
        }
        bottom(state.openTitle, .link(t.id), "arrow.up.right")
    }
}
