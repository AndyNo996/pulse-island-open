import AppKit

// All measurements are in logical points, using the selected screen's own origin.
struct Anchor: Equatable {
    var id: CGDirectDisplayID
    var builtin: Bool
    var screen: CGRect
    var center: CGFloat
    var cutout: CGFloat
    var safe: CGFloat
    var bar: CGFloat
    var name: String
    var topInset: CGFloat = 0
    var hasCutout: Bool { safe > 0 }
    var compactHeight: CGFloat { hasCutout ? max(30, safe + 4) : max(26, min(32, bar)) }
    var header: CGFloat { max(45, safe + 9) }
    init(
        screen: CGRect, safe: CGFloat, left: CGRect?, right: CGRect?, bar: CGFloat, name: String,
        id: CGDirectDisplayID = 0, builtin: Bool = false, preview: Bool = false
    ) {
        self.id = id
        self.builtin = builtin
        self.screen = screen
        self.safe = preview ? 0 : safe
        self.bar = bar
        self.name = name
        center = screen.midX
        cutout = 0
        if preview {
            topInset = max(32, safe, bar) + 10
        } else if builtin && !hasCutout {
            // Keep the full menu bar clickable on a small built-in display.
            // Reserve space even when auto-hide or full screen reports no bar.
            topInset = max(28, bar) + 4
        } else if hasCutout {
            if let l = left, let r = right, l.width + r.width < screen.width, l.width + r.width > screen.width / 2 {
                // Use widths only, also valid for an offset screen in a scaled desktop.
                cutout = screen.width - l.width - r.width
                center = screen.minX + l.width + cutout / 2
            } else {
                cutout = 224
            }
        }
    }
    static func available(preview: Bool = CommandLine.arguments.contains("--preview")) -> [Anchor] {
        // The first logical screen owns the menu bar. Ignore mirrored duplicates.
        var list: [Anchor] = []
        for screen in NSScreen.screens {
            guard let n = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                screen.frame.width > 0, !list.contains(where: { $0.screen == screen.frame })
            else { continue }
            let id = n.uint32Value
            // Older versions of AppKit expose neither a safe area nor the
            // two menu bar rectangles. Use the same path as an uncut display.
            var safe: CGFloat = 0
            var left, right: CGRect?
            if #available(macOS 12.0, *) {
                safe = screen.safeAreaInsets.top
                left = screen.auxiliaryTopLeftArea
                right = screen.auxiliaryTopRightArea
            }
            let a = Anchor(
                screen: screen.frame, safe: safe, left: left, right: right,
                bar: screen.frame.maxY - screen.visibleFrame.maxY,
                name: screen.localizedName, id: id, builtin: CGDisplayIsBuiltin(id) != 0, preview: preview)
            list.append(a)
        }
        return list
    }
    static func targets(_ screens: [Anchor], _ mode: Placement) -> [Anchor] {
        guard let primary = screens.first else { return [] }
        switch mode {
        case .notch:
            // Preserve the stored preference from notched Macs. The same
            // setting now also follows the built-in display on older models.
            return [screens.first(where: { $0.builtin }) ?? primary]
        case .primary: return [primary]
        case .external: return [screens.first(where: { !$0.builtin }) ?? primary]
        case .all: return screens
        }
    }
    func rect(_ size: CGSize) -> CGRect {
        CGRect(
            x: (center - size.width / 2).rounded(), y: screen.maxY - topInset - size.height, width: size.width,
            height: size.height)
    }
}
enum Stage { case mini, glance, board, detail, settings }

enum Action: Equatable {
    case expand, shrink, pin, settings, back, web, refresh, quit
    case task(String)
    case link(String)
    case select(String)
    case page(Int)
    case hoverToggle
    case hoverLevel(Bool)
    case delay(Int)
    case display(Placement)
    case destination(DetailDestination)
    case privacy
    case language(Language)
    case login
}

final class BoardState {
    let prefs: Preferences
    init(_ prefs: Preferences = Preferences()) { self.prefs = prefs }

    var stage: Stage = .mini
    var pinned = false
    var openedByHover = false
    var returnStage: Stage = .glance
    var fromSettings: Stage = .glance
    var selected = ""
    var category = "all"
    var offset = 0
    let previewLimit = 3
    var boardLimit = 6
    var loading = true
    var readSupported = false
    var warning = ""
    var linkFailed = false
    var syncTime = 0
    private(set) var tasks: [PulseTask] = []
    private var unreadTasks: [PulseTask] = []
    static let order = ["run", "ask", "wait", "open", "done", "timer"]
    static let filters = ["all", "run", "ask", "unread", "timer", "wait", "open", "done"]
    private static func byNextRun(_ a: PulseTask, _ b: PulseTask) -> Bool {
        let x = a.nextRun ?? Int.max, y = b.nextRun ?? Int.max
        if x != y { return x < y }
        return a.updated == b.updated ? a.id < b.id : a.updated > b.updated
    }
    private(set) var counts: [String: Int] = [:]
    var active: Int { counts["run", default: 0] }
    var needs: Int { counts["ask", default: 0] }
    var unread: Int { counts["unread", default: 0] }
    var fresh: Bool { !loading && (warning.isEmpty || warning == "partial") }
    var item: PulseTask? { tasks.first { $0.id == selected } }
    var filtered: [PulseTask] {
        switch category {
        case "all": return tasks
        case "unread": return unreadTasks
        case "timer": return tasks.filter(\.isTimer).sorted(by: Self.byNextRun)
        default: return tasks.filter { $0.status == category }
        }
    }

    func ingest(_ snapshot: PulseSnapshot) {
        warning = snapshot.warning
        loading = false
        if !fresh && snapshot.tasks.isEmpty {
            if prefs.privacy {
                tasks = tasks.map(\.redacted)
                unreadTasks = unreadTasks.map(\.redacted)
            }
            return
        }  // Keep the last usable snapshot during outages.
        readSupported = snapshot.readSupported
        syncTime = snapshot.now
        let date = Date(timeIntervalSince1970: TimeInterval(snapshot.now))
        let midnight = Int(Calendar.current.startOfDay(for: date).timeIntervalSince1970)
        tasks = snapshot.tasks.filter {
            $0.isTimer || $0.updated >= midnight || $0.status == "run" || $0.status == "ask" || $0.unread == true
        }.sorted { a, b in
            let x = Self.order.firstIndex(of: a.status) ?? 9
            let y = Self.order.firstIndex(of: b.status) ?? 9
            if x != y { return x < y }
            if a.status == "timer" { return Self.byNextRun(a, b) }
            if x == 0 && a.started != b.started { return (a.started ?? 0) > (b.started ?? 0) }
            if a.updated == b.updated { return a.id < b.id }
            return a.updated > b.updated
        }
        counts = Dictionary(grouping: tasks, by: { $0.status }).mapValues(\.count)
        counts["all"] = tasks.count
        // Scheduled is a source filter. A running timer is also in Running.
        counts["timer"] = tasks.filter(\.isTimer).count
        unreadTasks = tasks.filter { $0.unread == true }.sorted { a, b in
            let left = a.status == "done"
            let right = b.status == "done"
            if left != right { return left }
            return a.updated == b.updated ? a.id < b.id : a.updated > b.updated
        }
        counts["unread"] = unreadTasks.count
        clamp()
    }

    func clamp() { offset = min(max(0, offset), max(0, filtered.count - boardLimit)) }

    var wing: CGFloat {
        let digits = max(1, String(needs).count) + max(1, String(unread).count)
        return max(81, CGFloat(digits * 9 + 62), CGFloat(String(active).count * 9 + 49))
    }

    func size(_ anchor: Anchor) -> CGSize {
        let head = anchor.header
        let maxWidth = anchor.screen.width - 16
        let maxHeight = anchor.screen.height - anchor.topInset - 12
        boardLimit = max(2, min(6, Int((maxHeight - head - 104) / 59)))
        let short = max(456, anchor.cutout + 252)
        let value: (CGFloat, CGFloat)
        switch stage {
        case .mini: value = (anchor.cutout + wing * 2, anchor.compactHeight)
        case .glance: value = (short, head + 38 + 56 * CGFloat(max(1, min(previewLimit, filtered.count))) + 50)
        case .board: value = (max(716, short), head + 44 + 59 * CGFloat(max(2, min(boardLimit, filtered.count))) + 54)
        case .settings: value = (max(540, short), head + 430)
        case .detail: value = (max(538, short), head + 308)
        }
        return CGSize(width: min(maxWidth, value.0), height: min(maxHeight, value.1))
    }

    func open(_ level: Stage, hover: Bool = false) {
        if stage == .mini {
            category = "all"
            offset = 0
            openedByHover = hover
        }
        if !hover { openedByHover = false }
        stage = level
        linkFailed = false
        if stage == .mini {
            pinned = false
            openedByHover = false
            selected = ""
        }
        clamp()
    }
}

extension PulseTask {
    var duration: String {
        if status == "run", let started {
            let s = max(0, Int(Date().timeIntervalSince1970) - started)
            return s < 3600
                ? String(format: "%02d:%02d", s / 60, s % 60)
                : String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
        }
        return timeText(updated, dateIfOlder: true)
    }
    var progress: String {
        guard let percent = stepPercent else { return duration }
        let prefix = total > 0 ? "\(current)/\(total)  ·  " : ""
        return prefix + "\(percent)%"
    }
}

func timeText(_ ts: Int, dateIfOlder: Bool = false) -> String {
    let date = Date(timeIntervalSince1970: TimeInterval(ts))
    let c = Calendar.current.dateComponents([.month, .day, .hour, .minute], from: date)
    let prefix =
        dateIfOlder && !Calendar.current.isDateInToday(date)
        ? String(format: "%02d/%02d ", c.month ?? 1, c.day ?? 1) : ""
    return prefix + String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
}
