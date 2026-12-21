import Foundation

struct QuestionDraft: Equatable {
    var choices: Set<String> = []
    var custom = ""
    var usesCustom = false

    func answer(for question: AgentRequest.Question) -> String? {
        let text = usesCustom ? custom.trimmingCharacters(in: .whitespacesAndNewlines)
            : question.options.filter { choices.contains($0.label) }.map(\.label).joined(separator: ", ")
        guard !text.isEmpty, text.utf8.count <= 8192 else { return nil }
        return text
    }
}

/// A live interaction, held only in memory for the lifetime of its hook connection.
/// The local UUID identifies an invocation, never a project or a tool name.
struct AgentRequest: Identifiable, Equatable {
    enum Kind { case permission, question }
    struct Question: Identifiable, Equatable {
        struct Option: Identifiable, Equatable {
            let label: String
            let detail: String
            var id: String { label }
        }
        let text: String
        let options: [Option]
        let multiple: Bool
        var id: String { text }
    }
    enum Reply { case allow, deny, terminal, answers([String: String]) }

    let id: UUID
    let source: String
    let sessionID: String
    let cwd: String
    let tool: String
    let kind: Kind
    let input: Data
    let questions: [Question]
    let detail: ToolDetail
    let expiresAt: Date
    let terminal: TerminalLocation?

    var agentName: String { source == "codex" ? "Codex" : "Claude" }
    var project: String { AgentEvents.projectName(cwd).nilIfEmpty ?? agentName }
    var inputText: String { String(decoding: input, as: UTF8.self) }
    var preview: ChangePreview? { detail.change }
    // Large requests can still be handed back to the terminal, but never approved
    // from an incomplete on-screen representation.
    var canReview: Bool { input.count <= 65_536 }

    static func parse(_ envelope: [String: Any], now: Date = Date(), lifetime: TimeInterval = 120) -> AgentRequest? {
        guard let source = envelope["source"] as? String, ["claude", "codex"].contains(source),
              let payload = envelope["payload"] as? [String: Any],
              let session = payload["session_id"] as? String, !session.isEmpty, session.utf8.count <= 512,
              let cwd = payload["cwd"] as? String, cwd.hasPrefix("/"), cwd.utf8.count <= 4096,
              let tool = payload["tool_name"] as? String, !tool.isEmpty, tool.utf8.count <= 512,
              let arguments = payload["tool_input"] as? [String: Any],
              let input = try? JSONSerialization.data(withJSONObject: arguments, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { return nil }
        let kind: Kind
        var questions: [Question] = []
        if payload["hook_event_name"] as? String == "PermissionRequest" {
            // These require more than a plain permission decision. Keep their
            // dedicated agent dialogs unless we handle the full answer contract.
            guard !["AskUserQuestion", "ExitPlanMode"].contains(tool) else { return nil }
            kind = .permission
        } else if source == "claude", payload["hook_event_name"] as? String == "PreToolUse", tool == "AskUserQuestion" {
            guard let raw = arguments["questions"] as? [[String: Any]], (1...4).contains(raw.count) else { return nil }
            for item in raw {
                guard let text = item["question"] as? String, !text.isEmpty,
                      let options = item["options"] as? [[String: Any]], (2...8).contains(options.count) else { return nil }
                guard item["multiSelect"] == nil || item["multiSelect"] is Bool else { return nil }
                let multiple = item["multiSelect"] as? Bool ?? false
                var choices: [Question.Option] = []
                for option in options {
                    guard let label = option["label"] as? String, !label.isEmpty,
                          let detail = option["description"] as? String else { return nil }
                    choices.append(.init(label: label, detail: detail))
                }
                guard Set(choices.map(\.label)).count == choices.count else { return nil }
                questions.append(.init(text: text, options: choices, multiple: multiple))
            }
            guard Set(questions.map(\.text)).count == questions.count else { return nil }
            kind = .question
        } else { return nil }
        let terminal = (envelope["terminal"] as? [String: Any])
            .flatMap { try? JSONSerialization.data(withJSONObject: $0) }
            .flatMap { try? JSONDecoder().decode(TerminalLocation.self, from: $0) }
        return AgentRequest(id: UUID(), source: source, sessionID: source == "codex" ? "codex-\(session)" : session,
                            cwd: cwd, tool: tool, kind: kind, input: input, questions: questions,
                            detail: input.count <= 65_536 ? ToolDetail.make(tool: tool, input: arguments) : ToolDetail(),
                            expiresAt: now.addingTimeInterval(lifetime), terminal: terminal)
    }

    /// The agents' documented hook output. A fallback is deliberately an empty
    /// object: the agent retains its normal permission/interactive behavior.
    func response(to reply: Reply) -> Data? {
        let output: [String: Any]
        switch reply {
        case .terminal: output = [:]
        case .allow, .deny:
            guard kind == .permission else { return nil }
            let allow: Bool
            if case .allow = reply { allow = true } else { allow = false }
            guard !allow || canReview else { return nil }
            var decision: [String: Any] = ["behavior": allow ? "allow" : "deny"]
            if !allow { decision["message"] = "Denied by the user in AgentNotch." }
            output = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
        case .answers(let answers):
            guard kind == .question, canReview, Set(answers.keys) == Set(questions.map(\.text)),
                  answers.values.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.utf8.count <= 8192 }),
                  var updated = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any] else { return nil }
            updated["answers"] = answers
            output = ["hookSpecificOutput": ["hookEventName": "PreToolUse", "permissionDecision": "allow", "updatedInput": updated]]
        }
        return try? JSONSerialization.data(withJSONObject: output, options: [.sortedKeys])
    }
}

/// A tool call laid out for a person: the command or the change first, then
/// every other argument by name, so nothing about the request is hidden.
struct ToolDetail: Equatable {
    struct Field: Equatable { let name: String; let value: String }
    var command: String?
    /// What the agent says the command is for. Its words, not a guarantee.
    var purpose: String?
    var change: ChangePreview?
    var fields: [Field] = []

    static func make(tool: String, input: [String: Any]) -> ToolDetail {
        var detail = ToolDetail()
        var shown: Set<String> = []
        if let change = ChangePreview.make(tool: tool, input: input) {
            detail.change = change
            switch change.kind {
            case .replacement: shown = ["file_path", "old_string", "new_string"]
            case .contents: shown = ["file_path", "content"]
            case .patch: shown = tool == "apply_patch" ? ["command"] : ["proposedChanges"]
            }
        } else if let command = input["command"] as? String {
            detail.command = command
            shown = ["command"]
        }
        if detail.command != nil, let purpose = input["description"] as? String {
            detail.purpose = purpose
            shown.insert("description")
        }
        detail.fields = input.keys.filter { !shown.contains($0) }.sorted().map { .init(name: $0, value: text(input[$0]!)) }
        return detail
    }

    private static func text(_ value: Any) -> String {
        if let string = value as? String { return string }
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes])
        else { return String(describing: value) }
        return String(decoding: data, as: UTF8.self)
    }
}

/// Shows the proposed tool arguments; does not read or execute project files.
struct ChangePreview: Equatable {
    enum Kind { case replacement, contents, patch }
    struct Line: Equatable {
        let prefix: String
        let text: String
    }
    let kind: Kind
    let path: String
    let lines: [Line]
    let shortened: Bool

    /// Codex file changes: one diff per file.
    private static func patch(_ changes: Any?) -> String? {
        guard let changes = changes as? [[String: Any]], !changes.isEmpty else { return nil }
        let diffs = changes.compactMap { change in (change["diff"] as? String).map { (change["path"] as? String ?? "") + "\n" + $0 } }
        return diffs.count == changes.count ? diffs.joined(separator: "\n\n") : nil
    }

    static func make(tool: String, input: [String: Any]) -> ChangePreview? {
        let kind: Kind
        var lines: [Line] = []
        let path = input["file_path"] as? String ?? ""
        if tool == "Edit", let old = input["old_string"] as? String, let new = input["new_string"] as? String {
            kind = .replacement
            // A replacement is a fragment, not a whole-file diff. Preserve every
            // character and its ordering, including trailing empty lines.
            lines = old.components(separatedBy: "\n").map { .init(prefix: "−", text: $0) }
                + new.components(separatedBy: "\n").map { .init(prefix: "+", text: $0) }
        } else if tool == "Write", let content = input["content"] as? String {
            kind = .contents
            lines = content.components(separatedBy: "\n").map { .init(prefix: "+", text: $0) }
        } else if let patch = tool == "apply_patch" ? input["command"] as? String : patch(input["proposedChanges"]) {
            kind = .patch
            lines = patch.components(separatedBy: "\n").map { line in
                let prefix = line.first.map(String.init) ?? ""
                return ["+", "-"].contains(prefix)
                    ? .init(prefix: prefix == "-" ? "−" : "+", text: String(line.dropFirst()))
                    : .init(prefix: " ", text: line)
            }
        } else { return nil }
        let shortened = lines.count > 160 || lines.contains { $0.text.count > 500 }
        return ChangePreview(kind: kind, path: path,
                             lines: lines.prefix(160).map { .init(prefix: $0.prefix, text: String($0.text.prefix(500))) },
                             shortened: shortened)
    }
}
