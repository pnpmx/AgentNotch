import AppKit
import AVFoundation
import Combine
import Foundation
import Speech

@MainActor
final class AppModel: ObservableObject {
    enum PanelTab { case agents, limits, voice }

    // MARK: State

    @Published var isExpanded = false
    @Published var panelTab: PanelTab = .limits
    @Published var dropTargeted = false
    @Published var workspaceOpen = false
    @Published var settingsOpen = false
    /// A short message about the last action. It clears itself.
    @Published var notice: String? { didSet { expireNotice() } }

    @Published var status = NotchStatus()
    @Published var sessions: [AgentSession] = []
    @Published var agentEvents: [AgentEvent] = []
    @Published var openSessionID: String?
    @Published var requests: [AgentRequest] = []
    @Published var selectedRequestID: UUID?
    @Published var questionDrafts: [UUID: [String: QuestionDraft]] = [:]
    /// Agents open in a terminal while AgentNotch isn't connected to them.
    @Published var unconnectedAgents = 0

    @Published var codexUsage: UsageSnapshot?
    @Published var claudeUsage: UsageSnapshot?
    @Published var codexError: String?
    @Published var claudeError: String?
    @Published var limitAlerts: [LimitAlert] = []
    @Published var projections: [String: Date] = [:]
    @Published var claudeSession: SessionInfo?
    @Published var refreshing = false
    @Published var week: WeekSummary?
    @Published var weekImage: URL?

    @Published var speechState: SpeechState = .idle
    @Published var liveTranscript = ""
    @Published var history: [String] = []
    @Published var accessibilityReady = false
    @Published var keyboardStatus = ""
    @Published var voicePermissionsReady = false

    @Published var claudeConfig = AgentConfiguration()
    @Published var codexConfig = AgentConfiguration()
    @Published var claudeBridgeReady = false
    /// Which agents this Mac has. Nobody needs a row for one they don't use.
    @Published var installed: Set<String> = ["claude", "codex"]
    /// Why connecting an agent failed, by source.
    @Published var connectionErrors: [String: String] = [:]
    @Published var openAtLogin = false

    /// Which page the workspace window should show next.
    @Published var workspaceTarget: NotchStatus.Target?
    let workspace: AgentWorkspace

    // MARK: Preferences

    @Published var uiLanguage: UILanguage {
        didSet {
            UserDefaults.standard.set(uiLanguage.rawValue, forKey: UILanguage.defaultsKey)
            L10n.current = uiLanguage.resolved
            // Stored messages were rendered in the previous language.
            notice = nil
            holdSpaceMonitor.republishStatus()
            refreshClaudeUsage()
            refreshStatus()
            Task { await refreshCodex() }
        }
    }
    @Published var selectedLocale: String { didSet { save(selectedLocale, "speechLocale") } }
    @Published var vocabulary: String { didSet { save(vocabulary, "vocabulary") } }
    @Published var autoEnter: Bool { didSet { save(autoEnter, "autoEnter") } }
    @Published var removeFillers: Bool { didSet { save(removeFillers, "removeFillers") } }
    @Published var limitAlertsEnabled: Bool { didSet { save(limitAlertsEnabled, "limitAlerts") } }
    @Published var agentAlertsEnabled: Bool { didSet { save(agentAlertsEnabled, "agentAlerts"); reloadEvents(); refreshStatus() } }
    @Published var soundsEnabled: Bool { didSet { save(soundsEnabled, "soundsEnabled") } }
    @Published var effectsEnabled: Bool { didSet { save(effectsEnabled, "effectsEnabled") } }
    @Published var setupDismissed: Bool { didSet { save(setupDismissed, "setupDismissed") } }
    private func save(_ value: Any, _ key: String) { UserDefaults.standard.set(value, forKey: key) }

    static let localeOptions: [(id: String, name: String)] = [
        ("es-ES", "Español"), ("en-US", "English"), ("it-IT", "Italiano"),
        ("fr-FR", "Français"), ("de-DE", "Deutsch"), ("pt-BR", "Português")
    ]
    var localeName: String { Self.localeOptions.first { $0.id == selectedLocale }?.name ?? selectedLocale }

    // MARK: Private

    private let codexProvider = CodexUsageProvider()
    private let speechService: any SpeechServing
    private let holdSpaceMonitor = HoldSpaceMonitor()
    private let soundEffects = SoundEffects()
    private var requestBroker: RequestBroker?
    private var watcher: DirectoryWatcher?
    private var timer: Timer?
    private var observations: Set<AnyCancellable> = []
    private var noticeTask: Task<Void, Never>?
    private var speechTask: Task<Void, Never>?
    private var finishingSpeech = false
    private var speechPressHeld = false
    private var targetPID: pid_t?
    private var refreshingCodex = false
    private var codexCheckedAt = Date.distantPast
    private var codexActiveAt = Date.distantPast
    private var limitTracker = LimitTracker()
    private var completionTracker = CompletionTracker()
    private var modified: [URL: Date] = [:]
    private var claudeVersion: [Int]?
    private let launchedAt = Int64(Date().timeIntervalSince1970 * 1000)
    private var dismissedEvents: Set<String> = []
    private var remindedWaits: Set<String> = []
    private var seenChats: [UUID: Int64] = [:]
    @Published private var closedSessions: Set<String> = []

    private static var nowMs: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    init(speechService: (any SpeechServing)? = nil, workspace: AgentWorkspace? = nil) {
        self.workspace = workspace ?? AgentWorkspace(storage: nil)
        self.speechService = speechService ?? SpeechService()
        let defaults = UserDefaults.standard
        func flag(_ key: String, _ fallback: Bool) -> Bool { defaults.object(forKey: key) as? Bool ?? fallback }
        selectedLocale = defaults.string(forKey: "speechLocale") ?? Self.preferredLocale(Locale.preferredLanguages)
        vocabulary = defaults.string(forKey: "vocabulary") ?? ""
        autoEnter = flag("autoEnter", false)
        removeFillers = flag("removeFillers", true)
        limitAlertsEnabled = flag("limitAlerts", true)
        agentAlertsEnabled = flag("agentAlerts", true)
        soundsEnabled = flag("soundsEnabled", false)
        effectsEnabled = flag("effectsEnabled", true)
        setupDismissed = flag("setupDismissed", false)
        uiLanguage = UILanguage.stored
        L10n.current = uiLanguage.resolved
        for chat in self.workspace.conversations { seenChats[chat.id] = chat.record.completedAt }
        // Only changes to a chat's title, state or requests arrive here.
        self.workspace.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in
            self?.objectWillChange.send()
            self?.refreshStatus()
        }.store(in: &observations)
        self.workspace.onTurnFinished = { [weak self] in self?.playFeedback(.success) }
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.refreshStatus() }.store(in: &observations)
        updateVoicePermissions()
        refreshStatus()
    }

    /// Dictate in the language the Mac is set to, when it is one we offer.
    static func preferredLocale(_ languages: [String]) -> String {
        for language in languages {
            if let match = localeOptions.first(where: { $0.id.prefix(2) == language.prefix(2) }) { return match.id }
        }
        return "en-US"
    }

    // MARK: Life cycle

    func start() {
        _ = completionTracker.update(Array(AgentSessions.load().values))
        let broker = RequestBroker { [weak self] requests in
            DispatchQueue.main.async { self?.receiveRequests(requests) }
        }
        do { try broker.start(); requestBroker = broker }
        catch { notice = tr("Approvals from the terminal aren't available: %@", error.localizedDescription) }
        startDictation()
        openAtLogin = LaunchAtLoginController.isEnabled
        refreshAgentConfigs()
        Task.detached(priority: .utility) { [weak self] in
            let version = AgentConfig.installedClaudeVersion()
            await self?.setClaudeVersion(version)
        }
        reloadFiles()
        // Everything agents report lands in this folder.
        watcher = DirectoryWatcher(AppPaths.supportDirectory) { [weak self] in
            MainActor.assumeIsolated { self?.reloadFiles() }
        }
        // Only for what changes by itself: time passing and closed terminals.
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        Task { await refreshCodex() }
    }

    private func setClaudeVersion(_ version: [Int]?) {
        claudeVersion = version
        refreshAgentConfigs()
    }

    func stop() {
        workspace.stop()
        requestBroker?.stop()
        requestBroker = nil
        watcher = nil
        timer?.invalidate()
        holdSpaceMonitor.uninstall()
        speechTask?.cancel()
        Task { await cancelSpeech() }
    }

    private func tick() {
        let now = Self.nowMs
        let closed = Set(sessions.filter { $0.terminal?.isAlive == false }.map(\.id))
        if closed != closedSessions { closedSessions = closed }
        for alert in limitTracker.dueAvailable() where limitAlertsEnabled { showLimitAlert(alert) }
        remindAboutWaiting(now: now)
        refreshStatus()
        let interval: TimeInterval = Date().timeIntervalSince(codexActiveAt) < 15 * 60 ? 5 * 60 : 30 * 60
        if Date().timeIntervalSince(codexCheckedAt) > interval { Task { await refreshCodex() } }
    }

    private func expireNotice() {
        noticeTask?.cancel()
        guard notice != nil else { return }
        noticeTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            self?.notice = nil
        }
    }

    // MARK: Files written by the agents

    private func hasChanged(_ url: URL) -> Bool {
        let date = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        guard date != modified[url] else { return false }
        modified[url] = date
        return true
    }

    private func reloadFiles() {
        if hasChanged(AppPaths.agentSessions) { reloadSessions() }
        if hasChanged(AppPaths.agentEvents) { reloadEvents() }
        if hasChanged(AppPaths.claudeSession) {
            let info = ClaudeUsageProvider.loadSession()
            if info != claudeSession { claudeSession = info }
        }
        if hasChanged(AppPaths.claudeSnapshot) || claudeUsage == nil { refreshClaudeUsage() }
        refreshStatus()
    }

    private func reloadSessions() {
        let loaded = AgentSessions.load().values.sorted { $0.updatedAt > $1.updatedAt }
        let finished = completionTracker.update(loaded)
        if loaded != sessions { sessions = loaded }
        guard finished else { return }
        if loaded.contains(where: { $0.source == "codex" && Self.nowMs - ($0.completedAt ?? 0) < 60_000 }) {
            codexActiveAt = Date()
            if Date().timeIntervalSince(codexCheckedAt) > 60 { Task { await refreshCodex() } }
        }
        guard agentAlertsEnabled else { return }
        // A light trackpad tap (Force Touch trackpads).
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        playFeedback(.success)
    }

    private func reloadEvents() {
        let events = agentAlertsEnabled ? AgentEvents.load().filter { $0.at > launchedAt && !dismissedEvents.contains($0.id) } : []
        if events != agentEvents { agentEvents = events }
    }

    // MARK: Agents

    func hasNews(_ session: AgentSession) -> Bool { agentEvents.contains { $0.sessionID == session.id } }

    func markRead(_ session: AgentSession) {
        let events = agentEvents.filter { $0.sessionID == session.id }
        guard !events.isEmpty else { return }
        dismissedEvents.formUnion(events.map(\.id))
        agentEvents.removeAll { $0.sessionID == session.id }
        refreshStatus()
    }

    /// Sessions worth listing: what needs an answer first, then news, then
    /// work in progress, then whatever was active in the last hour.
    var listedSessions: [AgentSession] {
        let now = Self.nowMs
        let owned = workspace.ownedSessions
        func rank(_ session: AgentSession) -> Int {
            switch session.notchKind(unread: hasNews(session), now: now) {
            case .needsYou: return 0
            case .question: return 1
            case .failed, .done: return 2
            case .working: return 3
            case .idle: return 4
            }
        }
        return sessions.filter { session in
            guard !owned.contains(session.id) else { return false }
            if hasNews(session) { return true }
            if session.ended == true || closedSessions.contains(session.id) { return false }
            return rank(session) < 4 || now - session.updatedAt < 60 * 60 * 1000
        }.sorted { (rank($0), -$0.updatedAt) < (rank($1), -$1.updatedAt) }
    }

    /// Terminal requests, plus chats that wait for a decision.
    var pendingCount: Int { requests.count + workspace.pendingCount }
    var badgeCount: Int {
        let now = Self.nowMs
        let asking = Set(requests.map(\.sessionID))
        return pendingCount + listedSessions.filter {
            !asking.contains($0.id) && [.needsYou, .question, .failed, .done].contains($0.notchKind(unread: hasNews($0), now: now))
        }.count
    }

    private var statusItems: [NotchStatus.Item] {
        let now = Self.nowMs
        let asking = Set(requests.map(\.sessionID))
        var items = requests.map {
            NotchStatus.Item(target: .request($0.id), kind: .needsYou, name: $0.project, at: now)
        }
        items += listedSessions.filter { !asking.contains($0.id) }.map { session in
            NotchStatus.Item(target: .session(session.id), kind: session.notchKind(unread: hasNews(session), now: now),
                             name: session.project.nilIfEmpty ?? session.agentName, activity: session.activity?.text,
                             at: session.stateAt ?? session.updatedAt)
        }
        items += workspace.conversations.map { chat in
            let finished = chat.record.completedAt ?? 0
            let kind: NotchStatus.Kind = !chat.approvals.isEmpty ? .needsYou : chat.busy ? .working
                : finished > (seenChats[chat.id] ?? 0) ? .done : .idle
            return NotchStatus.Item(target: .chat(chat.id), kind: kind, name: chat.record.displayTitle, at: finished)
        }
        return items
    }

    func refreshStatus() {
        // A chat behind another window has not been seen.
        if workspaceOpen, NSApp?.isActive == true, let chat = workspace.selected { seenChats[chat.id] = chat.record.completedAt }
        let next = NotchStatus.summarize(statusItems, now: Self.nowMs)
        if next != status { status = next }
    }

    private func remindAboutWaiting(now: Int64) {
        guard agentAlertsEnabled else { return }
        for session in listedSessions where session.isBlocked && now - (session.stateAt ?? now) >= 3 * 60 * 1000 {
            if remindedWaits.insert("\(session.id)-\(session.stateAt ?? 0)").inserted { playFeedback(.attention) }
        }
    }

    /// Brings the session's terminal tab or desktop chat to the front.
    func jump(to session: AgentSession) {
        markRead(session)
        switch TerminalLocator.jump(to: session) {
        case .tab, .chat: notice = nil; isExpanded = false
        case .app: notice = tr("Opened the app. The exact tab couldn't be found.")
        case .unavailable: notice = tr("That terminal isn't open any more.")
        }
    }

    func handoff(_ session: AgentSession) {
        copy(session.handoffPrompt, notice: tr("Copied. Paste it in %@ to carry on there.", session.source == "codex" ? "Claude" : "Codex"))
    }

    func copy(_ text: String, notice message: String? = nil) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        notice = message ?? tr("Copied.")
    }

    /// Files dropped on the notch are pasted, as paths, into the frontmost app
    /// (the panel never activates, so that is where you were typing).
    func pasteDroppedPaths(_ urls: [URL]) {
        let text = urls.map { $0.path.contains(" ") ? "\"\($0.path)\"" : $0.path }.joined(separator: " ")
        guard !text.isEmpty else { return }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if let front, front != getpid(), TextInjector.paste(text, into: front) == .attempted {
            notice = tr("Path pasted where you were typing.")
        } else {
            copy(text, notice: tr("Path copied. Paste it with Cmd+V."))
        }
    }

    // MARK: Requests

    var selectedRequest: AgentRequest? { requests.first { $0.id == selectedRequestID } ?? requests.first }

    /// The notch takes the keyboard only to answer a question.
    var acceptsNotchKeyboard: Bool { isExpanded && panelTab == .agents && selectedRequest?.kind == .question }

    private func receiveRequests(_ incoming: [AgentRequest]) {
        let isNew = incoming.contains { request in !requests.contains { $0.id == request.id } }
        requests = incoming
        questionDrafts = questionDrafts.filter { entry in incoming.contains { $0.id == entry.key } }
        if !incoming.contains(where: { $0.id == selectedRequestID }) { selectedRequestID = incoming.first?.id }
        if isNew {
            if !isExpanded { panelTab = .agents }
            playFeedback(.attention)
        }
        refreshStatus()
    }

    func respond(to request: AgentRequest, with reply: AgentRequest.Reply) {
        guard requests.contains(where: { $0.id == request.id }), request.expiresAt > Date(),
              request.response(to: reply) != nil else { return }
        requestBroker?.reply(id: request.id, reply) { delivered in
            guard delivered else { return }
            // The agent reports its next step only when it takes one, which
            // for an approved build can be minutes away.
            if case .terminal = reply { return }
            let now = Self.currentMs()
            _ = try? AgentSessions.update { sessions in
                guard sessions[request.sessionID]?.state == .waiting else { return }
                sessions[request.sessionID]?.enter(.working, at: now)
            }
        }
    }
    private nonisolated static func currentMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    func returnToTerminal(_ request: AgentRequest) {
        respond(to: request, with: .terminal)
        var session = sessions.first { $0.id == request.sessionID } ?? AgentSession(id: request.sessionID, source: request.source)
        session.cwd = request.cwd
        session.terminal = request.terminal ?? session.terminal
        jump(to: session)
    }

    func playFeedback(_ cue: SoundEffects.Cue) {
        if soundsEnabled { soundEffects.play(cue) }
    }

    // MARK: Opening things

    func togglePanel(_ tab: PanelTab) {
        if isExpanded { isExpanded = false; return }
        week = nil
        panelTab = tab
        if tab == .agents {
            openSessionID = nil
            switch status.target {
            case let .chat(id) where status.kind != .idle && listedSessions.isEmpty && requests.isEmpty: openWorkspace(.chat(id)); return
            case let .session(id) where [.question, .failed, .done].contains(status.kind): openSessionID = id
            case let .request(id): selectedRequestID = id
            default: break
            }
            countUnconnectedAgents()
        }
        updateVoicePermissions()
        refreshStatus()
        isExpanded = true
        if Date().timeIntervalSince(codexCheckedAt) > 60 { Task { await refreshCodex() } }
        if let openSessionID, let session = sessions.first(where: { $0.id == openSessionID }) { markRead(session) }
    }

    func openWorkspace(_ target: NotchStatus.Target? = nil) {
        if case let .chat(id) = target { workspace.selectedID = id }
        workspaceTarget = target
        workspaceOpen = true
        isExpanded = false
        refreshStatus()
    }

    func openSettings() {
        refreshAgentConfigs()
        updateVoicePermissions()
        openAtLogin = LaunchAtLoginController.isEnabled
        settingsOpen = true
        isExpanded = false
    }

    func setOpenAtLogin(_ enabled: Bool) {
        do { try enabled ? LaunchAtLoginController.enable() : LaunchAtLoginController.disable() }
        catch { notice = tr("Couldn't change opening at login: %@", error.localizedDescription) }
        openAtLogin = LaunchAtLoginController.isEnabled
    }

    // MARK: Limits

    /// Agents with limits to show: installed ones, or any that has reported.
    var limitSources: [UsageSource] {
        let shown = [UsageSource.codex, .claude].filter { installed.contains($0.rawValue) || ($0 == .codex ? codexUsage : claudeUsage) != nil }
        return shown.isEmpty ? [.codex, .claude] : shown
    }

    func refreshAll() async {
        refreshing = true
        defer { refreshing = false }
        refreshClaudeUsage()
        await refreshCodex()
    }

    func refreshCodex() async {
        guard !refreshingCodex else { return }
        refreshingCodex = true
        codexCheckedAt = Date()
        defer { refreshingCodex = false }
        do {
            let snapshot = try await codexProvider.fetch()
            codexUsage = snapshot
            trackLimits(snapshot)
            codexError = nil
        } catch { codexError = error.localizedDescription }
    }

    func refreshClaudeUsage() {
        guard let snapshot = try? ClaudeUsageProvider.load() else {
            claudeError = claudeBridgeReady ? tr("Send Claude Code a message and its limits appear here.") : tr("Connect Claude Code to see its limits.")
            return
        }
        if snapshot != claudeUsage { trackLimits(snapshot); claudeUsage = snapshot }
        if claudeError != nil { claudeError = nil }
    }

    private func trackLimits(_ snapshot: UsageSnapshot) {
        let alerts = limitTracker.update(snapshot)
        for window in snapshot.windows { projections[window.id] = limitTracker.projection(for: window.id) }
        if limitAlertsEnabled { alerts.forEach(showLimitAlert) }
    }

    private func showLimitAlert(_ alert: LimitAlert) {
        // The latest news about a limit replaces the previous one.
        limitAlerts.removeAll { $0.windowID == alert.windowID }
        limitAlerts.append(alert)
    }

    func dismiss(_ alert: LimitAlert) { limitAlerts.removeAll { $0.id == alert.id } }

    func showWeek() {
        weekImage = nil
        week = AgentStats.weekSummary(AgentStats.load(), today: Date())
    }

    // MARK: Connections

    func refreshAgentConfigs() {
        claudeConfig = AgentConfig.claudeConfiguration(version: claudeVersion)
        codexConfig = AgentConfig.codexConfiguration()
        let found = Set(["claude", "codex"].filter { AgentExecutable.find($0) != nil })
        if found != installed { installed = found }
        let bridge = ClaudeUsageProvider.isBridgeConfigured()
        if bridge != claudeBridgeReady { claudeBridgeReady = bridge; refreshClaudeUsage() }
    }

    enum Connection { case notInstalled, off, partial, outdated, on }

    func connection(_ source: String) -> Connection {
        let config = source == "claude" ? claudeConfig : codexConfig
        let limits = source != "claude" || claudeBridgeReady
        if config.isConnected && limits { return config.hooksOutdated ? .outdated : .on }
        if config.hooksInstalled || config.controlsInstalled { return .partial }
        return installed.contains(source) ? .off : .notInstalled
    }

    /// Everything one agent needs, in one step. Each part is independent: a
    /// status line the user already has must not stop approvals from working.
    func connect(_ source: String) {
        var errors: [String] = []
        func attempt(_ step: () throws -> Void) { do { try step() } catch { errors.append(error.localizedDescription) } }
        do { try AgentConfig.requirePermanentLocation() } catch { connectionErrors[source] = error.localizedDescription; return }
        if source == "claude" {
            attempt { try AgentConfig.installClaudeHooks(version: claudeVersion) }
            attempt { try AgentConfig.installControls(source: "claude", at: AgentConfig.claudeSettingsURL) }
            attempt { try ClaudeUsageProvider.installBridge() }
        } else {
            attempt { try AgentConfig.installCodexNotify() }
            attempt { try AgentConfig.installControls(source: "codex", at: AgentConfig.codexHooksURL) }
        }
        connectionErrors[source] = errors.isEmpty ? nil : errors.joined(separator: " ")
        refreshAgentConfigs()
        if errors.isEmpty {
            notice = source == "claude" ? tr("Claude Code is connected. Sessions you start from now on appear here.")
                : tr("Codex is connected. In your next session, type /hooks and trust AgentNotch.")
        }
        countUnconnectedAgents()
    }

    /// Agents the notch can't follow yet, for the hint in an empty list.
    private func countUnconnectedAgents() {
        let missing = ["claude", "codex"].filter { [.off, .partial].contains(connection($0)) }
        guard !missing.isEmpty else { if unconnectedAgents != 0 { unconnectedAgents = 0 }; return }
        unconnectedAgents = AgentPresence.current().instances.filter { missing.contains($0.source) }.count
    }

    /// What is left to set up. Dictation is optional, so it never nags.
    var needsSetup: Bool {
        !setupDismissed && ["claude", "codex"].contains { [.off, .partial, .outdated].contains(connection($0)) }
    }

    func setDefaults(_ source: String, model: String? = nil, effort: String? = nil) {
        do {
            if source == "claude" { try AgentConfig.setClaudeDefaults(model: model, effort: effort) }
            else { try AgentConfig.setCodexDefaults(model: model, effort: effort) }
            connectionErrors[source] = nil
        } catch { connectionErrors[source] = error.localizedDescription }
        refreshAgentConfigs()
    }

    // MARK: Dictation

    private func startDictation() {
        speechService.onPartialText = { [weak self] text in self?.liveTranscript = text }
        speechService.onFailure = { [weak self] error in
            Task { @MainActor in
                guard let self else { return }
                await self.cancelSpeech()
                self.speechState = .failed(error.localizedDescription)
            }
        }
        holdSpaceMonitor.onLongPressBegan = { [weak self] in self?.beginSpeech() }
        holdSpaceMonitor.onLongPressEnded = { [weak self] in Task { @MainActor in await self?.finishSpeech() } }
        holdSpaceMonitor.onCancelled = { [weak self] in Task { @MainActor in await self?.cancelSpeech() } }
        holdSpaceMonitor.onStatus = { [weak self] status in
            if self?.keyboardStatus != status { self?.keyboardStatus = status }
        }
        holdSpaceMonitor.onAvailabilityChanged = { [weak self] available in
            if self?.accessibilityReady != available { self?.accessibilityReady = available }
        }
        accessibilityReady = holdSpaceMonitor.install()
        holdSpaceMonitor.monitorAccessibilityPermission()
    }

    func requestAccessibility() {
        holdSpaceMonitor.requestAccessibilityPermission()
        if !accessibilityReady { openPrivacySettings("Accessibility") }
    }

    func requestVoicePermissions() {
        Task {
            guard await AVCaptureDevice.requestAccess(for: .audio) else { openPrivacySettings("Microphone"); return }
            let speech = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
            }
            updateVoicePermissions()
            if speech { resetSpeechError() } else { openPrivacySettings("SpeechRecognition") }
        }
    }

    private func openPrivacySettings(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)")!)
    }

    private func updateVoicePermissions() {
        let ready = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
            && SFSpeechRecognizer.authorizationStatus() == .authorized
        if voicePermissionsReady != ready { voicePermissionsReady = ready }
    }

    func beginSpeech() {
        guard speechTask == nil, !finishingSpeech, !speechService.isRunning else { return }
        speechPressHeld = true
        targetPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        liveTranscript = ""
        speechState = .preparing
        speechTask = Task {
            defer { speechTask = nil }
            do {
                speechService.contextualStrings = vocabulary
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                try await speechService.start(localeIdentifier: selectedLocale)
                try Task.checkCancellation()
                guard speechPressHeld else { await speechService.cancel(); speechState = .idle; return }
                speechState = .listening
            } catch is CancellationError {
                await speechService.cancel()
                speechState = .idle
            } catch {
                await speechService.cancel()
                speechState = .failed(error.localizedDescription)
            }
        }
    }

    func finishSpeech() async {
        speechPressHeld = false
        if speechTask != nil { await cancelSpeech(); return }
        guard speechService.isRunning, !finishingSpeech else { return }
        finishingSpeech = true
        defer { finishingSpeech = false }
        speechState = .transcribing
        do {
            let raw = try await speechService.stop()
            let result = removeFillers ? TranscriptCleanup.removeFillers(raw, locale: selectedLocale) : raw
            liveTranscript = result
            if result.isEmpty {
                notice = tr("Nothing was heard. Hold Space and try again.")
            } else {
                history.insert(result, at: 0)
                if history.count > 8 { history.removeLast(history.count - 8) }
                switch targetPID.map({ TextInjector.paste(result, into: $0, pressEnter: autoEnter) }) ?? .unavailable {
                case .attempted: notice = nil
                case .destinationChanged: notice = tr("You switched apps, so nothing was pasted. The text is in the Voice tab.")
                case .unavailable: notice = tr("Couldn't paste. The text is in the Voice tab.")
                }
            }
            speechState = .idle
        } catch {
            await speechService.cancel()
            speechState = .failed(error.localizedDescription)
        }
    }

    func cancelSpeech() async {
        speechPressHeld = false
        targetPID = nil
        if let task = speechTask { task.cancel(); await task.value }
        await speechService.cancel()
        if speechState != .idle { speechState = .idle }
    }

    func resetSpeechError() {
        if case .failed = speechState { speechState = .idle }
    }

    var keyboardDiagnostics: [String: Any] {
        ["tapAvailable": holdSpaceMonitor.isAvailable, "acceptedPresses": holdSpaceMonitor.acceptedPresses,
         "completedPresses": holdSpaceMonitor.completedPresses]
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
