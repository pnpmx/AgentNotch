import Darwin
import Foundation

/// Read-modify-write of a small JSON file shared by the app and by the hook
/// processes that agents start, several at a time.
///
/// The lock lives beside the file and the new contents replace it in one step,
/// so a reader sees the old version or the new one, never half of it.
enum LockedFile {
    @discardableResult
    static func update<Value: Codable, T>(_ url: URL, as type: Value.Type, default empty: Value,
                                          _ change: (inout Value) -> T) throws -> T {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let lock = open(url.path + ".lock", O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard lock >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(lock) }
        while flock(lock, LOCK_EX) != 0 {
            guard errno == EINTR else { throw CocoaError(.fileLocking) }
        }
        let current = try? Data(contentsOf: url)
        var value = empty
        if let current, !current.isEmpty {
            if let decoded = try? JSONDecoder().decode(Value.self, from: current) { value = decoded }
            // Start again rather than stay broken, but keep what was there.
            else { try? current.write(to: url.appendingPathExtension("damaged"), options: .atomic) }
        }
        let result = change(&value)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let updated = try encoder.encode(value)
        if updated != current { try AppPaths.writePrivately(updated, to: url) }
        return result
    }
}

/// Edits to files that belong to another program (`settings.json`,
/// `config.toml`). They may be symbolic links into a dotfiles repository, and
/// the program may be saving them at the same moment.
enum ConfigFile {
    /// Nil only when there is no file. A file that exists but can't be read is
    /// an error: treating it as empty would overwrite the user's settings.
    static func read(_ url: URL) throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    static func readText(_ url: URL) throws -> String {
        guard let data = try read(url) else { return "" }
        guard let text = String(data: data, encoding: .utf8) else { throw AgentConfigError.malformed }
        return text
    }

    static func write(_ data: Data, to url: URL, replacing original: Data?, backup: Bool) throws {
        guard data != original else { return }
        let files = FileManager.default
        let target = url.resolvingSymlinksInPath()
        let mode = (try? files.attributesOfItem(atPath: target.path))?[.posixPermissions] as? NSNumber
        try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if backup, let original {
            let copy = target.deletingLastPathComponent()
                .appendingPathComponent("\(target.lastPathComponent).agentnotch-backup-\(UUID())")
            try original.write(to: copy, options: .withoutOverwriting)
            try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: copy.path)
        }
        guard try read(target) == original else { throw AgentConfigError.changed }
        try data.write(to: target, options: .atomic)
        try files.setAttributes([.posixPermissions: mode ?? 0o600], ofItemAtPath: target.path)
    }
}

/// Reports changes in a directory without polling. Files replaced in one step
/// (everything AgentNotch writes) change their directory.
final class DirectoryWatcher {
    private let source: DispatchSourceFileSystemObject
    private var pending: DispatchWorkItem?

    init?(_ directory: URL, onChange: @escaping () -> Void) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let descriptor = open(directory.path, O_EVTONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setCancelHandler { close(descriptor) }
        source.setEventHandler { [weak self] in
            // A burst of tool calls becomes one reload.
            guard let self, self.pending == nil else { return }
            let work = DispatchWorkItem { [weak self] in self?.pending = nil; onChange() }
            self.pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
        }
        source.resume()
    }

    deinit { source.cancel() }
}
