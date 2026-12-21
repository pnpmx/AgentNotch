import SwiftUI

/// The open notch: one tab at a time, sized to what it has to say.
struct NotchPanelView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 2) {
                tab(.agents, tr("Agents"), badge: model.badgeCount)
                tab(.limits, tr("Limits"))
                tab(.voice, tr("Voice"))
                Spacer(minLength: 8)
                IconButton(symbol: "bubble.left.and.text.bubble.right", label: tr("Open chats")) { model.openWorkspace() }
                IconButton(symbol: "gearshape", label: tr("Settings")) { model.openSettings() }
            }
            ForEach(model.limitAlerts) { alert in LimitAlertRow(alert: alert) { model.dismiss(alert) } }
            if let week = model.week { WeekSection(model: model, week: week) }
            else {
                switch model.panelTab {
                case .agents: AgentsTab(model: model)
                case .limits: LimitsTab(model: model)
                case .voice: VoiceTab(model: model)
                }
            }
            if let notice = model.notice {
                Text(notice).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true).transition(.opacity)
            }
        }
    }

    private func tab(_ value: AppModel.PanelTab, _ title: String, badge: Int = 0) -> some View {
        let selected = model.panelTab == value && model.week == nil
        return Button { model.week = nil; model.panelTab = value } label: {
            HStack(spacing: 5) {
                Text(title)
                if badge > 0 {
                    Text("\(badge)").font(.system(size: 10, weight: .bold).monospacedDigit()).foregroundStyle(.black)
                        .padding(.horizontal, 5).padding(.vertical, 1).background(Theme.attention, in: Capsule())
                }
            }
            .font(.system(size: 13, weight: selected ? .semibold : .medium))
            .foregroundStyle(selected ? .white : Theme.secondary)
            .padding(.horizontal, 11).frame(height: 28)
            .background(selected ? Theme.raised : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct LimitAlertRow: View {
    let alert: LimitAlert
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: isWarning ? "gauge.with.dots.needle.100percent" : "arrow.counterclockwise")
                .foregroundStyle(isWarning ? Theme.attention : Theme.success)
            Text(alert.text).frame(maxWidth: .infinity, alignment: .leading)
            IconButton(symbol: "xmark", label: tr("Dismiss"), size: 10, action: dismiss)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.leading, 11).padding(.trailing, 4).padding(.vertical, 4)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 9))
    }

    private var isWarning: Bool { if case .threshold = alert { return true } else { return false } }
}

// MARK: - Agents

private struct AgentsTab: View {
    @ObservedObject var model: AppModel
    @State private var showsAll = false

    var body: some View {
        let asking = Set(model.requests.map(\.sessionID))
        let sessions = model.listedSessions.filter { !asking.contains($0.id) }
        let chats = model.workspace.conversations.filter { $0.busy || !$0.approvals.isEmpty }
        let visible = showsAll ? sessions : Array(sessions.prefix(model.requests.isEmpty ? 4 : 2))
        VStack(alignment: .leading, spacing: 6) {
            if model.needsSetup { SetupCard(model: model) }
            if !model.requests.isEmpty { RequestInbox(model: model).padding(.bottom, 4) }
            ForEach(chats) { chat in ChatRow(chat: chat, animated: model.effectsEnabled) { model.openWorkspace(.chat(chat.id)) } }
            ForEach(visible) { session in SessionRow(model: model, session: session) }
            if sessions.count > visible.count || showsAll && sessions.count > 4 {
                Button(showsAll ? tr("Show less") : tr("Show %d more", sessions.count - visible.count)) { showsAll.toggle() }
                    .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 10).padding(.vertical, 4)
            }
            if sessions.isEmpty && chats.isEmpty && model.requests.isEmpty && !model.needsSetup { empty }
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("Nothing running")).font(.system(size: 13, weight: .semibold))
            Text(tr("Start Claude Code or Codex in a terminal and it shows up here."))
                .font(.system(size: 12)).foregroundStyle(Theme.secondary)
        }
        .padding(.vertical, 8)
    }
}

/// Shown until the agents are connected. Everything else depends on it.
private struct SetupCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(outdatedOnly ? tr("Your agents can tell AgentNotch more") : tr("Connect your agents")).font(.system(size: 13, weight: .semibold))
                    Text(outdatedOnly ? tr("Update the connection so the notch also notices when a turn is stopped or fails.")
                         : model.unconnectedAgents > 0 ? tr("%d open in your terminal, but the notch can't follow them yet.", model.unconnectedAgents)
                         : tr("The notch then shows what they are doing and lets you approve from here."))
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                IconButton(symbol: "xmark", label: tr("Not now"), size: 10) { model.setupDismissed = true }
            }
            HStack(spacing: 8) {
                ForEach(["claude", "codex"], id: \.self) { source in
                    if [.off, .partial, .outdated].contains(model.connection(source)) {
                        Button((model.connection(source) == .outdated ? tr("Update %@", name(source)) : tr("Connect %@", name(source)))) { model.connect(source) }
                            .buttonStyle(ActionButton(role: .primary, compact: true))
                    }
                }
            }
            ForEach(model.connectionErrors.sorted { $0.key < $1.key }, id: \.key) { entry in
                Text(entry.value).font(.system(size: 12)).foregroundStyle(Theme.attention).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12).background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
    }

    private var outdatedOnly: Bool { !["claude", "codex"].contains { [.off, .partial].contains(model.connection($0)) } }
    private func name(_ source: String) -> String { source == "claude" ? "Claude Code" : "Codex" }
}

private struct ChatRow: View {
    @ObservedObject var chat: AgentConversation
    let animated: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            RowLabel(kind: chat.approvals.isEmpty ? .working : .needsYou, source: chat.record.source, animated: animated,
                     title: chat.record.displayTitle, detail: chat.status.label, trailing: tr("Chat"))
        }
        .buttonStyle(RowButton())
    }
}

/// State, name, what is happening, and since when: the same for every agent.
private struct RowLabel: View {
    let kind: NotchStatus.Kind
    let source: String
    var animated = true
    let title: String
    let detail: String
    let trailing: String

    var body: some View {
        HStack(spacing: 10) {
            StateMark(kind: kind, source: source, size: 15, animated: animated).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(source == "codex" ? "Codex" : "Claude").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.agent(source))
                }
                Text(detail).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(trailing).font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.tertiary)
        }
        .contentShape(Rectangle())
    }
}

private struct RowButton: ButtonStyle {
    var open = false
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.padding(.horizontal, 10).padding(.vertical, 8)
            .background(hovering && !open ? Theme.surface : .clear, in: RoundedRectangle(cornerRadius: 10))
            .onHover { hovering = $0 }
    }
}

private struct SessionRow: View {
    @ObservedObject var model: AppModel
    let session: AgentSession

    var body: some View {
        let open = model.openSessionID == session.id
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        VStack(alignment: .leading, spacing: 0) {
            Button {
                model.openSessionID = open ? nil : session.id
                model.markRead(session)
            } label: {
                TimelineView(.periodic(from: .now, by: 10)) { context in
                    RowLabel(kind: session.notchKind(unread: model.hasNews(session), now: now), source: session.source,
                             animated: model.effectsEnabled, title: session.project.nilIfEmpty ?? session.agentName,
                             detail: session.summaryLine, trailing: elapsed(context.date))
                }
            }
            .buttonStyle(RowButton(open: open))
            .accessibilityHint(tr("Shows the last reply"))
            if open { details }
        }
        .background(open ? Theme.surface : .clear, in: RoundedRectangle(cornerRadius: 10))
    }

    private func elapsed(_ date: Date) -> String {
        let since = session.state == .working && session.startedAt > 0 ? session.startedAt : session.stateAt ?? session.updatedAt
        let seconds = date.timeIntervalSince1970 - Double(since) / 1000
        return seconds < 60 ? tr("now") : UsageFormatting.duration(seconds)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !session.lastMessage.isEmpty {
                ScrollView {
                    Text(AgentText.plain(session.lastMessage)).font(.system(size: 12)).lineSpacing(2).textSelection(.enabled)
                        .foregroundStyle(.white.opacity(0.9)).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 132).fixedSize(horizontal: false, vertical: true)
            }
            if let facts { Text(facts).font(.system(size: 11)).foregroundStyle(Theme.tertiary) }
            HStack(spacing: 8) {
                Button(tr("Open")) { model.jump(to: session) }.buttonStyle(ActionButton(role: .primary, compact: true))
                    .help(tr("Go to its terminal tab or desktop chat"))
                if !session.lastMessage.isEmpty {
                    Button(tr("Copy reply")) { model.copy(session.lastMessage) }.buttonStyle(ActionButton(compact: true))
                }
                Button(session.source == "codex" ? tr("Continue in Claude") : tr("Continue in Codex")) { model.handoff(session) }
                    .buttonStyle(ActionButton(compact: true))
            }
        }
        .padding(.leading, 38).padding(.trailing, 12).padding(.bottom, 12)
    }

    private var facts: String? {
        let parts = [session.model, session.state == .working ? nil : session.lastTask?.text.nilIfEmpty].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension AgentSession {
    /// The one line that says what is going on, most specific first.
    var summaryLine: String {
        switch state {
        case .working: return activity?.text ?? stateText
        case .waiting: return question ?? tr("Waiting for your decision")
        case .failed: return failure?.nilIfEmpty ?? stateText
        case .done, .idle:
            let reply = AgentText.plain(lastMessage).split(whereSeparator: \.isNewline).first.map(String.init)
            return reply ?? stateText
        }
    }
}

// MARK: - Limits

private struct LimitsTab: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(model.limitSources, id: \.self) { source in
                    if source == .codex { card("Codex", .codex, model.codexUsage, error: model.codexError, session: nil) }
                    else { card("Claude", .claude, model.claudeUsage, error: model.claudeError, session: model.claudeSession) }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(tr("Your week")) { model.showWeek() }.buttonStyle(ActionButton(compact: true))
                Spacer()
                if model.refreshing { Spinner(color: Theme.secondary, size: 13) }
                else { IconButton(symbol: "arrow.clockwise", label: tr("Refresh")) { Task { await model.refreshAll() } } }
            }
        }
    }

    private func card(_ name: String, _ source: UsageSource, _ snapshot: UsageSnapshot?, error: String?, session: SessionInfo?) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.agent(source.rawValue))
                if let snapshot { Text(snapshot.ageLabel()).font(.system(size: 11)).foregroundStyle(Theme.tertiary) }
            }
            if let snapshot {
                ForEach(snapshot.windows.prefix(3)) { window in windowRow(window, source) }
            } else {
                Text(error ?? tr("Loading…")).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let context = session?.contextPercent {
                Text(tr("Last session: %d%% of its memory used", Int(context.rounded()))).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(12).background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
    }

    private func windowRow(_ window: UsageWindow, _ source: UsageSource) -> some View {
        let percent = window.percent()
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(window.displayLabel).font(.system(size: 12)).lineLimit(1)
                Spacer(minLength: 4)
                Text(UsageFormatting.percent(percent)).font(.system(size: 15, weight: .semibold).monospacedDigit())
            }
            UsageBar(percent: percent, color: Theme.usage(percent, source: source))
            Text(UsageFormatting.resetDescription(window.resetsAt)).font(.system(size: 11)).foregroundStyle(Theme.secondary)
            if let runsOut = model.projections[window.id], runsOut > Date(), percent < 100 {
                Text(tr("At this pace it runs out at %@", runsOut.formatted(date: .omitted, time: .shortened)))
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.attention).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Voice

private struct VoiceTab: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if case let .failed(message) = model.speechState {
                HStack(alignment: .top) {
                    Text(message).font(.system(size: 12)).foregroundStyle(Theme.attention).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(tr("OK")) { model.resetSpeechError() }.buttonStyle(ActionButton(compact: true))
                }
            }
            if !model.accessibilityReady {
                permission(tr("Let AgentNotch notice when you hold Space"), tr("Allow"), model.requestAccessibility)
            } else if !model.voicePermissionsReady {
                permission(tr("Let AgentNotch use the microphone"), tr("Allow"), model.requestVoicePermissions)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("Hold Space and speak")).font(.system(size: 13, weight: .semibold))
                    Text(tr("Works in your terminal and code editor. Release it and the text is typed for you."))
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if !model.liveTranscript.isEmpty, [.listening, .transcribing].contains(model.speechState) {
                Text(model.liveTranscript).font(.system(size: 13)).lineLimit(4)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(11).background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
            }
            ForEach(Array(model.history.prefix(4).enumerated()), id: \.offset) { _, text in
                Button { model.copy(text) } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Text(text).font(.system(size: 12)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "doc.on.doc").font(.system(size: 11)).foregroundStyle(Theme.tertiary)
                    }
                }
                .buttonStyle(RowButton()).help(tr("Copy"))
            }
            Menu {
                ForEach(AppModel.localeOptions, id: \.id) { locale in
                    Button(locale.name) { model.selectedLocale = locale.id }
                }
            } label: { Text(tr("Language: %@", model.localeName)) }
            .menuStyle(.borderlessButton).fixedSize().font(.system(size: 12)).tint(Theme.secondary)
        }
    }

    private func permission(_ title: String, _ button: String, _ action: @escaping () -> Void) -> some View {
        HStack {
            Text(title).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 10)
            Button(button, action: action).buttonStyle(ActionButton(role: .primary, compact: true))
        }
        .padding(12).background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
    }
}
