import Foundation

struct PulseEvent: Decodable {
    let ts: Int
    let kind, text: String
}

struct PulseTask: Decodable, Identifiable {
    let id, title, project, status, summary, next: String
    let updated: Int
    let started, percent: Int?
    let current, total: Int
    let unit: String
    let minutes: [String: Int]
    let events: [PulseEvent]
    let unread: Bool?
    // Older feeds have no source metadata. Only scheduled rows have a board
    // identifier that differs from their Codex conversation.
    var kind, threadId: String?
    var nextRun, lastRun: Int?
    var frequency, state: String?

    var isTimer: Bool { kind == "timer" }
    var isManual: Bool { kind == "manual" }
    var ended: Bool { isManual && status == "done" }
    var stepPercent: Int? { ended && total == 0 ? nil : percent }

    func detailID(for destination: DetailDestination) -> String? {
        let value = destination == .web ? id : threadId ?? (isTimer ? "" : id)
        return UUID(uuidString: value) == nil ? nil : value
    }

    var redacted: PulseTask {
        PulseTask(
            id: id, title: "", project: "", status: status, summary: "", next: "", updated: updated,
            started: started, percent: percent, current: current, total: total, unit: "",
            minutes: [:], events: [], unread: unread, kind: kind, threadId: threadId)
    }
}

struct PulseSnapshot: Decodable {
    let now: Int
    let readSupported: Bool
    let tasks: [PulseTask]
    let warning: String

    var redacted: PulseSnapshot {
        PulseSnapshot(now: now, readSupported: readSupported, tasks: tasks.map(\.redacted), warning: warning)
    }
}

// Never forward the local token to a redirected destination.
private final class LoopbackOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

final class PulseFeed {
    var onUpdate: ((PulseSnapshot) -> Void)?
    var privacy = false {
        didSet {
            guard oldValue != privacy, timer != nil else { return }
            cancelPoll()
            refresh()
        }
    }
    var tasksURL: URL {
        let endpoint = localBoard.appendingPathComponent("api/tasks")
        return privacy ? URL(string: "?privacy=1", relativeTo: endpoint)!.absoluteURL : endpoint
    }
    private let base = localBoard
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.connectionProxyDictionary = [:]
        c.httpShouldSetCookies = false
        c.urlCache = nil
        c.urlCredentialStorage = nil
        c.timeoutIntervalForRequest = 5
        c.timeoutIntervalForResource = 7
        return URLSession(configuration: c, delegate: LoopbackOnly(), delegateQueue: nil)
    }()
    private var timer: Timer?
    private var poll: URLSessionDataTask?
    private var child: Process?
    private var nextLaunch = Date.distantPast
    private var token: String?

    // Public lifecycle methods and callbacks run on the AppKit main thread.
    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.refresh() }
        t.fireDate = Date().addingTimeInterval(5)
        t.tolerance = 0.35
        timer = t
        RunLoop.main.add(t, forMode: .common)
        refresh()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        cancelPoll()
        token = nil
        if let owned = child, owned.isRunning { owned.terminate() }
        child = nil
        nextLaunch = .distantPast
    }

    // A completion-based URLSession works on Catalina without the Swift
    // concurrency runtime. Ignore any older request when privacy changes.
    private var generation: UInt64 = 0
    private func cancelPoll() {
        generation &+= 1
        poll?.cancel()
        poll = nil
    }

    func refresh() {
        guard timer != nil, poll == nil else { return }
        generation &+= 1
        request(canRenew: true, canLaunch: true)
    }

    private enum Response {
        case token(String)
        case renew
        case tasks(PulseSnapshot)
    }

    private static func parse(_ data: Data?, _ response: URLResponse?, gettingToken: Bool) throws -> Response {
        let code = (response as? HTTPURLResponse)?.statusCode
        if code == 403 && !gettingToken { return .renew }
        guard code == 200, let data else { throw URLError(.badServerResponse) }
        if !gettingToken {
            return .tasks(try JSONDecoder().decode(PulseSnapshot.self, from: data))
        }
        let html = String(decoding: data, as: UTF8.self)
        guard let prefix = html.range(of: #"<meta name="pulse" content=""#),
              let end = html[prefix.upperBound...].firstIndex(of: "\"")
        else { throw URLError(.badServerResponse) }
        let value = String(html[prefix.upperBound..<end])
        guard value.range(of: "^[a-zA-Z0-9_-]{32}$", options: .regularExpression) != nil else {
            throw URLError(.badServerResponse)
        }
        return .token(value)
    }

    private func request(canRenew: Bool, canLaunch: Bool) {
        let current = generation
        let gettingToken = token == nil
        var req = URLRequest(url: gettingToken ? base : tasksURL)
        if let token { req.setValue(token, forHTTPHeaderField: "X-Pulse") }
        let task = session.dataTask(with: req) { [weak self] data, response, error in
            let result = Result<Response, Error> {
                if let error { throw error }
                return try PulseFeed.parse(data, response, gettingToken: gettingToken)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == current, self.timer != nil else { return }
                self.poll = nil
                do {
                    switch try result.get() {
                    case let .tasks(data):
                        self.onUpdate?(data)
                    case let .token(value):
                        self.token = value
                        self.request(canRenew: canRenew, canLaunch: canLaunch)
                    case .renew:
                        guard canRenew else { throw URLError(.badServerResponse) }
                        self.token = nil
                        self.request(canRenew: false, canLaunch: canLaunch)
                    }
                } catch {
                    self.token = nil
                    if canLaunch && (error as? URLError)?.code == .cannotConnectToHost {
                        do { try self.launchIfNeeded() }
                        catch { self.disconnected(error); return }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [weak self] in
                            guard let self, self.generation == current, self.timer != nil else { return }
                            self.request(canRenew: true, canLaunch: false)
                        }
                    } else {
                        self.disconnected(error)
                    }
                }
            }
        }
        poll = task
        task.resume()
    }

    private func disconnected(_ error: Error) {
        let warning = (error as? URLError)?.code == .fileDoesNotExist ? "runtime" : "offline"
        onUpdate?(PulseSnapshot(now: 0, readSupported: false, tasks: [], warning: warning))
    }


    private func launchIfNeeded() throws {
        guard child?.isRunning != true, Date() >= nextLaunch else { return }
        nextLaunch = Date().addingTimeInterval(20)
        let fs = FileManager.default
        guard let script = Bundle.main.resourceURL?.appendingPathComponent("pulse/server.py"),
            fs.isReadableFile(atPath: script.path),
            let python = ["/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/usr/bin/python3"]
                .first(where: { fs.isExecutableFile(atPath: $0) })
        else {
            throw URLError(.fileDoesNotExist)
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: python)
        process.currentDirectoryURL = script.deletingLastPathComponent()
        process.arguments = ["-B", "-E", "-s", script.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        child = process
    }
}
