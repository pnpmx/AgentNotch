import SwiftUI

/// Lines longer than this are hard to follow from one to the next.
struct ReadingColumn: ViewModifier {
    func body(content: Content) -> some View {
        content.frame(maxWidth: 720, alignment: .leading).padding(.horizontal, 32).padding(.vertical, 18).frame(maxWidth: .infinity)
    }
}

struct PageHeader<Actions: View>: View {
    let title: String
    let detail: String
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1).help(title)
                Text(detail).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 12)
            actions
        }
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 11)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }
}

struct ConversationView: View {
    @ObservedObject var conversation: AgentConversation
    let animated: Bool
    var chooseProject: () -> Void
    @State private var atEnd = true
    @FocusState private var composing: Bool

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: conversation.record.displayTitle, detail: conversation.agentName + " · " + conversation.status.label) { projectButton }
            messages
            if let error = conversation.error { failure(error) }
            composer
        }
        .onAppear { composing = true }
        .onChange(of: composing) { _, focused in if focused { keepDraft() } }
    }

    private var projectButton: some View {
        Menu {
            if conversation.record.isGeneralChat != true {
                Button(tr("Show in Finder")) { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: conversation.record.cwd) }
            }
            Button(conversation.canAttachProject ? tr("Choose a project folder…") : tr("New chat in another folder…"), action: chooseProject)
        } label: { Label(conversation.record.locationLabel, systemImage: "folder").font(.system(size: 12, weight: .medium)) }
        .menuStyle(.button).buttonStyle(ActionButton(compact: true)).fixedSize()
        .help(conversation.record.isGeneralChat == true ? tr("This chat isn't tied to a project") : conversation.record.cwd)
    }

    private var messages: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if conversation.record.messages.isEmpty { welcome }
                    ForEach(MessageGroup.make(conversation.record.messages)) { group in
                        switch group.content {
                        case let .message(message): MessageView(message: message, source: conversation.record.source).equatable()
                        case let .tools(messages): ToolGroup(messages: messages).equatable()
                        }
                    }
                    ForEach(conversation.approvals) { approval in
                        ApprovalCard(approval: approval) { allow, answers in conversation.answer(approval, allow: allow, answers: answers) }
                    }
                    if conversation.busy && conversation.approvals.isEmpty {
                        HStack(spacing: 9) {
                            Spinner(color: Theme.agent(conversation.record.source), size: 13, turns: animated)
                            Text(conversation.status.label).font(.system(size: 13)).foregroundStyle(Theme.secondary)
                        }
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .modifier(ReadingColumn())
            }
            // Follow the reply, unless the reader has scrolled back.
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.containerSize.height >= $0.contentSize.height - 60 } action: { _, now in atEnd = now }
            .onChange(of: conversation.record.messages) { old, new in
                if atEnd || new.last?.role == "user" && old.count != new.count { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: conversation.approvals.count) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("What should we work on?")).font(.system(size: 24, weight: .semibold))
            Text(conversation.record.isGeneralChat == true ? tr("Ask anything, or choose a project folder first so the agent can work on your files.")
                 : tr("The agent works in %@ and asks before changing anything.", conversation.record.locationLabel))
                .font(.system(size: 14)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 60)
    }

    private func failure(_ error: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            StateMark(kind: .failed, size: 14)
            Text(error).font(.system(size: 13)).textSelection(.enabled).lineLimit(6).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let last = conversation.record.messages.last(where: { $0.role == "user" })?.text {
                Button(tr("Try again")) { conversation.record.draft = last; conversation.send() }.buttonStyle(ActionButton(compact: true)).disabled(conversation.busy)
            }
        }
        .padding(12).background(Theme.failure.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 32).frame(maxWidth: 784)
    }

    private var canSend: Bool { !conversation.record.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(tr("Message %@", conversation.agentName), text: $conversation.record.draft, axis: .vertical)
                .textFieldStyle(.plain).font(.system(size: 14)).lineSpacing(3).lineLimit(1...10).focused($composing)
                .onKeyPress(.return, phases: .down) { press in returnPressed(press) }
            HStack(spacing: 8) {
                if conversation.canAttachProject {
                    Picker(tr("Agent"), selection: $conversation.record.source) { Text("Claude").tag("claude"); Text("Codex").tag("codex") }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                Text(tr("Return sends, Shift + Return adds a line")).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
                Spacer()
                if conversation.busy {
                    Button { conversation.interrupt() } label: { Label(tr("Stop"), systemImage: "stop.fill") }.buttonStyle(ActionButton(compact: true))
                        .keyboardShortcut(".", modifiers: .command)
                } else {
                    Button { conversation.send() } label: { Label(tr("Send"), systemImage: "arrow.up") }.buttonStyle(ActionButton(role: .primary, compact: true))
                        .keyboardShortcut(.return, modifiers: .command).disabled(!canSend)
                }
            }
        }
        .padding(13).background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(composing ? .white.opacity(0.24) : Theme.hairline))
        .contentShape(Rectangle()).onTapGesture { composing = true }
        .padding(.horizontal, 32).padding(.top, 8).padding(.bottom, 20).frame(maxWidth: 784)
    }

    /// Focus selects a text field's contents, and the next key would replace a
    /// draft left there earlier. Put the cursor after it instead.
    private func keepDraft() {
        DispatchQueue.main.async {
            for window in NSApp.windows {
                guard let editor = window.firstResponder as? NSTextView, editor.isFieldEditor, editor.string == conversation.record.draft else { continue }
                let end = (editor.string as NSString).length
                if end > 0, editor.selectedRange().length == end { editor.setSelectedRange(NSRange(location: end, length: 0)) }
            }
        }
    }

    private func returnPressed(_ press: KeyPress) -> KeyPress.Result {
        let editor = (NSApp.currentEvent?.window ?? NSApp.keyWindow)?.firstResponder as? NSTextView
        // Return also confirms a word in Japanese, Chinese and Korean input.
        if editor?.hasMarkedText() == true { return .ignored }
        if press.modifiers.contains(.shift) || press.modifiers.contains(.option) {
            editor?.insertNewlineIgnoringFieldEditor(nil)
            return .handled
        }
        guard press.modifiers.isEmpty else { return .ignored }
        if canSend && !conversation.busy { conversation.send() }
        return .handled
    }
}

/// Consecutive tool calls read as one step of the work.
struct MessageGroup: Identifiable, Equatable {
    enum Content: Equatable { case message(ChatMessage), tools([ChatMessage]) }
    let id: String
    let content: Content

    static func make(_ messages: [ChatMessage]) -> [MessageGroup] {
        var groups: [MessageGroup] = []
        for message in messages {
            guard message.role == "tool" else { groups.append(.init(id: message.id, content: .message(message))); continue }
            if case let .tools(previous)? = groups.last?.content { groups[groups.count - 1] = .init(id: groups[groups.count - 1].id, content: .tools(previous + [message])) }
            else { groups.append(.init(id: message.id, content: .tools([message]))) }
        }
        return groups
    }
}

struct MessageView: View, Equatable {
    let message: ChatMessage
    let source: String

    var body: some View {
        Group {
            switch message.role {
            case "user":
                Text(verbatim: message.text).font(.system(size: 14)).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14).padding(.vertical, 10).background(Theme.raised, in: RoundedRectangle(cornerRadius: 14))
                    .frame(maxWidth: 560, alignment: .trailing).frame(maxWidth: .infinity, alignment: .trailing)
            case "notice": Text(message.text).font(.system(size: 12)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true)
            default: MarkdownView(text: message.text).equatable()
            }
        }
        .contextMenu {
            Button(tr("Copy")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(message.text, forType: .string) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(message.role == "user" ? tr("You") : source == "codex" ? "Codex" : "Claude")
    }
}

struct ToolGroup: View, Equatable {
    let messages: [ChatMessage]
    @State private var open = false
    nonisolated static func == (a: ToolGroup, b: ToolGroup) -> Bool { a.messages == b.messages }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { open.toggle() } label: {
                HStack(spacing: 8) {
                    Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 10, weight: .semibold)).frame(width: 10)
                    Text(messages.count == 1 ? Self.label(messages[0].text) : tr("%d steps, last: %@", messages.count, Self.label(messages.last!.text))).lineLimit(1)
                }
                .font(.system(size: 13)).foregroundStyle(Theme.secondary).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                ForEach(messages) { message in
                    VStack(alignment: .leading, spacing: 5) {
                        if messages.count > 1 { Text(Self.label(message.text)).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondary) }
                        // Output can run to thousands of lines; the start says enough.
                        CodeText(String(message.text.prefix(6000)) + (message.text.count > 6000 ? "\n…" : ""))
                    }
                    .padding(.leading, 18)
                }
            }
        }
    }

    /// "Bash\n{…}" → "running npm test".
    static func label(_ text: String) -> String {
        let parts = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        let first = parts.first.map(String.init) ?? ""
        guard parts.count == 2, let input = (try? JSONSerialization.jsonObject(with: Data(parts[1].utf8))) as? [String: Any] else { return first }
        return AgentSessions.activity(tool: first, input: input).text
    }
}

/// A decision inside a chat. Same shape as a request from a terminal.
private struct ApprovalCard: View {
    let approval: WorkspaceApproval
    let answer: (Bool, [String: String]) -> Void
    @State private var written: [String: String] = [:]
    @State private var choices: [String: Set<String>] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                StateMark(kind: approval.questions.isEmpty ? .needsYou : .question, size: 16)
                Text(approval.title).font(.system(size: 14, weight: .semibold))
            }
            if approval.questions.isEmpty {
                if approval.canReview { FittedScroll(maxHeight: 340) { ToolDetailView(detail: approval.detail, raw: approval.details) } }
                else {
                    Text(approval.reviewProblem ?? tr("This request is too long to review here. Decline, and ask for a smaller step."))
                        .font(.system(size: 13)).foregroundStyle(Theme.attention).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                ForEach(approval.questions) { question in
                    VStack(alignment: .leading, spacing: 7) {
                        Text(question.text).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                        ForEach(question.options, id: \.self) { option in
                            OptionRow(label: option, selected: choices[question.id, default: []].contains(option), multiple: question.multiple) {
                                written[question.id] = nil
                                if !question.multiple { choices[question.id] = [option] }
                                else if choices[question.id, default: []].remove(option) == nil { choices[question.id, default: []].insert(option) }
                            }
                        }
                        AnswerField(text: Binding(get: { written[question.id] ?? "" }, set: { written[question.id] = $0; if !$0.isEmpty { choices[question.id] = [] } }))
                    }
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Button(approval.questions.isEmpty ? tr("Deny") : tr("Cancel")) { answer(false, [:]) }
                    .buttonStyle(ActionButton(role: approval.questions.isEmpty ? .destructive : .normal))
                Button(approval.questions.isEmpty ? tr("Allow once") : tr("Send")) { answer(true, answers) }.buttonStyle(ActionButton(role: .primary))
                    .disabled(!approval.canReview || answers.count != approval.questions.count)
            }
        }
        .padding(16).background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.attention.opacity(0.35)))
    }

    private var answers: [String: String] {
        var result: [String: String] = [:]
        for question in approval.questions {
            let text = (written[question.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
                ?? question.options.filter { choices[question.id, default: []].contains($0) }.joined(separator: ", ")
            if !text.isEmpty { result[question.id] = text }
        }
        return result
    }
}
