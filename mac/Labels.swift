import AppKit

// The API sends machine-readable event keys only. Never show an unrecognised
// value verbatim, since it could contain a command or other sensitive text.
extension BoardState {
    func tr(_ en: String, _ zh: String) -> String { prefs.language.chinese ? zh : en }
    func name(_ category: String) -> String {
        switch category {
        case "all": return tr("All", "全部")
        case "run": return tr("Running", "执行中")
        case "ask": return tr("Needs you", "等我处理")
        case "unread": return tr("Unread", "未读")
        case "timer": return tr("Scheduled", "定时")
        case "wait": return tr("Waiting", "等待中")
        case "done": return tr("Done", "已完成")
        default: return tr("Follow up", "待跟进")
        }
    }
    func count(_ key: String) -> String {
        if loading || (key == "unread" && !readSupported) || (!fresh && syncTime == 0) { return "–" }
        return String(counts[key, default: 0])
    }
    func title(_ task: PulseTask) -> String {
        guard !prefs.privacy else { return tr("Hidden task", "已隐藏任务名称") }
        let value = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty && task.isTimer { return tr("Scheduled task", "定时任务") }
        return value.isEmpty ? tr("Untitled task", "未命名任务") : value
    }
    func source(_ task: PulseTask) -> String? {
        if task.isTimer { return name("timer") }
        return task.isManual ? tr("Manual", "手动") : nil
    }
    func status(_ task: PulseTask) -> String {
        if task.ended { return tr("Turn ended", "本轮结束") }
        if task.status == "timer" { return tr("Pending", "待运行") }
        return name(task.status)
    }
    private func scheduleTime(_ ts: Int) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(ts))
        let reference = Date(timeIntervalSince1970: TimeInterval(syncTime))
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: reference), to: cal.startOfDay(for: date)).day
        if days == 0 { return tr("Today ", "今天 ") + timeText(ts) }
        if days == 1 { return tr("Tomorrow ", "明天 ") + timeText(ts) }
        let parts = cal.dateComponents([.month, .day], from: date)
        return String(format: "%02d/%02d ", parts.month ?? 1, parts.day ?? 1) + timeText(ts)
    }
    func nextTime(_ task: PulseTask) -> String {
        guard task.isTimer && !prefs.privacy && task.frequency != "hidden" else { return "" }
        guard let ts = task.nextRun, ts > 0 else { return tr("Next run unknown", "下次时间待定") }
        let prefix = ts < syncTime - 60 ? tr("Planned · ", "原计划 ") : tr("Next · ", "下次 ")
        return prefix + scheduleTime(ts)
    }
    func schedule(_ task: PulseTask, showLast: Bool = false) -> String {
        guard task.isTimer && !prefs.privacy else { return "" }
        if task.frequency == "hidden" { return showLast ? "" : tr("Schedule hidden", "定时信息已隐藏") }
        let cadence: String
        switch task.frequency {
        case "once": cadence = tr("One time", "单次")
        case "hourly": cadence = tr("Hourly", "每小时")
        case "daily": cadence = tr("Daily", "每天")
        case "weekly": cadence = tr("Weekly", "每周")
        case "monthly": cadence = tr("Monthly", "每月")
        case "yearly": cadence = tr("Yearly", "每年")
        case "interval": cadence = tr("Recurring", "周期执行")
        default: cadence = tr("On schedule", "按计划")
        }
        if !showLast { return cadence + "  ·  " + nextTime(task) }
        let last: String
        switch task.state {
        case "failed": last = tr("Last run failed", "上次执行失败")
        case "aborted": last = tr("Last run interrupted", "上次执行中断")
        default: last = tr("Last run", "上次触发")
        }
        guard let ts = task.lastRun, ts > 0 else {
            return task.status == "timer" ? cadence + tr("  ·  No runs recorded", "  ·  暂无执行记录") : subtitle(task)
        }
        return cadence + "  ·  " + last + "  " + timeText(ts, dateIfOlder: true)
    }
    func event(_ key: String) -> String {
        switch key {
        case "start": return tr("Turn started", "本轮任务已启动")
        case "end": return tr("Turn complete", "本轮任务已结束")
        case "abort": return tr("Turn interrupted", "本轮任务已中断")
        case "command": return tr("Ran a command", "运行命令")
        case "edit": return tr("Edited a file", "编辑文件")
        case "search": return tr("Searched for information", "检索资料")
        case "image": return tr("Worked with an image", "处理图片")
        case "agent": return tr("Worked with an agent", "协作处理任务")
        case "approval": return tr("Requested approval", "申请批准")
        case "tool": return tr("Used a tool", "调用工具")
        default: return tr("Task updated", "任务已更新")
        }
    }
    func subtitle(_ task: PulseTask) -> String {
        if prefs.privacy || task.frequency == "hidden" { return tr("Activity hidden", "动态已隐藏") }
        if task.status == "ask" { return tr("Waiting for your input", "等待你回复") }
        if task.state == "failed" { return tr("Turn failed", "本轮执行失败") }
        if task.state == "aborted" { return event("abort") }
        if task.isTimer && task.status == "timer" { return schedule(task) }
        if task.ended {
            return tr("Open the conversation to check the result", "可回原对话核对结果")
        }
        if let latest = task.events.first { return event(latest.text) }
        switch task.status {
        case "run": return event("start")
        case "done": return event("end")
        default: return tr("No recent activity", "暂无最近动态")
        }
    }
    var statusMessage: String {
        if linkFailed { return tr("Couldn’t open link", "无法打开链接") }

        if loading { return tr("Connecting locally…", "正在连接本机看板") }
        switch warning {
        case "partial": return tr("Some tasks unavailable", "部分任务暂不可用")
        case "runtime": return tr("Check Python 3 and app files", "请检查 Python 3 和应用文件")
        case "unavailable": return tr("Codex data unavailable", "Codex 数据不可用")
        case "no_index": return tr("No Codex index found", "未找到 Codex 索引")
        case "": break
        default:
            return syncTime == 0
                ? tr("Local server offline", "本机看板离线") : tr("Offline · showing saved results", "已离线，显示上次结果")
        }
        if !readSupported { return tr("Unread status unavailable", "未读状态不可用") }
        if prefs.demo { return tr("Offline demo", "离线演示") }
        return tr("Updated ", "更新于 ") + timeText(syncTime)
    }
    var openTitle: String {
        prefs.destination == .codex ? tr("Open Codex", "打开 Codex") : tr("Web details", "网页详情")
    }
    var displayNames: [String] { [tr("Built-in", "内置优先"), tr("Main", "主屏"), tr("External", "外接优先"), tr("All", "所有屏幕")] }
    var languageNames: [String] { [tr("System", "跟随系统"), "简体中文", "English"] }
    private func accessibleTask(_ task: PulseTask) -> [String] {
        var parts = [source(task), status(task), title(task), subtitle(task)].compactMap { $0 }
        if !prefs.privacy && task.frequency != "hidden" {
            if task.isTimer {
                if task.status != "timer" { parts.append(schedule(task)) }
                parts.append(schedule(task, showLast: true))
            }
            if task.status != "timer" { parts.append(task.progress) }
        }
        if task.unread == true { parts.append(name("unread")) }
        return parts
    }
    var accessLabel: String {
        let countText = ["run", "ask", "unread"].map { name($0) + " " + count($0) }.joined(separator: ", ")
        var parts = ["Pulse Island Open", countText, statusMessage]
        if stage == .detail, let t = item {
            parts += accessibleTask(t)
            if !prefs.privacy { parts += t.events.prefix(4).map { timeText($0.ts) + " " + event($0.text) } }
        }
        return parts.joined(separator: ", ")
    }
    var hoverLabel: String { tr("Expand on hover", "鼠标悬停时展开") }
    var privacyLabel: String { tr("Hide titles and activity", "隐藏任务标题和动态") }
    var loginLabel: String { tr("Start at login", "登录时启动") }
    var loginNote: String {
        if prefs.demo { return tr("Disabled in demo", "演示模式下不可用") }
        if !prefs.loginAvailable { return tr("Requires macOS 13 or later", "需要 macOS 13 或更高版本") }
        if prefs.loginError { return tr("Check Login Items in System Settings", "请检查系统设置中的登录项") }
        if prefs.loginNeedsApproval { return tr("Approve in System Settings", "请在系统设置中批准") }
        return ""
    }
    func accessibility(_ action: Action) -> String {
        func toggle(_ label: String, _ on: Bool) -> String { label + ", " + (on ? tr("On", "开") : tr("Off", "关")) }
        switch action {
        case .expand: return stage == .glance ? tr("Open board", "展开看板") : tr("Quick view", "任务速览")
        case .shrink: return tr("Collapse", "收起")
        case .pin: return pinned ? tr("Unpin", "取消固定") : tr("Pin", "固定")
        case .settings: return tr("Settings", "设置")
        case .back: return tr("Go back", "返回")
        case .web: return tr("Open web board", "打开网页版")
        case .refresh: return statusMessage + ", " + tr("Refresh", "刷新")
        case .quit: return tr("Quit Pulse", "退出 Pulse")
        case .link: return openTitle
        case .task(let id):
            guard let t = tasks.first(where: { $0.id == id }) else { return tr("Task", "任务") }
            return accessibleTask(t).joined(separator: ", ")
        case .select(let key): return toggle(name(key) + " " + count(key), category == key)
        case .page(let dir): return dir > 0 ? tr("Next page", "下一页") : tr("Previous page", "上一页")
        case .hoverToggle: return toggle(hoverLabel, prefs.hoverEnabled)
        case .hoverLevel(let full):
            return toggle(full ? tr("Full board", "完整看板") : tr("Quick view", "任务速览"), prefs.hoverFull == full)
        case .delay(let index):
            return toggle(["0.15", "0.32", "0.65"][index] + tr(" seconds", " 秒"), prefs.delay == index)
        case .display(let mode): return toggle(displayNames[mode.rawValue], prefs.placement == mode)
        case .destination(let dest):
            return toggle(dest == .codex ? "Codex" : tr("Web", "网页版"), prefs.destination == dest)
        case .privacy: return toggle(privacyLabel, prefs.privacy)
        case .language(let lang): return toggle(languageNames[lang.rawValue], prefs.language == lang)
        case .login: return toggle(loginLabel, prefs.loginEnabled) + " " + loginNote
        }
    }
}
