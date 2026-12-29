import Foundation

// Fictional fixtures. IDs are stable within the demo and never sent to Codex.
extension PulseSnapshot {
    static func demo(_ prefs: Preferences, now: Int = Int(Date().timeIntervalSince1970)) -> PulseSnapshot {
        let zh = prefs.language.chinese
        let dayStart = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(now)))
        let secondsToday = now - Int(dayStart.timeIntervalSince1970)
        func example(
            _ n: Int, _ en: String, _ cn: String, _ status: String,
            _ age: Int, _ unread: Bool?, _ actions: [String], started: Int = 0, percent: Int? = nil
        ) -> PulseTask {
            let age = unread == true ? age : min(age, secondsToday)
            let events = actions.enumerated().map { i, text in
                PulseEvent(
                    ts: now - age - 45 * i, kind: ["start", "end", "abort"].contains(text) ? text : "action", text: text
                )
            }
            var minutes: [String: Int] = [:]
            for (i, count) in [1, 4, 2, 5, 2, 8, 5, 6, 3, 9, 6, 3, 4, 2].enumerated() {
                minutes[String(now / 60 - 13 + i)] = count
            }
            return PulseTask(
                id: String(format: "00000000-0000-4000-8000-%012d", n), title: zh ? cn : en,
                project: "", status: status, summary: "", next: "", updated: now - age,
                started: started == 0 ? nil : now - started, percent: percent,
                current: (percent ?? 0) / 25, total: percent == nil ? 0 : 4, unit: "",
                minutes: minutes, events: events, unread: unread)
        }
        var manual = example(
            6, "Index the comet archive", "整理彗星档案索引", "done", max(86480, secondsToday + 60), true,
            ["end", "command", "start"])
        manual.kind = "manual"
        var hourly = example(
            7, "Sync comet observations", "同步彗星观测记录", "timer", 860, nil, ["end", "tool", "start"])
        hourly.kind = "timer"
        hourly.threadId = manual.id
        hourly.frequency = "hourly"
        hourly.lastRun = now - 950
        hourly.nextRun = now + 2650
        var review = example(8, "Review the comet archive", "复查彗星档案", "timer", 0, nil, [])
        review.kind = "timer"
        review.threadId = manual.id
        review.frequency = "once"
        review.nextRun = now + 86400
        return PulseSnapshot(
            now: now, readSupported: true,
            tasks: [
                example(
                    1, "Build the night sky atlas", "制作星空图谱", "run", 3, true, ["edit", "image", "search", "start"],
                    started: 206, percent: 75),
                example(
                    2, "Test the tide simulator", "测试潮汐模拟器", "run", 8, false, ["command", "tool", "edit", "start"],
                    started: 781),
                example(
                    3, "Publish the lunar field guide", "发布月球探索手册", "ask", 95, true, ["approval", "edit", "start"]),
                example(4, "Render cloud layers", "渲染云层", "wait", 175, false, ["image", "start"]),
                example(5, "Review telescope controls", "复查望远镜控制面板", "open", 280, false, ["abort", "agent", "start"]),
                manual, hourly, review,
            ], warning: "")
    }
}
