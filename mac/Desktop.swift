import AppKit

final class Islands {
    let prefs: Preferences
    var windows: [IslandController] = []
    private var snapshot: PulseSnapshot?
    var onRefresh: (() -> Void)?
    var onPrivacyChange: ((Bool) -> Void)?
    init(_ prefs: Preferences) { self.prefs = prefs }

    func receive(_ data: PulseSnapshot) {
        let visible = prefs.privacy ? data.redacted : data
        snapshot = visible
        for window in windows { window.receive(visible) }
    }
    func arrange(_ screens: [Anchor], prefer: IslandController? = nil) {
        let mode = prefs.placement
        let anchors = Anchor.targets(screens, mode)
        guard !anchors.isEmpty else { return }  // May be transient while waking.
        var old = windows
        var arranged: [IslandController] = []
        for a in anchors {
            let window: IslandController
            // Keep panel state on its own screen. If the only display changes,
            // carry over the active panel (including a pinned task or Settings).
            let own = old.firstIndex(where: { $0.anchor.id == a.id })
            let keep = anchors.count == 1 ? old.firstIndex(where: { $0 === prefer }) : nil
            let spare = old.firstIndex(where: { w in !anchors.contains(where: { $0.id == w.anchor.id }) })
            if let index = keep ?? own ?? spare {
                window = old.remove(at: index)
                window.relocate(a)
            } else {
                window = IslandController(a, state: BoardState(prefs))
                window.onPreference = { [weak self] source, move in
                    guard let self else { return }
                    if self.prefs.demo {
                        self.receive(.demo(self.prefs))
                    } else if self.prefs.privacy, let snapshot = self.snapshot {
                        self.receive(snapshot)
                    }
                    self.onPrivacyChange?(self.prefs.privacy)
                    self.windows.forEach { $0.layout(immediate: true) }
                    if move { self.arrange(Anchor.available(), prefer: source) }
                }
                window.onRefresh = { [weak self] in self?.onRefresh?() }
                if let snapshot { window.receive(snapshot) }
                window.show()
            }
            arranged.append(window)
        }
        windows = arranged
        for unused in old { unused.retire() }
    }
    func close() {
        windows.forEach { $0.retire() }
        windows = []
    }
}

final class PulseDelegate: NSObject, NSApplicationDelegate {
    let islands: Islands
    let feed: PulseFeed?
    override init() {
        let demo = CommandLine.arguments.contains("--demo")
        islands = Islands(Preferences(defaults: demo ? nil : .standard))
        feed = demo ? nil : PulseFeed()
        super.init()
    }
    var timer: Timer?
    var recheck: DispatchWorkItem?
    var localClicks: Any?
    var globalClicks: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        islands.onRefresh = { [weak self] in self?.refresh() }
        islands.onPrivacyChange = { [weak self] enabled in self?.feed?.privacy = enabled }
        feed?.privacy = islands.prefs.privacy
        feed?.onUpdate = { [weak self] data in self?.islands.receive(data) }
        islands.arrange(Anchor.available())
        if let feed { feed.start() } else { refresh() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged(_:)), name: NSApplication.didChangeScreenParametersNotification,
            object: nil)
        for name in [
            NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
            NSWorkspace.activeSpaceDidChangeNotification,
        ] {
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(screensChanged(_:)), name: name, object: nil)
        }
        let t = Timer(timeInterval: 0.085, repeats: true) { [weak self] _ in
            self?.islands.windows.forEach { $0.tick() }
        }
        timer = t
        t.tolerance = 0.015
        RunLoop.main.add(t, forMode: .common)
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        localClicks = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
            self?.clickedOutside()
            return event
        }
        globalClicks = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in self?.clickedOutside() }
    }
    private func refresh() {
        if let feed { feed.refresh() } else { islands.receive(.demo(islands.prefs)) }
    }

    func clickedOutside() {
        let p = NSEvent.mouseLocation
        islands.windows.forEach { $0.outsideClick(p) }
    }
    @objc func screensChanged(_ n: Notification) {
        islands.arrange(Anchor.available())
        // AppKit may briefly publish the old arrangement when a lid opens.
        recheck?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.islands.arrange(Anchor.available())
            self?.refresh()
        }
        recheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85, execute: work)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        islands.arrange(Anchor.available())
        let point = NSEvent.mouseLocation
        let window = islands.windows.first(where: { $0.anchor.screen.contains(point) }) ?? islands.windows.first
        if window?.state.stage == .mini { window?.change(.glance) }
        return false
    }
    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        recheck?.cancel()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        if let localClicks { NSEvent.removeMonitor(localClicks) }
        if let globalClicks { NSEvent.removeMonitor(globalClicks) }
        feed?.stop()
        islands.close()
    }
}
