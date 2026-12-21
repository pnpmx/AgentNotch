import Darwin
import Foundation

/// A private local socket. No network service, persisted tool inputs, shell
/// execution or keyboard injection is involved in answering a request.
final class RequestBroker: @unchecked Sendable {
    static let flag = "--agent-request"
    static let maximumBytes = 524_288
    static var socketURL: URL { AppPaths.supportDirectory.appendingPathComponent("requests.sock") }
    private let queue = DispatchQueue(label: "dev.agentnotch.requests")
    private var listener: DispatchSourceRead?
    private var timer: DispatchSourceTimer?
    private var lockFD: Int32 = -1
    private var boundURL: URL?
    private var clients: [Int32: Client] = [:]
    private let changed: @Sendable ([AgentRequest]) -> Void
    private let lifetime: TimeInterval

    private final class Client {
        let fd: Int32
        let reader: DispatchSourceRead
        var data = Data()
        var request: AgentRequest?
        var deadline = Date().addingTimeInterval(5)
        init(fd: Int32, queue: DispatchQueue) {
            self.fd = fd
            reader = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            reader.setCancelHandler { Darwin.close(fd) }
        }
    }

    init(lifetime: TimeInterval = 120, changed: @escaping @Sendable ([AgentRequest]) -> Void) {
        self.lifetime = lifetime
        self.changed = changed
    }

    func start(at url: URL = RequestBroker.socketURL) throws {
        try queue.sync {
            guard listener == nil else { return }
            let directory = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            var info = stat()
            guard lstat(directory.path, &info) == 0, info.st_uid == getuid(),
                  info.st_mode & S_IFMT == S_IFDIR else { throw POSIXError(.EACCES) }
            guard chmod(directory.path, 0o700) == 0 else { throw POSIXError(.EACCES) }
            let lockPath = url.appendingPathExtension("lock").path
            let fd = Darwin.open(lockPath, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw POSIXError(.EACCES) }
            guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { Darwin.close(fd); throw POSIXError(.EADDRINUSE) }
            lockFD = fd
            do {
                var address = try Self.address(url.path)
                let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
                guard socket >= 0 else { throw POSIXError(.ENOBUFS) }
                var success = false
                defer { if !success { Darwin.close(socket) } }
                // The lock owns this path. Refuse to replace anything except our
                // user's stale socket, including symbolic links.
                if lstat(url.path, &info) == 0 {
                    guard info.st_uid == getuid(), info.st_mode & S_IFMT == S_IFSOCK else { throw POSIXError(.EACCES) }
                    guard unlink(url.path) == 0 else { throw POSIXError(.EACCES) }
                }
                let result = withUnsafePointer(to: &address) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(socket, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
                }
                guard result == 0 else { throw POSIXError(.EADDRINUSE) }
                boundURL = url
                guard chmod(url.path, 0o600) == 0, Darwin.listen(socket, 16) == 0 else { throw POSIXError(.EACCES) }
                Self.configure(socket)
                let source = DispatchSource.makeReadSource(fileDescriptor: socket, queue: queue)
                source.setEventHandler { [weak self] in self?.acceptClients(socket) }
                source.setCancelHandler { Darwin.close(socket) }
                listener = source
                source.resume()
                let timer = DispatchSource.makeTimerSource(queue: queue)
                timer.schedule(deadline: .now() + .milliseconds(250), repeating: .milliseconds(250))
                timer.setEventHandler { [weak self] in self?.expire() }
                self.timer = timer
                timer.resume()
                success = true
            } catch {
                if let boundURL { unlink(boundURL.path); self.boundURL = nil }
                Darwin.close(lockFD); lockFD = -1
                throw error
            }
        }
    }

    func stop() {
        queue.sync {
            for fd in Array(clients.keys) { finish(fd, data: Data("{}".utf8)) }
            timer?.cancel(); timer = nil
            listener?.cancel(); listener = nil
            if let boundURL { unlink(boundURL.path); self.boundURL = nil }
            if lockFD >= 0 { Darwin.close(lockFD); lockFD = -1 }
        }
    }

    /// A queued click must still refer to the same live connection. A newly
    /// arrived request never inherits another card's decision.
    func reply(id: UUID, _ reply: AgentRequest.Reply, completion: @escaping @Sendable (Bool) -> Void = { _ in }) {
        queue.async { [weak self] in
            guard let self, let client = self.clients.values.first(where: { $0.request?.id == id }),
                  let request = client.request, client.deadline > Date() else { completion(false); return }
            var byte: UInt8 = 0
            let available = recv(client.fd, &byte, 1, MSG_PEEK | MSG_DONTWAIT)
            guard available < 0, errno == EAGAIN || errno == EWOULDBLOCK else {
                self.finish(client.fd, data: nil); completion(false); return
            }
            guard let response = request.response(to: reply) else { completion(false); return }
            completion(self.finish(client.fd, data: response))
        }
    }

    private func acceptClients(_ socket: Int32) {
        while true {
            let fd = Darwin.accept(socket, nil, nil)
            guard fd >= 0 else { return }
            var uid: uid_t = 0
            var gid: gid_t = 0
            guard clients.count < 32, getpeereid(fd, &uid, &gid) == 0, uid == getuid() else { Darwin.close(fd); continue }
            Self.configure(fd)
            let client = Client(fd: fd, queue: queue)
            clients[fd] = client
            client.reader.setEventHandler { [weak self] in self?.read(fd) }
            client.reader.resume()
        }
    }

    private func read(_ fd: Int32) {
        guard let client = clients[fd] else { return }
        var bytes = [UInt8](repeating: 0, count: 8192)
        while true {
            let count = recv(fd, &bytes, bytes.count, 0)
            if count < 0, errno == EINTR { continue }
            if count < 0, errno == EAGAIN || errno == EWOULDBLOCK { return }
            guard count > 0, client.request == nil else { finish(fd, data: nil); return }
            client.data.append(contentsOf: bytes.prefix(count))
            guard client.data.count <= Self.maximumBytes else { finish(fd, data: nil); return }
            if let end = client.data.firstIndex(of: 10) {
                guard end == client.data.index(before: client.data.endIndex),
                      let envelope = (try? JSONSerialization.jsonObject(with: client.data.prefix(upTo: end))) as? [String: Any],
                      let request = AgentRequest.parse(envelope, lifetime: lifetime) else { finish(fd, data: nil); return }
                client.request = request
                client.deadline = request.expiresAt
                client.data = Data()
                publish()
                return
            }
        }
    }

    private func expire() {
        for client in Array(clients.values) where client.deadline <= Date() { finish(client.fd, data: Data("{}".utf8)) }
    }

    @discardableResult
    private func finish(_ fd: Int32, data: Data?) -> Bool {
        guard let client = clients.removeValue(forKey: fd) else { return false }
        let sent = data.map { Self.send($0 + Data([10]), to: fd) } ?? false
        client.reader.cancel()
        if client.request != nil { publish() }
        return sent
    }

    private func publish() {
        changed(clients.values.compactMap(\.request).sorted {
            if $0.expiresAt == $1.expiresAt { return $0.id.uuidString < $1.id.uuidString }
            return $0.expiresAt < $1.expiresAt
        })
    }

    private static func address(_ path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        let bytes = Array(path.utf8) + [0]
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw POSIXError(.ENAMETOOLONG) }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return address
    }

    private static func configure(_ fd: Int32) {
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        var one: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
    }

    private static func send(_ data: Data, to fd: Int32) -> Bool {
        data.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return false }
            var offset = 0
            let deadline = Date().addingTimeInterval(1)
            while offset < data.count, Date() < deadline {
                let count = Darwin.send(fd, base.advanced(by: offset), data.count - offset, 0)
                if count > 0 { offset += count; continue }
                if count < 0, errno == EINTR { continue }
                guard count < 0, errno == EAGAIN || errno == EWOULDBLOCK else { return false }
                var writable = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                _ = poll(&writable, 1, 20)
            }
            return offset == data.count
        }
    }

    /// Testable hook-side transport. Absence, disconnect, timeout and malformed
    /// replies all leave the agent's own prompt in control.
    static func exchange(_ envelope: Data, at url: URL = socketURL, timeout: TimeInterval = 125) -> Data? {
        guard envelope.count < maximumBytes, var address = try? address(url.path) else { return nil }
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }
        configure(fd)
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { return nil }
        var uid: uid_t = 0
        var gid: gid_t = 0
        guard getpeereid(fd, &uid, &gid) == 0, uid == getuid(), send(envelope + Data([10]), to: fd) else { return nil }
        let deadline = Date().addingTimeInterval(timeout)
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while Date() < deadline {
            var ready = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let result = poll(&ready, 1, min(250, Int32(max(1, deadline.timeIntervalSinceNow * 1000))))
            if result < 0, errno == EINTR { continue }
            guard result >= 0 else { return nil }
            if result == 0 { continue }
            let count = recv(fd, &buffer, buffer.count, 0)
            guard count > 0 else { return nil }
            data.append(contentsOf: buffer.prefix(count))
            guard data.count <= maximumBytes else { return nil }
            if let end = data.firstIndex(of: 10) {
                let response = Data(data.prefix(upTo: end))
                guard (try? JSONSerialization.jsonObject(with: response)) is [String: Any] else { return nil }
                return response
            }
        }
        return nil
    }

    static func run(arguments: [String]) -> Int32 {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count,
              ["claude", "codex"].contains(arguments[index + 1]), !AgentEvents.isWorkspaceAgent else { return 0 }
        // Bound stdin as well as the socket payload. Hook writers close stdin.
        var data = Data()
        var bytes = [UInt8](repeating: 0, count: 8192)
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            var ready = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
            let result = poll(&ready, 1, 100)
            if result < 0, errno == EINTR { continue }
            guard result >= 0 else { return 0 }
            if result == 0 { continue }
            let count = Darwin.read(STDIN_FILENO, &bytes, bytes.count)
            if count == 0 { break }
            guard count > 0, data.count + count <= maximumBytes else { return 0 }
            data.append(contentsOf: bytes.prefix(count))
        }
        guard let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return 0 }
        var envelope: [String: Any] = ["source": arguments[index + 1], "payload": payload]
        if let terminal = TerminalLocator.capture(), let encoded = try? JSONEncoder().encode(terminal) {
            envelope["terminal"] = try? JSONSerialization.jsonObject(with: encoded)
        }
        guard let encoded = try? JSONSerialization.data(withJSONObject: envelope),
              let response = exchange(encoded) else { return 0 }
        FileHandle.standardOutput.write(response + Data([10]))
        return 0
    }
}
