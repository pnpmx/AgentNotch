import SwiftUI

struct AgentWalker: Identifiable, Equatable {
    enum Mood: Equatable { case walking, strolling, needsYou, finished }
    let id: String
    let source: String
    let mood: Mood
    var sessionID: String?
    var conversationID: UUID?
    var title = ""
    var completedAt: Int64?
    var eventAt: Int64?

    var agentName: String { source == "codex" ? "Codex" : "Claude" }
    var stopped: Bool { mood == .needsYou || mood == .finished }
    var label: String {
        let status: String
        switch mood {
        case .needsYou: status = tr("%@ is waiting for you", agentName)
        case .finished: status = tr("%@ finished", agentName)
        case .walking: status = agentName + " · " + tr("working")
        case .strolling: status = sessionID == nil ? agentName : agentName + " · " + tr("idle")
        }
        return title.isEmpty ? status : status + " · " + title
    }
}

/// Immutable input keeps session counting and alert precedence independently testable.
struct WorkspaceRoverState {
    let id: UUID
    let source: String
    let sessionID: String?
    let title: String
    let busy: Bool
    let needsAttention: Bool
    let completedAt: Int64?
}

enum AgentParade {
    static let recentMs: Int64 = 30 * 60 * 1000
    static func sessionKey(_ source: String, _ id: String) -> String { "session:\(source):\(id)" }
    static func workspaceKey(_ id: UUID) -> String { "workspace:\(id)" }

    static func walkers(presence: AgentPresence, sessions: [AgentSession], events: [AgentEvent],
                        requests: [AgentRequest] = [], workspace: [WorkspaceRoverState] = [],
                        acknowledged: [String: Int64] = [:], now: Int64) -> [AgentWalker] {
        let owned = Set(workspace.compactMap { chat in chat.sessionID.map { sessionKey(chat.source, $0) } })
        var result: [AgentWalker] = []
        func unread(_ key: String, _ at: Int64?) -> Bool {
            guard let at else { return false }
            return at > (acknowledged[key] ?? 0) && at <= now && now - at < AgentSessions.expiryMs
        }
        for chat in workspace {
            let key = workspaceKey(chat.id)
            let mood: AgentWalker.Mood
            if chat.needsAttention { mood = .needsYou }
            else if chat.busy { mood = .walking }
            else if unread(key, chat.completedAt) { mood = .finished }
            else { continue }
            result.append(AgentWalker(id: key, source: chat.source, mood: mood, sessionID: chat.sessionID,
                                      conversationID: chat.id, title: chat.title, completedAt: chat.completedAt))
        }
        for (source, count) in [("codex", presence.codex), ("claude", presence.claude)] {
            let pending = requests.filter { $0.source == source && !owned.contains(sessionKey(source, $0.sessionID)) }
            var tracked = sessions.filter { $0.source == source && !owned.contains(sessionKey(source, $0.id)) }
            // Approval hooks can be connected without status hooks. Their tty
            // still identifies the live process, so it must not get a second robot.
            for request in pending {
                var session = tracked.first { $0.id == request.sessionID } ?? AgentSession(id: request.sessionID, source: source, now: now)
                session.project = request.project; session.cwd = request.cwd
                session.terminal = request.terminal ?? session.terminal
                session.updatedAt = now
                tracked.removeAll { $0.id == session.id }; tracked.append(session)
            }
            let mine = tracked.sorted { $0.updatedAt == $1.updatedAt ? $0.id < $1.id : $0.updatedAt > $1.updatedAt }
            var latestEvents: [String: AgentEvent] = [:]
            for event in events where event.source == source && now - event.at < AgentSessions.expiryMs {
                let key = event.sessionID.map { sessionKey(source, $0) } ?? "event:\(source):\(event.project)"
                guard !owned.contains(key) else { continue }
                if event.at > (latestEvents[key]?.at ?? 0) { latestEvents[key] = event }
            }
            func rover(_ session: AgentSession) -> AgentWalker {
                let key = sessionKey(source, session.id)
                let event = latestEvents[key].flatMap { $0.at >= session.startedAt ? $0 : nil }
                let completion = max(session.completedAt ?? 0, event?.kind == .done ? event?.at ?? 0 : 0)
                let hasRequest = pending.contains { $0.sessionID == session.id }
                let mood: AgentWalker.Mood
                // Current activity wins over a notification from an earlier turn.
                if hasRequest || session.state == .waiting { mood = .needsYou }
                else if session.state == .working { mood = .walking }
                else if event?.kind == .permission || event?.kind == .needsInput { mood = .needsYou }
                else if unread(key, completion),
                        event?.kind == .done || session.completedAt.map({ now - $0 < 60_000 }) == true { mood = .finished }
                else { mood = .strolling }
                return AgentWalker(id: key, source: source, mood: mood, sessionID: session.id,
                                   title: session.project, completedAt: completion > 0 ? completion : nil, eventAt: event?.at)
            }
            var used: Set<String> = []
            let instances = presence.instances.filter { $0.source == source }
            for index in 0..<max(0, count) {
                let instance = instances.indices.contains(index) ? instances[index] : nil
                let matching = mine.first { session in
                    !used.contains(session.id) && now - session.updatedAt < recentMs &&
                    (instance == nil || (instance?.tty != nil && session.terminal?.tty == instance?.tty))
                }
                if let matching { result.append(rover(matching)); used.insert(matching.id) }
                else {
                    let identity = instance.map { String($0.pid) } ?? String(index)
                    result.append(AgentWalker(id: "process:\(source):\(identity)", source: source, mood: .strolling))
                }
            }
            // A completed or waiting session still signals after its process exits.
            for session in mine where !used.contains(session.id) {
                let item = rover(session)
                let currentRequest = pending.contains { $0.sessionID == session.id }
                if currentRequest || item.mood == .finished || (item.mood == .needsYou && now - session.updatedAt < recentMs) {
                    result.append(item); used.insert(session.id)
                }
            }
            for request in pending where !used.contains(request.sessionID) {
                let key = sessionKey(source, request.sessionID)
                result.append(AgentWalker(id: key, source: source, mood: .needsYou, sessionID: request.sessionID, title: request.project))
                used.insert(request.sessionID)
            }
            for (key, event) in latestEvents.sorted(by: { $0.key < $1.key }) {
                guard !mine.contains(where: { $0.id == event.sessionID }),
                      !result.contains(where: { $0.id == key }), unread(key, event.at) else { continue }
                result.append(AgentWalker(id: key, source: source, mood: event.kind == .done ? .finished : .needsYou,
                                          sessionID: event.sessionID, title: event.project, completedAt: event.at, eventAt: event.at))
            }
        }
        return result.sorted {
            if $0.source != $1.source { return $0.source == "codex" }
            return $0.id < $1.id
        }
    }
}

struct AgentParadeLane: View {
    let walkers: [AgentWalker]
    var effects = true
    var onSelect: (AgentWalker) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let height: CGFloat = 22
    static let roverSize: CGFloat = 22
    static let minimumSlot: CGFloat = 30
    private var animating: Bool { effects && !reduceMotion && walkers.contains { !$0.stopped } }
    private var orderedWalkers: [AgentWalker] {
        // Keep requests visible when a busy wing needs horizontal scrolling.
        func priority(_ walker: AgentWalker) -> Int {
            walker.mood == .needsYou ? 0 : walker.mood == .finished ? 1 : 2
        }
        return walkers.sorted {
            priority($0) == priority($1) ? $0.id < $1.id : priority($0) < priority($1)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, CGFloat(walkers.count) * Self.minimumSlot)
            ScrollView(.horizontal, showsIndicators: false) {
                TimelineView(.animation(minimumInterval: 1 / 15, paused: !animating)) { context in
                    let time = animating ? context.date.timeIntervalSinceReferenceDate : 0
                    HStack(spacing: 0) {
                        ForEach(orderedWalkers) { walker in
                            let slot = width / CGFloat(max(walkers.count, 1))
                            let step = Self.position(id: walker.id, width: slot, time: time,
                                                     moving: animating && !walker.stopped, working: walker.mood == .walking)
                            Button { onSelect(walker) } label: {
                                WalkingRover(walker: walker, facingLeft: step.left, phase: step.phase)
                                    .offset(y: step.bob)
                            }
                            .buttonStyle(.plain).help(walker.label).accessibilityLabel(walker.label)
                            .frame(width: Self.roverSize, height: Self.height)
                            .offset(x: step.x)
                            .frame(width: slot, height: Self.height, alignment: .leading)
                        }
                    }.frame(width: width, height: Self.height)
                }
            }
        }.frame(height: Self.height)
    }

    /// Separate sections keep walking robots from covering parked alert badges.
    /// Stable seeds avoid a different position each time the model refreshes.
    static func position(id: String, width: CGFloat, time: Double, moving: Bool, working: Bool) -> (x: CGFloat, left: Bool, bob: CGFloat, phase: CGFloat) {
        let travel = max(0, width - roverSize - 6)
        guard moving else { return (travel / 2, false, 0, 0) }
        let seed = Double(id.utf8.reduce(UInt64(0)) { ($0 &* 31 &+ UInt64($1)) % 997 }) / 997
        let speed = working ? 18.0 : 8.0
        let cycle = (time * speed / max(1, Double(travel)) + seed * 2).truncatingRemainder(dividingBy: 2)
        let x = cycle < 1 ? cycle : 2 - cycle
        return (CGFloat(x) * travel, cycle >= 1, -CGFloat(abs(sin(time * 8 + seed))) * 0.7,
                CGFloat((time * speed / 10).truncatingRemainder(dividingBy: 1)))
    }
}

private struct WalkingRover: View {
    let walker: AgentWalker
    let facingLeft: Bool
    let phase: CGFloat

    var body: some View {
        Group {
            if let image = RoverSprites.image(source: walker.source, mood: walker.mood, step: phase >= 0.5) {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                RoverBody(palette: walker.source == "codex" ? .codex : .claude)
                    .overlay(RoverEyes(lookingUp: walker.stopped))
            }
        }
        .frame(width: AgentParadeLane.roverSize, height: AgentParadeLane.roverSize)
        .scaleEffect(x: facingLeft ? -1 : 1, y: 1)
        .overlay(alignment: .topTrailing) {
            if walker.stopped {
                Image(systemName: walker.mood == .needsYou ? "exclamationmark" : "checkmark")
                    .font(.system(size: 6, weight: .black)).foregroundStyle(.black)
                    .frame(width: 9, height: 9)
                    .background(walker.mood == .needsYou ? Color.yellow : .green, in: Circle())
                    .overlay(Circle().stroke(.black, lineWidth: 1))
                    .offset(x: 4, y: 0)
            }
        }
        .contentShape(Rectangle())
    }
}

/// Draw the detailed vector artwork once per pose, then move cached sprites.
/// Repainting dozens of tiny gradients every frame wastes CPU on a persistent UI.
@MainActor
private enum RoverSprites {
    private static var cache: [String: NSImage] = [:]

    static func image(source: String, mood: AgentWalker.Mood, step: Bool) -> NSImage? {
        let stopped = mood == .needsYou || mood == .finished
        let pose = mood == .needsYou ? "attention" : mood == .finished ? "done" : "walking"
        let step = !stopped && step
        let key = source + pose + (step ? "1" : "0")
        if let cached = cache[key] { return cached }
        let artwork = ZStack {
            RoverBody(palette: source == "codex" ? .codex : .claude, treadPhase: step ? 0.5 : 0)
            RoverEyes(lookingUp: stopped)
                .rotationEffect(.degrees(mood == .needsYou ? -10 : mood == .finished ? 7 : 0), anchor: UnitPoint(x: 0.5, y: 0.44))
        }.frame(width: 160, height: 160)
        let renderer = ImageRenderer(content: artwork)
        renderer.scale = 2
        guard let image = renderer.nsImage else { return nil }
        cache[key] = image
        return image
    }
}
