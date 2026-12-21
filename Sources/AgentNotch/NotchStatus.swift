import Foundation

/// The one thing the notch says at a glance: whatever matters most right now.
struct NotchStatus: Equatable {
    enum Kind: Equatable { case idle, working, done, failed, question, needsYou }
    enum Target: Hashable { case session(String), request(UUID), chat(UUID) }

    var kind = Kind.idle
    var title = ""
    var detail = ""
    /// Where a click on it leads.
    var target: Target?

    /// Something an agent is doing or has to say, wherever it runs.
    struct Item: Equatable {
        var target: Target
        var kind: Kind
        var name: String
        var activity: String?
        /// When it entered this state, in Unix milliseconds.
        var at: Int64
    }

    /// A finished task is announced ahead of work in progress for this long.
    static let announceMs: Int64 = 20_000

    static func summarize(_ items: [Item], now: Int64) -> NotchStatus {
        func rank(_ item: Item) -> Int? {
            switch item.kind {
            case .needsYou: return 0
            case .question: return 1
            case .failed: return 2
            case .done: return now - item.at < announceMs ? 3 : 5
            case .working: return 4
            case .idle: return nil
            }
        }
        let ranked = items.compactMap { item in rank(item).map { (rank: $0, item: item) } }
            .sorted { ($0.rank, -$0.item.at) < ($1.rank, -$1.item.at) }
        guard let first = ranked.first else { return NotchStatus(title: tr("Idle")) }
        let same = ranked.filter { $0.rank == first.rank }.map(\.item)
        let name = same.count > 1 ? "\(first.item.name) +\(same.count - 1)" : first.item.name
        var status = NotchStatus(kind: first.item.kind, detail: name, target: first.item.target)
        switch first.item.kind {
        case .needsYou: status.title = tr("Needs you")
        case .question: status.title = tr("Question")
        case .failed: status.title = tr("Stopped")
        case .done: status.title = tr("Finished")
        case .working:
            if same.count > 1 {
                status.title = tr("%d working", same.count)
                status.detail = same.map(\.name).joined(separator: ", ")
            } else {
                status.title = first.item.name
                status.detail = first.item.activity ?? tr("working")
            }
        case .idle: break
        }
        return status
    }
}

/// What a session means to the person watching it. Finished work only counts
/// until it has been seen.
extension AgentSession {
    /// A working session that has said nothing for this long was abandoned.
    static let quietMs: Int64 = 30 * 60 * 1000

    func notchKind(unread: Bool, now: Int64) -> NotchStatus.Kind {
        switch state {
        case .waiting: return isBlocked ? .needsYou : unread ? .question : .idle
        case .working: return now - updatedAt < Self.quietMs ? .working : .idle
        case .done: return unread ? .done : .idle
        case .failed: return unread ? .failed : .idle
        case .idle: return .idle
        }
    }
}
