import AppKit
import Combine
import SwiftUI

@MainActor
final class DashboardController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?
    private var observation: AnyCancellable?

    init(model: AppModel) {
        self.model = model
        super.init()
        observation = model.$dashboardOpen.receive(on: RunLoop.main).sink { [weak self] open in
            if open { self?.show() }
            else { self?.window?.orderOut(nil) }
        }
    }

    private func show() {
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 760),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "AgentNotch"
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.backgroundColor = NSColor(red: 0.035, green: 0.03, blue: 0.07, alpha: 1)
            window.minSize = NSSize(width: 900, height: 680)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentView = NSHostingView(rootView: DashboardView(model: model).environment(\.colorScheme, .dark))
            window.center()
            self.window = window
        }
        model.isExpanded = false
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) { model.dashboardOpen = false }
}

struct DashboardView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var workspace: AgentWorkspace
    @State private var page: String
    @State private var selectedSessionID: String?
    @State private var settings = false

    init(model: AppModel, page: String = "workspace") {
        self.model = model
        workspace = model.workspace
        _page = State(initialValue: page == "overview" ? "workspace" : page)
    }

    private var terminalSessions: [AgentSession] {
        let owned = Set(workspace.conversations.compactMap { chat -> String? in
            guard let id = chat.record.threadID else { return nil }
            return chat.record.source == "codex" ? "codex-" + id : id
        })
        return model.orderedSessions.filter { !owned.contains($0.id) }
    }

    private var selectedSession: AgentSession? {
        terminalSessions.first { $0.id == selectedSessionID } ?? terminalSessions.first
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Label(page == "requests" ? "Pending requests" : page == "sessions" ? "Terminal sessions" : "Workspace", systemImage: "rectangle.split.2x1")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    Spacer()
                    if !model.requests.isEmpty || workspace.pendingCount > 0 {
                        Button { page = "requests" } label: { Label("\(model.requests.count + workspace.pendingCount) need you", systemImage: "hand.raised.fill") }
                            .buttonStyle(.bordered).tint(.orange).controlSize(.small)
                    }
                    Button { settings.toggle() } label: { Image(systemName: "slider.horizontal.3") }
                        .buttonStyle(.plain).help("Workspace settings")
                        .popover(isPresented: $settings) { preferences.padding(20).frame(width: 285) }
                }.padding(.horizontal, 24).padding(.top, 40).padding(.bottom, 16)
                Divider().opacity(0.5)
                if page == "requests" {
                    if model.requests.isEmpty && workspace.pendingCount == 0 { empty("All clear", detail: "Permission requests appear here when an agent needs a decision.") }
                    else {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(workspace.conversations.filter { !$0.approvals.isEmpty }) { conversation in
                                Button {
                                    workspace.selectedID = conversation.id; page = "workspace"
                                } label: {
                                    HStack {
                                        Label(conversation.record.title, systemImage: "hand.raised")
                                        Spacer()
                                        Text("Review \(conversation.approvals.count) request(s)")
                                        Image(systemName: "arrow.right")
                                    }.padding(14).background(.orange.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
                                }.buttonStyle(.plain).foregroundStyle(.orange)
                            }
                            if !model.requests.isEmpty {
                                GeometryReader { geometry in
                                    RequestInbox(model: model, roomy: true, bodyHeight: max(120, geometry.size.height - 190 - (model.requests.count > 1 ? 40 : 0)))
                                }
                            }
                            Spacer(minLength: 0)
                        }.padding(24)
                    }
                } else if page == "sessions" {
                    terminalConversation
                } else if let conversation = workspace.selected {
                    ConversationView(conversation: conversation) { chooseProject(for: conversation) }.id(conversation.id)
                } else {
                    VStack(alignment: .leading, spacing: 20) {
                        if model.mascotEnabled {
                            RoverMascot(state: model.overallState, size: 124, effects: model.effectsEnabled)
                        }
                        Text("A place to do the work.").font(.system(size: 27, weight: .semibold))
                        Text("Start a conversation with your agent. Bring a question, an idea, or a project. Replies, tool activity, and decisions stay together.")
                            .font(.system(size: 14)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button("New Claude chat") { newConversation("claude") }
                            Button("New Codex chat") { newConversation("codex") }
                        }.buttonStyle(.bordered).controlSize(.large)
                        Text("Uses the agents already installed and signed in on this Mac.").font(.system(size: 11)).foregroundStyle(.secondary)
                    }.frame(maxWidth: 470, alignment: .leading).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if let error = workspace.error { Text(error).font(.caption).foregroundStyle(.orange).padding(10) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(.white)
        .background(Color(red: 0.043, green: 0.047, blue: 0.058))
        .frame(minWidth: 900, minHeight: 640)
        .onChange(of: model.workspaceFocusToken) { _, _ in page = "workspace" }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 9) {
                Image(systemName: "terminal.fill").foregroundStyle(.mint)
                Text("AgentNotch").font(.system(size: 16, weight: .semibold))
            }.padding(.bottom, 6)
            HStack(spacing: 0) {
                Button { newConversation(workspace.selected?.record.source ?? workspace.conversations.last?.record.source ?? "codex") } label: {
                    Label("New conversation", systemImage: "plus").frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 11).padding(.leading, 10).contentShape(Rectangle())
                }.buttonStyle(.plain).keyboardShortcut("n", modifiers: .command)
                Menu {
                    Button("New Claude chat") { newConversation("claude") }
                    Button("New Codex chat") { newConversation("codex") }
                } label: { Image(systemName: "chevron.down").frame(width: 26, height: 34) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel("Choose agent for new conversation")
            }.font(.system(size: 11, weight: .medium))
                .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 8))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    Text("CONVERSATIONS").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary).padding(.vertical, 8)
                    if workspace.conversations.isEmpty { Text("Your chats will stay here.").font(.system(size: 11)).foregroundStyle(.tertiary).padding(.vertical, 6) }
                    ForEach(workspace.conversations.reversed()) { conversation in
                        conversationRow(conversation)
                    }
                    Text("FROM TERMINAL").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 24).padding(.bottom, 8)
                    ForEach(terminalSessions) { session in
                        Button { selectedSessionID = session.id; page = "sessions" } label: {
                            HStack(alignment: .top, spacing: 8) {
                                Circle().fill(session.state == .working ? Color.mint : session.state == .waiting ? .orange : .gray).frame(width: 5, height: 5).padding(.top, 5)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(session.project.nilIfEmpty ?? session.agentName).font(.system(size: 11, weight: .medium)).lineLimit(1)
                                    Text(session.agentName + " · " + session.stateText).font(.system(size: 9)).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }.padding(8).background(page == "sessions" && selectedSession?.id == session.id ? Color.white.opacity(0.065) : .clear, in: RoundedRectangle(cornerRadius: 7))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
            Spacer(minLength: 0)
            if model.mascotEnabled {
                HStack(spacing: 4) {
                    RoverMascot(state: model.overallState, size: 78, effects: model.effectsEnabled)
                    Text(model.overallState == .working ? "Keeping you company." : model.overallState == .waiting ? "An agent needs you." : "Ready when you are.")
                        .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Button { page = "requests" } label: {
                HStack { Label("Requests", systemImage: "hand.raised"); Spacer(); Text("\(model.requests.count + workspace.pendingCount)").monospacedDigit() }
            }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(model.requests.isEmpty ? Color.secondary : .orange)
            Divider().opacity(0.4)
            Text("LOCAL AGENTS · YOUR WORKSPACE").font(.system(size: 8, weight: .medium)).foregroundStyle(.tertiary)
        }.padding(18).padding(.top, 36).padding(.bottom, 8).frame(width: 218)
            .background(.black.opacity(0.21))
            .overlay(alignment: .trailing) { Rectangle().fill(.white.opacity(0.06)).frame(width: 1) }
    }

    private func conversationRow(_ conversation: AgentConversation) -> some View {
        Button { workspace.selectedID = conversation.id; page = "workspace" } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: conversation.busy ? "circle.dotted" : "bubble.left").foregroundStyle(conversation.record.source == "codex" ? Color.mint : .orange).padding(.top, 2)
                VStack(alignment: .leading, spacing: 5) {
                    Text(conversation.record.title).font(.system(size: 11, weight: .medium)).lineLimit(2)
                    Text(conversation.agentName + " · " + conversation.record.locationLabel)
                        .font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if !conversation.approvals.isEmpty { Circle().fill(.orange).frame(width: 6, height: 6) }
            }.padding(9)
                .background(page == "workspace" && workspace.selectedID == conversation.id ? Color.mint.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var terminalConversation: some View {
        Group {
            if let session = selectedSession {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(session.project.nilIfEmpty ?? session.agentName).font(.system(size: 20, weight: .semibold))
                            Text(session.agentName + " · " + session.stateText).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("In terminal") { model.jumpToTerminal(session) }.buttonStyle(.bordered)
                    }
                    Text(session.cwd).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 22) {
                            if !session.lastPrompt.isEmpty { ChatMessageView(message: .init(role: "user", text: session.lastPrompt), agent: session.agentName) }
                            if !session.lastMessage.isEmpty { ChatMessageView(message: .init(role: "assistant", text: session.lastMessage), agent: session.agentName) }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Divider()
                    HStack(spacing: 18) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Continue the conversation here").font(.system(size: 13, weight: .semibold))
                            Text("Creates a separate chat with this agent’s existing context. The terminal session keeps its own history.")
                                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Button("Branch into workspace") {
                            workspace.create(source: session.source, cwd: session.cwd, branch: session)
                            page = "workspace"
                        }.buttonStyle(WorkspacePrimaryButton()).disabled(session.cwd.isEmpty)
                    }.padding(.vertical, 10)
                }.padding(24)
            } else { empty("No terminal sessions", detail: "Start Claude Code or Codex in a terminal, or create a conversation here.") }
        }
    }

    private var preferences: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Workspace settings").font(.headline)
            Toggle("Event sounds", isOn: $model.soundsEnabled)
            Text("Off by default. Only new requests and completed turns can play a cue.").font(.caption).foregroundStyle(.secondary)
            Toggle("Robot companion", isOn: $model.mascotEnabled)
            Toggle("Animated effects", isOn: $model.effectsEnabled)
            Divider()
            Button("Connect terminal controls") { model.connectAgentControls() }
            Text("Workspace chats connect directly. Terminal sessions use agent hooks.").font(.caption).foregroundStyle(.secondary)
            if let notice = model.notice { Text(notice).font(.caption).foregroundStyle(.secondary) }
        }.toggleStyle(.switch).controlSize(.small)
    }

    private func newConversation(_ source: String) {
        workspace.create(source: source); page = "workspace"
    }

    private func chooseProject(for conversation: AgentConversation) {
        let attaching = conversation.canAttachProject
        let picker = NSOpenPanel()
        picker.title = attaching ? "Attach a project" : "Start a new project chat"
        picker.prompt = attaching ? "Attach project" : "Start chat"
        picker.canChooseFiles = false; picker.canChooseDirectories = true; picker.allowsMultipleSelection = false
        if conversation.record.isGeneralChat != true { picker.directoryURL = URL(fileURLWithPath: conversation.record.cwd) }
        guard picker.runModal() == .OK, let directory = picker.url else { return }
        if attaching {
            guard conversation.attachProject(directory) else { return }
        } else {
            let chat = workspace.create(source: conversation.record.source, cwd: directory.path)
            chat.record.draft = conversation.record.draft
        }
        workspace.save(); page = "workspace"
    }

    private func empty(_ title: String, detail: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle").font(.system(size: 25, weight: .light)).foregroundStyle(.mint)
            Text(title).font(.system(size: 20, weight: .medium))
            Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ConversationView: View {
    @ObservedObject var conversation: AgentConversation
    var chooseProject: () -> Void
    @State private var followLatest = true
    @FocusState private var composing: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(conversation.record.title).font(.system(size: 19, weight: .semibold)).lineLimit(2)
                    HStack(spacing: 7) {
                        Circle().fill(conversation.busy ? Color.mint : .gray).frame(width: 5, height: 5)
                        Text(conversation.agentName + " · " + conversation.status)
                        Text("·")
                        Text(conversation.record.locationLabel).lineLimit(1)
                    }.font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                if conversation.record.isGeneralChat == true || conversation.canAttachProject {
                    Button(action: chooseProject) {
                        Label(conversation.canAttachProject ? (conversation.record.isGeneralChat == true ? "Attach project" : "Change project") : "New project chat…", systemImage: "folder.badge.plus")
                    }.buttonStyle(.bordered).controlSize(.small)
                }
                if conversation.record.isGeneralChat != true {
                    Button { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: conversation.record.cwd) } label: { Image(systemName: "folder") }
                        .buttonStyle(.plain).help(conversation.record.cwd)
                }
            }.padding(24).padding(.bottom, 0)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        if conversation.record.messages.isEmpty {
                            Text("What should we work on?").font(.system(size: 22, weight: .medium)).foregroundStyle(.secondary).padding(.top, 48)
                            Text(conversation.record.isGeneralChat == true ? "Ask a question, work through an idea, or attach a project when you need files." : conversation.record.branchID == nil ? "Ask about the project, describe a change, or give the agent a task." : "The agent will pick up the existing context when you send your first message.")
                                .font(.system(size: 13)).foregroundStyle(.secondary)
                        }
                        ForEach(conversation.record.messages) { message in ChatMessageView(message: message, agent: conversation.agentName) }
                        ForEach(conversation.approvals) { approval in
                            WorkspaceApprovalView(approval: approval) { allow, answers in conversation.answer(approval, allow: allow, answers: answers) }
                        }
                        if conversation.busy {
                            HStack(spacing: 9) { ProgressView().controlSize(.mini); Text(conversation.status).font(.system(size: 11)).foregroundStyle(.secondary) }
                        }
                        Color.clear.frame(height: 1).id("latest")
                    }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: conversation.record.messages.last?.text) { _, _ in if followLatest { proxy.scrollTo("latest", anchor: .bottom) } }
                .onChange(of: conversation.approvals.count) { _, _ in if followLatest { proxy.scrollTo("latest", anchor: .bottom) } }
                .onAppear { proxy.scrollTo("latest", anchor: .bottom) }
            }
            if let error = conversation.error {
                HStack(alignment: .top) {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                    Text(error).font(.system(size: 11)).textSelection(.enabled).lineLimit(6)
                    Spacer()
                    Button("Edit last message") { conversation.record.draft = conversation.record.messages.last(where: { $0.role == "user" })?.text ?? "" }
                        .buttonStyle(.borderless).font(.system(size: 11))
                }.padding(12).background(.orange.opacity(0.08)).padding(.horizontal, 24)
            }
            composer
        }
        .onAppear { if conversation.record.messages.isEmpty { composing = true } }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                if conversation.record.draft.isEmpty { Text("Message \(conversation.agentName)…").font(.system(size: 13)).foregroundStyle(.tertiary).padding(.top, 9).padding(.leading, 5).allowsHitTesting(false) }
                TextEditor(text: $conversation.record.draft).font(.system(size: 13)).scrollContentBackground(.hidden)
                    .focused($composing)
                    .frame(minHeight: 68, maxHeight: 110).accessibilityLabel("Message agent")
            }
            HStack {
                Text("⌘ Return to send · Return for a new line").font(.system(size: 9)).foregroundStyle(.tertiary)
                Spacer()
                Toggle("Follow latest", isOn: $followLatest).toggleStyle(.checkbox).font(.system(size: 9)).foregroundStyle(.secondary)
                if conversation.busy {
                    Button { conversation.interrupt() } label: { Label("Stop", systemImage: "stop.fill") }.buttonStyle(.bordered)
                } else {
                    Button { conversation.send() } label: { Label("Send", systemImage: "arrow.up") }
                        .buttonStyle(WorkspacePrimaryButton())
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(conversation.record.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }.padding(14).background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.09)))
            .padding(24).padding(.top, 0)
    }
}

private struct ChatMessageView: View {
    let message: ChatMessage
    let agent: String
    var body: some View {
        Group {
            if message.role == "tool" {
                DisclosureGroup {
                    ScrollView(.horizontal) { Text(message.text).font(.system(size: 11, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.padding(.top, 8)
                } label: {
                    Label(String(message.text.split(separator: "\n").first ?? "Tool activity"), systemImage: "terminal")
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }.padding(12).background(.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 8))
            } else if message.role == "notice" {
                Text(message.text).font(.system(size: 11)).foregroundStyle(.secondary).padding(.vertical, 8)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text(message.role == "user" ? "YOU" : agent.uppercased()).font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(message.role == "user" ? Color.secondary : .mint)
                    Text(message.text).font(.system(size: 13)).lineSpacing(4).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct WorkspaceApprovalView: View {
    let approval: WorkspaceApproval
    let answer: (Bool, [String: String]) -> Void
    @State private var answers: [String: String] = [:]
    @State private var choices: [String: Set<String>] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(approval.title, systemImage: "hand.raised.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(.orange)
            if approval.questions.isEmpty {
                ScrollView { Text(String(approval.details.prefix(65_536))).font(.system(size: 11, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 240)
                if !approval.canReview { Text(approval.reviewProblem ?? "Request is too large to review here. Decline it and ask for a smaller operation.").font(.caption).foregroundStyle(.orange) }
            } else {
                ForEach(approval.questions) { question in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(question.text).font(.system(size: 12, weight: .medium))
                        ForEach(question.options, id: \.self) { option in
                            Button {
                                if question.multiple {
                                    if choices[question.id, default: []].contains(option) { choices[question.id]?.remove(option) }
                                    else { choices[question.id, default: []].insert(option) }
                                } else { choices[question.id] = [option] }
                                answers[question.id] = question.options.filter { choices[question.id, default: []].contains($0) }.joined(separator: ", ")
                            } label: {
                                Label(option, systemImage: choices[question.id, default: []].contains(option) ? "checkmark.circle.fill" : "circle")
                            }.buttonStyle(.bordered).controlSize(.small)
                        }
                        TextField("Your answer", text: Binding(get: { answers[question.id] ?? "" }, set: { answers[question.id] = $0; choices[question.id] = [] })).textFieldStyle(.roundedBorder)
                    }
                }
            }
            HStack {
                Button(approval.questions.isEmpty ? "Deny" : "Cancel") { answer(false, [:]) }.buttonStyle(.bordered)
                Spacer()
                Button(approval.questions.isEmpty ? "Allow once" : "Send answers") { answer(true, answers) }
                    .buttonStyle(WorkspacePrimaryButton())
                    .disabled(!approval.canReview || approval.questions.contains { (answers[$0.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            }
        }.padding(16).background(.orange.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.orange.opacity(0.25)))
    }
}


private struct WorkspacePrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .semibold)).foregroundStyle(.black)
            .padding(.horizontal, 13).padding(.vertical, 8)
            .background(Color.mint.opacity(configuration.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: 7))
            .opacity(enabled ? 1 : 0.35)
    }
}
