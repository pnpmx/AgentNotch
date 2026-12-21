import AppKit
import AVFoundation
import SwiftUI

@MainActor
enum RequestRegressionTests {
    static func envelope(session: String = "test-session", source: String = "claude", question: Bool = false) -> [String: Any] {
        let input: [String: Any] = question ? ["questions": [[
            "question": "Which checks should run?", "header": "Checks", "multiSelect": true,
            "options": [["label": "Unit tests", "description": "Run the isolated tests."],
                        ["label": "UI checks", "description": "Check the rendered interface."]]]], "metadata": "preserve"]
            : ["file_path": "/projects/aurora/Status.swift", "old_string": "let ready = false", "new_string": "let ready = true"]
        return ["source": source, "payload": ["session_id": session, "cwd": "/projects/aurora",
                                              "hook_event_name": question ? "PreToolUse" : "PermissionRequest",
                                              "tool_name": question ? "AskUserQuestion" : "Edit", "tool_input": input]]
    }

    static func run() async -> [String] {
        var failures: [String] = []
        func check(_ value: Bool, _ message: String) { if !value { failures.append("Requests: " + message) } }
        do {
            let first = AgentRequest.parse(envelope())!
            let second = AgentRequest.parse(envelope())!
            check(first.id != second.id, "Identical requests need distinct identities")
            check(first.sessionID == "test-session", "Claude session identity")
            check(AgentRequest.parse(envelope(source: "codex"))?.sessionID == "codex-test-session", "Codex identity namespace")
            var bad = envelope()
            bad["source"] = "unknown"
            check(AgentRequest.parse(bad) == nil, "Reject unsupported source")
            bad = envelope()
            var payload = bad["payload"] as! [String: Any]
            payload["session_id"] = ""; bad["payload"] = payload
            check(AgentRequest.parse(bad) == nil, "Reject missing identity")
            check(AgentRequest.parse(envelope(source: "codex", question: true)) == nil, "Do not pretend unsupported question protocols work")
            check(first.preview?.lines.map(\.prefix) == ["−", "+"], "Replacement preview")
            check(first.inputText.contains("/projects/aurora/Status.swift"), "Full target stays visible")
            let allow = try JSONSerialization.jsonObject(with: first.response(to: .allow)!) as! [String: Any]
            let specific = allow["hookSpecificOutput"] as! [String: Any]
            check(specific["hookEventName"] as? String == "PermissionRequest", "Approval event contract")
            check((specific["decision"] as? [String: String]) == ["behavior": "allow"], "Allow exactly once without persistent permissions")
            check(first.response(to: .terminal) == Data("{}".utf8), "Fallback has no decision")
            check(first.response(to: .answers([:])) == nil, "No question answers on a permission request")

            let question = AgentRequest.parse(envelope(question: true))!
            check(question.response(to: .allow) == nil, "Questions require an answer")
            check(question.response(to: .answers([:])) == nil, "Incomplete answers must not submit")
            let q = question.questions[0]
            var draft = QuestionDraft()
            check(draft.answer(for: q) == nil, "Never preselect an answer")
            draft.choices = ["UI checks", "Unit tests"]
            check(draft.answer(for: q) == "Unit tests, UI checks", "Multiple selections follow question order")
            draft.usesCustom = true; draft.custom = "  Only lint this time  "
            check(draft.answer(for: q) == "Only lint this time", "Custom reply overrides selections")
            let answered = try JSONSerialization.jsonObject(with: question.response(to: .answers([q.text: "Unit tests"]))!) as! [String: Any]
            let updated = (answered["hookSpecificOutput"] as? [String: Any])?["updatedInput"] as? [String: Any]
            check(updated?["metadata"] as? String == "preserve", "Preserve unchanged tool input fields")
            check(updated?["questions"] != nil && (updated?["answers"] as? [String: String])?[q.text] == "Unit tests", "Answer contract")

            var big = envelope()
            payload = big["payload"] as! [String: Any]
            payload["tool_input"] = ["content": String(repeating: "x", count: 70_000)]
            big["payload"] = payload
            let oversized = AgentRequest.parse(big)!
            check(!oversized.canReview && oversized.response(to: .allow) == nil, "Never approve a truncated request")
            check(oversized.response(to: .terminal) != nil && oversized.response(to: .deny) != nil, "Large request can be declined or returned")
            let preview = ChangePreview.make(tool: "apply_patch", input: ["command": "*** Begin Patch\n-old\n+new\n*** End Patch"])
            check(preview?.lines[1].prefix == "−" && preview?.lines[2].prefix == "+", "Patch colors preserve actual changes")
            check(ChangePreview.make(tool: "Write", input: ["content": String(repeating: "line\n", count: 500)])?.shortened == true, "Bound preview length explicitly")

            let directory = URL(fileURLWithPath: "/tmp/an-tests-" + String(UUID().uuidString.prefix(8)), isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: directory) }
            let settings = directory.appendingPathComponent("settings.json")
            let original: [String: Any] = ["permissions": ["allow": ["Read"]], "hooks": ["PermissionRequest": [[
                "matcher": "Bash", "custom": "keep", "hooks": [
                    ["type": "command", "command": "'/old/AgentNotch' --agent-request claude"],
                    ["type": "command", "command": "say keep-me"]]]]]]
            try AgentConfig.writeJSON(original, to: settings)
            try AgentConfig.installControls(source: "claude", at: settings)
            let installed = try Data(contentsOf: settings)
            try AgentConfig.installControls(source: "claude", at: settings)
            check(try Data(contentsOf: settings) == installed, "Install is idempotent")
            let config = try AgentConfig.readJSON(settings)
            check(AgentConfig.controlsPresent(config, source: "claude"), "Installed synchronous handlers detected")
            let groups = (config["hooks"] as! [String: Any])["PermissionRequest"] as! [[String: Any]]
            check(groups.count == 2 && groups[0]["custom"] as? String == "keep", "Keep mixed group metadata")
            check((groups[0]["hooks"] as? [[String: String]])?.first?["command"] == "say keep-me", "Never remove another handler")
            check((config["permissions"] as? [String: [String]])?["allow"] == ["Read"], "Keep existing agent permission settings")
            check(try FileManager.default.contentsOfDirectory(atPath: directory.path).contains { $0.contains("backup") }, "Backup before editing")
            let codexSettings = directory.appendingPathComponent("hooks.json")
            check(AgentConfig.hasInlineHooks("[[hooks.PermissionRequest]]\n"), "Detect inline hooks before adding overriding file")
            check(!AgentConfig.hasInlineHooks("# [hooks]\nmodel = 'test'\n"), "Ignore commented hook declarations")
            let tomlSettings = directory.appendingPathComponent("config.toml")
            try Data("[hooks]\n".utf8).write(to: tomlSettings)
            do { try AgentConfig.installControls(source: "codex", at: codexSettings); check(false, "Shadowed existing inline hooks") } catch {}
            try FileManager.default.removeItem(at: tomlSettings)
            try AgentConfig.installControls(source: "codex", at: codexSettings)
            check(AgentConfig.controlsPresent(try AgentConfig.readJSON(codexSettings), source: "codex"), "Codex handler installation")
            try Data("[]".utf8).write(to: settings)
            do { try AgentConfig.installControls(source: "claude", at: settings); check(false, "Malformed config overwritten") } catch {}
            check(try String(contentsOf: settings, encoding: .utf8) == "[]", "Malformed config remains unchanged")

            let box = RequestTestBox()
            let socket = directory.appendingPathComponent("r.sock")
            let broker = RequestBroker(lifetime: 3) { box.set($0) }
            try broker.start(at: socket)
            defer { broker.stop() }
            let attrs = try FileManager.default.attributesOfItem(atPath: socket.path)
            check((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600, "Socket is owner-only")
            let rival = RequestBroker { _ in }
            do { try rival.start(at: socket); check(false, "Second broker stole active socket"); rival.stop() } catch {}
            let data = try JSONSerialization.data(withJSONObject: envelope())
            let one = Task.detached { RequestBroker.exchange(data, at: socket) }
            let two = Task.detached { RequestBroker.exchange(data, at: socket) }
            for _ in 0..<100 { if box.get().count == 2 { break }; try await Task.sleep(for: .milliseconds(10)) }
            let queued = box.get()
            check(queued.count == 2, "Concurrent identical hooks both queue")
            if queued.count == 2 {
                broker.reply(id: queued[0].id, .allow)
                broker.reply(id: queued[0].id, .allow) // stale double click
                try await Task.sleep(for: .milliseconds(80))
                check(box.get().count == 1 && box.get()[0].id == queued[1].id, "Stale click cannot approve the next card")
                broker.reply(id: queued[1].id, .deny)
            }
            let responses = await [one.value, two.value].compactMap { $0 }.compactMap { String(data: $0, encoding: .utf8) }
            check(responses.count == 2 && responses.contains { $0.contains("allow") } && responses.contains { $0.contains("deny") }, "Independent end-to-end decisions")

            let disconnected = Task.detached { RequestBroker.exchange(data, at: socket, timeout: 0.15) }
            _ = await disconnected.value
            try await Task.sleep(for: .milliseconds(80))
            check(box.get().isEmpty, "Disconnected hook disappears")
            let waiting = Task.detached { RequestBroker.exchange(data, at: socket) }
            let fallback = await waiting.value
            try await Task.sleep(for: .milliseconds(30))
            check(fallback == Data("{}".utf8) && box.get().isEmpty, "Expired request returns to terminal without approval")
            let malformed = Task.detached { RequestBroker.exchange(Data("{bad}".utf8), at: socket) }
            check(await malformed.value == nil, "Malformed socket input closes safely")
            let shutdown = Task.detached { RequestBroker.exchange(data, at: socket) }
            for _ in 0..<100 { if !box.get().isEmpty { break }; try await Task.sleep(for: .milliseconds(10)) }
            broker.stop()
            check(await shutdown.value == Data("{}".utf8), "Shutdown releases pending hooks")
            check(RequestBroker.exchange(data, at: socket) == nil, "Absent app returns immediately")

            let model = AppModel()
            model.requests = [question]
            model.panelTab = .sessions
            model.isExpanded = true
            check(model.acceptsNotchKeyboard, "Question allows ordinary typing")
            let panel = NotchPanelController(model: model, show: false)
            try await Task.sleep(for: .milliseconds(120))
            check(panel.frame.height > 300 && panel.frame.height < 700, "Question card fits notch window")
            let expandedHeight = panel.frame.height
            model.isExpanded = false
            try await Task.sleep(for: .milliseconds(120))
            check(!model.acceptsNotchKeyboard && panel.frame.height < 60 && panel.frame.height < expandedHeight - 200,
                  "Collapse releases keyboard and returns to the slim usage strip")
            for cue: SoundEffects.Cue in [.attention, .success] {
                let wave = SoundEffects.wave(cue)
                let player = try AVAudioPlayer(data: wave)
                check(player.duration > 0.2 && player.duration < 0.6, "Generated sound decodes with bounded duration")
            }
        } catch { failures.append("Requests: unexpected error \(error)") }
        print("Request, controls and sound checks: \(failures.isEmpty ? "passed" : "failed")")
        return failures
    }
}

private final class RequestTestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [AgentRequest] = []
    func set(_ value: [AgentRequest]) { lock.lock(); requests = value; lock.unlock() }
    func get() -> [AgentRequest] { lock.lock(); defer { lock.unlock() }; return requests }
}
