import Foundation

enum ClaudeBridgeError: LocalizedError {
    case existingStatusLine

    var errorDescription: String? {
        switch self {
        case .existingStatusLine:
            return tr("Claude already has a status line. I didn't overwrite it.")
        }
    }
}

enum ClaudeUsageProvider {
    static func load() throws -> UsageSnapshot {
        let snapshots = [try? loadBridgeSnapshot(), try? loadClaudeDesktopSnapshot()].compactMap { $0 }
        guard let newest = snapshots.max(by: { $0.fetchedAt < $1.fetchedAt }) else {
            throw UsageParseError.missingRateLimits
        }
        return newest
    }

    private static func loadBridgeSnapshot() throws -> UsageSnapshot {
        let data = try Data(contentsOf: AppPaths.claudeSnapshot)
        var snapshot = try JSONDecoder().decode(UsageSnapshot.self, from: data)
        guard !snapshot.windows.isEmpty,
              snapshot.fetchedAt <= Date().addingTimeInterval(60),
              snapshot.windows.allSatisfy({ $0.usedPercent.isFinite && (0...100).contains($0.usedPercent) })
        else { throw UsageParseError.malformedPayload }
        snapshot.origin = "Claude Code"
        return snapshot
    }

    /// Claude Desktop keeps recent plan percentages locally. This is only a
    /// fallback: the Claude Code status line remains the authoritative source
    /// for exact reset timestamps.
    static func loadClaudeDesktopSnapshot(now: Date = Date()) throws -> UsageSnapshot {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Claude/plan-usage-history.json")
        let data = try Data(contentsOf: url)
        return try parseClaudeDesktopHistory(data, now: now)
    }

    static func parseClaudeDesktopHistory(_ data: Data, now: Date = Date()) throws -> UsageSnapshot {
        guard data.count <= 4 * 1_024 * 1_024,
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = (root["version"] as? NSNumber)?.intValue,
              [1, 2].contains(version),
              let entries = root["samples"] as? [[String: Any]]
        else { throw UsageParseError.malformedPayload }

        let latest = entries.compactMap { entry -> (Date, [String: Any])? in
            guard let milliseconds = (entry["t"] as? NSNumber)?.doubleValue,
                  milliseconds.isFinite, milliseconds > 0 else { return nil }
            let values = version == 1 ? entry : (entry["u"] as? [String: Any] ?? [:])
            return (Date(timeIntervalSince1970: milliseconds / 1_000), values)
        }.max(by: { $0.0 < $1.0 })

        guard let latest, now.timeIntervalSince(latest.0) >= -60, now.timeIntervalSince(latest.0) < 30 * 60 else {
            throw UsageParseError.missingRateLimits
        }
        let definitions: [(key: String, label: String, minutes: Int)] = [
            ("fh", "5 hours", 300),
            ("sd", "7 days", 10_080),
            ("so", "Opus · 7 days", 10_080),
            ("sn", "Sonnet · 7 days", 10_080)
        ]
        let windows = definitions.compactMap { definition -> UsageWindow? in
            guard let number = latest.1[definition.key] as? NSNumber,
                  number.doubleValue.isFinite else { return nil }
            return UsageWindow(
                id: "claude-desktop-\(definition.key)",
                label: definition.label,
                usedPercent: min(100, max(0, number.doubleValue)),
                resetsAt: nil,
                durationMinutes: definition.minutes
            )
        }
        guard !windows.isEmpty else { throw UsageParseError.missingRateLimits }
        return UsageSnapshot(source: .claude, windows: windows, fetchedAt: latest.0, plan: nil, origin: "Claude Desktop")
    }

    static func loadSession() -> SessionInfo? {
        guard let data = try? Data(contentsOf: AppPaths.claudeSession) else { return nil }
        return try? JSONDecoder().decode(SessionInfo.self, from: data)
    }

    private static let flag = "--claude-bridge"
    private static var command: String { "\"\(AgentConfig.executable)\" \(flag)" }

    static func isBridgeConfigured(at url: URL = AgentConfig.claudeSettingsURL) -> Bool {
        let line = (try? AgentConfig.readJSON(url))?["statusLine"] as? [String: Any]
        return line?["command"] as? String == command
    }

    static func installBridge(at url: URL = AgentConfig.claudeSettingsURL) throws {
        var settings = try AgentConfig.readJSON(url)
        if let existing = (settings["statusLine"] as? [String: Any])?["command"] {
            if existing as? String == command { return }
            guard (existing as? String)?.hasSuffix(flag) == true else { throw ClaudeBridgeError.existingStatusLine }
        }
        settings["statusLine"] = ["type": "command", "command": command, "refreshInterval": 30]
        try AgentConfig.writeJSON(settings, to: url, backup: true)
    }
}

enum ClaudeBridgeRunner {
    static func run() -> Int32 {
        do {
            let input = FileHandle.standardInput.readDataToEndOfFile()
            let object = try JSONSerialization.jsonObject(with: input)
            // Per-session model, cost and line counts for the sessions panel.
            if let payload = object as? [String: Any] {
                let now = Int64(Date().timeIntervalSince1970 * 1000)
                try? AgentSessions.update { AgentSessions.applyStatusLine(&$0, payload, now: now) }
            }
            // Session details arrive even before the first rate-limit reading.
            if let session = UsageParser.parseClaudeSession(object), let data = try? JSONEncoder().encode(session) {
                try? AppPaths.writePrivately(data, to: AppPaths.claudeSession)
            }
            let snapshot = try UsageParser.parseClaudeStatusLine(object)
            try AppPaths.writePrivately(try JSONEncoder().encode(snapshot), to: AppPaths.claudeSnapshot)

            let summary = snapshot.windows.prefix(2).map {
                "\($0.displayLabel): \(UsageFormatting.percent($0.usedPercent))"
            }.joined(separator: " · ")
            FileHandle.standardOutput.write(Data("Claude \(summary)\n".utf8))
            return 0
        } catch UsageParseError.missingRateLimits {
            FileHandle.standardOutput.write(Data((tr("Claude: limits available after the first reply") + "\n").utf8))
            return 0
        } catch {
            FileHandle.standardError.write(Data("Agent Notch bridge: \(error.localizedDescription)\n".utf8))
            return 1
        }
    }
}
