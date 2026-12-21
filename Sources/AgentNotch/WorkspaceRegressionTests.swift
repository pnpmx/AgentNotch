import AppKit
import Foundation

@MainActor
enum WorkspaceRegressionTests {
    static func run() async -> [String] {
        var failures: [String] = []
        func check(_ value: Bool, _ message: String) { if !value { failures.append("Workspace: " + message) } }

        var sessions: AgentSessions.Sessions = [:]
        var tracker = CompletionTracker()
        check(!tracker.update([]), "Empty startup is silent")
        AgentSessions.applyClaudeHook(&sessions, ["session_id": "one", "hook_event_name": "UserPromptSubmit", "prompt": "Hello"], now: 1000)
        check(!tracker.update(Array(sessions.values)), "Starting a turn is silent")
        AgentSessions.applyClaudeHook(&sessions, ["session_id": "one", "hook_event_name": "Stop", "last_assistant_message": "Done"], now: 2000)
        check(tracker.update(Array(sessions.values)), "First completed turn is detected")
        for now: Int64 in [32000, 62000, 92000] {
            AgentSessions.applyStatusLine(&sessions, ["session_id": "one", "model": ["display_name": "test"]], now: now)
            check(!tracker.update(Array(sessions.values)), "Status refresh must not replay completion")
            check(sessions["one"]?.completedAt == 2000, "Status refresh preserves completion time")
        }
        var startup = CompletionTracker()
        check(!startup.update(Array(sessions.values)), "Historical completions are silent at launch")
        AgentSessions.applyClaudeHook(&sessions, ["session_id": "one", "hook_event_name": "UserPromptSubmit"], now: 100000)
        AgentSessions.applyClaudeHook(&sessions, ["session_id": "one", "hook_event_name": "Stop"], now: 101000)
        check(tracker.update(Array(sessions.values)), "Next turn on same session alerts even between polls")
        check(!tracker.update(Array(sessions.values)), "Unchanged completion is silent")

        do {
            let legacy = try JSONDecoder().decode(AgentSession.self, from: Data(#"{"id":"legacy","updatedAt":2000,"state":"done"}"#.utf8))
            check(legacy.completedAt == nil, "Old session format remains readable")
            let roundtrip = try JSONDecoder().decode(AgentSession.self, from: JSONEncoder().encode(sessions["one"]!))
            check(roundtrip.completedAt == 101000, "Completion time persists")

            let raw: [String: Any] = ["type": "control_request", "request_id": "permission-7", "request": ["subtype": "can_use_tool", "tool_name": "Bash", "input": ["command": "printf 'hello'", "other": "keep"]]]
            let approval = WorkspaceProtocol.approval(raw, source: "claude")!
            let allow = WorkspaceProtocol.response(approval, source: "claude", allow: true, answers: [:])!
            let response = allow["response"] as! [String: Any]
            check(response["request_id"] as? String == "permission-7", "Permission response preserves invocation identity")
            let body = response["response"] as! [String: Any]
            check(body["behavior"] as? String == "allow", "Allow-once response")
            check((body["updatedInput"] as? [String: String])?["other"] == "keep", "Approval preserves full tool input")
            check(body["updatedPermissions"] == nil, "Allow once never grants persistent access")
            let denied = WorkspaceProtocol.response(approval, source: "claude", allow: false, answers: [:])!
            check(((denied["response"] as? [String: Any])?["response"] as? [String: Any])?["behavior"] as? String == "deny", "Deny response")

            let codex = WorkspaceProtocol.approval(["id": 42, "method": "item/commandExecution/requestApproval", "params": ["command": "swift test", "threadId": "thread"]], source: "codex")!
            let codexReply = WorkspaceProtocol.response(codex, source: "codex", allow: true, answers: [:])!
            check(codexReply["id"] as? Int == 42 && (codexReply["result"] as? [String: String])?["decision"] == "accept", "Codex approval contract")
            check(WorkspaceProtocol.approval(["id": 1, "method": "unknown", "params": [:]], source: "codex") == nil, "Unknown requests cannot be approved")
            let fileRequest: [String: Any] = ["id": 44, "method": "item/fileChange/requestApproval", "params": ["itemId": "change"]]
            check(WorkspaceProtocol.approval(fileRequest, source: "codex")?.canReview == false, "Missing file-change details cannot be approved")
            let withChanges = WorkspaceProtocol.approval(fileRequest, source: "codex", items: ["change": ["changes": [["path": "/tmp/example", "diff": "-old\n+new"]]]])!
            check(withChanges.canReview && withChanges.details.contains("+new"), "File approval includes the actual proposed diff")

            let question = WorkspaceProtocol.approval(["id": 43, "method": "item/tool/requestUserInput", "params": ["questions": [["id": "q", "question": "Which checks?", "options": [["label": "Unit tests"]]]]]], source: "codex")!
            check(WorkspaceProtocol.response(question, source: "codex", allow: true, answers: [:]) == nil, "Question requires an explicit answer")
            let answer = WorkspaceProtocol.response(question, source: "codex", allow: true, answers: ["q": "Unit tests"])!
            check((((answer["result"] as? [String: Any])?["answers"] as? [String: Any])?["q"] as? [String: [String]])?["answers"] == ["Unit tests"], "Codex question answer shape")
            let huge = WorkspaceApproval(wireID: 1, method: "can_use_tool", title: "Write", tool: "Write", input: ["content": String(repeating: "a", count: 70000)], questions: [])
            check(WorkspaceProtocol.response(huge, source: "claude", allow: true, answers: [:]) == nil, "Truncated payload cannot be approved")

            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("agentnotch-workspace-test-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let storage = directory.appendingPathComponent("workspace.json")
            let workspace = AgentWorkspace(storage: storage)
            let general = workspace.create(source: "codex")
            check(workspace.create(source: "claude").id == general.id && general.record.source == "claude", "An empty chat is reused, not piled up")
            general.record.source = "codex"; general.record.draft = "Started"
            let another = workspace.create(source: "claude")
            check(general.record.isGeneralChat == true && general.record.locationLabel == tr("No project"), "New chat needs no project")
            check(general.record.cwd != another.record.cwd, "General chats have independent workspaces")
            check(!FileManager.default.fileExists(atPath: general.record.cwd), "An unsent chat does not create a directory")
            try general.prepareDirectory()
            let folderAttributes = try FileManager.default.attributesOfItem(atPath: general.record.cwd)
            check((folderAttributes[.posixPermissions] as? NSNumber)?.intValue == 0o700, "General chat gets an owner-only working directory")
            general.record.draft = "Keep this idea"
            check(general.attachProject(directory) && general.record.isGeneralChat == false && general.record.draft == "Keep this idea", "Attach project preserves the unsent chat")
            general.record.messages = [ChatMessage(role: "user", text: "Started")]
            check(!general.attachProject(directory.appendingPathComponent("Chats")), "A started chat cannot silently change working directory")
            let invalid = directory.appendingPathComponent("missing")
            check(!another.attachProject(invalid) && another.record.isGeneralChat == true, "Missing project cannot replace general chat")
            let legacyRecord = ConversationRecord(source: "claude", cwd: directory.path)
            let legacyData = try JSONEncoder().encode(legacyRecord)
            let decodedLegacy = try JSONDecoder().decode(ConversationRecord.self, from: legacyData)
            check(decodedLegacy.isGeneralChat == nil && decodedLegacy.cwd == directory.path, "Previous project records stay compatible")
            let chat = workspace.create(source: "claude", cwd: directory.path)
            chat.record.draft = "unsent draft"
            chat.record.threadID = "thread-persist"
            workspace.save()
            let restored = AgentWorkspace(storage: storage)
            check(restored.conversations.first(where: { $0.id == chat.id })?.record.draft == "unsent draft", "Unsent draft survives reopening")
            check(restored.conversations.first(where: { $0.id == chat.id })?.record.threadID == "thread-persist", "Resume identity survives reopening")
            check(restored.conversations.first(where: { $0.id == another.id })?.record.isGeneralChat == true, "General chat remains project-optional after reopening")
            let attributes = try FileManager.default.attributesOfItem(atPath: storage.path)
            check((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600, "Saved chat is owner-only")
            var terminal = AgentSession(id: "codex-original", source: "codex")
            terminal.cwd = directory.path
            let branch = workspace.create(source: "codex", cwd: directory.path, branch: terminal)
            check(branch.record.threadID == nil && branch.record.branchID == "original", "Terminal branch keeps original thread separate")

            let record = ConversationRecord(source: "claude", cwd: directory.path, branchID: "parent")
            check(WorkspaceProtocol.claudeArguments(record).suffix(2) == ["--resume=parent", "--fork-session"], "Claude terminal branch explicitly forks")
            check(!WorkspaceProtocol.claudeArguments(record).contains("--dangerously-skip-permissions"), "Permissions remain enabled")
            var hostile = record
            hostile.branchID = "--dangerously-skip-permissions"
            check(!WorkspaceProtocol.claudeArguments(hostile).contains("--dangerously-skip-permissions"), "Session identifiers cannot inject CLI options")

            let streamed = AgentConversation(record: ConversationRecord(source: "claude", cwd: directory.path))
            streamed.receive(["type": "stream_event", "event": ["type": "message_start", "message": ["id": "message1"]]])
            streamed.receive(["type": "stream_event", "event": ["delta": ["type": "text_delta", "text": "Hello"]]])
            streamed.receive(["type": "assistant", "message": ["id": "message1", "content": [["type": "text", "text": "Hello there"]]]])
            check(streamed.record.messages.count == 1 && streamed.record.messages[0].text == "Hello there", "Final text replaces partial text without duplication")
            streamed.receive(["type": "result", "is_error": true, "errors": ["Sign in first"]])
            check(streamed.error == "Sign in first" && !streamed.busy, "Failed result is not displayed as success")

            let transport = WorkspaceProcess()
            var received: [[String: Any]] = []
            var exited = false
            transport.onMessage = { received.append($0) }
            transport.onExit = { _, _ in exited = true }
            let fixture = "import json,sys,time\nx=json.loads(sys.stdin.readline())\ns=json.dumps({'echo':x['text']},ensure_ascii=False).encode()\nsys.stdout.buffer.write(s[:8]);sys.stdout.buffer.flush();time.sleep(.03);sys.stdout.buffer.write(s[8:]+b\"\\n\");sys.stdout.buffer.flush();time.sleep(1);sys.stdout.buffer.write(json.dumps({\"final\":True}).encode());sys.stdout.buffer.flush()"
            try transport.launch(executable: URL(fileURLWithPath: "/usr/bin/python3"), cwd: directory.path, arguments: ["-c", fixture])
            let prompt = "Literal $(touch NEVER) `echo nope`\nUnicode café 🟢"
            transport.send(["text": prompt])
            // Up to several seconds: a busy machine takes a while to start Python.
            for _ in 0..<400 where received.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
            check(!received.isEmpty && !exited, "Output streams before child exit")
            for _ in 0..<100 where !exited { try await Task.sleep(for: .milliseconds(30)) }
            check(exited, "Child exit is delivered")
            check(received.last?["final"] as? Bool == true, "Final line without newline is delivered")
            check(received.first?["echo"] as? String == prompt, "Split output, final line without newline, Unicode and literal shell characters survive")
            check(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("NEVER").path), "Prompt never becomes shell code")
            transport.stop(); workspace.stop(); restored.stop()

            // Exercise the full controller/pipe lifecycle without running an agent tool.
            let server = """
            import json,sys
            def send(value): print(json.dumps(value),flush=True)
            turn=0
            for line in sys.stdin:
                obj=json.loads(line)
                method=obj.get('method')
                if method=='initialize': send({'id':obj['id'],'result':{}})
                elif method in ('thread/start','thread/resume'): send({'id':obj['id'],'result':{'thread':{'id':'fixture-thread'}}})
                elif method=='turn/start':
                    turn+=1
                    send({'id':obj['id'],'result':{'turn':{'id':'fixture-turn'}}})
                    send({'id':'permission-fixture','method':'item/commandExecution/requestApproval','params':{'threadId':'fixture-thread','command':'fixture only; never executed'}})
                elif obj.get('id')=='permission-fixture':
                    send({'method':'item/completed','params':{'threadId':'fixture-thread','item':{'id':'reply-'+str(turn),'type':'agentMessage','text':obj['result']['decision']}}})
                    send({'method':'turn/completed','params':{'threadId':'fixture-thread','turn':{'id':'fixture-turn','status':'completed'}}})
                elif method=='turn/interrupt':
                    send({'id':obj['id'],'result':{}})
                    send({'method':'turn/completed','params':{'threadId':'fixture-thread','turn':{'id':'fixture-turn','status':'interrupted'}}})
            """
            let controlled = AgentConversation(record: ConversationRecord(source: "codex", cwd: directory.path), launch: { child, record in
                try child.launch(executable: URL(fileURLWithPath: "/usr/bin/python3"), cwd: record.cwd, arguments: ["-c", server])
            })
            for allow in [true, false] {
                controlled.record.draft = "Fixture request"
                controlled.send()
                for _ in 0..<100 where controlled.approvals.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
                check(controlled.busy && controlled.approvals.count == 1, "Controller pauses for exactly one permission")
                if let pending = controlled.approvals.first {
                    controlled.answer(pending, allow: allow)
                    controlled.answer(pending, allow: !allow) // stale double-click must do nothing
                }
                for _ in 0..<100 where controlled.busy { try await Task.sleep(for: .milliseconds(20)) }
                check(!controlled.busy && controlled.error == nil && controlled.record.messages.last?.text == (allow ? "accept" : "decline"), "Only the matching, first decision reaches the child")
            }
            controlled.record.draft = "Wait for permission"
            controlled.send()
            for _ in 0..<100 where controlled.approvals.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
            controlled.interrupt()
            for _ in 0..<100 where controlled.busy { try await Task.sleep(for: .milliseconds(20)) }
            check(!controlled.busy && controlled.status == .stopped && controlled.approvals.isEmpty, "Stop interrupts the owned turn and removes pending approvals")
            controlled.close()
        } catch { failures.append("Workspace: " + error.localizedDescription) }
        print("Workspace and quiet-completion checks: \(failures.isEmpty ? "passed" : "failed")")
        return failures
    }

    /// Explicit opt-in integration check using installed agents in a fresh empty project.
    /// It never asks for tools, modifies projects, or approves permission requests.
    static func liveSmoke() async -> Int32 {
        setbuf(stdout, nil)
        var failures = 0
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("agentnotch-chat-smoke-" + UUID().uuidString)
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        catch { print("Smoke test directory: \(error)"); return 1 }
        defer { try? FileManager.default.removeItem(at: directory) }
        for source in ["codex", "claude"] {
            let chat = AgentConversation(record: ConversationRecord(source: source, cwd: directory.path))
            let marker = "NOTCH_" + String(UUID().uuidString.prefix(8))
            chat.record.draft = "This is a chat connection test. Do not call tools or access files. Remember this token: \(marker). Reply with exactly that token."
            chat.send()
            for _ in 0..<600 where chat.busy {
                for approval in chat.approvals { chat.answer(approval, allow: false) }
                try? await Task.sleep(for: .milliseconds(100))
            }
            let first = !chat.busy && chat.error == nil && chat.record.threadID != nil && chat.record.messages.contains { $0.role == "assistant" && $0.text.contains(marker) }
            print("\(source) streamed first reply: \(first ? "PASS" : "FAIL")")
            if !first { failures += 1; if let error = chat.error { print(String(error.prefix(600))) }; chat.close(); continue }
            // Restart the transport, then resume persisted agent history without repeating the token.
            chat.close()
            let resumed = AgentConversation(record: chat.record)
            let count = resumed.record.messages.count
            resumed.record.draft = "What token did I ask you to remember? Reply only with that token. Do not use tools."
            resumed.send()
            for _ in 0..<600 where resumed.busy {
                for approval in resumed.approvals { resumed.answer(approval, allow: false) }
                try? await Task.sleep(for: .milliseconds(100))
            }
            let second = !resumed.busy && resumed.error == nil && resumed.record.messages.dropFirst(count).contains { $0.role == "assistant" && $0.text.contains(marker) }
            print("\(source) conversation resume and context: \(second ? "PASS" : "FAIL")")
            if !second { failures += 1; if let error = resumed.error { print(String(error.prefix(600))) } }
            resumed.close()
            let fork = AgentConversation(record: ConversationRecord(source: source, cwd: directory.path, branchID: resumed.record.threadID))
            fork.record.draft = "What token did I ask you to remember? Reply only with that token. Do not use tools."
            fork.send()
            for _ in 0..<600 where fork.busy {
                for approval in fork.approvals { fork.answer(approval, allow: false) }
                try? await Task.sleep(for: .milliseconds(100))
            }
            let branched = !fork.busy && fork.error == nil && fork.record.threadID != nil && fork.record.threadID != resumed.record.threadID && fork.record.messages.contains { $0.role == "assistant" && $0.text.contains(marker) }
            print("\(source) branch retains context with a separate identity: \(branched ? "PASS" : "FAIL")")
            if !branched { failures += 1; if let error = fork.error { print(String(error.prefix(600))) } }
            fork.close()
        }
        return failures == 0 ? 0 : 1
    }
}
