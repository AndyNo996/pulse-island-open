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
            poll?.cancel()
            poll = nil
            refresh()
        }
    }
    var tasksURL: URL {
        let endpoint = localBoard.appendingPathComponent("api/tasks")
        return privacy ? endpoint.appending(queryItems: [URLQueryItem(name: "privacy", value: "1")]) : endpoint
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
    private var poll: Task<Void, Never>?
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
        poll?.cancel()
        poll = nil
        token = nil
        if let owned = child, owned.isRunning { owned.terminate() }
        child = nil
        nextLaunch = .distantPast
    }

    func refresh() {
        guard poll == nil else { return }
        poll = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            defer { if !Task.isCancelled { self.poll = nil } }
            do {
                let snapshot: PulseSnapshot
                do {
                    snapshot = try await self.readSnapshot()
                } catch let error as URLError where error.code == .cannotConnectToHost {
                    try Task.checkCancellation()
                    self.token = nil
                    try self.launchIfNeeded()
                    try await Task.sleep(nanoseconds: 650_000_000)
                    snapshot = try await self.readSnapshot()
                }
                try Task.checkCancellation()
                self.onUpdate?(snapshot)
            } catch {
                guard !Task.isCancelled else { return }
                self.token = nil
                let warning = (error as? URLError)?.code == .fileDoesNotExist ? "runtime" : "offline"
                self.onUpdate?(PulseSnapshot(now: 0, readSupported: false, tasks: [], warning: warning))
            }
        }
    }

    @MainActor
    private func readSnapshot() async throws -> PulseSnapshot {
        for _ in 0..<2 {
            if token == nil {
                let (page, response) = try await session.data(from: base)
                try Task.checkCancellation()
                let html = String(decoding: page, as: UTF8.self)
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                    let prefix = html.range(of: #"<meta name="pulse" content=""#),
                    let end = html[prefix.upperBound...].firstIndex(of: "\"")
                else {
                    throw URLError(.badServerResponse)
                }
                let value = String(html[prefix.upperBound..<end])
                guard value.range(of: "^[a-zA-Z0-9_-]{32}$", options: .regularExpression) != nil else {
                    throw URLError(.badServerResponse)
                }
                token = value
            }
            var request = URLRequest(url: tasksURL)
            request.setValue(token, forHTTPHeaderField: "X-Pulse")
            let (data, response) = try await session.data(for: request)
            try Task.checkCancellation()
            let code = (response as? HTTPURLResponse)?.statusCode
            if code == 403 {
                token = nil
                continue
            }  // Server restarted.
            guard code == 200 else { throw URLError(.badServerResponse) }
            return try JSONDecoder().decode(PulseSnapshot.self, from: data)
        }
        throw URLError(.badServerResponse)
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
