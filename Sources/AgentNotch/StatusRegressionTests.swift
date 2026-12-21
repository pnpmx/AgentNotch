import Foundation

/// What the notch says, and when: the behaviour people rely on to look away.
@MainActor
enum StatusRegressionTests {
    static func run() async -> [String] {
        var failures: [String] = []
        func check(_ condition: Bool, _ message: String) { if !condition { failures.append("Status: " + message) } }
        func hook(_ sessions: inout AgentSessions.Sessions, _ event: String, _ extra: [String: Any] = [:], at now: Int64) -> TaskSummary? {
            AgentSessions.applyClaudeHook(&sessions, ["session_id": "s", "hook_event_name": event, "cwd": "/w/app"].merging(extra) { $1 }, now: now)
        }

        // A turn that ends while agents still work in the background isn't finished.
        var sessions: AgentSessions.Sessions = [:]
        _ = hook(&sessions, "UserPromptSubmit", ["prompt": "Audit everything"], at: 1_000)
        let agents: [String: Any] = ["last_assistant_message": "Two agents are on it.",
                                     "background_tasks": [["type": "subagent", "status": "running"], ["type": "workflow", "status": "running"], ["type": "shell", "command": "npm run dev"]]]
        check(hook(&sessions, "Stop", agents, at: 2_000) == nil, "Background agents delay the end of the task")
        check(sessions["s"]?.state == .working && sessions["s"]?.background == 2 && sessions["s"]?.completedAt == nil, "Still working, and says why")
        check(AgentEvents.fromClaudeHook(["hook_event_name": "Stop"].merging(agents) { $1 }, at: 1) == nil, "No alert before the work is done")
        _ = hook(&sessions, "UserPromptSubmit", ["prompt": "<task-notification>"], at: 3_000)
        check(sessions["s"]?.lastPrompt == "Audit everything" && sessions["s"]?.startedAt == 1_000, "An agent reporting back continues the same task")
        let done = hook(&sessions, "Stop", ["last_assistant_message": "All done.", "background_tasks": [[String: Any]]()], at: 61_000)
        check(done?.durationSecs == 60 && sessions["s"]?.state == .done, "The whole task is measured once it really ends")
        check(hook(&sessions, "Stop", ["background_tasks": [["type": "shell"]]], at: 62_000) != nil, "A dev server left running doesn't keep a task open")

        // Hooks are separate processes and can finish out of order.
        _ = hook(&sessions, "PreToolUse", ["tool_name": "Bash", "tool_input": ["command": "ls"]], at: 61_500)
        check(sessions["s"]?.state == .done, "A late tool call can't reopen a finished task")
        _ = hook(&sessions, "PreToolUse", ["tool_name": "Bash", "agent_id": "a"], at: 63_000)
        check(sessions["s"]?.state == .done, "A subagent's tool call can't either")

        // A reply that ends with a question is waiting for an answer.
        _ = hook(&sessions, "Stop", ["last_assistant_message": "It works.\n\nShip it to staging?"], at: 70_000)
        check(sessions["s"]?.state == .waiting && sessions["s"]?.question == "Ship it to staging?" && sessions["s"]?.isBlocked == false, "Closing question detected")
        check(sessions["s"]?.completedAt == 70_000, "The task still counts as finished")
        for (text, question) in [("Done. **Want me to deploy it?**", "Want me to deploy it?"), ("Why? Because it was null.", nil), ("```\nx ? y : z?\n```", nil),
                                 ("¿Lo subo a producción?", "¿Lo subo a producción?"), ("- Keep it\n- Drop it?", "Drop it?"), ("", nil)] as [(String, String?)] {
            check(AgentText.trailingQuestion(text) == question, "Question in \(text.debugDescription): \(AgentText.trailingQuestion(text) ?? "none")")
        }
        check(AgentEvents.fromCodexNotify(#"{"type":"agent-turn-complete","last-assistant-message":"Ready. Merge it?"}"#, at: 1)?.kind == .question, "Codex questions too")
        _ = hook(&sessions, "Notification", ["notification_type": "idle_prompt"], at: 130_000)
        check(sessions["s"]?.isBlocked == false, "Not answering for a minute isn't a new reason to interrupt")
        check(AgentEvents.fromClaudeHook(["hook_event_name": "Notification", "notification_type": "idle_prompt"], at: 1) == nil, "…nor a second alert")

        // The other ways a turn can end.
        _ = hook(&sessions, "UserPromptSubmit", at: 140_000)
        _ = hook(&sessions, "Interrupt", ["source": "user"], at: 141_000)
        check(sessions["s"]?.state == .idle && sessions["s"]?.activity == nil, "Esc stops the notch too")
        _ = hook(&sessions, "UserPromptSubmit", at: 142_000)
        _ = hook(&sessions, "StopFailure", ["error": "rate_limit", "last_assistant_message": "API Error: Rate limit reached"], at: 143_000)
        check(sessions["s"]?.state == .failed && sessions["s"]?.failure == "API Error: Rate limit reached", "An error is not left as working")
        _ = hook(&sessions, "SessionEnd", ["reason": "other"], at: 144_000)
        check(sessions["s"]?.ended == true, "A closed session is marked as such")
        AgentSessions.prune(&sessions, now: 144_000 + AgentSessions.endedExpiryMs)
        check(sessions.isEmpty, "…and forgotten after an hour")
        _ = hook(&sessions, "SessionEnd", at: 145_000)
        check(sessions.isEmpty, "Closing an unknown session doesn't create one")

        // One message, the most important one.
        func item(_ id: String, _ kind: NotchStatus.Kind, at: Int64 = 0, activity: String? = nil) -> NotchStatus.Item {
            .init(target: .session(id), kind: kind, name: id, activity: activity, at: at)
        }
        let now: Int64 = 1_000_000
        check(NotchStatus.summarize([], now: now).kind == .idle, "Nothing to say")
        let one = NotchStatus.summarize([item("aurora", .working, activity: "editing a.ts")], now: now)
        check(one.title == "aurora" && one.detail == "editing a.ts", "One agent: its name and what it does")
        check(NotchStatus.summarize([item("a", .working), item("b", .working)], now: now).title == tr("%d working", 2), "Several agents are counted")
        check(NotchStatus.summarize([item("a", .working), item("b", .done, at: now - 5_000)], now: now).kind == .done, "News comes before work in progress")
        check(NotchStatus.summarize([item("a", .working), item("b", .done, at: now - 60_000)], now: now).kind == .working, "…but only while it is news")
        let urgent = NotchStatus.summarize([item("a", .question), item("b", .needsYou, at: 1), item("c", .needsYou, at: 2)], now: now)
        check(urgent.kind == .needsYou && urgent.target == .session("c") && urgent.detail == "c +1", "A blocked agent comes first")

        // Lists and badges.
        let model = AppModel()
        let real = Int64(Date().timeIntervalSince1970 * 1000)
        func session(_ id: String, _ state: AgentSession.State, minutesAgo: Int64 = 0) -> AgentSession {
            var s = AgentSession(id: id, now: real - minutesAgo * 60_000)
            s.project = id; s.enter(state, at: s.updatedAt)
            return s
        }
        var closed = session("closed", .working); closed.ended = true
        var gone = session("gone", .working); gone.terminal = TerminalLocation(tty: "/dev/ttys001", pid: 99_999_999)
        check(gone.terminal?.isAlive == false && TerminalLocation(pid: getpid()).isAlive && TerminalLocation().isAlive, "A closed terminal is noticed")
        model.sessions = [session("old", .done, minutesAgo: 90), session("recent", .done), session("busy", .working), session("blocked", .waiting), closed]
        check(model.listedSessions.map(\.id) == ["blocked", "busy", "recent"], "Listed by need: \(model.listedSessions.map(\.id))")
        check(model.badgeCount == 1, "Only what needs attention is counted")
        model.agentEvents = [AgentEvent(source: "claude", kind: .done, message: "", project: "old", at: real, sessionID: "old"),
                             AgentEvent(source: "claude", kind: .done, message: "", project: "x", at: real, sessionID: "nobody")]
        check(model.badgeCount == 2, "An event without a visible session can't leave a badge that never clears")
        check(model.listedSessions.contains { $0.id == "old" }, "News keeps a session in view")
        model.markRead(model.sessions[0])
        check(!model.listedSessions.contains { $0.id == "old" } && model.badgeCount == 1, "Reading it clears it")
        let request = AgentRequest.parse(RequestRegressionTests.envelope(session: "blocked"))!
        model.requests = [request]
        check(model.badgeCount == 1, "A request and its session are one thing")
        model.refreshStatus()
        check(model.status.target == .request(request.id), "The notch leads to the request")
        model.installed = ["claude"]
        check(model.limitSources == [.claude], "No row for an agent that isn't installed")
        let chat = model.workspace.create(source: "codex")
        model.openWorkspace(.chat(chat.id))
        check(model.workspaceOpen && model.workspace.selectedID == chat.id && !model.isExpanded, "A chat opens in its window")
        let interrupted = AgentConversation(record: ConversationRecord(source: "codex", cwd: "/tmp"))
        interrupted.busy = true
        interrupted.receive(["method": "turn/completed", "params": ["turn": ["status": "interrupted"]]])
        check(interrupted.record.completedAt == nil, "Stopping a turn is not finishing it")

        // The whole request is visible, whatever the tool.
        let shell = ToolDetail.make(tool: "Bash", input: ["command": "rm -rf build", "description": "Clean", "dangerouslyDisableSandbox": true])
        check(shell.command == "rm -rf build" && shell.purpose == "Clean" && shell.fields.map(\.name) == ["dangerouslyDisableSandbox"], "Every argument is shown")
        let odd = ToolDetail.make(tool: "Edit", input: ["file_path": "/a", "old_string": "1", "new_string": "2", "content": "hidden", "replace_all": true])
        check(odd.fields.map(\.name) == ["content", "replace_all"], "An unexpected argument can't hide behind the preview")
        let codex = ToolDetail.make(tool: "x", input: ["proposedChanges": [["path": "/a", "diff": "-1\n+2"]], "reason": "why"])
        check(codex.change?.lines.map(\.prefix) == [" ", "−", "+"] && codex.fields.map(\.name) == ["reason"], "Codex changes read as a diff")

        check(Markdown.parse("# Title\n\nText **bold**\nmore\n\n1. One\n   still one\n- Two\n\n```swift\nlet a = 1\n\n# no\n```\n| A | B |\n|---|---|\n| 1 | 2 |\n---\n> Quote") == [
            .heading(1, "Title"), .paragraph("Text **bold**\nmore"), .item(marker: "1.", text: "One still one", indent: 0), .item(marker: "•", text: "Two", indent: 0),
            .code(language: "swift", text: "let a = 1\n\n# no"), .table([["A", "B"], ["1", "2"]]), .rule, .quote("Quote")], "Markdown blocks")
        check(Markdown.parse("```\nunfinished") == [.code(language: "", text: "unfinished")], "A reply still being written")
        check(String(Markdown.inline("a [x](file:///etc/passwd) [y](https://a.b)").characters) == "a x y"
              && Markdown.inline("[x](file:///etc/passwd)").runs.allSatisfy { $0.link == nil }, "Only web links are clickable")
        check(ToolGroup.label("Bash\n{\"command\":\"npm test\"}") == tr("running %@", "npm test"), "Steps read as actions")

        do { try await files(check) } catch { failures.append("Status: \(error)") }
        print("Status, storage and connection checks: \(failures.isEmpty ? "passed" : "failed")")
        return failures
    }

    private static func files(_ check: (Bool, String) -> Void) async throws {
        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent("agentnotch-files-\(UUID())")
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: directory) }

        // Many hooks at once, with a reader looking all the time.
        let shared = directory.appendingPathComponent("shared.json")
        try LockedFile.update(shared, as: [String: Int].self, default: [:]) { $0["n"] = 0 }
        let reader = Task.detached { () -> Int in
            var torn = 0
            while !Task.isCancelled {
                if let data = try? Data(contentsOf: shared), (try? JSONDecoder().decode([String: Int].self, from: data)) == nil { torn += 1 }
                await Task.yield()
            }
            return torn
        }
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<8 { group.addTask { for _ in 0..<25 { try? LockedFile.update(shared, as: [String: Int].self, default: [:]) { $0["n", default: 0] += 1 } } } }
        }
        reader.cancel()
        check(await reader.value == 0, "A reader never sees half a file")
        check(try JSONDecoder().decode([String: Int].self, from: Data(contentsOf: shared))["n"] == 200, "No update is lost")
        check((try manager.attributesOfItem(atPath: shared.path)[.posixPermissions] as? NSNumber)?.intValue == 0o600, "Shared files are private")
        try Data("{broken".utf8).write(to: shared)
        try LockedFile.update(shared, as: [String: Int].self, default: [:]) { $0["n"] = 1 }
        check(try String(contentsOf: shared.appendingPathExtension("damaged"), encoding: .utf8) == "{broken", "Unreadable data is kept, not erased")

        // One damaged chat, and what the next save does to it.
        let storage = directory.appendingPathComponent("workspace.json")
        let good = String(decoding: try JSONEncoder().encode(ConversationRecord(source: "claude", cwd: "/w")), as: UTF8.self)
        try Data("[\(good),{\"source\":5}]".utf8).write(to: storage)
        let workspace = AgentWorkspace(storage: storage)
        check(workspace.conversations.count == 1 && manager.fileExists(atPath: storage.path + ".damaged"), "One unreadable chat doesn't take the rest")
        let chat = workspace.create(source: "claude")
        workspace.rename(chat, to: "  Plans  ")
        check(chat.record.title == "Plans", "Rename")
        try chat.prepareDirectory()
        workspace.delete(chat)
        check(workspace.conversations.count == 1 && !manager.fileExists(atPath: chat.record.cwd), "Delete removes an empty private folder")
        let project = workspace.create(source: "claude", cwd: directory.path)
        workspace.delete(project)
        check(manager.fileExists(atPath: directory.path), "Delete never touches a project folder")
        workspace.stop()

        // Settings that belong to other programs.
        let target = directory.appendingPathComponent("dotfiles.json"), link = directory.appendingPathComponent("settings.json")
        try Data(#"{"model":"opus","modelSettings":{"claude-opus-5-9":{"autoCompactWindow":1}}}"#.utf8).write(to: target)
        try manager.setAttributes([.posixPermissions: 0o640], ofItemAtPath: target.path)
        try manager.createSymbolicLink(at: link, withDestinationURL: target)
        try AgentConfig.setClaudeDefaults(model: nil, effort: "high", at: link)
        check((try manager.attributesOfItem(atPath: link.path)[.type] as? FileAttributeType) == .typeSymbolicLink, "A linked settings file stays linked")
        check((try manager.attributesOfItem(atPath: target.path)[.posixPermissions] as? NSNumber)?.intValue == 0o640, "…and keeps its permissions")
        let entry = (try AgentConfig.readJSON(link)["modelSettings"] as? [String: Any])?["claude-opus-5-9"] as? [String: Any]
        check(entry?["effortLevel"] as? String == "high" && entry?["autoCompactWindow"] as? Int == 1, "Effort goes where current models read it, beside what is there")
        check(AgentConfig.canonicalModel("sonnet", settings: [:]) == "claude-sonnet-5-5" && AgentConfig.canonicalModel("", settings: [:]) == nil, "Model names")
        try AgentConfig.installClaudeHooks(command: "'/A/AgentNotch' --agent-event claude", at: link, version: [2, 1, 353])
        let text = try String(contentsOf: target, encoding: .utf8)
        check(text.contains("\"Interrupt\"") && text.contains("\"SessionEnd\"") && !text.contains("\\/"), "A current Claude Code reports every ending")
        try AgentConfig.installClaudeHooks(command: "'/A/AgentNotch' --agent-event claude", at: link, version: [2, 1, 100])
        check(!(try String(contentsOf: target, encoding: .utf8)).contains("\"Interrupt\""), "An older one isn't given names it doesn't know")
        check(AgentConfig.claudeConfiguration(at: link, version: [2, 1, 353], exists: { _ in true }).hooksOutdated, "…and is offered the update later")
        check(AgentConfig.parseVersion("2.1.353 (Claude Code)") == [2, 1, 353] && AgentConfig.parseVersion("oops") == nil, "Version")
        check(AgentConfig.ownedExecutable("say done # --agent-event claude", flag: "--agent-event", source: "claude") == nil, "Someone else's command is never ours")
        check(AgentConfig.ownedExecutable(AgentConfig.hookCommand(source: "claude"), flag: "--agent-event", source: "claude") == AgentConfig.executable, "Our own always is, whatever the program is called")
        let toml = directory.appendingPathComponent("config.toml")
        try Data([0xFF, 0xFE, 0x00]).write(to: toml)
        check((try? ConfigFile.readText(toml)) == nil, "An unreadable file is an error, not an empty one")
        let moved = try AgentConfig.installingCodexNotify(in: "notify = ['/old/AgentNotch', '--agent-event', 'codex']\n", executable: "/new/AgentNotch")
        check(moved.contains("/new/AgentNotch") && !moved.contains("/old/"), "Codex follows an app that moved")
        for path in ["/Volumes/AgentNotch/AgentNotch.app/x", "/private/var/folders/a/AppTranslocation/b/x"] {
            check((try? AgentConfig.requirePermanentLocation(path)) == nil, "Not connected from a temporary place")
        }

        // Desktop chats, and only links the desktop app would accept.
        let chats = directory.appendingPathComponent("sessions/account/org")
        try manager.createDirectory(at: chats, withIntermediateDirectories: true)
        try Data(#"{"sessionId":"local_abc-1","cliSessionId":"cli-1"}"#.utf8).write(to: chats.appendingPathComponent("local_abc-1.json"))
        let root = directory.appendingPathComponent("sessions")
        check(DesktopChats.chatID(session: "cli-1", in: root) == "local_abc-1" && DesktopChats.chatID(session: "cli-2", in: root) == nil, "Desktop chat found by session")
        check(DesktopChats.link("local_abc-1")?.absoluteString == "claude://code/continue?session=local_abc-1" && DesktopChats.link("x&y") == nil, "Desktop link")

        // Several Codex sessions in one folder: the reply tells them apart.
        let reply = "I moved the plan table above the questions, and **checked it** on a phone-sized screen."
        let wrapped = "› fix it\n\n• I moved the plan table above the ques-\n  tions, and checked it on a phone-\n    sized screen.\n"
        check(TerminalLocator.match(reply, in: [("a", "nothing here"), ("b", wrapped)]) == "b", "Reply found in its tab, wrapped or not")
        check(TerminalLocator.match(reply, in: [("a", wrapped), ("b", wrapped)]) == nil, "Two matches are not a match")
        check(TerminalLocator.match("OK.", in: [("a", "OK.")]) == nil, "A short reply proves nothing")
        check(TerminalLocator.readTabScript(bundleID: "com.apple.Terminal", tty: "x\" then") == nil, "Only a real tab is read")

        // Writing to an agent that already exited used to end the app.
        let process = WorkspaceProcess()
        var exited = false
        process.onExit = { _, _ in exited = true }
        try process.launch(executable: URL(fileURLWithPath: "/usr/bin/true"), cwd: directory.path, arguments: [])
        for _ in 0..<100 where !exited { try await Task.sleep(for: .milliseconds(20)) }
        process.send(["text": "anyone there?"])
        try await Task.sleep(for: .milliseconds(60))
        check(exited, "Writing to a closed agent is survivable")
        process.stop()
    }
}
