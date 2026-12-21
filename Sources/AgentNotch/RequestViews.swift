import SwiftUI

struct RequestInbox: View {
    @ObservedObject var model: AppModel
    var roomy = false
    var bodyHeight: CGFloat?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(tr("Needs you"), systemImage: "hand.raised.fill")
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                Text("\(model.requests.count)").monospacedDigit()
                    .font(.system(size: 10, weight: .bold)).foregroundStyle(.orange)
            }
            if model.requests.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.requests) { request in
                            Button { model.selectedRequestID = request.id } label: {
                                HStack(spacing: 4) {
                                    Circle().fill(request.source == "codex" ? Color.mint : Color.orange).frame(width: 5, height: 5)
                                    Text(request.project).lineLimit(1)
                                    Text(String(request.sessionID.suffix(5))).foregroundStyle(.secondary)
                                }
                                .font(.system(size: 10, weight: .medium))
                                .padding(.horizontal, 9).padding(.vertical, 6)
                                .background(model.selectedRequest?.id == request.id ? Color.white.opacity(0.16) : .white.opacity(0.05), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .help(request.cwd + " · " + request.sessionID)
                        }
                    }
                }
            }
            if let request = model.selectedRequest {
                RequestCard(model: model, request: request, roomy: roomy, bodyHeight: bodyHeight).id(request.id)
            }
        }
    }
}

struct RequestCard: View {
    @ObservedObject var model: AppModel
    let request: AgentRequest
    var roomy = false
    var bodyHeight: CGFloat?
    @State private var questionIndex = 0
    @State private var showsInput = false

    private var answers: [String: String] {
        var result: [String: String] = [:]
        for question in request.questions {
            if let answer = model.questionDrafts[request.id]?[question.id]?.answer(for: question) { result[question.text] = answer }
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(request.project).font(.system(size: roomy ? 20 : 13, weight: .bold, design: .rounded))
                    Text(request.agentName + " · " + request.tool + " · " + String(request.sessionID.suffix(8)))
                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                        .help(request.sessionID)
                }
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(tr("%d s left", max(0, Int(request.expiresAt.timeIntervalSince(context.date)))))
                        .font(.system(size: 9, design: .monospaced)).foregroundStyle(.orange)
                }
            }
            Text(request.cwd).font(.system(size: 9, design: .monospaced))
                .foregroundStyle(.white.opacity(0.55)).textSelection(.enabled).lineLimit(2).help(request.cwd)
            ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !request.canReview {
                        Label(tr("This request is too large to review here. Continue in the terminal."), systemImage: "arrow.up.forward.app")
                    } else if request.kind == .question, request.questions.indices.contains(questionIndex) {
                        let question = request.questions[questionIndex]
                        HStack {
                            Text(tr("Question %d of %d", questionIndex + 1, request.questions.count)).foregroundStyle(.secondary)
                            Spacer()
                            Button { questionIndex -= 1 } label: { Image(systemName: "chevron.left") }
                                .disabled(questionIndex == 0).help(tr("Previous question"))
                            Button { questionIndex += 1 } label: { Image(systemName: "chevron.right") }
                                .disabled(questionIndex + 1 == request.questions.count).help(tr("Next question"))
                        }
                        QuestionEditor(question: question, draft: Binding(
                            get: { model.questionDrafts[request.id]?[question.id] ?? QuestionDraft() },
                            set: { model.questionDrafts[request.id, default: [:]][question.id] = $0 }))
                    } else {
                        if let preview = request.preview { ChangePreviewView(preview: preview) }
                        if request.preview != nil {
                            DisclosureGroup(tr("Full request"), isExpanded: $showsInput) { inputText }
                        } else { inputText }
                    }
                }
                .font(.system(size: roomy ? 12 : 11))
                .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            .frame(height: bodyHeight ?? (roomy ? 340 : 235))
            .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
            .onChange(of: model.questionDrafts[request.id]) { _, drafts in
                guard request.questions.indices.contains(questionIndex) else { return }
                let question = request.questions[questionIndex]
                if drafts?[question.id]?.usesCustom == true { scroll.scrollTo("answer-" + question.id, anchor: .bottom) }
            }
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                HStack(spacing: 8) {
                    Button(tr("In terminal")) { model.returnToTerminal(request) }.buttonStyle(.bordered)
                    Spacer(minLength: 0)
                    if request.kind == .permission {
                        Button(tr("Deny")) { model.respond(to: request, with: .deny) }
                            .buttonStyle(.bordered).tint(.red)
                        Button(tr("Allow once")) { model.respond(to: request, with: .allow) }
                            .buttonStyle(RequestActionStyle())
                            .disabled(!request.canReview)
                    } else {
                        Button(tr("Send answers")) { model.respond(to: request, with: .answers(answers)) }
                            .buttonStyle(RequestActionStyle())
                            .disabled(!request.canReview || answers.count != request.questions.count)
                    }
                }
                .disabled(context.date >= request.expiresAt)
            }
            .controlSize(roomy ? .regular : .small)
            .font(.system(size: roomy ? 12 : 10, weight: .semibold))
        }
    }

    private var inputText: some View {
        Text(verbatim: request.inputText).font(.system(size: roomy ? 11 : 10, design: .monospaced))
            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct QuestionEditor: View {
    let question: AgentRequest.Question
    @Binding var draft: QuestionDraft
    @FocusState private var typingAnswer: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: question.text).font(.system(size: 13, weight: .semibold)).textSelection(.enabled)
            if question.multiple { Text(tr("Choose one or more")).font(.system(size: 10)).foregroundStyle(.secondary) }
            ForEach(question.options) { option in
                Button {
                    draft.usesCustom = false
                    if question.multiple {
                        if draft.choices.contains(option.label) { draft.choices.remove(option.label) }
                        else { draft.choices.insert(option.label) }
                    } else { draft.choices = [option.label] }
                } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: !draft.usesCustom && draft.choices.contains(option.label)
                              ? "checkmark.circle.fill" : "circle").foregroundStyle(.mint)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: option.label).fontWeight(.semibold)
                            Text(verbatim: option.detail).font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(9).frame(maxWidth: .infinity, alignment: .leading)
                    .background(!draft.usesCustom && draft.choices.contains(option.label) ? Color.mint.opacity(0.1) : .white.opacity(0.04),
                                in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Toggle(tr("Write an answer"), isOn: $draft.usesCustom).toggleStyle(.checkbox)
            if draft.usesCustom {
                TextField(tr("Your answer"), text: $draft.custom, axis: .vertical)
                    .lineLimit(2...5).textFieldStyle(.roundedBorder)
                    .focused($typingAnswer).id("answer-" + question.id)
            }
        }
        .onChange(of: draft.usesCustom) { _, custom in typingAnswer = custom }
    }
}

private struct RequestActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.padding(.horizontal, 12).padding(.vertical, 6)
            .foregroundStyle(enabled ? Color.black : Color.white.opacity(0.35))
            .background(enabled ? Color.mint.opacity(configuration.isPressed ? 0.7 : 1) : Color.white.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
    }
}

struct ChangePreviewView: View {
    let preview: ChangePreview
    private var title: String {
        switch preview.kind {
        case .replacement: return tr("Proposed replacement")
        case .contents: return tr("Proposed file contents")
        case .patch: return tr("Proposed patch")
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            if !preview.path.isEmpty { Text(verbatim: preview.path).font(.system(size: 10, design: .monospaced)).textSelection(.enabled) }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(preview.lines.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .top, spacing: 8) {
                        Text(line.prefix).frame(width: 10)
                        Text(verbatim: line.text.isEmpty ? " " : line.text).textSelection(.enabled)
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(line.prefix == "+" ? Color.mint : line.prefix == "−" ? .pink : .white.opacity(0.8))
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(line.prefix == "+" ? Color.mint.opacity(0.06) : line.prefix == "−" ? Color.pink.opacity(0.06) : .clear)
                }
            }
            if preview.shortened {
                Text(tr("Preview shortened. Review the full request below.")).font(.system(size: 10)).foregroundStyle(.orange)
            }
        }
    }
}
