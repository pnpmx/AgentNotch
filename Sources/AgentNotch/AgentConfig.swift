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
    /// Live activity and alerts.
    var hooksInstalled = false
    /// Connected by an earlier version, or this agent can now report more.
    var hooksOutdated = false
    /// Approving and answering from the notch.
    var controlsInstalled = false

    var selectedModel: AgentModelOption? { models.first { $0.id == model } ?? models.first }
    var isConnected: Bool { hooksInstalled && controlsInstalled }
}

enum AgentConfigError: LocalizedError, Equatable {
    case malformed, notifyInUse, invalid, inlineHooks, changed, notInstalled

    var errorDescription: String? {
        switch self {
        case .malformed: return tr("Couldn't read the agent's settings file.")
        case .notifyInUse: return tr("Codex already runs another notify program; it was not replaced.")
        case .invalid: return tr("That value isn't supported.")
        case .inlineHooks: return tr("Codex has inline hooks. Move them to hooks.json before connecting controls.")
        case .changed: return tr("The settings file changed while saving. Nothing was overwritten; try again.")
        case .notInstalled: return tr("Move AgentNotch to Applications and open it from there first.")
        }
    }
}

enum AgentConfig {
    static let claudeModels: [(id: String, name: String)] = [
        ("", "Default"), ("opus", "Opus"), ("sonnet", "Sonnet"), ("haiku", "Haiku"), ("fable", "Fable")
    ]
    static let claudeEfforts = ["low", "medium", "high", "xhigh"]

    static var executable: String { Bundle.main.executableURL?.path ?? "AgentNotch" }

    /// Agents keep this path in their settings. Opened straight from a disk
    /// image or a download, macOS runs the app from a place that disappears.
    static func requirePermanentLocation(_ path: String = executable) throws {
        if path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/") { throw AgentConfigError.notInstalled }
    }

    private static func command(_ flag: String, _ source: String) -> String {
        "'" + executable.replacingOccurrences(of: "'", with: "'\\''") + "' \(flag) \(source)"
    }
    static func hookCommand(source: String) -> String { command(AgentEvents.flag, source) }
    static func requestCommand(source: String) -> String { command(RequestBroker.flag, source) }

    /// The executable of a handler that AgentNotch installed, or nil for
    /// anything else. Anchored to the whole command, so a user's own script
    /// that merely mentions the flag is never taken for ours.
    static func ownedExecutable(_ command: String?, flag: String, source: String) -> String? {
        guard let command, command.hasSuffix(" \(flag) \(source)") else { return nil }
        var path = String(command.dropLast(" \(flag) \(source)".count))
        if let quote = path.first, quote == "'" || quote == "\"" {
            guard path.count > 2, path.last == quote else { return nil }
            path = String(path.dropFirst().dropLast())
            if quote == "'" { path = path.replacingOccurrences(of: "'\\''", with: "'") }
        }
        guard !path.contains("\n"), path == executable || path == "AgentNotch" || path.hasSuffix("/AgentNotch") else { return nil }
        return path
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

    /// Replaces only our own handlers for one event. A shared group may also
    /// contain another program; that program and the group's settings stay.
    private static func replaceHandlers(in hooks: inout [String: Any], event: String, flag: String, source: String,
                                        with group: [String: Any]?) throws {
        if hooks[event] != nil && !(hooks[event] is [[String: Any]]) { throw AgentConfigError.malformed }
        var groups: [[String: Any]] = []
        for var existing in hooks[event] as? [[String: Any]] ?? [] {
            guard let handlers = existing["hooks"] as? [[String: Any]] else { throw AgentConfigError.malformed }
            let retained = handlers.filter { ownedExecutable($0["command"] as? String, flag: flag, source: source) == nil }
            if retained.count == handlers.count { groups.append(existing) }
            else if !retained.isEmpty { existing["hooks"] = retained; groups.append(existing) }
        }
        if let group { groups.append(group) }
        hooks[event] = groups.isEmpty ? nil : groups
    }

    private static func editHooks(at url: URL, _ change: (inout [String: Any]) throws -> Void) throws {
        let original = try ConfigFile.read(url)
        var settings = try parse(original)
        if settings["hooks"] != nil && !(settings["hooks"] is [String: Any]) { throw AgentConfigError.malformed }
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        try change(&hooks)
        // Already as it should be: leave the file, and its formatting, alone.
        if NSDictionary(dictionary: hooks).isEqual(to: settings["hooks"] as? [String: Any] ?? [:]) { return }
        settings["hooks"] = hooks
        try ConfigFile.write(encode(settings), to: url, replacing: original, backup: true)
    }

    static func installControls(source: String, at url: URL, command: String? = nil) throws {
        guard ["claude", "codex"].contains(source) else { throw AgentConfigError.invalid }
        if source == "codex", !FileManager.default.fileExists(atPath: url.path) {
            let config = url.deletingLastPathComponent().appendingPathComponent("config.toml")
            if hasInlineHooks(try ConfigFile.readText(config)) { throw AgentConfigError.inlineHooks }
        }
        try editHooks(at: url) { hooks in
            for event in source == "claude" ? ["PermissionRequest", "PreToolUse"] : ["PermissionRequest"] {
                var group: [String: Any] = ["hooks": [["type": "command", "command": command ?? requestCommand(source: source), "timeout": 130]]]
                if event == "PreToolUse" { group["matcher"] = "^AskUserQuestion$" }
                try replaceHandlers(in: &hooks, event: event, flag: RequestBroker.flag, source: source, with: group)
            }
        }
    }

    // MARK: Claude Code

    static var claudeSettingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    private static func parse(_ data: Data?) throws -> [String: Any] {
        guard let data else { return [:] }
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw AgentConfigError.malformed }
        return object
    }

    private static func encode(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    static func readJSON(_ url: URL) throws -> [String: Any] { try parse(ConfigFile.read(url)) }

    static func writeJSON(_ object: [String: Any], to url: URL, backup: Bool = false) throws {
        try ConfigFile.write(encode(object), to: url, replacing: ConfigFile.read(url), backup: backup)
    }

    /// Prompts and tool calls feed live activity; the rest are alerts.
    static let claudeHookEvents = ["UserPromptSubmit", "PreToolUse", "Notification", "Stop"]
    /// Turns that end in an error, with Esc, or with the session itself. An
    /// older Claude Code doesn't know these names, so it isn't given them.
    static let claudeEndingEvents = ["StopFailure", "Interrupt", "SessionEnd"]
    static let endingEventsVersion = [2, 1, 335]

    static func hookEvents(claudeVersion: [Int]?) -> [String] {
        guard let claudeVersion, !claudeVersion.lexicographicallyPrecedes(endingEventsVersion) else { return claudeHookEvents }
        return claudeHookEvents + claudeEndingEvents
    }

    /// "2.1.353 (Claude Code)" → [2, 1, 353]
    static func parseVersion(_ text: String) -> [Int]? {
        let parts = text.prefix { $0.isNumber || $0 == "." }.split(separator: ".").compactMap { Int($0) }
        return parts.count == 3 ? parts : nil
    }

    /// Starts `claude --version`; call off the main thread.
    static func installedClaudeVersion() -> [Int]? {
        guard let executable = AgentExecutable.find("claude") else { return nil }
        let process = Process(), output = Pipe()
        process.executableURL = executable
        process.arguments = ["--version"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + 10) { if process.isRunning { process.terminate() } }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return parseVersion(String(decoding: data, as: UTF8.self))
    }

    static func claudeHookPresent(_ settings: [String: Any], _ event: String,
                                  exists: (String) -> Bool = FileManager.default.isExecutableFile) -> Bool {
        let hooks = settings["hooks"] as? [String: Any] ?? [:]
        return (hooks[event] as? [[String: Any]] ?? []).contains { group in
            (group["hooks"] as? [[String: Any]] ?? []).contains {
                ownedExecutable($0["command"] as? String, flag: AgentEvents.flag, source: "claude").map(exists) == true
            }
        }
    }

    static func claudeConfiguration(at url: URL = claudeSettingsURL, version: [Int]? = nil,
                                    exists: (String) -> Bool = FileManager.default.isExecutableFile) -> AgentConfiguration {
        let settings = (try? readJSON(url)) ?? [:]
        let model = settings["model"] as? String ?? ""
        let installed = claudeHookEvents.allSatisfy { claudeHookPresent(settings, $0, exists: exists) }
        return AgentConfiguration(
            model: model,
            effort: claudeEffort(settings, model: model),
            models: claudeModels.map { AgentModelOption(id: $0.id, name: $0.name, efforts: $0.id.isEmpty ? [] : claudeEfforts) },
            hooksInstalled: installed,
            hooksOutdated: installed && !hookEvents(claudeVersion: version).allSatisfy { claudeHookPresent(settings, $0, exists: exists) },
            controlsInstalled: controlsPresent(settings, source: "claude"))
    }

    /// Current models read their effort from their own entry in
    /// `modelSettings` and ignore the top-level `effortLevel`, so the entry is
    /// what has to change. It is keyed by full name, not by alias.
    static func canonicalModel(_ model: String, settings: [String: Any]) -> String? {
        let newest = ["opus": "claude-opus-5-5", "sonnet": "claude-sonnet-5-5", "haiku": "claude-haiku-5-5", "fable": "claude-fable-5-2"]
        let name = model.replacingOccurrences(of: "[1m]", with: "")
        guard let known = newest[name] else { return name.hasPrefix("claude-") ? name : nil }
        // Claude Code adds entries for newer models than this build knows.
        func version(_ id: String) -> [Int]? {
            let parts = id.dropFirst("claude-\(name)-".count).split(separator: "-").map { Int($0) }
            guard id.hasPrefix("claude-\(name)-"), !parts.isEmpty, parts.allSatisfy({ ($0 ?? 1000) < 1000 }) else { return nil }
            return parts.compactMap { $0 }
        }
        let saved = (settings["modelSettings"] as? [String: Any] ?? [:]).keys
        return ([known] + saved).filter { version($0) != nil }.max { version($0)!.lexicographicallyPrecedes(version($1)!) }
    }

    static func claudeEffort(_ settings: [String: Any], model: String) -> String {
        guard let name = canonicalModel(model, settings: settings) else { return "" }
        return ((settings["modelSettings"] as? [String: Any])?[name] as? [String: Any])?["effortLevel"] as? String ?? ""
    }

    /// Empty strings remove the key, restoring Claude Code's default.
    static func setClaudeDefaults(model: String?, effort: String?, at url: URL = claudeSettingsURL) throws {
        var settings = try readJSON(url)
        if let model {
            guard claudeModels.contains(where: { $0.id == model }) else { throw AgentConfigError.invalid }
            settings["model"] = model.isEmpty ? nil : model
        }
        if let effort {
            guard effort.isEmpty || claudeEfforts.contains(effort),
                  let name = canonicalModel(settings["model"] as? String ?? "", settings: settings) else { throw AgentConfigError.invalid }
            if settings["modelSettings"] != nil && !(settings["modelSettings"] is [String: Any]) { throw AgentConfigError.malformed }
            var models = settings["modelSettings"] as? [String: Any] ?? [:]
            var entry = models[name] as? [String: Any] ?? [:]
            entry["effortLevel"] = effort.isEmpty ? nil : effort
            models[name] = entry.isEmpty ? nil : entry
            settings["modelSettings"] = models.isEmpty ? nil : models
        }
        try writeJSON(settings, to: url)
    }

    static func installClaudeHooks(command: String = hookCommand(source: "claude"), at url: URL = claudeSettingsURL,
                                   version: [Int]? = nil) throws {
        let wanted = hookEvents(claudeVersion: version)
        try editHooks(at: url) { hooks in
            for event in claudeHookEvents + claudeEndingEvents {
                var handler: [String: Any] = ["type": "command", "command": command]
                // Claude Code is about to exit; a background hook might not run.
                if event == "SessionEnd" { handler["timeout"] = 5 }
                else { handler["async"] = true; handler["timeout"] = 10 }
                try replaceHandlers(in: &hooks, event: event, flag: AgentEvents.flag, source: "claude",
                                    with: wanted.contains(event) ? ["matcher": "*", "hooks": [handler]] : nil)
            }
        }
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
            hooksInstalled: notifyExecutable(text).map(FileManager.default.isExecutableFile) == true,
            controlsInstalled: controlsPresent((try? readJSON(codexHooksURL)) ?? [:], source: "codex"))
    }

    static func isSafeIdentifier(_ value: String) -> Bool {
        !value.isEmpty && value.count <= 80
            && value.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || "-_.:".unicodeScalars.contains($0) }
            && value.allSatisfy(\.isASCII)
    }

    static func setCodexDefaults(model: String?, effort: String?) throws {
        let url = codexDirectory.appendingPathComponent("config.toml")
        let original = try ConfigFile.read(url)
        var text = try ConfigFile.readText(url)
        for (key, value) in [("model", model), ("model_reasoning_effort", effort)] {
            guard let value else { continue }
            guard value.isEmpty || isSafeIdentifier(value) else { throw AgentConfigError.invalid }
            text = tomlSet(text, key, value.isEmpty ? nil : "\"\(value)\"")
        }
        try ConfigFile.write(Data(text.utf8), to: url, replacing: original, backup: false)
    }

    static func codexNotifyLine(executable: String) -> String {
        func literal(_ s: String) -> String { s.contains("'") ? "\"\(s.replacingOccurrences(of: "\"", with: "\\\""))\"" : "'\(s)'" }
        return "[\([executable, AgentEvents.flag, "codex"].map(literal).joined(separator: ", "))]"
    }

    /// The program in our own `notify` line, or nil if it is someone else's.
    static func notifyExecutable(_ text: String) -> String? {
        guard let value = tomlGet(text, "notify"), value.contains(AgentEvents.flag),
              let match = value.range(of: #"[^'"\[]*/AgentNotch(?=['"])"#, options: .regularExpression) else { return nil }
        return String(value[match])
    }

    static func installingCodexNotify(in text: String, executable: String) throws -> String {
        switch tomlGet(text, "notify") {
        case let existing? where existing.contains(AgentEvents.flag):
            return notifyExecutable(text) == executable ? text : tomlSet(text, "notify", codexNotifyLine(executable: executable))
        case .some: throw AgentConfigError.notifyInUse // Codex runs one notify program; keep the user's.
        case nil: return tomlSet(text, "notify", codexNotifyLine(executable: executable))
        }
    }

    static func installCodexNotify() throws {
        let url = codexDirectory.appendingPathComponent("config.toml")
        let original = try ConfigFile.read(url)
        let updated = try installingCodexNotify(in: ConfigFile.readText(url), executable: executable)
        guard Data(updated.utf8) != original else { return }
        try ConfigFile.write(Data(updated.utf8), to: url, replacing: original, backup: true)
    }
}
