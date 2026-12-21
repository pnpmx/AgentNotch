import Foundation

/// Limit alerts and pace projection: thresholds crossed, resets, and when
/// 100% would be reached at the recent pace.
enum LimitAlert: Equatable, Identifiable {
    case threshold(windowID: String, label: String, source: UsageSource, percent: Int)
    case reset(windowID: String, label: String, source: UsageSource)
    /// A window that had run out (95%+) is available again at its reset time.
    case available(windowID: String, label: String, source: UsageSource)

    var id: String {
        switch self {
        case let .threshold(windowID, _, _, percent): return "\(windowID)-\(percent)"
        case let .reset(windowID, _, _): return "\(windowID)-reset"
        case let .available(windowID, _, _): return "\(windowID)-available"
        }
    }

    var windowID: String {
        switch self {
        case let .threshold(windowID, _, _, _), let .reset(windowID, _, _), let .available(windowID, _, _): return windowID
        }
    }

    var text: String {
        switch self {
        case let .threshold(_, label, source, percent):
            return tr("%@ %@ limit at %d%%", source.agentName, label, percent)
        case let .reset(_, label, source):
            return tr("%@ %@ limit has reset", source.agentName, label)
        case let .available(_, label, source):
            return tr("%@ %@ limit is available again", source.agentName, label)
        }
    }
}

extension UsageSource {
    var agentName: String { self == .codex ? "Codex" : "Claude" }
}

struct LimitTracker {
    static let thresholds = [80, 95]
    private static let windowSeconds: TimeInterval = 45 * 60
    private static let minimumSpan: TimeInterval = 5 * 60

    private struct Track {
        var samples: [(Date, Double)] = []
        var resetsAt: Date?
        var notified = 0
        var exhausted = false
        var label = ""
        var source: UsageSource = .claude
    }

    private var tracks: [String: Track] = [:]

    mutating func update(_ snapshot: UsageSnapshot) -> [LimitAlert] {
        let now = snapshot.fetchedAt
        var alerts: [LimitAlert] = []
        for window in snapshot.windows {
            var track = tracks[window.id] ?? Track()
            let last = track.samples.last?.1
            var newPeriod = false
            if let old = track.resetsAt, let new = window.resetsAt, new > old.addingTimeInterval(60) { newPeriod = true }
            if let last, window.usedPercent + 15 < last { newPeriod = true }
            if newPeriod {
                if track.notified > 0 || (last ?? 0) >= 50 {
                    alerts.append(.reset(windowID: window.id, label: window.displayLabel, source: snapshot.source))
                }
                track = Track()
            }
            track.resetsAt = window.resetsAt
            track.label = window.displayLabel
            track.source = snapshot.source
            if window.usedPercent >= 95 { track.exhausted = true }
            if track.samples.last?.0 != now { track.samples.append((now, window.usedPercent)) }
            track.samples.removeAll { now.timeIntervalSince($0.0) > Self.windowSeconds }
            if let level = Self.thresholds.reversed().first(where: { window.usedPercent >= Double($0) && track.notified < $0 }) {
                track.notified = level
                alerts.append(.threshold(windowID: window.id, label: window.displayLabel, source: snapshot.source, percent: level))
            }
            tracks[window.id] = track
        }
        return alerts
    }

    /// Exhausted windows whose reset time has passed; each fires once.
    mutating func dueAvailable(now: Date = Date()) -> [LimitAlert] {
        var alerts: [LimitAlert] = []
        for (id, track) in tracks where track.exhausted && (track.resetsAt.map { $0 <= now } ?? false) {
            tracks[id]?.exhausted = false
            alerts.append(.available(windowID: id, label: track.label, source: track.source))
        }
        return alerts
    }

    /// When the window reaches 100% at the recent pace, if before its reset.
    func projection(for windowID: String) -> Date? {
        guard let track = tracks[windowID], let eta = Self.project(track.samples) else { return nil }
        if let reset = track.resetsAt, eta >= reset { return nil }
        return eta
    }

    static func project(_ samples: [(Date, Double)]) -> Date? {
        guard let first = samples.first, let last = samples.last, samples.count >= 3,
              last.0.timeIntervalSince(first.0) >= minimumSpan, last.1 < 100 else { return nil }
        let n = Double(samples.count)
        let times = samples.map { $0.0.timeIntervalSince(first.0) }
        let meanT = times.reduce(0, +) / n
        let meanP = samples.map(\.1).reduce(0, +) / n
        var numerator = 0.0, denominator = 0.0
        for (t, sample) in zip(times, samples) {
            numerator += (t - meanT) * (sample.1 - meanP)
            denominator += (t - meanT) * (t - meanT)
        }
        guard denominator > 0 else { return nil }
        let perSecond = numerator / denominator
        guard perSecond > 0 else { return nil }
        return last.0.addingTimeInterval((100 - last.1) / perSecond)
    }
}

enum TranscriptCleanup {
    /// Hesitation sounds, per dictation language. One language's hesitation is
    /// another's everyday word: "um" is "a" in Portuguese and "at" in German,
    /// "em" is "in" in Portuguese. Real words such as Spanish "este" stay,
    /// even though people also hesitate with them.
    static let fillers: [String: Set<String>] = [
        "en": ["um", "umm", "uh", "uhm", "erm", "hmm", "mmm"],
        "es": ["eh", "ehh", "ehm", "em", "emm", "mmm", "hmm"],
        "it": ["ehm", "uhm", "mmm", "hmm"],
        "fr": ["euh", "heu", "mmm", "hmm"],
        "de": ["äh", "ähm", "öh", "öhm", "hmm", "mmm"],
        "pt": ["hã", "ahn", "hmm", "mmm"]
    ]

    static func removeFillers(_ text: String, locale: String) -> String {
        guard let fillers = fillers[String(locale.prefix(2)).lowercased()] else { return text }
        let words = text.split(whereSeparator: \.isWhitespace)
        let kept = words.filter { word in
            !fillers.contains(word.trimmingCharacters(in: CharacterSet.alphanumerics.inverted).lowercased())
        }
        guard kept.count < words.count else { return text }
        var result = kept.joined(separator: " ")
        while let first = result.first, ",;.…".contains(first) {
            result = String(result.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        // Only a sentence that lost its opening needs a new capital letter.
        guard kept.first != words.first, let first = result.first else { return result }
        return first.uppercased() + result.dropFirst()
    }
}
