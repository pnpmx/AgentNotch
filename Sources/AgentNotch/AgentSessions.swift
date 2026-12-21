import Darwin
import Foundation

/// Per-session agent activity, so several Claude Code and Codex sessions in
/// different terminal tabs can be followed at once. Hook processes update a
/// shared file under an exclusive lock; the app only reads it.
struct SessionActivity: Codable, Equatable, Sendable {
    /// thinking | edit | run | read | search | web | agent | tool
    var kind: String
    var detail: String

    var text: String {
        switch kind {
        case "thinking": return tr("thinking…")
        case "edit": return tr("editing %@", detail)
        case "run": return tr("running %@", detail)
        case "read": return tr("reading %@", detail)
        case "search": return tr("searching %@", detail)
        case "web": return tr("browsing %@", detail)
        case "agent": return tr("delegating: %@", detail)
        case "background": return detail == "1" ? tr("1 background agent still working") : tr("%@ background agents still working", detail)
        default: return tr("using %@", detail)
        }
    }
}

struct TaskSummary: Codable, Equatable, Sendable {
    var costUsd: Double?
    var durationSecs: Int64
    var linesAdded: Int64?
    var linesRemoved: Int64?

    /// "$0.42 · 4 min · +156/−23", leaving out what is unknown.
    var text: String {
        var parts: [String] = []
        if let costUsd, costUsd > 0 { parts.append(String(format: "$%.2f", costUsd)) }
        if durationSecs > 0 {
            parts.append(durationSecs < 60 ? tr("%d s", Int(durationSecs)) : tr("%d min", Int((Double(durationSecs) / 60).rounded())))
        }
        if (linesAdded ?? 0) > 0 || (linesRemoved ?? 0) > 0 { parts.append("+\(linesAdded ?? 0)/−\(linesRemoved ?? 0)") }
        return parts.joined(separator: " · ")
    }
}

struct AgentSession: Codable, Equatable, Identifiable, Sendable {
    enum State: String, Codable, Sendable { case idle, working, waiting, done, failed }

    var id: String
    var source = "claude"
    var project = ""
    var cwd = ""
    var state: State = .idle
    var activity: SessionActivity?
    var model: String?
    var lastPrompt = ""
    var lastMessage = ""
    /// Unix milliseconds.
    var startedAt: Int64 = 0
    var updatedAt: Int64 = 0
    /// Changed only by a completed turn, never by a status-line refresh.
    var completedAt: Int64?
    var costUsd: Double?
    var linesAdded: Int64?
    var linesRemoved: Int64?
    var costAtStart: Double?
    var linesAddedAtStart: Int64?
    var linesRemovedAtStart: Int64?
    var lastTask: TaskSummary?
    /// Terminal app and tab the session runs in, to jump back to it.
    var terminal: TerminalLocation?
    /// When the state last changed. Unlike `updatedAt`, a status-line refresh
    /// leaves it alone, so it says how long an agent has been waiting.
    var stateAt: Int64?
    /// Agents still running after the main turn ended.
    var background: Int?
    /// The question the last reply ended on.
    var question: String?
    /// Why the last turn stopped with an error.
    var failure: String?
    /// The session was closed; it stays listed only while it has news.
    var ended: Bool?

    var agentName: String { source == "codex" ? "Codex" : "Claude" }

    var stateText: String {
        switch state {
        case .working: return tr("working")
        case .waiting: return tr("waiting for you")
        case .done: return tr("done")
        case .failed: return tr("stopped with an error")
        case .idle: return tr("idle")
        }
    }

    /// Waiting for a decision the agent can't continue without, as opposed to
    /// a finished reply that ends by asking something.
    var isBlocked: Bool { state == .waiting && question == nil }

    mutating func enter(_ next: State, at now: Int64) {
        state = next
        stateAt = now
        if next != .working { activity = nil; background = nil }
        if next != .waiting { question = nil }
        if next != .failed { failure = nil }
    }

    /// Prompt that lets the other agent pick up where this session stopped.
    var handoffPrompt: String {
        tr("Continue this task in the project “%@” (%@).\n\nWhat I asked:\n%@\n\nWhere it got to:\n%@\n\nCheck the current state of the files, then carry on.",
           project.isEmpty ? "?" : project, cwd,
           lastPrompt.isEmpty ? "—" : lastPrompt, lastMessage.isEmpty ? "—" : lastMessage)
    }

    init(id: String, source: String = "claude", now: Int64 = 0) {
        self.id = id
        self.source = source
        startedAt = now
        updatedAt = now
    }

    // Tolerate missing keys, e.g. files written by older versions.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? "claude"
        project = try c.decodeIfPresent(String.self, forKey: .project) ?? ""
        cwd = try c.decodeIfPresent(String.self, forKey: .cwd) ?? ""
        state = (try? c.decodeIfPresent(State.self, forKey: .state)) ?? .idle
        activity = try c.decodeIfPresent(SessionActivity.self, forKey: .activity)
        model = try c.decodeIfPresent(String.self, forKey: .model)
        lastPrompt = try c.decodeIfPresent(String.self, forKey: .lastPrompt) ?? ""
        lastMessage = try c.decodeIfPresent(String.self, forKey: .lastMessage) ?? ""
        startedAt = try c.decodeIfPresent(Int64.self, forKey: .startedAt) ?? 0
        updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
        completedAt = try c.decodeIfPresent(Int64.self, forKey: .completedAt)
        costUsd = try c.decodeIfPresent(Double.self, forKey: .costUsd)
        linesAdded = try c.decodeIfPresent(Int64.self, forKey: .linesAdded)
        linesRemoved = try c.decodeIfPresent(Int64.self, forKey: .linesRemoved)
        costAtStart = try c.decodeIfPresent(Double.self, forKey: .costAtStart)
        linesAddedAtStart = try c.decodeIfPresent(Int64.self, forKey: .linesAddedAtStart)
        linesRemovedAtStart = try c.decodeIfPresent(Int64.self, forKey: .linesRemovedAtStart)
        lastTask = try c.decodeIfPresent(TaskSummary.self, forKey: .lastTask)
        terminal = try c.decodeIfPresent(TerminalLocation.self, forKey: .terminal)
        stateAt = try c.decodeIfPresent(Int64.self, forKey: .stateAt)
        background = try c.decodeIfPresent(Int.self, forKey: .background)
        question = try c.decodeIfPresent(String.self, forKey: .question)
        failure = try c.decodeIfPresent(String.self, forKey: .failure)
        ended = try c.decodeIfPresent(Bool.self, forKey: .ended)
    }
}

enum AgentSessions {
    typealias Sessions = [String: AgentSession]

    static let messageLimit = 4000
    static let promptLimit = 1200
    static let detailLimit = 48
    static let expiryMs: Int64 = 12 * 60 * 60 * 1000
    static let endedExpiryMs: Int64 = 60 * 60 * 1000

    static func truncate(_ text: String, _ limit: Int) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    private static func fileName(_ path: String) -> String {
        AgentEvents.projectName(path).isEmpty ? path : AgentEvents.projectName(path)
    }

    /// Short, display-only description of a tool call. File contents and long
    /// commands are never kept.
    static func activity(tool: String, input: [String: Any]) -> SessionActivity {
        let text = { (key: String) in input[key] as? String ?? "" }
        let singleLine = { (s: String) in s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let kind: String
        let detail: String
        switch tool {
        case "Edit", "MultiEdit", "Write", "NotebookEdit":
            kind = "edit"; detail = fileName(text("file_path").isEmpty ? text("notebook_path") : text("file_path"))
        case "Bash", "PowerShell":
            kind = "run"; detail = singleLine(text("command"))
        case "Read":
            kind = "read"; detail = fileName(text("file_path"))
        case "Grep", "Glob":
            kind = "search"; detail = text("pattern")
        case "WebFetch":
            kind = "web"; detail = URL(string: text("url"))?.host ?? text("url")
        case "WebSearch":
            kind = "web"; detail = text("query")
        case "Task", "Agent":
            kind = "agent"; detail = singleLine(text("description"))
        default:
            kind = "tool"
            detail = tool.hasPrefix("mcp__") ? String(tool.components(separatedBy: "__").last ?? tool) : tool
        }
        return SessionActivity(kind: kind, detail: truncate(detail, detailLimit))
    }

    /// Agents the session is still waiting on when its main turn ends. A dev
    /// server or a log monitor can run forever, so those don't count.
    static func backgroundAgents(_ payload: [String: Any]) -> Int {
        (payload["background_tasks"] as? [[String: Any]] ?? [])
            .filter { !["shell", "monitor"].contains($0["type"] as? String ?? "") }.count
    }

    /// Applies a Claude Code hook payload; returns the finished task when the
    /// payload ends a main-agent turn.
    @discardableResult
    static func applyClaudeHook(_ sessions: inout Sessions, _ payload: [String: Any], now: Int64) -> TaskSummary? {
        let text = { (key: String) in payload[key] as? String ?? "" }
        let id = text("session_id")
        guard !id.isEmpty else { return nil }
        let event = text("hook_event_name")
        if event == "SessionEnd", sessions[id] == nil { return nil }
        var session = sessions[id] ?? AgentSession(id: id, now: now)
        defer { sessions[id] = session }
        if !text("cwd").isEmpty {
            session.cwd = text("cwd")
            session.project = AgentEvents.projectName(session.cwd)
        }
        session.updatedAt = max(session.updatedAt, now)
        // Hooks run as separate processes and may land out of order. A slow
        // tool call must not put a finished session back to work.
        guard now >= (session.stateAt ?? 0) else { return nil }
        let fromSubagent = payload["agent_id"] != nil
        switch event {
        case "UserPromptSubmit":
            session.ended = nil
            // A background agent reporting back continues the same task.
            let continues = session.state == .working && (session.background ?? 0) > 0
            session.enter(.working, at: now)
            session.background = nil
            session.activity = SessionActivity(kind: "thinking", detail: "")
            guard !continues else { break }
            session.lastPrompt = truncate(text("prompt").trimmingCharacters(in: .whitespacesAndNewlines), promptLimit)
            session.startedAt = now
            session.costAtStart = session.costUsd
            session.linesAddedAtStart = session.linesAdded
            session.linesRemovedAtStart = session.linesRemoved
        case "PreToolUse":
            if fromSubagent, session.state != .working { break }
            session.ended = nil
            let waitingOn = session.background
            session.enter(.working, at: now)
            session.background = waitingOn
            session.activity = activity(tool: text("tool_name"), input: payload["tool_input"] as? [String: Any] ?? [:])
        case "Notification":
            switch text("notification_type") {
            case "permission_prompt", "agent_needs_input", "elicitation_dialog", "elicitation_url_dialog":
                session.enter(.waiting, at: now)
            case "idle_prompt":
                // Sent a minute after every reply nobody answered. It is not a
                // new reason to interrupt; it only reveals a missed ending.
                if session.state == .working { session.enter(.idle, at: now) }
            default: break
            }
        case "Interrupt":
            session.enter(.idle, at: now)
        case "StopFailure":
            session.enter(.failed, at: now)
            session.failure = truncate(AgentText.plain(text("last_assistant_message").isEmpty ? text("error") : text("last_assistant_message")), 200)
        case "SessionEnd":
            if session.state == .working || session.isBlocked { session.enter(.idle, at: now) }
            session.ended = true
        case "Stop" where !fromSubagent:
            let reply = text("last_assistant_message").trimmingCharacters(in: .whitespacesAndNewlines)
            session.lastMessage = truncate(reply, messageLimit)
            if session.model == nil, let model = payload["model"] as? String { session.model = model }
            let running = backgroundAgents(payload)
            if running > 0 {
                session.enter(.working, at: now)
                session.background = running
                session.activity = SessionActivity(kind: "background", detail: String(running))
                break
            }
            let question = AgentText.trailingQuestion(reply)
            session.enter(question == nil ? .done : .waiting, at: now)
            session.question = question
            session.completedAt = now
            var cost: Double?
            if let now = session.costUsd { cost = session.costAtStart.map { max(0, now - $0) } ?? now }
            let task = TaskSummary(
                costUsd: cost,
                durationSecs: max(0, (now - session.startedAt) / 1000),
                linesAdded: session.linesAdded.map { max(0, $0 - (session.linesAddedAtStart ?? 0)) },
                linesRemoved: session.linesRemoved.map { max(0, $0 - (session.linesRemovedAtStart ?? 0)) })
            session.lastTask = task
            return task
        default:
            break
        }
        return nil
    }

    static func codexID(_ payload: [String: Any]) -> String {
        "codex-" + ((payload["thread-id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "codex")
    }

    @discardableResult
    static func applyCodexNotify(_ sessions: inout Sessions, _ payload: [String: Any], now: Int64) -> TaskSummary? {
        let type = payload["type"] as? String
        guard type == "agent-turn-complete" || type == "approval-requested" else { return nil }
        let id = codexID(payload)
        var session = sessions[id] ?? AgentSession(id: id, source: "codex", now: now)
        defer { sessions[id] = session }
        if let cwd = payload["cwd"] as? String, !cwd.isEmpty {
            session.cwd = cwd
            session.project = AgentEvents.projectName(cwd)
        }
        session.updatedAt = max(session.updatedAt, now)
        session.ended = nil
        guard type == "agent-turn-complete" else { session.enter(.waiting, at: now); return nil }
        let reply = (payload["last-assistant-message"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let question = AgentText.trailingQuestion(reply)
        session.enter(question == nil ? .done : .waiting, at: now)
        session.question = question
        session.completedAt = now
        session.lastMessage = truncate(reply, messageLimit)
        if let prompt = (payload["input-messages"] as? [String])?.last {
            session.lastPrompt = truncate(prompt.trimmingCharacters(in: .whitespacesAndNewlines), promptLimit)
        }
        let task = TaskSummary(costUsd: nil, durationSecs: 0, linesAdded: nil, linesRemoved: nil)
        session.lastTask = task
        return task
    }

    static func applyStatusLine(_ sessions: inout Sessions, _ payload: [String: Any], now: Int64) {
        guard let id = payload["session_id"] as? String else { return }
        var session = sessions[id] ?? AgentSession(id: id, now: now)
        session.updatedAt = max(session.updatedAt, now)
        let number = { (value: Any?) -> Double? in (value as? NSNumber).map(\.doubleValue).flatMap { $0.isFinite ? $0 : nil } }
        let cost = payload["cost"] as? [String: Any]
        session.costUsd = number(cost?["total_cost_usd"]) ?? session.costUsd
        session.linesAdded = number(cost?["total_lines_added"]).map { Int64($0) } ?? session.linesAdded
        session.linesRemoved = number(cost?["total_lines_removed"]).map { Int64($0) } ?? session.linesRemoved
        if let model = payload["model"] as? [String: Any], let name = (model["display_name"] ?? model["id"]) as? String {
            session.model = name
        }
        if let cwd = payload["cwd"] as? String {
            session.cwd = cwd
            session.project = AgentEvents.projectName(cwd)
        }
        sessions[id] = session
    }

    static func prune(_ sessions: inout Sessions, now: Int64) {
        sessions = sessions.filter { now - $0.value.updatedAt < ($0.value.ended == true ? endedExpiryMs : expiryMs) }
    }

    static func load() -> Sessions {
        guard let data = try? Data(contentsOf: AppPaths.agentSessions) else { return [:] }
        return (try? JSONDecoder().decode(Sessions.self, from: data)) ?? [:]
    }

    /// Read-modify-write under an exclusive lock so hooks from parallel
    /// sessions never lose each other's updates.
    @discardableResult
    static func update<T>(_ change: (inout Sessions) -> T) throws -> T {
        try LockedFile.update(AppPaths.agentSessions, as: Sessions.self, default: [:], change)
    }
}

// MARK: - Weekly statistics

struct DayStats: Codable, Equatable, Sendable {
    var claudeTasks = 0
    var codexTasks = 0
    var costUsd = 0.0
    var linesAdded: Int64 = 0
    var linesRemoved: Int64 = 0
    var busySeconds: Int64 = 0
    var models: [String: Int] = [:]
    var projects: [String: Int] = [:]
}

struct WeekSummary: Equatable, Sendable {
    var from = ""
    var to = ""
    var claudeTasks = 0
    var codexTasks = 0
    var costUsd = 0.0
    var linesAdded: Int64 = 0
    var linesRemoved: Int64 = 0
    var busyHours = 0.0
    var topModel: String?
    var topProject: String?
    /// Date of the busiest day.
    var busiestDay: Date?
    var dailyTasks: [Int] = []

    var tasks: Int { claudeTasks + codexTasks }
}

enum AgentStats {
    typealias Stats = [String: DayStats]

    static func key(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func record(_ stats: inout Stats, date: Date, source: String, model: String?, project: String,
                       task: TaskSummary, calendar: Calendar = .current) {
        var day = stats[key(date, calendar: calendar)] ?? DayStats()
        if source == "codex" { day.codexTasks += 1 } else { day.claudeTasks += 1 }
        day.costUsd += task.costUsd ?? 0
        day.linesAdded += task.linesAdded ?? 0
        day.linesRemoved += task.linesRemoved ?? 0
        day.busySeconds += task.durationSecs
        if let model, !model.isEmpty { day.models[model, default: 0] += 1 }
        if !project.isEmpty { day.projects[project, default: 0] += 1 }
        stats[key(date, calendar: calendar)] = day
        if let cutoff = calendar.date(byAdding: .day, value: -92, to: date) {
            let limit = key(cutoff, calendar: calendar)
            stats = stats.filter { $0.key >= limit }
        }
    }

    static func weekSummary(_ stats: Stats, today: Date, calendar: Calendar = .current) -> WeekSummary {
        var summary = WeekSummary()
        var models: [String: Int] = [:], projects: [String: Int] = [:]
        var busiest: (Date, Int)?
        var busySeconds: Int64 = 0
        for offset in (0..<7).reversed() {
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            if offset == 6 { summary.from = key(date, calendar: calendar) }
            if offset == 0 { summary.to = key(date, calendar: calendar) }
            let day = stats[key(date, calendar: calendar)]
            let tasks = (day?.claudeTasks ?? 0) + (day?.codexTasks ?? 0)
            summary.dailyTasks.append(tasks)
            guard let day else { continue }
            summary.claudeTasks += day.claudeTasks
            summary.codexTasks += day.codexTasks
            summary.costUsd += day.costUsd
            summary.linesAdded += day.linesAdded
            summary.linesRemoved += day.linesRemoved
            busySeconds += day.busySeconds
            day.models.forEach { models[$0.key, default: 0] += $0.value }
            day.projects.forEach { projects[$0.key, default: 0] += $0.value }
            if tasks > 0, tasks > (busiest?.1 ?? 0) { busiest = (date, tasks) }
        }
        let top = { (map: [String: Int]) in map.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key }
        summary.topModel = top(models)
        summary.topProject = top(projects)
        summary.busiestDay = busiest?.0
        summary.busyHours = (Double(busySeconds) / 3600 * 10).rounded() / 10
        return summary
    }

    static func load() -> Stats {
        guard let data = try? Data(contentsOf: AppPaths.stats) else { return [:] }
        return (try? JSONDecoder().decode(Stats.self, from: data)) ?? [:]
    }

    static func recordNow(source: String, model: String?, project: String, task: TaskSummary) throws {
        try LockedFile.update(AppPaths.stats, as: Stats.self, default: [:]) { stats in
            record(&stats, date: Date(), source: source, model: model, project: project, task: task)
        }
    }
}

/// Turns agent output into short plain text for the panel: pulls the text out
/// of JSON replies and drops Markdown syntax (tables, emphasis, code marks).
enum AgentText {
    static func plain(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("{"), let data = text.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let inner = ["summary", "message", "text", "content", "result"].lazy.compactMap({ object[$0] as? String }).first {
            text = inner
        }
        var lines: [String] = []
        for rawLine in text.components(separatedBy: .newlines) {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            // Table separator rows such as |---|:---:|
            if !line.isEmpty, line.allSatisfy({ "|-: ".contains($0) }), line.contains("-") { continue }
            if line.hasPrefix("|") || line.hasSuffix("|") {
                line = line.trimmingCharacters(in: CharacterSet(charactersIn: "| "))
                    .components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " · ")
            }
            while line.hasPrefix("#") { line.removeFirst() }
            if line.hasPrefix("> ") { line.removeFirst(2) }
            if line.hasPrefix("- ") || line.hasPrefix("* ") { line = "• " + line.dropFirst(2) }
            line = line.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
                .replacingOccurrences(of: "`", with: "")
            lines.append(line.trimmingCharacters(in: .whitespaces))
        }
        var result = lines.joined(separator: "\n")
        while result.contains("\n\n\n") { result = result.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension AgentText {
    /// The question a reply ends on, or nil. Only the last line counts: a
    /// question in the middle of an explanation is not waiting for anyone.
    static func trailingQuestion(_ raw: String) -> String? {
        let lines = raw.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // An unfinished code block or a closing fence is code, not a question.
        guard let last = lines.last, !last.hasPrefix("```") else { return nil }
        guard lines.filter({ $0.hasPrefix("```") }).count.isMultiple(of: 2) else { return nil }
        var text = plain(last)
        while let end = text.last, "\"'”’»)*_".contains(end) { text.removeLast() }
        guard text.hasSuffix("?") || text.hasSuffix("？") else { return nil }
        for mark in [". ", "! ", "? "] {
            if let cut = text.dropLast().range(of: mark, options: .backwards) { text = String(text[cut.upperBound...]) }
        }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "• ").union(.whitespaces))
        return text.isEmpty ? nil : AgentSessions.truncate(text, 200)
    }
}

/// Baseline historical completions silently, then alert once for each new turn.
struct CompletionTracker {
    private var known: [String: Int64] = [:]
    private var initialized = false

    mutating func update(_ sessions: [AgentSession]) -> Bool {
        let current = Dictionary(sessions.compactMap { session in
            session.completedAt.map { (session.id, $0) }
        }, uniquingKeysWith: max)
        let changed = initialized && current.contains { id, at in at > (known[id] ?? 0) }
        known = current
        initialized = true
        return changed
    }
}
