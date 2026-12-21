import AppKit
import Combine
import SwiftUI

/// Opens a window when the model asks for it, and tells the model when it is closed.
@MainActor
final class WindowController: NSObject, NSWindowDelegate {
    private let make: () -> NSWindow
    private let closed: () -> Void
    private var window: NSWindow?
    private var observation: AnyCancellable?

    init(isOpen: Published<Bool>.Publisher, closed: @escaping () -> Void, make: @escaping () -> NSWindow) {
        self.make = make
        self.closed = closed
        super.init()
        // Not only on changes: asking again brings a hidden window forward.
        observation = isOpen.receive(on: RunLoop.main).sink { [weak self] open in open ? self?.show() : self?.window?.orderOut(nil) }
    }

    private func show() {
        if window == nil {
            let window = make()
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) { closed() }

    static func workspace(_ model: AppModel) -> WindowController {
        WindowController(isOpen: model.$workspaceOpen, closed: { model.workspaceOpen = false }) {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1060, height: 740),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            window.title = "AgentNotch"
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = NSColor(Theme.window)
            window.minSize = NSSize(width: 760, height: 520)
            window.setFrameAutosaveName("AgentNotchWorkspace")
            window.contentView = NSHostingView(rootView: WorkspaceView(model: model))
            return window
        }
    }

    static func settings(_ model: AppModel) -> WindowController {
        WindowController(isOpen: model.$settingsOpen, closed: { model.settingsOpen = false }) {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 640),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.title = tr("AgentNotch Settings")
            window.minSize = NSSize(width: 460, height: 420)
            window.contentView = NSHostingView(rootView: SettingsView(model: model))
            return window
        }
    }
}

struct WorkspaceView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var workspace: AgentWorkspace
    @State private var page: Page
    @State private var renaming: AgentConversation?
    @State private var newTitle = ""
    @State private var deleting: AgentConversation?

    enum Page: Hashable { case chat, session(String), requests }

    init(model: AppModel, page: Page = .chat) {
        self.model = model
        workspace = model.workspace
        _page = State(initialValue: page)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 236).background(Theme.sidebar)
            Rectangle().fill(Theme.hairline).frame(width: 1)
            content.frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.window)
        }
        .background(Theme.window)
        .ignoresSafeArea()
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .frame(minWidth: 760, minHeight: 520)
        .onAppear { follow(model.workspaceTarget) }
        .onChange(of: model.workspaceTarget) { _, target in follow(target) }
        .alert(tr("Rename chat"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { chat in
            TextField(tr("Name"), text: $newTitle)
            Button(tr("Cancel"), role: .cancel) {}
            Button(tr("Rename")) { workspace.rename(chat, to: newTitle) }
        }
        .confirmationDialog(tr("Delete “%@”?", deleting?.record.displayTitle ?? ""),
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { chat in
            Button(tr("Delete"), role: .destructive) { workspace.delete(chat) }
            Button(tr("Cancel"), role: .cancel) {}
        } message: { chat in
            Text(chat.record.isGeneralChat == true ? tr("Files it created in its own folder go to the Trash.") : tr("Your project files are not touched."))
        }
    }

    private func follow(_ target: NotchStatus.Target?) {
        switch target {
        case let .chat(id): workspace.selectedID = id; page = .chat
        case let .session(id): page = .session(id)
        case .request: page = .requests
        case nil: return
        }
        model.workspaceTarget = nil
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            newChatButton.padding(.horizontal, 12).padding(.top, 48).padding(.bottom, 10)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if !model.requests.isEmpty {
                        row(selected: page == .requests, kind: .needsYou, source: "claude", title: tr("Needs you"),
                            detail: model.requests.map(\.project).joined(separator: ", ")) { page = .requests }
                    }
                    if !workspace.conversations.isEmpty { section(tr("Chats")) }
                    ForEach(workspace.conversations.reversed()) { chat in
                        let kind: NotchStatus.Kind = !chat.approvals.isEmpty ? .needsYou : chat.busy ? .working : chat.error != nil ? .failed : .idle
                        row(selected: page == .chat && workspace.selectedID == chat.id, kind: kind, source: chat.record.source,
                            title: chat.record.displayTitle, detail: chat.agentName + " · " + chat.record.locationLabel) {
                            workspace.selectedID = chat.id
                            page = .chat
                            model.refreshStatus()
                        }
                        .contextMenu {
                            Button(tr("Rename…")) { newTitle = chat.record.displayTitle; renaming = chat }
                            Button(tr("Delete…"), role: .destructive) { deleting = chat }
                        }
                    }
                    let sessions = model.listedSessions
                    if !sessions.isEmpty { section(tr("In your terminal")) }
                    ForEach(sessions) { session in
                        row(selected: page == .session(session.id), kind: session.notchKind(unread: model.hasNews(session), now: Int64(Date().timeIntervalSince1970 * 1000)),
                            source: session.source, title: session.project.nilIfEmpty ?? session.agentName, detail: session.agentName + " · " + session.stateText) {
                            page = .session(session.id)
                            model.markRead(session)
                        }
                    }
                }
                .padding(.horizontal, 8)
            }
            HStack {
                IconButton(symbol: "gearshape", label: tr("Settings")) { model.openSettings() }
                Spacer()
            }
            .padding(8)
        }
    }

    private var newChatButton: some View {
        Button { newChat(workspace.selected?.record.source ?? "claude") } label: {
            Label(tr("New chat"), systemImage: "square.and.pencil").frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(ActionButton()).keyboardShortcut("n", modifiers: .command)
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.tertiary)
            .padding(.horizontal, 10).padding(.top, 16).padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(selected: Bool, kind: NotchStatus.Kind, source: String, title: String, detail: String, action: @escaping () -> Void) -> some View {
        SidebarRow(selected: selected, action: action) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text(detail).font(.system(size: 11)).foregroundStyle(Theme.tertiary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if kind != .idle { StateMark(kind: kind, source: source, size: 12, animated: model.effectsEnabled) }
            }
        }
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        switch page {
        case .requests where !model.requests.isEmpty:
            VStack(alignment: .leading, spacing: 16) {
                Text(tr("Waiting for you in the terminal")).font(.system(size: 17, weight: .semibold))
                GeometryReader { proxy in
                    ScrollView { RequestInbox(model: model, maxHeight: max(160, proxy.size.height - 170)).frame(maxWidth: 720, alignment: .leading) }
                }
            }
            .padding(.horizontal, 32).padding(.top, 48).padding(.bottom, 24)
        case let .session(id):
            if let session = model.sessions.first(where: { $0.id == id }) { SessionPage(model: model, session: session) { continueHere(session) } }
            else { start }
        default:
            if let chat = workspace.selected {
                ConversationView(conversation: chat, animated: model.effectsEnabled) { chooseProject(for: chat) }.id(chat.id)
            } else { start }
        }
    }

    private var start: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("What should we work on?")).font(.system(size: 26, weight: .semibold))
            Text(tr("Chat with the agents already installed on this Mac. They use your own account, and ask before changing anything."))
                .font(.system(size: 14)).foregroundStyle(Theme.secondary).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button(tr("Chat with %@", "Claude")) { newChat("claude") }.buttonStyle(ActionButton(role: .primary))
                Button(tr("Chat with %@", "Codex")) { newChat("codex") }.buttonStyle(ActionButton())
            }
            .padding(.top, 4)
            if let error = workspace.error { Text(error).font(.system(size: 13)).foregroundStyle(Theme.attention) }
        }
        .frame(maxWidth: 440, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func newChat(_ source: String) { workspace.create(source: source); page = .chat }

    private func continueHere(_ session: AgentSession) {
        workspace.create(source: session.source, cwd: session.cwd, branch: session)
        page = .chat
    }

    private func chooseProject(for chat: AgentConversation) {
        let attaching = chat.canAttachProject
        let picker = NSOpenPanel()
        picker.message = attaching ? tr("Choose the folder the agent should work in") : tr("Choose the folder for the new chat")
        picker.prompt = tr("Choose")
        picker.canChooseFiles = false; picker.canChooseDirectories = true
        if chat.record.isGeneralChat != true { picker.directoryURL = URL(fileURLWithPath: chat.record.cwd) }
        guard picker.runModal() == .OK, let folder = picker.url else { return }
        if attaching { chat.attachProject(folder) }
        else { workspace.create(source: chat.record.source, cwd: folder.path) }
        page = .chat
    }
}

private struct SidebarRow<Content: View>: View {
    let selected: Bool
    let action: () -> Void
    @ViewBuilder let content: Content
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            content.padding(.horizontal, 10).padding(.vertical, 7)
                .background(selected ? Theme.raised : hovering ? Theme.surface : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The latest exchange of a terminal session, and the way into it.
private struct SessionPage: View {
    @ObservedObject var model: AppModel
    let session: AgentSession
    let continueHere: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: session.project.nilIfEmpty ?? session.agentName, detail: session.agentName + " · " + session.stateText) {
                Button(tr("Open")) { model.jump(to: session) }.buttonStyle(ActionButton(compact: true)).help(tr("Go to its terminal tab or desktop chat"))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if !session.lastPrompt.isEmpty { MessageView(message: .init(id: "prompt", role: "user", text: session.lastPrompt), source: session.source) }
                    if !session.lastMessage.isEmpty { MessageView(message: .init(id: "reply", role: "assistant", text: session.lastMessage), source: session.source) }
                }
                .modifier(ReadingColumn())
            }
            HStack(spacing: 16) {
                Text(tr("Continue here in a separate chat. The agent keeps everything it knows, and your terminal session stays as it is."))
                    .font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(tr("Continue here"), action: continueHere).buttonStyle(ActionButton(role: .primary)).disabled(session.cwd.isEmpty)
            }
            .padding(14).background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
            .modifier(ReadingColumn()).fixedSize(horizontal: false, vertical: true)
        }
    }
}
