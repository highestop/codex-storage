import Foundation

public enum CleanupKind: String, Hashable, Sendable {
    case remove
}

public struct Session: Sendable {
    public var id: String
    public var cwd: String
    public var archived: Bool
    public var transcript: String?
    public init(id: String, cwd: String, archived: Bool) {
        self.id = id; self.cwd = cwd; self.archived = archived
    }
}

public struct SessionInventory: Sendable {
    public var sessions: [Session]
    public var complete: Bool
    public var issue: String?
    public init(sessions: [Session], complete: Bool = true, issue: String? = nil) {
        self.sessions = sessions; self.complete = complete; self.issue = issue
    }
}

public protocol SessionBackend: AnyObject {
    func inventory() throws -> SessionInventory
    func inventory(cancellation: Cancellation?) throws -> SessionInventory
}

extension SessionBackend {
    public func inventory(cancellation: Cancellation?) throws -> SessionInventory { try inventory() }
}

public struct Layout: Sendable {
    public var home: URL
    public var codexHome: URL
    public var worktreeRoot: URL
    public var projects: URL?
    public var chatRoot: URL { home.appendingPathComponent("Documents/Codex") }
    public var support: URL { home.appendingPathComponent("Library/Application Support/Codex") }
    public var systemCache: URL { home.appendingPathComponent("Library/Caches/Codex") }
    public var systemCacheBundle: URL { home.appendingPathComponent("Library/Caches/com.openai.codex") }
    public var activeSessions: URL { codexHome.appendingPathComponent("sessions") }
    public var archivedSessions: URL { codexHome.appendingPathComponent("archived_sessions") }
    public static func optionalPath(_ raw: String?, home: URL) -> URL? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        if trimmed == "~" { return home.standardizedFileURL }
        if trimmed.hasPrefix("~/") { return home.appendingPathComponent(String(trimmed.dropFirst(2))).standardizedFileURL }
        return URL(fileURLWithPath: trimmed).standardizedFileURL
    }
    public init(home: URL, codexHome: URL? = nil, worktreeRoot: URL? = nil, projectsRoot: URL? = nil) {
        self.home = home.standardizedFileURL
        self.codexHome = (codexHome ?? home.appendingPathComponent(".codex")).standardizedFileURL
        self.worktreeRoot = (worktreeRoot ?? self.codexHome.appendingPathComponent("worktrees")).standardizedFileURL
        self.projects = projectsRoot?.standardizedFileURL
    }
    public var roots: [(String, URL)] {
        var items: [(String, URL)] = [("Chat Workspaces", chatRoot)]
        if let projects { items.append(("Local Projects", projects)) }
        items.append(contentsOf: [("Worktrees", worktreeRoot),
                                  ("Active Session Records", activeSessions),
                                  ("Archived Session Records", archivedSessions)])
        return items
    }
    public func display(_ path: String) -> String {
        path == home.path ? "~" : (path.hasPrefix(home.path + "/") ? "~" + path.dropFirst(home.path.count) : path)
    }
}

public struct Measurement: Sendable {
    public var logical: Int64 = 0
    public var allocated: Int64 = 0
    public var files: Int = 0
    public var isDirectory = false
    public var isRegularFile = false
    public var identity = ""
    public var inspectedEntries = 0
    public var scanning = false
    public var excluded = false
    public var countedElsewhere = false
    public var issues: [String] = []
    public var exists: Bool = true
    public var capacityLabel: String {
        if !exists { return "Not found" }
        if scanning { return "Scanning…" }
        if excluded { return "Excluded" }
        if countedElsewhere { return "Counted elsewhere" }
        if !issues.isEmpty { return identity.isEmpty ? "Unavailable" : "Partial" }
        return bytes(allocated)
    }
    public var capacityHelp: String {
        ([scanning ? "Measurement in progress; current totals are incomplete." : "Measurement finished.", "Logical size: " + bytes(logical) + ". Regular files: \(files). Allocated size counts regular-file blocks; directory metadata is excluded."] + issues).joined(separator: "\n")
    }
}

public enum StorageRowRole: Sendable, Equatable {
    case directory, cache, sizeOnly
}

public struct DiskRow: Identifiable, Sendable {
    public var id: String { path }
    public var title: String
    public var path: String
    public var measurement: Measurement
    public var detail: [DiskRow] = []
    public var role: StorageRowRole = .directory
    public var archivedCount = 0
    public var activeCount = 0
    public var canOpenInFinder: Bool {
        measurement.exists && !measurement.excluded
            && (measurement.isDirectory || measurement.isRegularFile)
    }
}

public struct Resource: Sendable {
    public var path: String
    public var measurement: Measurement
}
public struct CleanupPlan: Sendable {
    public var kind: CleanupKind
    public var targets: [Resource] = []
    var removalScope: RemovalScope? = nil
    public var estimatedBytes: Int64 { targets.reduce(0) { $0 + $1.measurement.allocated } }
    public var actionable: Bool { !targets.isEmpty }
}
public struct ScanResult: Sendable {
    public var date = Date()
    let layout: Layout
    public var rows: [DiskRow]
    public var totalLogical: Int64
    public var totalAllocated: Int64
    public var inventory: SessionInventory
    public var snapshot: AppSnapshot? = nil
    public var cancelled = false
    public var scanning = false
}
public struct CleanupOutcome: Sendable {
    public var target: String
    public var status: String
    public var detail: String
    public var removedBytes: Int64 = 0
    public var trashedBytes: Int64 = 0
    public var trashPath: String?
}
public enum StorageError: Error, LocalizedError {
    case message(String)
    public var errorDescription: String? { if case let .message(value) = self { return value }; return nil }
}
public final class Cancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    public init() {}
    public func cancel() { lock.lock(); value = true; lock.unlock() }
    public var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
}
public func bytes(_ n: Int64) -> String {
    let units = ["B", "KiB", "MiB", "GiB", "TiB", "PiB", "EiB"]
    var value = Double(max(n, 0)), unit = 0
    while value >= 1024 && unit < units.count - 1 { value /= 1024; unit += 1 }
    if unit == 0 { return "\(max(n, 0)) B" }
    var number = String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
    if number.hasSuffix(".0") { number.removeLast(2) }
    return number + " " + units[unit]
}
public func englishTimestamp(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "MMM d, yyyy, HH:mm"
    return formatter.string(from: date)
}
public func englishError(_ error: Error) -> String {
    if let error = error as? StorageError { return error.localizedDescription }
    let error = error as NSError
    return "Operation failed (\(error.domain), code \(error.code)). Check file access and try again."
}
