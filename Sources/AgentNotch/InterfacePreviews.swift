import AppKit
import SwiftUI

/// Explicit diagnostic command: renders only synthetic fixtures, without
/// starting providers, installing hooks, playing sounds or reading transcripts.
@MainActor
enum InterfacePreviews {
    /// An explicit GUI check in a caller-provided temporary project. No normal
    /// providers or hooks start; sending still uses the real workspace transport.
    static func interactive(project: URL) async -> Int32 {
        let workspace = AgentWorkspace(storage: nil, chatDirectory: project)
        let chat = workspace.create(source: "codex")
        chat.record.title = "Workspace connection check"
        let model = AppModel(workspace: workspace)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 760),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "AgentNotch · workspace check"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: DashboardView(model: model).environment(\.colorScheme, .dark))
        window.center(); window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        for _ in 0..<1200 {
            try? await Task.sleep(for: .milliseconds(100))
            if !window.isVisible { break }
        }
        workspace.stop(); window.orderOut(nil)
        return 0
    }

    static func run(to directory: URL) async -> Int32 {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let workspace = AgentWorkspace(storage: nil, chatDirectory: directory.appendingPathComponent("Chats"))
            let model = AppModel(workspace: workspace)
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            var session = AgentSession(id: "preview-aurora", now: now)
            session.project = "aurora"; session.cwd = "/projects/aurora"; session.state = .working
            session.model = "Opus"; session.lastPrompt = "Make the status indicator reflect the active session."
            session.activity = SessionActivity(kind: "edit", detail: "Status.swift")
            session.lastMessage = "The status indicator now follows each session independently."
            var other = AgentSession(id: "codex-preview-studio", now: now)
            other.source = "codex"; other.project = "studio"; other.cwd = "/projects/studio"; other.state = .working
            other.activity = SessionActivity(kind: "run", detail: "swift test")
            model.sessions = [session, other]
            model.codexUsage = .init(source: .codex, windows: [
                .init(id: "codex-primary", label: "5 hours", usedPercent: 32, resetsAt: Date().addingTimeInterval(3600), durationMinutes: 300)], fetchedAt: Date(), plan: nil)
            model.claudeUsage = .init(source: .claude, windows: [
                .init(id: "claude-five_hour", label: "5 hours", usedPercent: 58, resetsAt: Date().addingTimeInterval(7200), durationMinutes: 300),
                .init(id: "claude-seven_day", label: "Weekly", usedPercent: 21, resetsAt: nil, durationMinutes: 10080)], fetchedAt: Date(), plan: nil)
            model.requests = [AgentRequest.parse(RequestRegressionTests.envelope())!]
            model.selectedRequestID = model.requests[0].id
            model.claudeBridgeReady = true; model.accessibilityReady = true; model.voicePermissionsReady = true
            model.claudeConfig.hooksInstalled = true; model.codexConfig.hooksInstalled = true
            let chat = workspace.create(source: "codex", cwd: "/projects/aurora")
            chat.record.title = "Make session status reliable"
            chat.record.messages = [
                ChatMessage(role: "user", text: "The completion sound keeps firing while the agent is idle. Can you find out why?"),
                ChatMessage(role: "assistant", text: "The status refresh was updating the timestamp used to identify a completed turn. That made the same finished turn look new every time the status line refreshed.\n\nI’m separating completion time from activity time, then checking that each completed turn produces one notification."),
                ChatMessage(role: "tool", text: "swift test\nCompletion notifications: 5 checks passed"),
                ChatMessage(role: "assistant", text: "The fix is in place. Status refreshes no longer replay the completion cue, and a new turn still produces its own event.")
            ]
            chat.record.draft = "Check how this behaves with two agents running at once."
            for (name, page) in [("dashboard", "overview"), ("dashboard-request", "requests"), ("dashboard-session", "sessions")] {
                try await render(AnyView(DashboardView(model: model, page: page).environment(\.colorScheme, .dark)),
                                 size: NSSize(width: 1080, height: 760), to: directory.appendingPathComponent(name + ".png"))
            }
            model.requests.append(AgentRequest.parse(RequestRegressionTests.envelope(session: "another-session", source: "codex"))!)
            try await render(AnyView(DashboardView(model: model, page: "requests").environment(\.colorScheme, .dark)),
                             size: NSSize(width: 900, height: 640), to: directory.appendingPathComponent("dashboard-small-queue.png"))
            model.requests.removeLast()
            workspace.create(source: "codex")
            try await render(AnyView(DashboardView(model: model).environment(\.colorScheme, .dark)),
                             size: NSSize(width: 1080, height: 760), to: directory.appendingPathComponent("dashboard-new-chat.png"))
            var waiting = AgentSession(id: model.requests[0].sessionID, now: now)
            waiting.project = "aurora"; waiting.state = .waiting
            var finished = AgentSession(id: "codex-preview-finished", source: "codex", now: now)
            finished.project = "website"; finished.state = .done; finished.completedAt = now
            finished.lastMessage = "The changes are ready to review."
            model.sessions += [waiting, finished]
            model.presence = AgentPresence(claude: 3, codex: 3)
            model.isExpanded = false; model.panelTab = .sessions
            let panel = NotchPanelController(model: model, show: true)
            try await Task.sleep(for: .milliseconds(300))
            if let window = NSApp.windows.first(where: { $0.windowNumber == panel.windowNumber }), let view = window.contentView {
                try save(view, to: directory.appendingPathComponent("notch-rovers.png"))
                try await Task.sleep(for: .milliseconds(1100))
                try save(view, to: directory.appendingPathComponent("notch-rovers-walking.png"))
                model.isExpanded = true
                try await Task.sleep(for: .milliseconds(250))
                try save(view, to: directory.appendingPathComponent("notch-approval.png"))
                model.requests = [AgentRequest.parse(RequestRegressionTests.envelope(question: true))!]
                model.selectedRequestID = model.requests[0].id
                try await Task.sleep(for: .milliseconds(150))
                let question = model.requests[0].questions[0]
                model.questionDrafts[model.requests[0].id] = [question.id: QuestionDraft(choices: [], custom: "Only lint this time", usesCustom: true)]
                try await Task.sleep(for: .milliseconds(300))
                try save(view, to: directory.appendingPathComponent("notch-question.png"))
                window.orderOut(nil)
            }
            print("Synthetic interface previews: \(directory.path)")
            return 0
        } catch { print("Interface preview failed: \(error)"); return 1 }
    }

    private static func render(_ root: AnyView, size: NSSize, to url: URL) async throws {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = NSHostingView(rootView: root)
        window.contentView = view
        window.center(); window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(250))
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
