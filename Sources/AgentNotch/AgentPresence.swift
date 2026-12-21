import Darwin
import Foundation

/// Interactive `claude` and `codex` processes attached to a terminal.
/// Background helpers (such as Codex's app server) have no terminal and are
/// not included. Scans the whole process table: ask only when needed.
struct AgentPresence: Equatable, Sendable {
    struct Instance: Equatable, Sendable {
        let pid: Int32
        let source: String
        let tty: String?
        var cwd: String?
    }
    var instances: [Instance] = []

    static func current() -> AgentPresence {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, u_int(mib.count), nil, &size, nil, 0) == 0, size > 0 else { return AgentPresence() }
        // The process table can grow between the two calls; leave headroom.
        let capacity = size / MemoryLayout<kinfo_proc>.stride + 32
        var processes = [kinfo_proc](repeating: kinfo_proc(), count: capacity)
        size = capacity * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, u_int(mib.count), &processes, &size, nil, 0) == 0 else { return AgentPresence() }
        var presence = AgentPresence()
        for process in processes.prefix(size / MemoryLayout<kinfo_proc>.stride) {
            let device = process.kp_eproc.e_tdev
            guard device != -1 && device != 0 else { continue }
            var command = process.kp_proc.p_comm
            let name = withUnsafeBytes(of: &command) { raw in
                String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
            }
            let pid = process.kp_proc.p_pid
            guard let source = agent(named: name, pid: pid) else { continue }
            let tty = devname(device, S_IFCHR).map { "/dev/" + String(cString: $0) }
            presence.instances.append(Instance(pid: pid, source: source, tty: tty, cwd: workingDirectory(pid)))
        }
        presence.instances.sort { $0.pid < $1.pid }
        return presence
    }

    /// The one agent working in a folder. Two in the same folder can't be told
    /// apart, and guessing would open the wrong tab.
    func only(source: String, cwd: String) -> Instance? {
        let matches = instances.filter { $0.source == source && $0.cwd == cwd }
        return matches.count == 1 ? matches[0] : nil
    }

    static func workingDirectory(_ pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return path.isEmpty ? nil : path
    }

    /// Claude Code's native installer names the binary after its version
    /// (…/claude/versions/2.1.285), so the executable path decides.
    static func agent(named name: String, pid: pid_t) -> String? {
        if name == "claude" || name == "codex" { return name }
        guard name.first?.isNumber == true else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return classify(path: String(cString: buffer))
    }

    static func classify(path: String) -> String? {
        if path.contains("/claude/versions/") { return "claude" }
        if path.contains("/codex/") && path.hasSuffix("/codex") { return "codex" }
        return nil
    }
}

/// Finds the agents' command-line programs. An app opened from the Finder
/// doesn't get the terminal's PATH, so the usual places come first.
enum AgentExecutable {
    static let directories = [FileManager.default.homeDirectoryForCurrentUser.path + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]

    static func find(_ source: String) -> URL? {
        guard ["claude", "codex"].contains(source) else { return nil }
        let path = (ProcessInfo.processInfo.environment["PATH"] ?? "").components(separatedBy: ":")
        return (directories + path).filter { $0.hasPrefix("/") }
            .map { URL(fileURLWithPath: $0).appendingPathComponent(source) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}

extension Pipe {
    /// Writing to a program that has already exited must fail like any other
    /// write. By default macOS ends the writing process instead.
    func ignoreBrokenPipe() {
        _ = fcntl(fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    }
}
