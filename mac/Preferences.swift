import AppKit
import ServiceManagement

let localBoard = URL(string: "http://127.0.0.1:49481/")!

enum Language: Int, CaseIterable {
    case system, zh, en
    var chinese: Bool {
        switch self {
        case .system:
            let supported = Bundle.preferredLocalizations(
                from: ["en", "zh-Hans"], forPreferences: Locale.preferredLanguages)
            return supported.first?.hasPrefix("zh") == true
        case .zh: return true
        case .en: return false
        }
    }
}

enum DetailDestination: Int { case codex, web }
enum Placement: Int, CaseIterable { case notch, primary, external, all }

// Share preferences across screens. Demo mode is entirely in memory.
final class Preferences {
    private let defaults: UserDefaults?
    var demo: Bool { defaults == nil }
    var language: Language { didSet { defaults?.set(language.rawValue, forKey: "language") } }
    var privacy: Bool { didSet { defaults?.set(privacy, forKey: "privacy") } }
    var destination: DetailDestination { didSet { defaults?.set(destination.rawValue, forKey: "destination") } }
    var hoverEnabled: Bool { didSet { defaults?.set(hoverEnabled, forKey: "hoverOpens") } }
    var hoverFull: Bool { didSet { defaults?.set(hoverFull, forKey: "hoverFull") } }
    var placement: Placement { didSet { defaults?.set(placement.rawValue, forKey: "placement") } }
    var delay: Int { didSet { defaults?.set(delay, forKey: "delayChoice") } }
    var hoverSeconds: Double { [0.15, 0.32, 0.65][delay] }
    private(set) var loginEnabled = false
    private(set) var loginNeedsApproval = false
    private(set) var loginError = false

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        language = Language(rawValue: defaults?.integer(forKey: "language") ?? 0) ?? .system
        privacy = defaults?.bool(forKey: "privacy") ?? false
        destination = DetailDestination(rawValue: defaults?.integer(forKey: "destination") ?? 0) ?? .codex
        hoverEnabled = defaults?.object(forKey: "hoverOpens") as? Bool ?? true
        hoverFull = defaults?.bool(forKey: "hoverFull") ?? false
        placement = Placement(rawValue: defaults?.integer(forKey: "placement") ?? 0) ?? .notch
        delay = min(2, max(0, defaults?.object(forKey: "delayChoice") as? Int ?? 1))
    }

    var loginAvailable: Bool {
        if #available(macOS 13.0, *) { return !demo }
        return false
    }

    func checkLogin() {
        guard !demo, #available(macOS 13.0, *) else { return }
        let status = SMAppService.mainApp.status
        loginEnabled = status == .enabled
        loginNeedsApproval = status == .requiresApproval
    }

    // Registration is never attempted at launch, only by pressing the switch.
    func toggleLogin() {
        guard !demo, #available(macOS 13.0, *) else { return }
        checkLogin()
        loginError = false
        do {
            if loginEnabled || loginNeedsApproval {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            loginError = true
        }
        checkLogin()
    }

    func webURL(task: String? = nil) -> URL? {
        guard !demo, var url = URLComponents(url: localBoard, resolvingAgainstBaseURL: false) else { return nil }
        var items: [URLQueryItem] = []
        if let task {
            guard UUID(uuidString: task) != nil else { return nil }
            items.append(URLQueryItem(name: "task", value: task))
        }
        items.append(URLQueryItem(name: "lang", value: language.chinese ? "zh" : "en"))
        if privacy { items.append(URLQueryItem(name: "privacy", value: "1")) }
        url.queryItems = items
        return url.url
    }

    func detailURL(for task: PulseTask) -> URL? {
        guard !demo else { return nil }
        guard let id = task.detailID(for: destination) else { return webURL(task: task.id) }
        return destination == .codex ? URL(string: "codex://threads/\(id)") : webURL(task: id)
    }
}
