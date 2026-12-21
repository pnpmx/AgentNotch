import Foundation

@MainActor
enum ParadeRegressionTests {
    static func run() -> [String] {
        var failures: [String] = []
        func check(_ condition: Bool, _ message: String) { if !condition { failures.append("Rovers: " + message) } }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        func session(_ id: String, _ source: String, _ state: AgentSession.State, tty: String? = nil) -> AgentSession {
            var s = AgentSession(id: id, source: source, now: now - 1000)
            s.state = state; s.project = id; s.terminal = TerminalLocation(tty: tty)
            if state == .done { s.completedAt = now - 100 }
            return s
        }
        let a = session("a", "claude", .working, tty: "/dev/ttys001")
        let b = session("b", "claude", .waiting, tty: "/dev/ttys002")
        let c = session("codex-c", "codex", .done, tty: "/dev/ttys003")
        let presence = AgentPresence(claude: 2, codex: 1, instances: [
            .init(pid: 1, source: "claude", tty: "/dev/ttys001"),
            .init(pid: 2, source: "claude", tty: "/dev/ttys002"),
            .init(pid: 3, source: "codex", tty: "/dev/ttys003")])
        let initial = AgentParade.walkers(presence: presence, sessions: [a,b,c], events: [], now: now)
        check(initial.count == 3 && Set(initial.map(\.id)).count == 3, "Each live session has exactly one robot")
        check(initial.first { $0.sessionID == "a" }?.mood == .walking, "Active session walks")
        check(initial.first { $0.sessionID == "b" }?.mood == .needsYou, "Waiting session has an attention sign")
        check(initial.first { $0.sessionID == "codex-c" }?.mood == .finished, "Completed session has a checkmark")
        let crowded = AgentParade.walkers(presence: AgentPresence(claude: 7, codex: 6), sessions: [], events: [], now: now)
        check(crowded.count == 13, "No agents are silently hidden by a per-provider cap")
        let old = AgentEvent(source: "claude", kind: .permission, message: "old", project: "a", at: now - 2000, sessionID: "a")
        let restarted = AgentParade.walkers(presence: presence, sessions: [a,b,c], events: [old], now: now)
        check(restarted.first { $0.sessionID == "a" }?.mood == .walking, "An old alert cannot stop a new turn")
        let request = AgentRequest.parse(RequestRegressionTests.envelope(session: "a"))!
        let pending = AgentParade.walkers(presence: presence, sessions: [a,b,c], events: [], requests: [request], now: now)
        check(pending.count == 3 && pending.first { $0.sessionID == "a" }?.mood == .needsYou, "A pending approval replaces the session's walker")
        let noHook = AgentRequest.parse(RequestRegressionTests.envelope(session: "no-hook"))!
        let unknown = AgentParade.walkers(presence: AgentPresence(), sessions: [], events: [], requests: [noHook, noHook], now: now)
        check(unknown.count == 1, "Even a session without status hooks has one approval robot")
        var terminalEnvelope = RequestRegressionTests.envelope(session: "no-hook")
        terminalEnvelope["terminal"] = ["tty": "/dev/ttys001"]
        let terminalRequest = AgentRequest.parse(terminalEnvelope)!
        let onlyControls = AgentParade.walkers(presence: AgentPresence(claude: 1, instances: [.init(pid: 1, source: "claude", tty: "/dev/ttys001")]),
                                              sessions: [], events: [], requests: [terminalRequest], now: now)
        check(onlyControls.count == 1 && onlyControls.first?.mood == .needsYou,
              "A live agent with approval hooks but no status hooks is not counted twice")
        let ack = [AgentParade.sessionKey("codex", c.id): c.completedAt!]
        let read = AgentParade.walkers(presence: AgentPresence(), sessions: [c], events: [], acknowledged: ack, now: now)
        check(read.isEmpty, "Acknowledging completion clears that robot's alert")
        var refreshed = c; refreshed.updatedAt = now + 2000
        check(AgentParade.walkers(presence: AgentPresence(), sessions: [refreshed], events: [], acknowledged: ack, now: now + 2000).isEmpty,
              "A status refresh does not bring back a read completion")
        var stale = c; stale.completedAt = now - 120_000
        check(AgentParade.walkers(presence: AgentPresence(), sessions: [stale], events: [], now: now).isEmpty,
              "Old completions are not shown as fresh alerts at startup")
        let chatID = UUID()
        let chat = WorkspaceRoverState(id: chatID, source: "codex", sessionID: c.id, title: "Workspace", busy: true, needsAttention: false, completedAt: nil)
        let owned = AgentParade.walkers(presence: AgentPresence(), sessions: [c], events: [], workspace: [chat], now: now)
        check(owned.count == 1 && owned[0].conversationID == chatID && owned[0].mood == .walking, "Workspace agents count without a terminal and deduplicate hook sessions")
        let chatDone = WorkspaceRoverState(id: chatID, source: "codex", sessionID: c.id, title: "Workspace", busy: false, needsAttention: false, completedAt: now - 1)
        check(AgentParade.walkers(presence: AgentPresence(), sessions: [c], events: [], workspace: [chatDone], now: now).first?.mood == .finished,
              "Workspace completion gets a checkmark")
        let model = AppModel()
        model.requests = [request, noHook]
        model.sessions = [a,c]
        model.select(pending.first { $0.sessionID == "a" }!)
        check(model.selectedRequestID == request.id && model.isExpanded && !model.roverSessionFocus, "Attention click selects the exact approval in the notch")
        model.select(initial.first { $0.sessionID == c.id }!)
        check(model.openSessionID == c.id && model.roverSessionFocus, "Completion click opens its result even with another approval pending")
        let conversation = model.workspace.create(source: "codex")
        model.select(AgentWalker(id: "workspace", source: "codex", mood: .needsYou, conversationID: conversation.id))
        check(model.dashboardOpen && model.workspace.selectedID == conversation.id, "Workspace click opens the matching chat")
        let stopped = AgentParadeLane.position(id: "a", width: 80, time: 100, moving: false, working: true)
        let later = AgentParadeLane.position(id: "a", width: 80, time: 300, moving: false, working: true)
        check(stopped.x == later.x && stopped.bob == 0 && stopped.phase == 0, "Reduced or disabled motion leaves robots and signs still")
        for time in stride(from: 0.0, to: 10.0, by: 0.1) {
            let step = AgentParadeLane.position(id: "a", width: AgentParadeLane.minimumSlot, time: time, moving: true, working: true)
            check(step.x >= 0 && step.x + AgentParadeLane.roverSize + 4 <= AgentParadeLane.minimumSlot, "Robot and badge stay inside their slot")
        }
        let interrupted = AgentConversation(record: ConversationRecord(source: "codex", cwd: "/tmp"))
        interrupted.busy = true
        interrupted.receive(["method": "turn/completed", "params": ["turn": ["status": "interrupted"]]])
        check(interrupted.record.completedAt == nil, "Interrupted turns do not claim successful completion")
        print("Per-agent rover and navigation checks: \(failures.isEmpty ? "passed" : "failed")")
        return failures
    }

    static func layoutChecks() async -> [String] {
        let model = AppModel(workspace: AgentWorkspace(storage: nil))
        let previousMascot = model.mascotEnabled
        defer { model.mascotEnabled = previousMascot }
        model.mascotEnabled = true
        let panel = NotchPanelController(model: model, show: false)
        try? await Task.sleep(for: .milliseconds(120))
        let emptyFrame = panel.frame
        var failures: [String] = []
        for count in [6, 13] {
            model.presence = AgentPresence(claude: count / 2, codex: count - count / 2)
            try? await Task.sleep(for: .milliseconds(120))
            if panel.frame != emptyFrame {
                failures.append("Rovers: \(count) agents changed the compact notch's footprint")
            }
        }
        model.requests = [AgentRequest.parse(RequestRegressionTests.envelope(question: true))!]
        try? await Task.sleep(for: .milliseconds(120))
        if panel.frame != emptyFrame {
            failures.append("Rovers: a pending request increased the compact notch's height")
        }
        print("Compact notch footprint with 0, 6, 13 agents and a request: \(failures.isEmpty ? "passed" : "failed") (\(emptyFrame.height) pt)")
        return failures
    }
}
