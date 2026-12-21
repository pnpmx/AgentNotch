import AppKit
import Darwin
import Foundation

/// Where an agent session runs: the terminal app and its tab's tty.
struct TerminalLocation: Codable, Equatable, Sendable {
    var bundleID: String?
    /// e.g. /dev/ttys004; identifies a tab in Terminal and iTerm2.
    var tty: String?
    /// The agent itself, to notice when its terminal has been closed.
    var pid: Int32?

    /// False only when the agent is known to be gone.
    var isAlive: Bool {
        guard let pid, pid > 1 else { return true }
        return kill(pid, 0) == 0 || errno == EPERM
    }
}

/// Code chats in the Claude desktop app. The app records each one in a small
/// file that ties its own chat ID to the Claude Code session.
enum DesktopChats {
    static let bundleID = "com.anthropic.claudefordesktop"
    static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Claude/claude-code-sessions")
    }

    static func chatID(session: String, in directory: URL = directory) -> String? {
        guard !session.isEmpty, let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil) else { return nil }
        for case let file as URL in files where file.lastPathComponent.hasPrefix("local_") && file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let chat = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  chat["cliSessionId"] as? String == session, let id = chat["sessionId"] as? String, link(id) != nil else { continue }
            return id
        }
        return nil
    }

    /// The link the desktop app accepts, or nil for an ID it would reject.
    static func link(_ id: String) -> URL? {
        guard id.range(of: "^local_[A-Za-z0-9-]{1,64}$", options: .regularExpression) != nil else { return nil }
        return URL(string: "claude://code/continue?session=\(id)")
    }
}

enum TerminalLocator {
    /// Called from a hook process. The terminal app comes from the
    /// environment; the tty from the nearest ancestor that has one (the hook
    /// itself runs without a terminal, its agent does not).
    static func capture(environment: [String: String] = ProcessInfo.processInfo.environment) -> TerminalLocation? {
        let bundleID = environment["__CFBundleIdentifier"].flatMap { $0.isEmpty ? nil : $0 }
        let agent = terminalAncestor()
        guard bundleID != nil || agent != nil else { return nil }
        return TerminalLocation(bundleID: bundleID, tty: agent?.tty, pid: agent?.pid)
    }

    /// Codex reports through a background server that has no terminal, so its
    /// tab is found by the folder it works in.
    static func captureCodex(cwd: String?) -> TerminalLocation? {
        var location = capture()
        if location?.tty == nil, let cwd, let agent = AgentPresence.current().only(source: "codex", cwd: cwd) {
            location = TerminalLocation(bundleID: location?.bundleID, tty: agent.tty, pid: agent.pid)
        }
        return location
    }

    private static func processInfo(_ pid: pid_t) -> kinfo_proc? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info
    }

    static func terminalAncestor(from start: pid_t = getpid(), maxDepth: Int = 8) -> (tty: String, pid: pid_t)? {
        var pid = start
        for _ in 0..<maxDepth {
            guard pid > 1, let info = processInfo(pid) else { return nil }
            let device = info.kp_eproc.e_tdev
            if device != -1 && device != 0, let name = devname(device, S_IFCHR) {
                let tty = String(cString: name)
                if tty.hasPrefix("tty") { return ("/dev/" + tty, pid) }
            }
            pid = info.kp_eproc.e_ppid
        }
        return nil
    }

    static func isValidTTY(_ tty: String) -> Bool {
        tty.range(of: #"^/dev/ttys?[0-9]+$"#, options: .regularExpression) != nil
    }

    /// AppleScript that runs `action` on the tab (`t`, in window `w`) owning
    /// `tty`. Nil for terminals without tab scripting. A window without tabs,
    /// such as Terminal's settings, is skipped: it must not hide the rest.
    private static func tabScript(bundleID: String, tty: String, terminal: String, iterm: String, otherwise: String) -> String? {
        guard isValidTTY(tty) else { return nil }
        switch bundleID {
        case "com.apple.Terminal":
            return """
            tell application id "com.apple.Terminal"
                repeat with w in windows
                    try
                        repeat with t in tabs of w
                            if tty of t is "\(tty)" then
                                \(terminal)
                            end if
                        end repeat
                    end try
                end repeat
            end tell
            return \(otherwise)
            """
        case "com.googlecode.iterm2":
            return """
            tell application id "com.googlecode.iterm2"
                repeat with w in windows
                    try
                        repeat with t in tabs of w
                            repeat with s in sessions of t
                                if tty of s is "\(tty)" then
                                    \(iterm)
                                end if
                            end repeat
                        end repeat
                    end try
                end repeat
            end tell
            return \(otherwise)
            """
        default: return nil
        }
    }

    static func selectTabScript(bundleID: String, tty: String) -> String? {
        tabScript(bundleID: bundleID, tty: tty, terminal: "set selected of t to true\nset index of w to 1\nactivate\nreturn true",
                  iterm: "select w\nselect t\nselect s\nactivate\nreturn true", otherwise: "false")
    }

    static func readTabScript(bundleID: String, tty: String) -> String? {
        tabScript(bundleID: bundleID, tty: tty, terminal: "return history of t", iterm: "return contents of s", otherwise: "\"\"")
    }

    enum JumpResult { case tab, chat, app, unavailable }

    /// Brings a session forward: its exact terminal tab or desktop chat where
    /// that is possible, otherwise the app it runs in.
    @MainActor
    static func jump(to session: AgentSession) -> JumpResult {
        var location = session.terminal
        if session.source == "codex", location?.tty == nil, let tty = codexTab(session) {
            location = TerminalLocation(bundleID: location?.bundleID, tty: tty)
        }
        if session.source == "claude", location?.tty == nil,
           let link = DesktopChats.chatID(session: session.id).flatMap(DesktopChats.link), NSWorkspace.shared.open(link) {
            return .chat
        }
        return location.map(jump) ?? .unavailable
    }

    /// Finds the tab of a Codex session, which can't name it itself. The folder
    /// settles it when only one Codex works there. Otherwise the session's last
    /// reply is on screen in its own tab and in no other.
    @MainActor
    static func codexTab(_ session: AgentSession) -> String? {
        let presence = AgentPresence.current()
        if let agent = presence.only(source: "codex", cwd: session.cwd) { return agent.tty }
        guard let bundleID = session.terminal?.bundleID else { return nil }
        let tabs = presence.instances.filter { $0.source == "codex" && $0.cwd == session.cwd }.compactMap(\.tty).compactMap { tty in
            readTabScript(bundleID: bundleID, tty: tty).flatMap { NSAppleScript(source: $0)?.executeAndReturnError(nil).stringValue }.map { (tty: tty, text: $0) }
        }
        // The reply scrolls away once the next turn begins; the prompt is there.
        return match(session.lastMessage, in: tabs) ?? match(session.lastPrompt, in: tabs)
    }

    /// The only tab showing the end of a reply. Terminals wrap and indent, and
    /// agents draw Markdown, so only letters and digits are compared.
    static func match(_ reply: String, in tabs: [(tty: String, text: String)]) -> String? {
        func letters(_ text: String) -> String { String(text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }) }
        let end = String(letters(reply).suffix(48))
        guard end.count >= 12 else { return nil }
        let found = tabs.filter { letters($0.text).contains(end) }
        return found.count == 1 ? found[0].tty : nil
    }

    @MainActor
    static func jump(to location: TerminalLocation) -> JumpResult {
        if let bundleID = location.bundleID, let tty = location.tty,
           let source = selectTabScript(bundleID: bundleID, tty: tty) {
            var error: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            if error == nil, result?.booleanValue == true { return .tab }
        }
        guard let bundleID = location.bundleID,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
            return .unavailable
        }
        return app.activate() ? .app : .unavailable
    }
}
