import Foundation
import Darwin

public protocol RPCTransport: AnyObject {
    func call(_ method: String, _ params: [String: Any]) throws -> [String: Any]
    func call(_ method: String, _ params: [String: Any], cancellation: Cancellation?) throws -> [String: Any]
}

extension RPCTransport {
    public func call(_ method: String, _ params: [String: Any], cancellation: Cancellation?) throws -> [String: Any] {
        if cancellation?.cancelled == true { throw StorageError.message("Scan cancelled") }
        return try call(method, params)
    }
}

public final class StdioRPC: RPCTransport {
    private let process = Process()
    private let input = Pipe(), output = Pipe()
    private var buffer = Data(), sequence = 0
    private var started = false
    public init(executable: String, codexHome: URL, proxy: Bool = false, cancellation: Cancellation? = nil) throws {
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = proxy ? ["app-server", "proxy"] : ["app-server", "--stdio"]
        var env = ProcessInfo.processInfo.environment; env["CODEX_HOME"] = codexHome.path
        process.environment = env
        process.standardInput = input; process.standardOutput = output; process.standardError = FileHandle.nullDevice
        try process.run()
        started = true
        _ = try call("initialize", ["clientInfo": ["name": "codex_storage", "version": "0.1.0"], "capabilities": ["experimentalApi": true]], cancellation: cancellation)
        try write(["method": "initialized", "params": [:]])
    }
    public func close() {
        guard started else { return }
        started = false
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
        process.waitUntilExit()
        try? output.fileHandleForReading.close()
    }
    deinit { close() }
    private func write(_ object: [String: Any]) throws {
        var data = try JSONSerialization.data(withJSONObject: object); data.append(10)
        try input.fileHandleForWriting.write(contentsOf: data)
    }
    public func call(_ method: String, _ params: [String: Any]) throws -> [String: Any] {
        try call(method, params, cancellation: nil)
    }
    public func call(_ method: String, _ params: [String: Any], cancellation: Cancellation?) throws -> [String: Any] {
        if cancellation?.cancelled == true { throw StorageError.message("Scan cancelled") }
        sequence += 1; let id = sequence
        try write(["id": id, "method": method, "params": params])
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            if cancellation?.cancelled == true { throw StorageError.message("Scan cancelled") }
            while let end = buffer.firstIndex(of: 10) {
                let line = buffer[..<end]; buffer.removeSubrange(...end)
                guard let value = try JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else { continue }
                // Discard notifications; never log message previews or conversation items.
                guard value["id"] as? Int == id else { continue }
                if let error = value["error"] as? [String: Any] { throw StorageError.message("Codex API failed: \(error["message"] as? String ?? "Unknown error")") }
                guard let result = value["result"] as? [String: Any] else { throw StorageError.message("Codex returned an unrecognized response.") }
                return result
            }
            var descriptor = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
            let status = poll(&descriptor, 1, 100)
            if status < 0 { throw StorageError.message("The Codex connection was interrupted.") }
            if status > 0 {
                var bytes = [UInt8](repeating: 0, count: 65536)
                let count = Darwin.read(descriptor.fd, &bytes, bytes.count)
                guard count > 0 else { throw StorageError.message("The Codex connection closed. Check the CLI version.") }
                buffer.append(contentsOf: bytes.prefix(count))
                if buffer.count > 64 * 1024 * 1024 { throw StorageError.message("A Codex response exceeded the size limit. Scanning stopped.") }
            }
        }
        throw StorageError.message("The Codex metadata request timed out. Scan again.")
    }
}

public final class CodexBackend: SessionBackend {
    private let rpc: RPCTransport
    private var cancellation: Cancellation?
    public init(rpc: RPCTransport, cancellation: Cancellation? = nil) {
        self.rpc = rpc; self.cancellation = cancellation
    }
    public static func executable() -> String? {
        let fm = FileManager.default
        let candidates = [ProcessInfo.processInfo.environment["CODEX_STORAGE_CLI"],
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
            "/Applications/Codex.app/Contents/Resources/codex", "/opt/homebrew/bin/codex", "/usr/local/bin/codex"].compactMap { $0 }
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }
    private func pages(archived: Bool) throws -> [Session] {
        var cursor: String?, cursors = Set<String>(), result: [Session] = []
        repeat {
            if cancellation?.cancelled == true { throw StorageError.message("Scan cancelled") }
            var params: [String: Any] = ["archived": archived, "limit": 100, "modelProviders": [],
                "sourceKinds": ["cli", "vscode", "exec", "appServer", "subAgent", "subAgentReview", "subAgentCompact", "subAgentThreadSpawn", "subAgentOther", "unknown"],
                "useStateDbOnly": true]
            if let cursor { params["cursor"] = cursor }
            let page = try rpc.call("thread/list", params, cancellation: cancellation)
            guard let values = page["data"] as? [[String: Any]] else { throw StorageError.message("The Codex session inventory is incomplete.") }
            for value in values {
                if value["ephemeral"] as? Bool == true { continue }
                guard let id = value["id"] as? String, let cwd = value["cwd"] as? String,
                      let status = (value["status"] as? [String: Any])?["type"] as? String,
                      !id.isEmpty, cwd.hasPrefix("/"), ["notLoaded", "idle", "active", "systemError"].contains(status) else {
                    throw StorageError.message("Session metadata is missing a required state or path; the inventory cannot be verified.")
                }
                var session = Session(id: id, cwd: cwd, archived: archived)
                session.transcript = value["path"] as? String
                result.append(session)
            }
            cursor = page["nextCursor"] as? String
            if let cursor, !cursors.insert(cursor).inserted { throw StorageError.message("Codex returned a repeated pagination cursor; the inventory cannot be verified.") }
        } while cursor != nil
        return result
    }
    public func inventory() throws -> SessionInventory {
        var byID: [String: Session] = [:]
        func merge(_ session: Session) throws {
            if let prior = byID[session.id], prior.archived != session.archived { throw StorageError.message("Archive state changed during scanning. Try again.") }
            byID[session.id] = session
        }
        for archived in [false, true] { for session in try pages(archived: archived) { try merge(session) } }
        return SessionInventory(sessions: byID.values.sorted { $0.id < $1.id },
                                issue: "Tags cover listed chats only; hidden/attached side chats are not expanded individually.")
    }
    public func inventory(cancellation: Cancellation?) throws -> SessionInventory {
        let previous = self.cancellation; self.cancellation = cancellation
        defer { self.cancellation = previous }
        return try inventory()
    }
}

public final class LocalBackend: SessionBackend {
    private let layout: Layout
    public init(layout: Layout) { self.layout = layout }
    public func inventory() throws -> SessionInventory { try inventory(cancellation: nil) }
    public func inventory(cancellation: Cancellation?) throws -> SessionInventory {
        guard let executable = CodexBackend.executable() else {
            throw StorageError.message("Codex CLI was not found. Install Codex or set CODEX_STORAGE_CLI to the installed executable.")
        }
        let rpc = try StdioRPC(executable: executable, codexHome: layout.codexHome, cancellation: cancellation)
        defer { rpc.close() }
        return try CodexBackend(rpc: rpc).inventory(cancellation: cancellation)
    }
}
