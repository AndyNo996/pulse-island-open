import AppKit

final class TopPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class IslandController {
    let state: BoardState
    let panel: TopPanel
    let view: IslandView
    var anchor: Anchor { view.anchor }
    var animate = true
    var onPreference: ((IslandController, Bool) -> Void)?
    var onRefresh: (() -> Void)?
    var openURL: (URL) -> Bool = { url in
        let workspace = NSWorkspace.shared
        guard url.scheme != "codex" || workspace.urlForApplication(toOpen: url) != nil else { return false }
        return workspace.open(url)
    }
    private var motion: Timer?
    private var destination: CGRect?
    private var entered: TimeInterval?
    private var left: TimeInterval?
    private var suspended = false
    private var lastTick = 0.0

    init(_ anchor: Anchor, state: BoardState = BoardState()) {
        self.state = state
        view = IslandView(state: state, anchor: anchor)
        panel = TopPanel(
            contentRect: anchor.rect(view.bounds.size), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.title = "Pulse Island Open"
        panel.isFloatingPanel = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = false
        panel.acceptsMouseMovedEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = view
        panel.animationBehavior = .none
        view.invoke = { [weak self] in self?.dispatch($0) }
        view.moveHandler = { [weak self] in self?.tick() }
        view.wheelHandler = { [weak self] delta in
            guard let self else { return }
            self.state.offset += delta
            self.state.clamp()
            self.view.needsDisplay = true
        }
        layout(immediate: true)
    }
    func show() { panel.orderFrontRegardless() }
    func retire() {
        motion?.invalidate()
        motion = nil
        panel.orderOut(nil)
        panel.close()
    }
    func relocate(_ a: Anchor) {
        view.anchor = a
        entered = nil
        left = nil
        layout(immediate: true)
        show()
    }
    func receive(_ snapshot: PulseSnapshot) {
        state.ingest(snapshot)
        layout()
    }
    func layout(immediate: Bool = false) {
        let end = anchor.rect(state.size(anchor))
        state.clamp()
        view.updateAccessibility()
        view.needsDisplay = true
        if !immediate && motion != nil && destination == end { return }
        motion?.invalidate()
        motion = nil
        destination = end
        let start = panel.frame
        guard start != end && animate && !immediate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            view.reveal = 1
            if start != end { panel.setFrame(end, display: true) }
            return
        }
        let begin = ProcessInfo.processInfo.systemUptime
        let duration: Double = state.stage == .mini ? 0.16 : 0.225
        view.reveal = 0
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            let pct = min(1, max(0, (ProcessInfo.processInfo.systemUptime - begin) / duration))
            let fraction = 1 - pow(1 - pct, 3.6)
            let size = CGSize(
                width: (start.width + (end.width - start.width) * fraction).rounded(),
                height: (start.height + (end.height - start.height) * fraction).rounded())
            self.view.reveal = min(1, max(0, (fraction - 0.30) / 0.70))
            self.panel.setFrame(pct >= 1 ? end : self.anchor.rect(size), display: true)
            self.view.needsDisplay = true
            if pct >= 1 {
                timer.invalidate()
                self.motion = nil
                self.view.reveal = 1
                self.view.needsDisplay = true
            }
        }
        motion = t
        RunLoop.main.add(t, forMode: .common)
    }
    func change(_ stage: Stage, hover: Bool = false) {
        entered = nil
        left = nil
        if stage == .mini { suspended = true }
        state.open(stage, hover: hover)
        view.zones.removeAll()
        view.hot = nil
        view.down = nil
        layout()
    }
    func contains(_ point: CGPoint) -> Bool {
        let rect = panel.frame
        return rect.minX <= point.x && point.x < rect.maxX && rect.minY <= point.y && point.y <= rect.maxY
    }
    func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let pos = NSEvent.mouseLocation
        let inside = contains(pos)
        if motion == nil {
            view.hoverPoint(inside ? view.convert(panel.convertPoint(fromScreen: pos), from: nil) : nil)
            pointer(inside, now: now)
        }
        if state.stage == .mini {
            if state.active > 0 && now - lastTick > 0.155 && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            {
                lastTick = now
                view.wave = now * 6
                view.needsDisplay = true
            }
        } else if now - lastTick >= 1 {
            lastTick = now
            view.needsDisplay = true
        }
    }
    func pointer(_ inside: Bool, now: TimeInterval) {
        if !inside {
            suspended = false
            entered = nil
        }
        if inside { left = nil }
        guard view.down == nil else { return }
        if state.stage == .mini {
            guard inside && !suspended && state.prefs.hoverEnabled else {
                entered = nil
                return
            }
            if entered == nil { entered = now }
            if now - (entered ?? now) >= state.prefs.hoverSeconds {
                change(state.prefs.hoverFull ? .board : .glance, hover: true)
            }
        } else if !inside && !state.pinned && state.openedByHover {
            if left == nil { left = now }
            if now - (left ?? now) >= 0.38 { change(.mini) }
        }
    }
    func outsideClick(_ p: CGPoint) {
        if state.stage != .mini && !state.pinned && !contains(p) { change(.mini) }
    }
    func dispatch(_ a: Action) {
        switch a {
        case .expand:
            if state.stage == .mini {
                change(.glance)
            } else if state.stage == .glance {
                change(.board)
            } else if state.stage == .board {
                change(.glance)
            } else {
                change(.mini)
            }
        case .shrink: change(.mini)
        case .settings:
            if state.stage != .settings {
                state.prefs.checkLogin()
                state.fromSettings = state.stage
                change(.settings)
            }
        case .back: change(state.stage == .settings ? state.fromSettings : state.returnStage)
        case .task(let id):
            state.selected = id
            state.returnStage = state.stage
            change(.detail)
        case .pin:
            state.pinned.toggle()
            if !state.pinned { state.openedByHover = state.prefs.hoverEnabled }
            view.needsDisplay = true
        case .web:
            guard let url = state.prefs.webURL() else { return }
            finishLink(openURL(url))
        case .link(let id):
            guard let task = state.tasks.first(where: { $0.id == id }),
                let url = state.prefs.detailURL(for: task) else { return }
            var opened = openURL(url)
            if !opened && url.scheme == "codex", let fallback = state.prefs.webURL(task: id) {
                opened = openURL(fallback)
            }
            finishLink(opened)
        case .refresh:
            state.linkFailed = false
            onRefresh?()
        case .select(let category):
            state.category = state.stage == .glance && state.category == category ? "all" : category
            state.offset = 0
            view.hot = nil
            view.zones.removeAll()
            layout()
        case .page(let dir):
            state.offset += state.boardLimit * dir
            state.clamp()
            view.needsDisplay = true
        case .hoverToggle:
            state.prefs.hoverEnabled.toggle()
            preference()
        case .hoverLevel(let full):
            state.prefs.hoverFull = full
            preference()
        case .delay(let delay):
            state.prefs.delay = delay
            preference()
        case .destination(let target):
            state.prefs.destination = target
            preference()
        case .display(let mode):
            state.prefs.placement = mode
            preference(true)
        case .language(let language):
            state.prefs.language = language
            preference()
        case .privacy:
            state.prefs.privacy.toggle()
            preference()
        case .login:
            state.prefs.toggleLogin()
            preference()
        case .quit: NSApp.terminate(nil)
        }
    }
    private func finishLink(_ success: Bool) {
        state.linkFailed = !success
        view.needsDisplay = true
        if success && !state.pinned { change(.mini) }
    }
    private func preference(_ reposition: Bool = false) {
        view.needsDisplay = true
        onPreference?(self, reposition)
    }
}
