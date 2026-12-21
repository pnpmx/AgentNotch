import Foundation

/// Reads and edits the agents' own configuration: default model and effort,
/// and the hooks that report activity. Only keys AgentNotch owns are touched.
struct AgentModelOption: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let efforts: [String]
}

struct AgentConfiguration: Equatable, Sendable {
    var model = ""
    var effort = ""
    var models: [AgentModelOption] = []
    var hooksInstalled = false
    var controlsInstalled = false

    var selectedModel: AgentModelOption? { models.first { $0.id == model } ?? models.first }
}

enum AgentConfigError: LocalizedError, Equatable {
    case malformed, notifyInUse, invalid, inlineHooks

    var errorDescription: String? {
        switch self {
        case .malformed: return tr("Couldn't read the agent's settings file.")
        case .notifyInUse: return tr("Codex already runs another notify program; it was not replaced.")
        case .invalid: return tr("That value isn't supported.")
        case .inlineHooks: return tr("Codex has inline hooks. Move them to hooks.json before connecting controls.")
        }
    }
}

enum AgentConfig {
    static let claudeModels: [(id: String, name: String)] = [
        ("", "Default"), ("opus", "Opus"), ("sonnet", "Sonnet"), ("haiku", "Haiku"), ("fable", "Fable")
    ]
    static let claudeEfforts = ["low", "medium", "high", "xhigh"]

    static func hookCommand(source: String) -> String {
        "\"\(Bundle.main.executableURL?.path ?? "AgentNotch")\" \(AgentEvents.flag) \(source)"
    }

    static func requestCommand(source: String) -> String {
        let path = Bundle.main.executableURL?.path ?? "AgentNotch"
        return "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "' \(RequestBroker.flag) \(source)"
    }

    static func controlsPresent(_ settings: [String: Any], source: String) -> Bool {
        let hooks = settings["hooks"] as? [String: Any] ?? [:]
        let events = source == "claude" ? ["PermissionRequest", "PreToolUse"] : ["PermissionRequest"]
        return events.allSatisfy { event in
            (hooks[event] as? [[String: Any]] ?? []).contains { group in
                let matcher = group["matcher"] as? String ?? ""
                let matches = event == "PreToolUse" ? matcher == "^AskUserQuestion$" : matcher.isEmpty || matcher == "*"
                return matches && (group["hooks"] as? [[String: Any]] ?? []).contains {
                    ($0["command"] as? String) == requestCommand(source: source)
                        && ($0["async"] as? Bool) != true && ($0["timeout"] as? Int ?? 0) >= 130
                }
            }
        }
    }

    static var codexHooksURL: URL { codexDirectory.appendingPathComponent("hooks.json") }

    static func hasInlineHooks(_ toml: String) -> Bool {
        toml.range(of: #"(?m)^\s*(?:\[\[?hooks(?:\.|\])|hooks\s*=)"#, options: .regularExpression) != nil
    }

    /// Replaces only our synchronous request handlers. A shared group may also
    /// contain another program; retain that program and all group metadata.
    static func installControls(source: String, at url: URL, command: String? = nil) throws {
        guard ["claude", "codex"].contains(source) else { throw AgentConfigError.invalid }
        let exists = FileManager.default.fileExists(atPath: url.path)
        if source == "codex", !exists {
            let config = url.deletingLastPathComponent().appendingPathComponent("config.toml")
            if let text = try? String(contentsOf: config, encoding: .utf8), hasInlineHooks(text) { throw AgentConfigError.inlineHooks }
        }
        let original = exists ? try Data(contentsOf: url) : nil
        var settings = try readJSON(url)
        if settings["hooks"] != nil && !(settings["hooks"] is [String: Any]) { throw AgentConfigError.malformed }
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        let events = source == "claude" ? ["PermissionRequest", "PreToolUse"] : ["PermissionRequest"]
        for event in events {
            if hooks[event] != nil && !(hooks[event] is [[String: Any]]) { throw AgentConfigError.malformed }
            var groups: [[String: Any]] = []
            for var group in hooks[event] as? [[String: Any]] ?? [] {
                guard let handlers = group["hooks"] as? [[String: Any]] else { throw AgentConfigError.malformed }
                let retained = handlers.filter { handler in
                    guard let value = handler["command"] as? String else { return true }
                    // Anchored to our executable and exact CLI suffix, not an
                    // arbitrary occurrence of the flag inside a shell script.
                    let pattern = #"^(?:'[^\n]*[/]AgentNotch'|\"[^\n]*[/]AgentNotch\"|AgentNotch) --agent-request "# + source + "$"
                    return value.range(of: pattern, options: .regularExpression) == nil
                }
                if !retained.isEmpty { group["hooks"] = retained; groups.append(group) }
            }
            var group: [String: Any] = ["hooks": [["type": "command", "command": command ?? requestCommand(source: source), "timeout": 130]]]
            if event == "PreToolUse" { group["matcher"] = "^AskUserQuestion$" }
            groups.append(group)
            hooks[event] = groups
        }
        settings["hooks"] = hooks
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys])
        if data == original { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let original {
            let backup = url.deletingLastPathComponent().appendingPathComponent("\(url.lastPathComponent).agentnotch-backup-\(UUID())")
            try original.write(to: backup, options: .withoutOverwriting)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
        }
        let current = FileManager.default.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
        guard current == original else { throw AgentConfigError.malformed }
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    // MARK: Claude Code

    static var claudeSettingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    static func readJSON(_ url: URL) throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        guard let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] else {
            throw AgentConfigError.malformed
        }
        return object
    }

    static func writeJSON(_ object: [String: Any], to url: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    /// Prompts and tool calls feed live activity; notifications and stops alerts.
    static let claudeHookEvents = ["UserPromptSubmit", "PreToolUse", "Notification", "Stop"]

    static func claudeHookPresent(_ settings: [String: Any], _ event: String) -> Bool {
        let hooks = settings["hooks"] as? [String: Any] ?? [:]
        return (hooks[event] as? [[String: Any]] ?? []).contains { group in
            (group["hooks"] as? [[String: Any]] ?? []).contains {
                ($0["command"] as? String)?.contains(AgentEvents.flag) == true
            }
        }
    }

    static func claudeHooksPresent(_ settings: [String: Any]) -> Bool {
        claudeHookEvents.allSatisfy { claudeHookPresent(settings, $0) }
    }

    static func claudeConfiguration(at url: URL = claudeSettingsURL) -> AgentConfiguration {
        let settings = (try? readJSON(url)) ?? [:]
        return AgentConfiguration(
            model: settings["model"] as? String ?? "",
            effort: settings["effortLevel"] as? String ?? "",
            models: claudeModels.map { AgentModelOption(id: $0.id, name: $0.name, efforts: claudeEfforts) },
            hooksInstalled: claudeHooksPresent(settings))
    }

    /// Empty strings remove the key, restoring Claude Code's default.
    static func setClaudeDefaults(model: String?, effort: String?, at url: URL = claudeSettingsURL) throws {
        var settings = try readJSON(url)
        if let model {
            guard claudeModels.contains(where: { $0.id == model }) else { throw AgentConfigError.invalid }
            settings["model"] = model.isEmpty ? nil : model
        }
        if let effort {
            guard effort.isEmpty || claudeEfforts.contains(effort) else { throw AgentConfigError.invalid }
            settings["effortLevel"] = effort.isEmpty ? nil : effort
        }
        try writeJSON(settings, to: url)
    }

    static func installClaudeHooks(command: String = hookCommand(source: "claude"), at url: URL = claudeSettingsURL) throws {
        var settings = try readJSON(url)
        guard !claudeHooksPresent(settings) else { return }
        if FileManager.default.fileExists(atPath: url.path) {
            let stamp = Int(Date().timeIntervalSince1970)
            let backup = url.deletingLastPathComponent().appendingPathComponent("settings.agentnotch-backup-\(stamp).json")
            try? FileManager.default.copyItem(at: url, to: backup)
        }
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        let hook: [String: Any] = ["type": "command", "command": command, "async": true, "timeout": 10]
        for event in claudeHookEvents where !claudeHookPresent(settings, event) {
            var groups = hooks[event] as? [[String: Any]] ?? []
            groups.append(["matcher": "*", "hooks": [hook]])
            hooks[event] = groups
        }
        settings["hooks"] = hooks
        try writeJSON(settings, to: url)
    }

    // MARK: Codex

    static var codexDirectory: URL {
        if let home = ProcessInfo.processInfo.environment["CODEX_HOME"], !home.isEmpty {
            return URL(fileURLWithPath: home, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true)
    }

    private static func topLevelEnd(_ lines: [String]) -> Int {
        lines.firstIndex { $0.trimmingCharacters(in: .whitespaces).hasPrefix("[") } ?? lines.count
    }

    private static func keyLine(_ lines: [String], _ key: String) -> Int? {
        lines[..<topLevelEnd(lines)].firstIndex { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix(key) else { return false }
            return trimmed.dropFirst(key.count).trimmingCharacters(in: .whitespaces).hasPrefix("=")
        }
    }

    static func tomlGet(_ text: String, _ key: String) -> String? {
        let lines = text.components(separatedBy: "\n")
        guard let index = keyLine(lines, key), let range = lines[index].range(of: "=") else { return nil }
        var value = lines[index][range.upperBound...].trimmingCharacters(in: .whitespaces)
        if let comment = value.range(of: " #") { value = String(value[..<comment.lowerBound]) }
        return value.trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
    }

    /// Sets or removes (nil) a top-level key, keeping comments and tables.
    static func tomlSet(_ text: String, _ key: String, _ value: String?) -> String {
        var lines = text.isEmpty ? [] : text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        switch (keyLine(lines, key), value) {
        case let (index?, value?): lines[index] = "\(key) = \(value)"
        case let (index?, nil): lines.remove(at: index)
        case let (nil, value?):
            var at = topLevelEnd(lines)
            while at > 0 && lines[at - 1].trimmingCharacters(in: .whitespaces).isEmpty { at -= 1 }
            lines.insert("\(key) = \(value)", at: at)
        case (nil, nil): break
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func codexModels(in directory: URL = codexDirectory) -> [AgentModelOption] {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("models_cache.json")),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = root["models"] as? [[String: Any]] else { return [] }
        return models.compactMap { model in
            guard model["visibility"] as? String == "list", let slug = model["slug"] as? String else { return nil }
            let efforts = (model["supported_reasoning_levels"] as? [[String: Any]] ?? []).compactMap { $0["effort"] as? String }
            return AgentModelOption(id: slug, name: model["display_name"] as? String ?? slug, efforts: efforts)
        }
    }

    static func codexConfiguration() -> AgentConfiguration {
        let text = (try? String(contentsOf: codexDirectory.appendingPathComponent("config.toml"), encoding: .utf8)) ?? ""
        return AgentConfiguration(
            model: tomlGet(text, "model") ?? "",
            effort: tomlGet(text, "model_reasoning_effort") ?? "",
            models: codexModels(),
            hooksInstalled: tomlGet(text, "notify")?.contains(AgentEvents.flag) == true)
    }

    static func isSafeIdentifier(_ value: String) -> Bool {
        !value.isEmpty && value.count <= 80
            && value.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || "-_.:".unicodeScalars.contains($0) }
            && value.allSatisfy(\.isASCII)
    }

    static func setCodexDefaults(model: String?, effort: String?) throws {
        let url = codexDirectory.appendingPathComponent("config.toml")
        var text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        for (key, value) in [("model", model), ("model_reasoning_effort", effort)] {
            guard let value else { continue }
            guard value.isEmpty || isSafeIdentifier(value) else { throw AgentConfigError.invalid }
            text = tomlSet(text, key, value.isEmpty ? nil : "\"\(value)\"")
        }
        try FileManager.default.createDirectory(at: codexDirectory, withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    static func codexNotifyLine(executable: String) -> String {
        func literal(_ s: String) -> String { s.contains("'") ? "\"\(s.replacingOccurrences(of: "\"", with: "\\\""))\"" : "'\(s)'" }
        return "[\([executable, AgentEvents.flag, "codex"].map(literal).joined(separator: ", "))]"
    }

    static func installingCodexNotify(in text: String, executable: String) throws -> String {
        switch tomlGet(text, "notify") {
        case let existing? where existing.contains(AgentEvents.flag): return text
        case .some: throw AgentConfigError.notifyInUse // Codex runs one notify program; keep the user's.
        case nil: return tomlSet(text, "notify", codexNotifyLine(executable: executable))
        }
    }

    static func installCodexNotify() throws {
        let url = codexDirectory.appendingPathComponent("config.toml")
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let updated = try installingCodexNotify(in: text, executable: Bundle.main.executableURL?.path ?? "AgentNotch")
        guard updated != text else { return }
        try FileManager.default.createDirectory(at: codexDirectory, withIntermediateDirectories: true)
        try updated.write(to: url, atomically: true, encoding: .utf8)
    }
}
