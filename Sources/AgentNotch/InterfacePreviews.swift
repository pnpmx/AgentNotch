import AppKit
import SwiftUI

/// Explicit diagnostic command: draws the interface from made-up data, without
/// starting agents, installing hooks, playing sounds or reading transcripts.
@MainActor
enum InterfacePreviews {
    static func run(to directory: URL) async -> Int32 {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            Spinner.drawsStill = true
            let workspace = AgentWorkspace(storage: nil, chatDirectory: directory.appendingPathComponent("Chats"))
            let model = sample(workspace)

            let panel = NotchPanelController(model: model, show: true)
            guard let view = NSApp.windows.first(where: { $0.windowNumber == panel.windowNumber })?.contentView else { throw CocoaError(.fileWriteUnknown) }
            func shot(_ name: String) async throws {
                // A click elsewhere on the screen closes the notch, as it should.
                model.isExpanded = name.hasPrefix("panel")
                model.refreshStatus()
                try await Task.sleep(for: .milliseconds(420))
                try save(view, to: directory.appendingPathComponent(name + ".png"))
            }
            let working = model.sessions
            try await shot("notch-working")
            model.sessions = []
            try await shot("notch-idle")
            model.sessions = working
            model.speechState = .listening
            try await shot("notch-listening")
            model.speechState = .idle
            model.agentEvents = [AgentEvent(source: "codex", kind: .done, message: "", project: "website", at: 1, sessionID: "codex-website")]
            try await shot("notch-finished")

            model.isExpanded = true
            model.panelTab = .agents
            try await shot("panel-agents")
            model.openSessionID = "codex-website"
            try await shot("panel-agent-open")
            model.openSessionID = nil
            model.panelTab = .limits
            try await shot("panel-limits")
            model.panelTab = .voice
            model.history = ["Check how this behaves with two agents running at once.", "Rename the variable and run the tests again."]
            try await shot("panel-voice")
            model.panelTab = .agents
            model.requests = [AgentRequest.parse(RequestRegressionTests.envelope())!]
            try await shot("panel-change")
            var command = RequestRegressionTests.envelope()
            var payload = command["payload"] as! [String: Any]
            payload["tool_name"] = "Bash"
            payload["tool_input"] = ["command": "npm test -- --watch=false", "description": "Run the test suite once", "run_in_background": true] as [String: Any]
            command["payload"] = payload
            model.requests = [AgentRequest.parse(command)!]
            try await shot("panel-command")
            payload["tool_name"] = "Write"
            payload["tool_input"] = ["file_path": "/projects/aurora/Long.swift", "content": (1...60).map { "let line\($0) = \($0)" }.joined(separator: "\n")]
            command["payload"] = payload
            model.requests = [AgentRequest.parse(command)!]
            try await shot("panel-long-change")
            model.requests = [AgentRequest.parse(RequestRegressionTests.envelope(question: true))!]
            try await shot("panel-question")
            model.isExpanded = false
            try await shot("notch-needs-you")
            model.requests = []
            model.sessions = []; model.agentEvents = []
            model.claudeConfig.controlsInstalled = false
            model.claudeConfig.hooksInstalled = false
            model.unconnectedAgents = 2
            model.setupDismissed = false
            model.isExpanded = true
            try await shot("panel-setup")
            NSApp.windows.first { $0.windowNumber == panel.windowNumber }?.orderOut(nil)

            model.sessions = working
            let small = NSSize(width: 760, height: 520), large = NSSize(width: 1060, height: 740)
            func window(_ name: String, _ size: NSSize = large, page: WorkspaceView.Page = .chat) async throws {
                try await render(AnyView(WorkspaceView(model: model, page: page)), size: size, to: directory.appendingPathComponent(name + ".png"))
            }
            try await window("chats")
            try await window("chats-small", small)
            try await window("chats-session", page: .session("aurora"))
            let chat = workspace.conversations[0]
            chat.approvals = [WorkspaceProtocol.approval(["type": "control_request", "request_id": "1", "request": ["subtype": "can_use_tool", "tool_name": "Edit",
                "input": ["file_path": "/projects/aurora/Status.swift", "old_string": "let at = updatedAt", "new_string": "let at = completedAt ?? updatedAt"]]], source: "claude")!]
            chat.busy = true; chat.status = .needsApproval
            try await window("chats-approval")
            workspace.create(source: "claude")
            try await window("chats-new")
            try await render(AnyView(SettingsView(model: model)), size: NSSize(width: 520, height: 900), to: directory.appendingPathComponent("settings.png"))
            let typed = await typing()
            print("Return sends, Shift + Return adds a line: \(typed ? "passed" : "FAILED")")
            print("Interface previews: \(directory.path)")
            return typed ? 0 : 1
        } catch { print("Interface preview failed: \(error)"); return 1 }
    }

    /// Real key events through a real window: what tests of the model can't see.
    private static func typing() async -> Bool {
        let chat = AgentConversation(record: ConversationRecord(source: "claude", cwd: NSTemporaryDirectory()), launch: { _, _ in throw CancellationError() })
        chat.record.draft = "one"
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 520), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ConversationView(conversation: chat, animated: false) {})
        window.center(); window.makeKeyAndOrderFront(nil)
        try? await Task.sleep(for: .milliseconds(500))
        func press(_ modifiers: NSEvent.ModifierFlags) async {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                                               isARepeat: false, keyCode: 36) else { return }
            NSApp.sendEvent(event)
            try? await Task.sleep(for: .milliseconds(200))
        }
        await press(.shift)
        let line = chat.record.draft == "one\n" && chat.record.messages.isEmpty
        await press([])
        let sent = chat.record.messages.first?.text == "one" && chat.record.draft.isEmpty
        window.orderOut(nil)
        if !line || !sent { print("  new line: \(line), sent: \(sent), draft: \(chat.record.draft.debugDescription)") }
        return line && sent
    }

    private static func sample(_ workspace: AgentWorkspace) -> AppModel {
        let model = AppModel(workspace: workspace)
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        var aurora = AgentSession(id: "aurora", now: now - 252_000)
        aurora.project = "aurora"; aurora.cwd = "/projects/aurora"; aurora.model = "Opus"
        aurora.lastPrompt = "Make the status indicator reflect the active session."
        aurora.lastMessage = "The status indicator now follows each session on its own.\n\n- `Status.swift` reads the completion time\n- 5 checks pass"
        aurora.enter(.working, at: now)
        aurora.activity = SessionActivity(kind: "edit", detail: "Status.swift")
        aurora.updatedAt = now
        var website = AgentSession(id: "codex-website", source: "codex", now: now - 90_000)
        website.project = "website"; website.cwd = "/projects/website"
        website.enter(.done, at: now - 4_000)
        website.completedAt = now - 4_000
        website.lastMessage = "The pricing page is ready to review. I moved the plan table above the questions and checked it on a phone-sized screen."
        website.lastTask = TaskSummary(costUsd: nil, durationSecs: 0)
        website.updatedAt = now - 4_000
        var studio = AgentSession(id: "studio", now: now - 600_000)
        studio.project = "studio"; studio.cwd = "/projects/studio"
        studio.enter(.waiting, at: now - 130_000)
        studio.question = "Should the export keep the old file names?"
        studio.lastMessage = "Both formats work. Should the export keep the old file names?"
        studio.updatedAt = now - 130_000
        model.sessions = [aurora, website, studio]
        model.codexUsage = .init(source: .codex, windows: [
            .init(id: "codex-primary", label: "5 hours", usedPercent: 32, resetsAt: Date().addingTimeInterval(3_900), durationMinutes: 300),
            .init(id: "codex-secondary", label: "7 days", usedPercent: 12, resetsAt: Date().addingTimeInterval(270_000), durationMinutes: 10_080)], fetchedAt: Date(), plan: nil)
        model.claudeUsage = .init(source: .claude, windows: [
            .init(id: "claude-five_hour", label: "5 hours", usedPercent: 84, resetsAt: Date().addingTimeInterval(7_500), durationMinutes: 300),
            .init(id: "claude-seven_day", label: "7 days", usedPercent: 21, resetsAt: Date().addingTimeInterval(400_000), durationMinutes: 10_080)], fetchedAt: Date().addingTimeInterval(-240), plan: nil)
        model.projections["claude-five_hour"] = Date().addingTimeInterval(2_400)
        model.claudeBridgeReady = true; model.accessibilityReady = true; model.voicePermissionsReady = true
        for config in [\AppModel.claudeConfig, \AppModel.codexConfig] {
            model[keyPath: config].hooksInstalled = true; model[keyPath: config].controlsInstalled = true
        }
        model.claudeConfig.model = "opus"; model.claudeConfig.effort = "high"
        model.claudeConfig.models = AgentConfig.claudeModels.map { AgentModelOption(id: $0.id, name: $0.name, efforts: AgentConfig.claudeEfforts) }
        let chat = workspace.create(source: "claude", cwd: "/projects/aurora")
        chat.record.title = "Make session status reliable"
        chat.record.messages = [
            ChatMessage(role: "user", text: "The completion sound keeps firing while the agent is idle. Can you find out why?"),
            ChatMessage(role: "tool", text: "Read\n{\"file_path\":\"/projects/aurora/Status.swift\"}"),
            ChatMessage(role: "tool", text: "Bash\n{\"command\":\"swift test\"}"),
            ChatMessage(role: "assistant", text: "Every refresh of the status line changed the time used to recognise a **finished turn**, so the same turn looked new again.\n\n### What I changed\n\n1. Completion time is now stored on its own\n2. A refresh leaves it alone\n\n```swift\nlet isNew = session.completedAt > known[session.id]\n```\n\n| Check | Result |\n|---|---|\n| Refresh while idle | no sound |\n| Next finished turn | one sound |"),
        ]
        chat.record.draft = "Check how this behaves with two agents running at once."
        return model
    }

    private static func render(_ root: AnyView, size: NSSize, to url: URL) async throws {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        let view = NSHostingView(rootView: root)
        window.contentView = view
        window.setContentSize(size)
        window.center(); window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(450))
        try save(view, to: url)
        window.orderOut(nil)
    }

    private static func save(_ view: NSView, to url: URL) throws {
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw CocoaError(.fileWriteUnknown) }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url)
    }
}
