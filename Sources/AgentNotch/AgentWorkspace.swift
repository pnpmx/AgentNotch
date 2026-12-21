import AppKit
import Combine
import Foundation

struct ChatMessage: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var role: String
    var text: String
}

struct ConversationRecord: Codable, Identifiable {
    var id = UUID()
    var source: String
    var cwd: String
    var title = "New conversation"
    var threadID: String?
    var branchID: String?
    var messages: [ChatMessage] = []
    var draft = ""
    // Nil preserves project-backed conversations saved by earlier versions.
    var isGeneralChat: Bool?
    var completedAt: Int64?

    var locationLabel: String { isGeneralChat == true ? "General chat" : URL(fileURLWithPath: cwd).lastPathComponent }
}

struct WorkspaceApproval: Identifiable {
    struct Question: Identifiable {
        var id: String
        var text: String
        var options: [String]
        var multiple: Bool
    }
    let id = UUID()
    let wireID: Any
    let method: String
    let title: String
    let input: [String: Any]
    var reviewProblem: String? = nil
    let questions: [Question]
    var details: String { WorkspaceProtocol.pretty(input) }
    var canReview: Bool { reviewProblem == nil && details.utf8.count <= 65_536 }
}

/// Protocol values only; user text is always JSON on stdin, never shell code.
enum WorkspaceProtocol {
    static func pretty(_ value: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func claudeArguments(_ record: ConversationRecord) -> [String] {
        var args = ["--print", "--verbose", "--input-format", "stream-json", "--output-format", "stream-json",
                    "--include-partial-messages", "--permission-prompt-tool", "stdio", "--permission-mode", "default"]
        if let id = record.threadID { args += ["--resume=" + id] }
        else if let id = record.branchID { args += ["--resume=" + id, "--fork-session"] }
        return args
    }

    static func approval(_ object: [String: Any], source: String, items: [String: [String: Any]] = [:]) -> WorkspaceApproval? {
        let params = (source == "claude" ? object["request"] : object["params"]) as? [String: Any] ?? [:]
        guard let id = source == "claude" ? object["request_id"] : object["id"] else { return nil }
        let method = source == "claude" ? (params["subtype"] as? String ?? "") : (object["method"] as? String ?? "")
        var input = source == "claude" ? (params["input"] as? [String: Any] ?? [:]) : params
        let tool = params["tool_name"] as? String ?? method
        let supported = source == "claude" ? method == "can_use_tool" : ["item/commandExecution/requestApproval", "item/fileChange/requestApproval", "item/tool/requestUserInput"].contains(method)
        guard supported else { return nil }
        var reviewProblem: String?
        if source == "codex" {
            let item = (params["itemId"] as? String).flatMap { items[$0] }
            if method == "item/fileChange/requestApproval" {
                if let changes = item?["changes"] as? [[String: Any]], !changes.isEmpty { input["proposedChanges"] = changes }
                else { reviewProblem = "The agent did not provide the proposed changes. Decline and ask it to show the changes first." }
            }
            if method == "item/commandExecution/requestApproval", input["command"] == nil {
                if let command = item?["command"] as? String { input["command"] = command }
                else { reviewProblem = "The agent did not provide a command to review. Decline and ask it to show the command first." }
            }
        }
        let questions = (input["questions"] as? [[String: Any]] ?? []).compactMap { q -> WorkspaceApproval.Question? in
            guard let text = q["question"] as? String else { return nil }
            return .init(id: q["id"] as? String ?? text, text: text,
                         options: (q["options"] as? [[String: Any]] ?? []).compactMap { $0["label"] as? String },
                         multiple: q["multiSelect"] as? Bool ?? false)
        }
        if method == "item/tool/requestUserInput" || tool == "AskUserQuestion" {
            guard !questions.isEmpty, questions.count <= 8, Set(questions.map(\.id)).count == questions.count else { return nil }
        }
        let title = source == "claude" ? tool : method.contains("fileChange") ? "Review file changes" : method.contains("requestUserInput") ? "Agent needs your input" : "Review command"
        return .init(wireID: id, method: method, title: title, input: input, reviewProblem: reviewProblem, questions: questions)
    }

    static func response(_ approval: WorkspaceApproval, source: String, allow: Bool, answers: [String: String]) -> [String: Any]? {
        guard !allow || approval.canReview, answers.values.allSatisfy({ $0.utf8.count <= 8192 }) else { return nil }
        guard !allow || approval.questions.allSatisfy({ !(answers[$0.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return nil }
        if source == "claude" {
            var input = approval.input
            if !approval.questions.isEmpty { input["answers"] = answers }
            let result: [String: Any] = allow ? ["behavior": "allow", "updatedInput": input] : ["behavior": "deny", "message": "Declined in AgentNotch."]
            return ["type": "control_response", "response": ["subtype": "success", "request_id": approval.wireID, "response": result]]
        }
        if approval.method == "item/tool/requestUserInput" {
            guard allow else { return nil } // Cancellation interrupts the turn instead of fabricating answers.
            return ["id": approval.wireID, "result": ["answers": answers.mapValues { ["answers": [$0]] }]]
        }
        return ["id": approval.wireID, "result": ["decision": allow ? "accept" : "decline"]]
    }
}

@MainActor
final class AgentWorkspace: ObservableObject {
    @Published var conversations: [AgentConversation] = []
    @Published var selectedID: UUID?
    @Published var error: String?
    private var observations: [UUID: AnyCancellable] = [:]
    private var saveTask: Task<Void, Never>?
    private let storage: URL?
    private let chatDirectory: URL

    init(storage: URL? = AppPaths.agentSessions.deletingLastPathComponent().appendingPathComponent("workspace.json"), chatDirectory: URL? = nil) {
        self.storage = storage
        self.chatDirectory = chatDirectory ?? (storage?.deletingLastPathComponent() ?? AppPaths.supportDirectory).appendingPathComponent("Chats", isDirectory: true)
        if let storage, let data = try? Data(contentsOf: storage), let records = try? JSONDecoder().decode([ConversationRecord].self, from: data) {
            for record in records { attach(AgentConversation(record: record)) }
            selectedID = conversations.first?.id
        }
    }

    var pendingCount: Int { conversations.reduce(0) { $0 + $1.approvals.count } }

    var selected: AgentConversation? { conversations.first { $0.id == selectedID } }

    @discardableResult
    func create(source: String, cwd: String? = nil, branch: AgentSession? = nil) -> AgentConversation {
        var record = ConversationRecord(source: source, cwd: cwd ?? branch?.cwd ?? "")
        if cwd == nil, branch == nil {
            record.isGeneralChat = true
            record.cwd = chatDirectory.appendingPathComponent(record.id.uuidString, isDirectory: true).path
        }
        if let branch {
            record.title = branch.project + " · branch"
            record.branchID = branch.source == "codex" ? String(branch.id.dropFirst("codex-".count)) : branch.id
            record.messages = [ChatMessage(role: "notice", text: "Branched from a terminal conversation. Earlier context stays with the agent; the latest exchange is shown below.")]
            if !branch.lastPrompt.isEmpty { record.messages.append(ChatMessage(role: "user", text: branch.lastPrompt)) }
            if !branch.lastMessage.isEmpty { record.messages.append(ChatMessage(role: "assistant", text: branch.lastMessage)) }
        }
        let conversation = AgentConversation(record: record)
        attach(conversation)
        selectedID = conversation.id
        save()
        return conversation
    }

    private func attach(_ conversation: AgentConversation) {
        conversations.append(conversation)
        observations[conversation.id] = conversation.objectWillChange.sink { [weak self] in
            self?.objectWillChange.send()
            self?.saveTask?.cancel()
            self?.saveTask = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                self?.save()
            }
        }
    }

    func save() {
        guard let storage else { return }
        do {
            try FileManager.default.createDirectory(at: storage.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(conversations.map(\.record))
            try data.write(to: storage, options: [.atomic])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storage.path)
        } catch { self.error = "Could not save conversations: " + error.localizedDescription }
    }

    func stop() {
        saveTask?.cancel()
        for conversation in conversations { conversation.close() }
        save()
    }
}

@MainActor
final class AgentConversation: ObservableObject, Identifiable {
    @Published var record: ConversationRecord
    @Published var busy = false
    @Published var status = "Ready"
    @Published var approvals: [WorkspaceApproval] = []
    @Published var error: String?
    nonisolated let id: UUID
    var agentName: String { record.source == "codex" ? "Codex" : "Claude" }
    var canAttachProject: Bool {
        !busy && record.threadID == nil && record.branchID == nil && !record.messages.contains { $0.role == "user" }
    }
    private var process: WorkspaceProcess?
    private var ready = false
    private var pendingText: String?
    private var rpcCounter = 0
    private var pendingRPC: [Int: String] = [:]
    private var turnID: String?
    private var partialID: String?
    private var toolItems: [String: [String: Any]] = [:]
    private var generation = UUID()
    private var startupTimeout: Task<Void, Never>?
    private let launch: (WorkspaceProcess, ConversationRecord) throws -> Void

    init(record: ConversationRecord, launch: ((WorkspaceProcess, ConversationRecord) throws -> Void)? = nil) {
        self.record = record; id = record.id
        self.launch = launch ?? { child, record in
            try child.start(source: record.source, cwd: record.cwd, arguments: record.source == "codex" ? ["app-server", "--listen", "stdio://"] : WorkspaceProtocol.claudeArguments(record))
        }
    }

    @discardableResult
    func attachProject(_ directory: URL) -> Bool {
        var isDirectory: ObjCBool = false
        guard canAttachProject, FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else { return false }
        record.cwd = directory.path
        record.isGeneralChat = false
        return true
    }

    func prepareDirectory() throws {
        if record.isGeneralChat == true {
            try FileManager.default.createDirectory(at: URL(fileURLWithPath: record.cwd), withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: record.cwd, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw NSError(domain: "AgentNotch", code: 2, userInfo: [NSLocalizedDescriptionKey: "The project folder no longer exists."])
        }
    }

    func send() {
        let text = record.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !text.isEmpty else { return }
        guard text.utf8.count <= 65_536 else { error = "Please keep each message under 64 KB."; return }
        do { try prepareDirectory() } catch { self.error = error.localizedDescription; return }
        error = nil; busy = true; record.completedAt = nil; status = "Connecting…"; pendingText = text
        record.messages.append(ChatMessage(role: "user", text: text))
        if record.title == "New conversation" { record.title = String(text.prefix(52)) }
        record.draft = ""
        if ready { startTurn(); return }
        do {
            let token = UUID(); generation = token
            let child = WorkspaceProcess()
            process = child
            child.onMessage = { [weak self] message in
                guard let self, self.generation == token else { return }
                self.receive(message)
            }
            child.onExit = { [weak self] code, detail in
                guard let self, self.generation == token else { return }
                self.ready = false; self.process = nil
                if self.busy { self.fail(detail.isEmpty ? "Agent disconnected (exit \(code)). Your message is kept above; you can retry." : detail) }
                self.approvals = []
            }
            try launch(child, record)
            if record.source == "codex" {
                rpc("initialize", ["clientInfo": ["name": "agentnotch", "title": "AgentNotch", "version": "0.9.3"], "capabilities": ["experimentalApi": false]])
            } else {
                child.send(["type": "control_request", "request_id": "initialize", "request": ["subtype": "initialize"]])
            }
            startupTimeout = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
                guard let self, !self.ready, self.generation == token else { return }
                self.fail("The agent did not connect within a minute. Check its sign-in in Terminal, then retry.")
                self.closeProcess()
            }
        } catch { fail(error.localizedDescription); closeProcess() }
    }

    private func rpc(_ method: String, _ params: [String: Any]) {
        rpcCounter += 1; pendingRPC[rpcCounter] = method
        process?.send(["id": rpcCounter, "method": method, "params": params])
    }

    private func startTurn() {
        guard let text = pendingText else { return }
        pendingText = nil; partialID = nil; toolItems = [:]; status = "Working…"
        if record.source == "codex" {
            guard let thread = record.threadID else { fail("The agent did not return a conversation ID."); return }
            rpc("turn/start", ["threadId": thread, "input": [["type": "text", "text": text]],
                               "approvalPolicy": "untrusted", "sandboxPolicy": ["type": "workspaceWrite", "writableRoots": [record.cwd], "networkAccess": false]])
        } else {
            process?.send(["type": "user", "session_id": record.threadID ?? "", "message": ["role": "user", "content": text], "parent_tool_use_id": NSNull()])
        }
    }

    func receive(_ object: [String: Any]) {
        if record.source == "codex" { receiveCodex(object) } else { receiveClaude(object) }
    }

    private func receiveCodex(_ object: [String: Any]) {
        if let id = object["id"] as? Int, object["method"] == nil, let method = pendingRPC.removeValue(forKey: id) {
            if let error = object["error"] as? [String: Any] { fail(error["message"] as? String ?? "Agent request failed."); closeProcess(); return }
            let result = object["result"] as? [String: Any] ?? [:]
            if method == "initialize" {
                process?.send(["method": "initialized", "params": [:]])
                var params: [String: Any] = ["cwd": record.cwd, "approvalPolicy": "untrusted", "sandbox": "workspace-write", "approvalsReviewer": "user"]
                if let id = record.threadID { params["threadId"] = id; params["excludeTurns"] = true; rpc("thread/resume", params) }
                else if let id = record.branchID { params["threadId"] = id; params["excludeTurns"] = true; rpc("thread/fork", params) }
                else { rpc("thread/start", params) }
            } else if ["thread/start", "thread/resume", "thread/fork"].contains(method) {
                guard let id = (result["thread"] as? [String: Any])?["id"] as? String else { fail("The agent returned no conversation ID."); closeProcess(); return }
                record.threadID = id; record.branchID = nil; ready = true; startupTimeout?.cancel(); startTurn()
            } else if method == "turn/start" { turnID = (result["turn"] as? [String: Any])?["id"] as? String }
            return
        }
        let method = object["method"] as? String ?? ""
        let params = object["params"] as? [String: Any] ?? [:]
        if let thread = params["threadId"] as? String, let expected = record.threadID, thread != expected { return }
        if object["id"] != nil {
            if let approval = WorkspaceProtocol.approval(object, source: "codex", items: toolItems) { approvals.append(approval); status = "Needs your approval" }
            else { process?.send(["id": object["id"]!, "error": ["code": -32601, "message": "This interaction is not supported in AgentNotch."]]) }
            return
        }
        switch method {
        case "turn/started": turnID = (params["turn"] as? [String: Any])?["id"] as? String
        case "item/agentMessage/delta": append(params["delta"] as? String ?? "", id: params["itemId"] as? String ?? "reply")
        case "item/started", "item/completed":
            let item = params["item"] as? [String: Any] ?? [:]
            let type = item["type"] as? String ?? ""
            let id = item["id"] as? String ?? UUID().uuidString
            if ["commandExecution", "fileChange"].contains(type) { toolItems[id] = item }
            if type == "agentMessage", method == "item/completed" { replace(item["text"] as? String ?? "", id: id, role: "assistant") }
            if type == "commandExecution" { replace([item["command"] as? String, item["aggregatedOutput"] as? String].compactMap { $0 }.joined(separator: "\n"), id: id, role: "tool") }
            if type == "fileChange" { replace("File changes\n" + WorkspaceProtocol.pretty(item), id: id, role: "tool") }
        case "serverRequest/resolved":
            if let id = params["requestId"] { approvals.removeAll { String(describing: $0.wireID) == String(describing: id) } }
        case "turn/completed":
            let turn = params["turn"] as? [String: Any] ?? [:]
            let state = turn["status"] as? String ?? "failed"
            if state == "failed" { fail((turn["error"] as? [String: Any])?["message"] as? String ?? "The turn failed.") }
            else if state == "completed" || state == "interrupted" { finish(state == "interrupted" ? "Stopped" : "Ready") }
            else { fail("The agent returned an unknown turn status: " + state) }
        case "error":
            if params["willRetry"] as? Bool != true { fail((params["error"] as? [String: Any])?["message"] as? String ?? "Agent error.") }
        default: break
        }
    }

    private func receiveClaude(_ object: [String: Any]) {
        let type = object["type"] as? String ?? ""
        if type == "control_response", let response = object["response"] as? [String: Any], response["request_id"] as? String == "initialize" {
            if response["subtype"] as? String == "error" { fail(response["error"] as? String ?? "Claude could not initialize."); closeProcess(); return }
            ready = true; startupTimeout?.cancel(); startTurn(); return
        }
        if type == "system", object["subtype"] as? String == "init", let id = object["session_id"] as? String {
            record.threadID = id; record.branchID = nil
        }
        if type == "control_request" {
            if let approval = WorkspaceProtocol.approval(object, source: "claude") { approvals.append(approval); status = "Needs your approval" }
            else if let id = object["request_id"] { process?.send(["type": "control_response", "response": ["subtype": "error", "request_id": id, "error": "Unsupported interaction."]]) }
        }
        if type == "control_cancel_request", let id = object["request_id"] as? String { approvals.removeAll { $0.wireID as? String == id } }
        guard object["parent_tool_use_id"] == nil || object["parent_tool_use_id"] is NSNull else { return }
        if type == "stream_event", let event = object["event"] as? [String: Any] {
            if event["type"] as? String == "message_start" { partialID = (event["message"] as? [String: Any])?["id"] as? String }
            if let delta = event["delta"] as? [String: Any], delta["type"] as? String == "text_delta" {
                if partialID == nil { partialID = UUID().uuidString }
                append(delta["text"] as? String ?? "", id: partialID!)
            }
        }
        if type == "assistant", let message = object["message"] as? [String: Any] {
            let content = message["content"] as? [[String: Any]] ?? []
            let text = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
            if !text.isEmpty { replace(text, id: message["id"] as? String ?? partialID ?? UUID().uuidString, role: "assistant") }
            for tool in content where tool["type"] as? String == "tool_use" {
                replace((tool["name"] as? String ?? "Tool") + "\n" + WorkspaceProtocol.pretty(tool["input"] as? [String: Any] ?? [:]), id: tool["id"] as? String ?? UUID().uuidString, role: "tool")
            }
            partialID = nil
        }
        if type == "result" {
            if let id = object["session_id"] as? String { record.threadID = id; record.branchID = nil }
            if object["is_error"] as? Bool == true {
                fail((object["errors"] as? [String])?.joined(separator: "\n") ?? object["result"] as? String ?? "Claude could not complete this turn.")
            } else { finish("Ready") }
        }
    }

    private func append(_ text: String, id: String) {
        guard !text.isEmpty else { return }
        if let index = record.messages.firstIndex(where: { $0.id == id }) { record.messages[index].text += text }
        else { record.messages.append(ChatMessage(id: id, role: "assistant", text: text)) }
    }

    private func replace(_ text: String, id: String, role: String) {
        guard !text.isEmpty else { return }
        let bounded = String(text.prefix(200_000))
        if let index = record.messages.firstIndex(where: { $0.id == id }) { record.messages[index].text = bounded }
        else { record.messages.append(ChatMessage(id: id, role: role, text: bounded)) }
    }

    func answer(_ approval: WorkspaceApproval, allow: Bool, answers: [String: String] = [:]) {
        guard process != nil, approvals.contains(where: { $0.id == approval.id }) else { return }
        if !allow, approval.method == "item/tool/requestUserInput" { interrupt(); return }
        guard let response = WorkspaceProtocol.response(approval, source: record.source, allow: allow, answers: answers) else { return }
        process?.send(response)
        approvals.removeAll { $0.id == approval.id }
        status = approvals.isEmpty ? "Working…" : "Needs your approval"
    }

    func interrupt() {
        guard busy else { return }
        if record.source == "codex", let thread = record.threadID, let turnID {
            rpc("turn/interrupt", ["threadId": thread, "turnId": turnID])
        } else if record.source == "claude", ready {
            process?.send(["type": "control_request", "request_id": UUID().uuidString, "request": ["subtype": "interrupt"]])
        } else { close(); return }
        status = "Stopping…"; approvals = []
        let token = generation
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard let self, self.generation == token, self.busy, self.status == "Stopping…" else { return }
            self.close()
        }
    }

    private func finish(_ status: String) {
        if busy && status == "Ready" && self.status != "Stopping…" {
            record.completedAt = Int64(Date().timeIntervalSince1970 * 1000)
        }
        busy = false; self.status = status; approvals = []; turnID = nil; pendingText = nil; startupTimeout?.cancel()
    }
    private func fail(_ message: String) { error = message; finish("Failed") }
    private func closeProcess() { generation = UUID(); ready = false; pendingRPC = [:]; startupTimeout?.cancel(); process?.stop(); process = nil }
    func close() { closeProcess(); finish("Stopped") }
}

/// Owns only processes started by this workspace. No keystroke injection or shell interpolation.
@MainActor
final class WorkspaceProcess {
    var onMessage: (([String: Any]) -> Void)?
    var onExit: ((Int32, String) -> Void)?
    private var child: Process?
    private var input: FileHandle?
    private let writer = DispatchQueue(label: "AgentNotch.chat.stdin")

    static func executable(_ source: String) -> URL? {
        guard ["claude", "codex"].contains(source) else { return nil }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let paths = [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"] + (ProcessInfo.processInfo.environment["PATH"] ?? "").components(separatedBy: ":")
        return paths.filter { $0.hasPrefix("/") }.map { URL(fileURLWithPath: $0).appendingPathComponent(source) }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    func start(source: String, cwd: String, arguments: [String]) throws {
        guard let executable = Self.executable(source) else { throw NSError(domain: "AgentNotch", code: 1, userInfo: [NSLocalizedDescriptionKey: "Install \(source == "codex" ? "Codex CLI" : "Claude Code") and sign in from Terminal first."]) }
        try launch(executable: executable, cwd: cwd, arguments: arguments)
    }

    func launch(executable: URL, cwd: String, arguments: [String]) throws {
        let child = Process(); let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        child.executableURL = executable; child.arguments = arguments; child.currentDirectoryURL = URL(fileURLWithPath: cwd)
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = [FileManager.default.homeDirectoryForCurrentUser.path + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")
        env.removeValue(forKey: "CLAUDECODE")
        child.environment = env
        child.standardInput = stdin; child.standardOutput = stdout; child.standardError = stderr
        try child.run(); self.child = child; input = stdin.fileHandleForWriting
        let errors = WorkspaceErrorBuffer()
        let drains = DispatchGroup()
        drains.enter()
        DispatchQueue.global(qos: .utility).async {
            defer { drains.leave() }
            while true {
                let data = stderr.fileHandleForReading.availableData
                if data.isEmpty { break }
                errors.append(data)
            }
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var buffer = Data()
            while true {
                let data = stdout.fileHandleForReading.availableData
                if data.isEmpty { break }
                buffer.append(data)
                while let newline = buffer.firstIndex(of: 10) {
                    let line = Data(buffer[..<newline]); buffer.removeSubrange(...newline)
                    if let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] {
                        DispatchQueue.main.async { [weak self] in self?.onMessage?(object) }
                    }
                }
                if buffer.count > 8 * 1024 * 1024 { child.terminate(); break }
            }
            if !buffer.isEmpty, let object = try? JSONSerialization.jsonObject(with: buffer) as? [String: Any] {
                DispatchQueue.main.async { [weak self] in self?.onMessage?(object) }
            }
            child.waitUntilExit(); _ = drains.wait(timeout: .now() + 1)
            let detail = errors.text
            DispatchQueue.main.async { [weak self] in self?.onExit?(child.terminationStatus, detail) }
        }
    }

    func send(_ value: [String: Any]) {
        guard let handle = input, var data = try? JSONSerialization.data(withJSONObject: value, options: [.withoutEscapingSlashes]) else { return }
        data.append(10)
        writer.async { [weak self] in
            do { try handle.write(contentsOf: data) }
            catch { DispatchQueue.main.async { [weak self] in self?.onExit?(-1, "Could not send to the agent: " + error.localizedDescription) } }
        }
    }

    func stop() {
        try? input?.close(); input = nil
        guard let child, child.isRunning else { return }
        child.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { if child.isRunning { kill(child.processIdentifier, SIGKILL) } }
    }
}

private final class WorkspaceErrorBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    func append(_ next: Data) { lock.lock(); defer { lock.unlock() }; data.append(next); if data.count > 8192 { data = Data(data.suffix(8192)) } }
    var text: String { lock.lock(); defer { lock.unlock() }; return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
}
