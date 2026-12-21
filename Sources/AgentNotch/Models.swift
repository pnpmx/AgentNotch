import Foundation

enum UsageSource: String, Codable, Sendable {
    case codex
    case claude
}

struct UsageWindow: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let label: String
    let usedPercent: Double
    let resetsAt: Date?
    let durationMinutes: Int?
}

struct UsageSnapshot: Codable, Equatable, Sendable {
    let source: UsageSource
    let windows: [UsageWindow]
    let fetchedAt: Date
    let plan: String?
    var origin: String? = nil

    var primary: UsageWindow? { windows.first }

    /// Usage barely moves while no agent runs, so an older reading is still a
    /// good one. After this long it is shown dimmed, with its age.
    static let freshFor: TimeInterval = 30 * 60
    func isStale(at now: Date = Date()) -> Bool { now.timeIntervalSince(fetchedAt) > Self.freshFor }

    func ageLabel(at now: Date = Date()) -> String {
        let seconds = max(0, now.timeIntervalSince(fetchedAt))
        return seconds < 90 ? tr("Updated just now") : tr("Updated %@ ago", UsageFormatting.duration(seconds))
    }
}

extension UsageWindow {
    /// A window whose reset time has passed starts again from zero, even
    /// before the agent reports a new reading.
    func percent(at now: Date = Date()) -> Double {
        if let resetsAt, resetsAt <= now { return 0 }
        return usedPercent
    }
}

/// Live Claude Code session details from the status line.
struct SessionInfo: Codable, Equatable, Sendable {
    let model: String
    let effort: String?
    let costUSD: Double?
    let contextPercent: Double?
    let project: String
    let updatedAt: Date
}

enum AgentEffort {
    /// English label used as the translation key.
    static func label(_ effort: String) -> String {
        switch effort {
        case "none": return "None"
        case "minimal": return "Minimal"
        case "low": return "Low"
        case "medium": return "Medium"
        case "high": return "High"
        case "xhigh": return "Extra high"
        case "max": return "Max"
        default: return effort
        }
    }
}

enum UsageParseError: LocalizedError {
    case malformedPayload
    case missingRateLimits

    var errorDescription: String? {
        switch self {
        case .malformedPayload:
            return tr("The response contains no valid JSON.")
        case .missingRateLimits:
            return tr("The response includes no usage limits.")
        }
    }
}

enum SpeechState: Equatable {
    case idle
    case preparing
    case listening
    case transcribing
    case failed(String)

    var shortLabel: String {
        switch self {
        case .idle: return tr("Hold Space")
        case .preparing: return tr("Preparing…")
        case .listening: return tr("Listening…")
        case .transcribing: return tr("Transcribing…")
        case .failed: return tr("Voice error")
        }
    }
}

enum AppVersion {
    static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
}

enum AppPaths {
    /// Tests and previews point this at a temporary folder.
    static let overrideKey = "AGENTNOTCH_SUPPORT_DIR"

    static var supportDirectory: URL {
        if let path = ProcessInfo.processInfo.environment[overrideKey], path.hasPrefix("/") {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/AgentNotch", isDirectory: true)
    }

    static var claudeSnapshot: URL {
        supportDirectory.appendingPathComponent("claude-usage.json")
    }

    static var claudeSession: URL {
        supportDirectory.appendingPathComponent("claude-session.json")
    }

    static var agentSessions: URL {
        supportDirectory.appendingPathComponent("agent-sessions.json")
    }

    static var stats: URL {
        supportDirectory.appendingPathComponent("stats.json")
    }

    static var agentEvents: URL {
        supportDirectory.appendingPathComponent("agent-events.json")
    }

    static var workspace: URL {
        supportDirectory.appendingPathComponent("workspace.json")
    }

    /// Replaces a file in one step, readable only by its owner throughout.
    static func writePrivately(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        guard rename(temporary.path, url.path) == 0 else {
            try? FileManager.default.removeItem(at: temporary)
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
