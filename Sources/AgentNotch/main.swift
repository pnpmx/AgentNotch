import AppKit
import ApplicationServices
import Combine
import Darwin
import Foundation
import ServiceManagement
import AVFoundation
import Speech

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel(workspace: AgentWorkspace())
    private var panelController: NotchPanelController?
    private var workspaceWindow: WindowController?
    private var settingsWindow: WindowController?
    private var statusItem: NSStatusItem?
    private var launchAtLoginItem: NSMenuItem?
    private var cancellables: Set<AnyCancellable> = []
    private var diagnosticTimer: Timer?
    private var terminationSource: DispatchSourceSignal?
    private var layoutChecks: [Bool] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if let identifier = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            .contains(where: { $0.processIdentifier != getpid() && !$0.isTerminated }) {
            NSApp.terminate(nil)
            return
        }
        signal(SIGTERM, SIG_IGN)
        let terminationSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        terminationSource.setEventHandler { NSApp.terminate(nil) }
        terminationSource.resume()
        self.terminationSource = terminationSource
        panelController = NotchPanelController(model: model)
        workspaceWindow = .workspace(model)
        settingsWindow = .settings(model)
        if CommandLine.arguments.contains("--chats") { model.openWorkspace() }
        configureStatusItem()
        enableLaunchAtLoginIfNeeded()
        model.start()
        if CommandLine.arguments.contains("--diagnostics") {
            diagnosticTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.writeDiagnostics() }
            }
        }
        if CommandLine.arguments.contains("--gui-layout-check") {
            Task { @MainActor [weak self] in
                guard let self else { return }
                try? await Task.sleep(for: .seconds(1))
                let compact = self.panelController?.frame.height ?? 0
                for _ in 0..<4 {
                    self.model.isExpanded = true
                    try? await Task.sleep(for: .milliseconds(450))
                    self.layoutChecks.append((self.panelController?.frame.height ?? 0) > compact + 50)
                    self.model.isExpanded = false
                    try? await Task.sleep(for: .milliseconds(450))
                    self.layoutChecks.append(abs((self.panelController?.frame.height ?? 0) - compact) < 1)
                }
                self.writeDiagnostics()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "AgentNotch")
        statusItem = item
        installMainMenu()
        model.$uiLanguage
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildStatusMenu() }
            .store(in: &cancellables)
        model.$openAtLogin
            .receive(on: RunLoop.main)
            .sink { [weak self] on in self?.launchAtLoginItem?.state = on ? .on : .off }
            .store(in: &cancellables)
    }

    /// Never visible for a menu bar app, but it is what makes Cmd+C, Cmd+V,
    /// Cmd+W and the rest work inside its windows.
    private func installMainMenu() {
        let main = NSMenu()
        func submenu(_ title: String, _ items: [(String, Selector, String)]) {
            let menu = NSMenu(title: title)
            for (name, action, key) in items { menu.addItem(withTitle: name, action: action, keyEquivalent: key) }
            let entry = NSMenuItem()
            entry.submenu = menu
            main.addItem(entry)
        }
        submenu("AgentNotch", [("Quit", #selector(NSApplication.terminate(_:)), "q")])
        submenu("Edit", [("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"), ("Cut", #selector(NSText.cut(_:)), "x"),
                         ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"),
                         ("Select All", #selector(NSText.selectAll(_:)), "a")])
        submenu("Window", [("Close", #selector(NSWindow.performClose(_:)), "w"), ("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")])
        NSApp.mainMenu = main
    }

    /// Rebuilt whenever the interface language changes.
    private func rebuildStatusMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: tr("Open chats"), action: #selector(openChats), keyEquivalent: "")
        menu.addItem(withTitle: tr("Show or hide the notch"), action: #selector(togglePanel), keyEquivalent: "")
        menu.addItem(withTitle: tr("Settings") + "…", action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        launchAtLoginItem = menu.addItem(withTitle: tr("Open at login"), action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        launchAtLoginItem?.state = model.openAtLogin ? .on : .off
        menu.addItem(withTitle: tr("Copy diagnostics"), action: #selector(copyDiagnostics), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: tr("Quit"), action: #selector(quit), keyEquivalent: "q")
        menu.items.forEach { if $0.action != nil { $0.target = self } }
        statusItem?.menu = menu
    }

    @objc private func togglePanel() { panelController?.toggleVisibility() }
    @objc private func openChats() { model.openWorkspace() }
    @objc private func openSettings() { model.openSettings() }
    @objc private func toggleLaunchAtLogin() { model.setOpenAtLogin(!model.openAtLogin) }
    @objc private func quit() { NSApp.terminate(nil) }

    private var diagnostics: [String: Any] {
        var values = model.keyboardDiagnostics
        values["pid"] = getpid()
        values["version"] = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
        values["accessibilityTrusted"] = AXIsProcessTrusted()
        values["microphoneAuthorized"] = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        values["speechAuthorized"] = SFSpeechRecognizer.authorizationStatus() == .authorized
        values["expanded"] = model.isExpanded
        values["panelHeight"] = panelController?.frame.height ?? 0
        values["panelWidth"] = panelController?.frame.width ?? 0
        values["windowNumber"] = panelController?.windowNumber ?? 0
        values["layoutChecks"] = layoutChecks
        // Never include keystrokes, transcripts, clipboard content or account data.
        return values
    }

    @objc private func copyDiagnostics() {
        guard let data = try? JSONSerialization.data(withJSONObject: diagnostics, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func writeDiagnostics() {
        do {
            let directory = AppPaths.supportDirectory
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent("diagnostics.json")
            let data = try JSONSerialization.data(withJSONObject: diagnostics, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch { /* Optional diagnostics must never interrupt dictation. */ }
    }

    /// Restores a choice the user made, for example after a reinstall.
    private func enableLaunchAtLoginIfNeeded() {
        if LaunchAtLoginController.shouldEnableOnLaunch, !LaunchAtLoginController.isEnabled { try? LaunchAtLoginController.enable() }
    }
}

if CommandLine.arguments.contains("--claude-bridge") {
    exit(ClaudeBridgeRunner.run())
}
if CommandLine.arguments.contains("--connect-agents") {
    var failed = false
    func step(_ name: String, _ work: () throws -> Void) {
        do { try work(); print("\(name): connected") }
        catch { failed = true; fputs("\(name): \(error.localizedDescription)\n", stderr) }
    }
    step("Location") { try AgentConfig.requirePermanentLocation() }
    if failed { exit(1) }
    if AgentExecutable.find("claude") != nil {
        step("Claude Code activity") { try AgentConfig.installClaudeHooks(version: AgentConfig.installedClaudeVersion()) }
        step("Claude Code approvals") { try AgentConfig.installControls(source: "claude", at: AgentConfig.claudeSettingsURL) }
        step("Claude Code limits") { try ClaudeUsageProvider.installBridge() }
    }
    if AgentExecutable.find("codex") != nil {
        step("Codex activity") { try AgentConfig.installCodexNotify() }
        step("Codex approvals") { try AgentConfig.installControls(source: "codex", at: AgentConfig.codexHooksURL) }
        print("In your next Codex session, type /hooks and trust AgentNotch.")
    }
    exit(failed ? 1 : 0)
}
// Agent hooks run this binary briefly; never start the app for them.
if CommandLine.arguments.contains(RequestBroker.flag) {
    exit(RequestBroker.run(arguments: CommandLine.arguments))
}
if CommandLine.arguments.contains(AgentEvents.flag) {
    exit(AgentEvents.run(arguments: CommandLine.arguments))
}
if CommandLine.arguments.contains("--regression-test") {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        Task { @MainActor in exit(await RegressionTests.run()) }
        app.run()
    }
    exit(1)
}
if let index = CommandLine.arguments.firstIndex(of: "--render-interface-previews"), index + 1 < CommandLine.arguments.count {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let directory = URL(fileURLWithPath: CommandLine.arguments[index + 1], isDirectory: true)
        Task { @MainActor in exit(await InterfacePreviews.run(to: directory)) }
        app.run()
    }
    exit(1)
}
if CommandLine.arguments.contains("--workspace-smoke-test") {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task { @MainActor in exit(await WorkspaceRegressionTests.liveSmoke()) }
        app.run()
    }
    exit(1)
}
if CommandLine.arguments.contains("--self-test") {
    exit(SelfTests.run())
}
if CommandLine.arguments.contains("--login-item-status") {
    print(String(describing: SMAppService.mainApp.status))
    exit(0)
}
if CommandLine.arguments.contains("--agent-presence") {
    let presence = AgentPresence.current()
    for source in ["claude", "codex"] { print("\(source)=\(presence.instances.filter { $0.source == source }.count)") }
    exit(0)
}
// Which tab "Open" would choose for each Codex session, without opening it.
if CommandLine.arguments.contains("--find-codex-tabs") {
    MainActor.assumeIsolated {
        for session in AgentSessions.load().values.sorted(by: { $0.updatedAt > $1.updatedAt }) where session.source == "codex" {
            print("\(session.id.prefix(20)) \(session.terminal?.tty ?? TerminalLocator.codexTab(session) ?? "not open")")
        }
    }
    exit(0)
}
if CommandLine.arguments.contains("--accessibility-status") {
    print(AXIsProcessTrusted() ? "trusted" : "not-trusted")
    exit(0)
}
if CommandLine.arguments.contains("--event-tap-status") {
    let monitor = HoldSpaceMonitor()
    print(monitor.install() ? "event-tap-ready" : "event-tap-unavailable")
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
    withExtendedLifetime(delegate) {}
}
