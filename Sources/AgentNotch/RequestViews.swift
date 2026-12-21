import SwiftUI

/// Decisions agents in a terminal are waiting for, one at a time.
struct RequestInbox: View {
    @ObservedObject var model: AppModel
    /// Room for the request itself; the buttons below never scroll away.
    var maxHeight: CGFloat = 250

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.requests.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.requests) { request in
                            let selected = model.selectedRequest?.id == request.id
                            Button { model.selectedRequestID = request.id } label: {
                                Text(request.project).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                    .padding(.horizontal, 10).frame(height: 24)
                                    .background(selected ? Theme.raised : Theme.surface, in: Capsule())
                                    .foregroundStyle(selected ? .white : Theme.secondary)
                            }
                            .buttonStyle(.plain).help(request.agentName + " · " + request.cwd)
                        }
                    }
                }
            }
            if let request = model.selectedRequest {
                RequestCard(model: model, request: request, maxHeight: maxHeight).id(request.id)
            }
        }
    }
}

struct RequestCard: View {
    @ObservedObject var model: AppModel
    let request: AgentRequest
    var maxHeight: CGFloat = 250
    @State private var questionIndex = 0

    private var answers: [String: String] {
        var result: [String: String] = [:]
        for question in request.questions {
            if let answer = model.questionDrafts[request.id]?[question.id]?.answer(for: question) { result[question.text] = answer }
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                StateMark(kind: request.kind == .question ? .question : .needsYou, size: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 14, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                    Text(request.project).font(.system(size: 12)).foregroundStyle(Theme.secondary).help(request.cwd)
                }
                Spacer(minLength: 0)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let seconds = max(0, Int(request.expiresAt.timeIntervalSince(context.date)))
                    Text(String(format: "%d:%02d", seconds / 60, seconds % 60)).font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(seconds < 30 ? Theme.attention : Theme.tertiary)
                        .help(tr("After this it goes back to the terminal"))
                }
            }
            FittedScroll(maxHeight: maxHeight) {
                if !request.canReview {
                    Text(tr("This request is too long to review here. Answer it in the terminal.")).font(.system(size: 13))
                } else if request.kind == .question, request.questions.indices.contains(questionIndex) {
                    let question = request.questions[questionIndex]
                    QuestionEditor(question: question, draft: Binding(
                        get: { model.questionDrafts[request.id]?[question.id] ?? QuestionDraft() },
                        set: { model.questionDrafts[request.id, default: [:]][question.id] = $0 }))
                    .id(question.id)
                } else {
                    ToolDetailView(detail: request.detail, raw: request.inputText)
                }
            }
            actions
        }
        .padding(13)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.attention.opacity(0.35)))
    }

    private var title: String {
        if request.kind == .question { return tr("%@ has a question", request.agentName) }
        if request.detail.change != nil { return tr("%@ wants to change files", request.agentName) }
        if request.detail.command != nil { return tr("%@ wants to run a command", request.agentName) }
        return tr("%@ wants to use %@", request.agentName, request.tool)
    }

    private var isLastQuestion: Bool { questionIndex + 1 >= request.questions.count }

    private var actions: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 8) {
                Button(tr("Open terminal")) { model.returnToTerminal(request) }.buttonStyle(ActionButton(compact: true))
                    .help(tr("Decide in the terminal instead"))
                Spacer(minLength: 0)
                if request.kind == .permission {
                    Button(tr("Deny")) { model.respond(to: request, with: .deny) }.buttonStyle(ActionButton(role: .destructive, compact: true))
                    Button(tr("Allow once")) { model.respond(to: request, with: .allow) }.buttonStyle(ActionButton(role: .primary, compact: true))
                        .disabled(!request.canReview)
                } else {
                    if request.questions.count > 1 {
                        Text(tr("%d of %d", questionIndex + 1, request.questions.count)).font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.secondary)
                    }
                    if questionIndex > 0 { Button(tr("Back")) { questionIndex -= 1 }.buttonStyle(ActionButton(compact: true)) }
                    if isLastQuestion {
                        Button(tr("Send")) { model.respond(to: request, with: .answers(answers)) }.buttonStyle(ActionButton(role: .primary, compact: true))
                            .disabled(!request.canReview || answers.count != request.questions.count)
                    } else {
                        Button(tr("Next")) { questionIndex += 1 }.buttonStyle(ActionButton(role: .primary, compact: true))
                            .disabled(answers[request.questions[questionIndex].text] == nil)
                    }
                }
            }
            .disabled(context.date >= request.expiresAt)
        }
    }
}

/// As tall as its content, up to a limit; only then does it scroll.
struct FittedScroll<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView { content.frame(maxWidth: .infinity, alignment: .leading) }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: maxHeight)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// What an agent wants to do. The command or change comes first, every other
/// argument after it, and the untouched request is one click away.
struct ToolDetailView: View {
    let detail: ToolDetail
    let raw: String
    @State private var showsRaw = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let purpose = detail.purpose {
                Text(purpose).font(.system(size: 13)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let command = detail.command { CodeText(command) }
            if let change = detail.change { ChangePreviewView(preview: change) }
            ForEach(detail.fields, id: \.name) { field in
                VStack(alignment: .leading, spacing: 2) {
                    Text(field.name).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.tertiary)
                    Text(verbatim: field.value).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button { showsRaw.toggle() } label: {
                Label(tr("Full request"), systemImage: showsRaw ? "chevron.down" : "chevron.right")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondary).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showsRaw { CodeText(raw) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CodeText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(verbatim: text).font(.system(size: 12, design: .monospaced)).lineSpacing(2).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.hairline))
    }
}

/// A choice the user makes by clicking anywhere on it.
struct OptionRow: View {
    let label: String
    var detail = ""
    let selected: Bool
    var multiple = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: selected ? (multiple ? "checkmark.square.fill" : "checkmark.circle.fill") : multiple ? "square" : "circle")
                    .foregroundStyle(selected ? .white : Theme.tertiary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: label).font(.system(size: 13, weight: .medium))
                    if !detail.isEmpty { Text(verbatim: detail).font(.system(size: 12)).foregroundStyle(Theme.secondary) }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11).padding(.vertical, 8)
            .background(selected ? Theme.raised : hovering ? Theme.surface : .white.opacity(0.03), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? .white.opacity(0.4) : Theme.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct AnswerField: View {
    @Binding var text: String
    var body: some View {
        TextField(tr("Or write your own answer"), text: $text, axis: .vertical).textFieldStyle(.plain).font(.system(size: 13)).lineLimit(1...5)
            .padding(.horizontal, 11).padding(.vertical, 9)
            .background(.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(text.isEmpty ? Theme.hairline : .white.opacity(0.4)))
    }
}

private struct QuestionEditor: View {
    let question: AgentRequest.Question
    @Binding var draft: QuestionDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(verbatim: question.text).font(.system(size: 13, weight: .medium)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true).padding(.bottom, 2)
            if question.multiple { Text(tr("Choose one or more")).font(.system(size: 12)).foregroundStyle(Theme.secondary) }
            ForEach(question.options) { option in
                OptionRow(label: option.label, detail: option.detail, selected: !draft.usesCustom && draft.choices.contains(option.label),
                          multiple: question.multiple) {
                    draft.usesCustom = false
                    if !question.multiple { draft.choices = [option.label] }
                    else if draft.choices.remove(option.label) == nil { draft.choices.insert(option.label) }
                }
            }
            // Writing an answer chooses it; clearing it returns to the options.
            AnswerField(text: Binding(get: { draft.custom }, set: { draft.custom = $0; draft.usesCustom = !$0.isEmpty }))
        }
    }
}

struct ChangePreviewView: View {
    let preview: ChangePreview
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !preview.path.isEmpty {
                Text(verbatim: preview.path).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.secondary)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(preview.lines.enumerated()), id: \.offset) { _, line in
                    let color = line.prefix == "+" ? Theme.success : line.prefix == "−" ? Theme.failure : Color.white.opacity(0.8)
                    HStack(alignment: .top, spacing: 8) {
                        Text(line.prefix).frame(width: 9)
                        Text(verbatim: line.text.isEmpty ? " " : line.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 12, design: .monospaced)).foregroundStyle(color)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background { Rectangle().fill(line.prefix.trimmingCharacters(in: .whitespaces).isEmpty ? .clear : color.opacity(0.10)) }
                }
            }
            .padding(.vertical, 4)
            .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.hairline))
            if preview.shortened {
                Text(tr("This is only the beginning. Open the full request to see everything.")).font(.system(size: 12)).foregroundStyle(Theme.attention)
            }
        }
    }
}
