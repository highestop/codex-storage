import Darwin
import Foundation
import StorageCore

private final class Fixture {
  let data: [String: Any]
  init() throws {
    let url = Bundle.module.url(
      forResource: "acceptance", withExtension: "json", subdirectory: "Fixtures")!
    data = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
  }
  var shared: [String: String] { data["shared"] as! [String: String] }
  func input(_ id: String, _ key: String) -> Any {
    ((data[id] as! [String: Any])["input"] as! [String: Any])[key]!
  }
  func expected(_ id: String, _ key: String) -> Any {
    ((data[id] as! [String: Any])["expected"] as! [String: Any])[key]!
  }
}
private final class Backend: SessionBackend {
  var value: SessionInventory
  var fail = false
  var calls = 0
  init(_ value: SessionInventory) { self.value = value }
  func inventory() throws -> SessionInventory {
    calls += 1
    if fail { throw StorageError.message("Metadata unavailable") }
    return value
  }
}
private final class FixtureTrash: TrashMoving {
  var fail = false
  var rejectedPath: URL?
  let root: URL
  var calls = 0
  init(_ root: URL) { self.root = root }
  func move(_ path: URL) throws -> URL {
    calls += 1
    if fail || path.path == rejectedPath?.path { throw StorageError.message("Fixture Trash failure") }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let destination = root.appendingPathComponent(UUID().uuidString + "-" + path.lastPathComponent)
    try FileManager.default.moveItem(at: path, to: destination)
    return destination
  }
}
private final class Context {
  let home: URL, layout: Layout, cwd: URL, work: URL, output: URL, projectsRoot: URL, project: URL
  let fixture: Fixture, backend: Backend, trash: FixtureTrash
  var engine: StorageEngine { StorageEngine(layout: layout, backend: backend, trash: trash) }
  init(_ fixture: Fixture) throws {
    self.fixture = fixture
    home = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("work/test-runs/" + UUID().uuidString)
    projectsRoot = home.appendingPathComponent("Workspace").standardizedFileURL
    layout = Layout(home: home, projectsRoot: projectsRoot)
    cwd = layout.chatRoot.appendingPathComponent("2026-11-24/fixture-chat")
    work = cwd.appendingPathComponent("work")
    output = cwd.appendingPathComponent("outputs/deliverable.txt")
    project = projectsRoot.appendingPathComponent("fixture-project")
    trash = FixtureTrash(home.appendingPathComponent("private-fixture-trash"))
    backend = Backend(
      SessionInventory(sessions: [
        Session(
          id: "fixture-session", cwd: cwd.path, archived: true)
      ]))
    try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(
      at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fixture.shared["workContent"]!.write(
      to: work.appendingPathComponent("temporary.txt"), atomically: true, encoding: .utf8)
    try fixture.shared["outputContent"]!.write(to: output, atomically: true, encoding: .utf8)
  }
  deinit { try? FileManager.default.removeItem(at: home) }
  @discardableResult func write(_ relative: String, _ content: String) throws -> URL {
    let path = home.appendingPathComponent(relative)
    try FileManager.default.createDirectory(
      at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
    try content.write(to: path, atomically: true, encoding: .utf8)
    return path
  }
  func cache(recognized: Bool = true) throws -> URL {
    let root = layout.systemCache.appendingPathComponent("GPUCache")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    for name in recognized ? ["index", "data_0"] : ["unknown.txt"] {
      try fixture.shared["cacheContent"]!.write(
        to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
    return root
  }
  func row(_ path: URL) throws -> DiskRow {
    func find(_ rows: [DiskRow]) -> DiskRow? {
      for row in rows {
        if row.path == path.path { return row }
        if let found = find(row.detail) { return found }
      }
      return nil
    }
    return try unwrap(find(engine.scan().rows))
  }
}

private func allRows(_ rows: [DiskRow]) -> [DiskRow] {
  rows.flatMap { [$0] + allRows($0.detail) }
}

final class AcceptanceTests {
  private var fixture: Fixture!
  func setUpWithError() throws { fixture = try Fixture() }
  private func bool(_ id: String, _ key: String) -> Bool { fixture.expected(id, key) as! Bool }
  private func writeSnapshot(_ c: Context, total: Int) throws {
    let path = AppSnapshot.path(in: c.layout)
    try FileManager.default.createDirectory(
      at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
    let record: [String: Any] = [
      "version": 5, "measuredAt": 1700000000000.0,
      "usage": [
        "codexHome": c.layout.codexHome.path, "workspacesRoot": c.layout.chatRoot.path,
        "workspaceBytes": 2, "totalBytes": total,
        "categories": AppSnapshot.categoryNames.map {
          ["category": $0, "bytes": 1] as [String: Any]
        },
      ],
    ]
    try JSONSerialization.data(withJSONObject: record).write(to: path)
  }
  func test_STORAGE_001() throws {
    let c = try Context(fixture)
    let root = c.home.appendingPathComponent("measurement")
    try FileManager.default.createDirectory(
      at: root.appendingPathComponent("nested"), withIntermediateDirectories: true)
    try "1234567890\n".write(
      to: root.appendingPathComponent("a"), atomically: true, encoding: .utf8)
    try "abcdefghij\n".write(
      to: root.appendingPathComponent("nested/b"), atomically: true, encoding: .utf8)
    try FileManager.default.createSymbolicLink(
      at: root.appendingPathComponent("external"), withDestinationURL: c.cwd)
    var seen = Set<String>()
    let a = Files.measure(root, seen: &seen)
    let b = Files.measure(root.appendingPathComponent("nested"), seen: &seen)
    expectEqual(
      a.logical + b.logical,
      (fixture.expected("STORAGE_001", "logicalBytes") as! NSNumber).int64Value)
    expectGreater(a.allocated, 0)
    expectEqual(a.files, 2)
  }
  func test_STORAGE_003() throws {
    let c = try Context(fixture)
    let total = fixture.expected("STORAGE_003", "total") as! Int
    try writeSnapshot(c, total: total)
    let snapshot = try unwrap(AppSnapshot.read(in: c.layout))
    expectEqual(snapshot.total, Int64(total))
    expectEqual(snapshot.workspace, c.layout.chatRoot.path)
    expectEqual(snapshot.categories.count, AppSnapshot.categoryNames.count)
  }
  func test_STORAGE_004() throws {
    let c = try Context(fixture)
    try writeSnapshot(c, total: 999)
    expectEqual(AppSnapshot.read(in: c.layout) != nil, bool("STORAGE_004", "accepted"))
  }
  func test_STORAGE_006() throws {
    let id = "STORAGE_006"
    let c = try Context(fixture)
    let bucket = c.layout.worktreeRoot.appendingPathComponent(
      fixture.input(id, "bucket") as! String)
    try FileManager.default.createDirectory(at: bucket, withIntermediateDirectories: true)
    try "".write(
      to: bucket.appendingPathComponent(fixture.input(id, "marker") as! String), atomically: true,
      encoding: .utf8)
    let project = c.projectsRoot.appendingPathComponent(fixture.input(id, "project") as! String)
    try FileManager.default.createDirectory(
      at: project.appendingPathComponent("nested"), withIntermediateDirectories: true)
    try (fixture.input(id, "projectContent") as! String).write(
      to: project.appendingPathComponent("nested/source.txt"), atomically: true, encoding: .utf8)
    try c.write(".codex/sessions/fixture.jsonl", fixture.shared["sourceContent"]!)
    let linkedProject = c.projectsRoot.appendingPathComponent("linked-project")
    try FileManager.default.createSymbolicLink(at: linkedProject, withDestinationURL: project)
    let scan = c.engine.scan()
    let row = try unwrap(scan.rows.first { $0.path == c.layout.worktreeRoot.path }?.detail.first)
    expectEqual(
      row.measurement.allocated, (fixture.expected(id, "bucketAllocated") as! NSNumber).int64Value)
    expectEqual(
      row.measurement.logical, (fixture.expected(id, "bucketLogical") as! NSNumber).int64Value)
    expectEqual(row.measurement.files, fixture.expected(id, "bucketFiles") as! Int)
    expectEqual(row.measurement.capacityLabel, fixture.expected(id, "bucketLabel") as! String)
    expectEqual(row.canOpenInFinder, bool(id, "directoryFinder"))
    let projectRow = try unwrap(scan.rows.first { $0.path == c.projectsRoot.path }?.detail.first)
    expectEqual(projectRow.title, fixture.input(id, "project") as! String)
    expectEqual(projectRow.detail.count, fixture.expected(id, "projectChildren") as! Int)
    expectEqual(
      projectRow.measurement.logical,
      Int64((fixture.input(id, "projectContent") as! String).utf8.count))
    let record = try unwrap(scan.rows.first { $0.title == "Active Session Records" }?.detail.first)
    expectEqual(record.canOpenInFinder, bool(id, "fileFinder"))
    let linked = try unwrap(allRows(scan.rows).first { $0.path == linkedProject.path })
    expectFalse(linked.canOpenInFinder)
    let missing = try unwrap(scan.rows.first { $0.path == c.layout.archivedSessions.path })
    expectFalse(missing.canOpenInFinder)
    var partial = row.measurement
    partial.issues = ["Incomplete access"]
    expectEqual(partial.capacityLabel, fixture.expected(id, "partialLabel") as! String)
  }
  func test_LANGUAGE_002() throws {
    expectEqual(bytes(0), fixture.expected("LANGUAGE_002", "zero") as! String)
    expectEqual(bytes(1536), fixture.expected("LANGUAGE_002", "kib") as! String)
    expectEqual(bytes(1_048_576), fixture.expected("LANGUAGE_002", "mib") as! String)
    expectTrue(
      englishTimestamp(Date(timeIntervalSince1970: 1_700_000_000)).contains(
        fixture.expected("LANGUAGE_002", "month") as! String))
    expectTrue(englishError(NSError(domain: "Fixture", code: 1)).hasPrefix("Operation failed"))
  }
  func test_CODEX_001() throws {
    let rpc = FakeRPC()
    let inventory = try CodexBackend(rpc: rpc).inventory()
    expectEqual(inventory.complete, bool("CODEX_001", "complete"))
    expectEqual(inventory.sessions.count, 4)
    expectTrue(
      rpc.calls.filter { $0.0 == "thread/list" }.allSatisfy {
        $0.1["useStateDbOnly"] as? Bool == true
          && ($0.1["sourceKinds"] as? [String])?.contains("exec") == true
      })
    expectFalse(
      rpc.calls.contains { $0.0 == "thread/turns/list" || $0.1["includeTurns"] as? Bool == true })
    expectEqual(rpc.calls.count, fixture.expected("CODEX_001", "calls") as! Int)
    expectFalse(
      rpc.calls.contains { $0.1["attachedToThreadId"] != nil || $0.1["ancestorThreadId"] != nil })

  }
  func test_STORAGE_002() throws {
    let c = try Context(fixture)
    let token = Cancellation()
    token.cancel()
    expectFalse(Files.measure(c.home.appendingPathComponent("missing")).exists)
    let scan = c.engine.scan(cancellation: token)
    expectEqual(allRows(scan.rows).contains { scan.cleanupPlan(for: $0) != nil }, bool("STORAGE_002", "canClean"))
  }
  func test_STORAGE_005() throws {
    let id = "STORAGE_005"
    let c = try Context(fixture)
    let content = fixture.input(id, "cacheContent") as! String
    let secret = fixture.input(id, "privateContent") as! String
    try c.write(".codex/models_cache.json", content)
    try c.write(
      ".codex/cache/codex_app_directory/" + (fixture.input(id, "hashName") as! String), content)
    for path in [
      ".codex/state_5.sqlite", ".codex/cache/unknown/private", ".codex/archived-sessions/alternate",
    ] { try c.write(path, secret) }
    try c.write("Library/Application Support/Codex/state", secret)
    try c.write("Library/Caches/com.openai.codex/state", secret)
    _ = try c.cache()
    let scan = c.engine.scan()
    expectEqual(
      scan.rows.filter { $0.role == .directory }.map(\.title),
      fixture.expected(id, "folderRoots") as! [String])
    expectEqual(
      scan.rows.filter { $0.role != .directory }.map(\.title),
      fixture.expected(id, "cacheRoots") as! [String])
    let cache = try unwrap(scan.rows.first { $0.title == "Codex Caches" })
    expectEqual(
      cache.measurement.logical,
      (fixture.expected(id, "selectedCacheLogical") as! NSNumber).int64Value)
    expectEqual(cache.detail.count, 2)
    for row in scan.rows where row.role == .sizeOnly {
      expectTrue(row.detail.isEmpty)
      expectTrue(scan.cleanupPlan(for: row) == nil)
    }
    for row in allRows(scan.rows) where row.role == .cache {
      expectTrue(scan.cleanupPlan(for: row) == nil)
    }
  }
  func test_CACHE_001() throws {
    let id = "CACHE_001"
    let c = try Context(fixture)
    let root = try c.cache()
    let identity = Files.measure(root).identity
    let scan = c.engine.scan()
    let system = try unwrap(scan.rows.first { $0.path == c.layout.systemCache.path })
    let child = try unwrap(system.detail.first { $0.path == root.path })
    expectTrue(scan.cleanupPlan(for: system) == nil)
    expectTrue(scan.cleanupPlan(for: child) == nil)
    expectGreater(child.measurement.logical, 0)
    expectEqual(FileManager.default.fileExists(atPath: root.path), bool(id, "cacheExists"))
    expectEqual(
      try FileManager.default.contentsOfDirectory(atPath: root.path).count,
      fixture.expected(id, "children") as! Int)
    expectEqual(Files.measure(root).identity, identity)
  }
  func test_CACHE_002() throws {
    let c = try Context(fixture)
    _ = try c.cache()
    let scan = c.engine.scan()
    let cacheChildren = scan.rows.filter { $0.role == .cache }.flatMap(\.detail)
    expectEqual(cacheChildren.count, fixture.expected("CACHE_002", "cacheTargets") as! Int)
    let actionable = allRows(scan.rows).filter { $0.role == .cache }.contains {
      scan.cleanupPlan(for: $0) != nil
    }
    expectEqual(actionable, bool("CACHE_002", "actionable"))
  }
  func test_CACHE_003() throws {
    let c = try Context(fixture)
    _ = try c.cache(recognized: false)
    let scan = c.engine.scan()
    let cacheChildren = scan.rows.filter { $0.role == .cache }.flatMap(\.detail)
    expectEqual(cacheChildren.count, fixture.expected("CACHE_003", "cacheTargets") as! Int)
  }
  func test_CACHE_004() throws {
    let c = try Context(fixture)
    let root = try c.cache()
    c.backend.fail = true
    let scan = c.engine.scan()
    let system = try unwrap(scan.rows.first { $0.path == c.layout.systemCache.path })
    expectEqual(system.detail.count, fixture.expected("CACHE_004", "cacheTargets") as! Int)
    expectTrue(scan.cleanupPlan(for: system) == nil)
    expectTrue(system.detail.allSatisfy { scan.cleanupPlan(for: $0) == nil })
    expectEqual(FileManager.default.fileExists(atPath: root.path), bool("CACHE_004", "cacheExists"))
  }
  func test_CACHE_005() throws {
    let c = try Context(fixture)
    let root = try c.cache()
    try fixture.shared["sourceContent"]!.write(
      to: root.appendingPathComponent("unknown-source"), atomically: true, encoding: .utf8)
    let scan = c.engine.scan()
    let cacheChildren = scan.rows.filter { $0.role == .cache }.flatMap(\.detail)
    expectEqual(cacheChildren.count, fixture.expected("CACHE_005", "cacheTargets") as! Int)
  }
  func test_CACHE_006() throws {
    let id = "CACHE_006"
    let c = try Context(fixture)
    let content = fixture.input(id, "protectedContent") as! String
    var protected: [URL: Data] = [:]
    for base in ["Library/Application Support/Codex", "Library/Caches/com.openai.codex"] {
      for name in ["index", "data_0"] {
        let path = try c.write(base + "/GPUCache/" + name, content)
        protected[path] = try Data(contentsOf: path)
      }
    }
    let supported = try c.cache()
    let scan = c.engine.scan()
    let cacheChildren = scan.rows.filter { $0.role == .cache }.flatMap(\.detail)
    expectEqual(cacheChildren.count, fixture.expected(id, "targets") as! Int)
    for row in allRows(scan.rows) where row.role != .directory {
      expectTrue(scan.cleanupPlan(for: row) == nil)
    }
    for (path, data) in protected {
      expectEqual(try Data(contentsOf: path) == data, bool(id, "protectedPreserved"))
    }
    expectEqual(FileManager.default.fileExists(atPath: supported.path), bool(id, "supportedExists"))
    try c.write("Library/Application Support/Codex/models_cache.json", content)
    try c.write(
      "Library/Application Support/Codex/cache/codex_app_directory/"
        + (fixture.input(id, "hashName") as! String), content)
    _ = try c.cache()
    let custom = StorageEngine(
      layout: Layout(home: c.home, codexHome: c.layout.support), backend: c.backend, trash: c.trash)
    let customScan = custom.scan()
    expectEqual(customScan.rows.filter { $0.role == .cache }.flatMap(\.detail).count, 1)
    expectTrue(customScan.rows.first { $0.title == "Codex Caches" } == nil)
  }
  func test_CACHE_007() throws {
    let id = "CACHE_007"
    let c = try Context(fixture)
    let content = fixture.input(id, "cacheContent") as! String
    let secret = fixture.input(id, "protectedContent") as! String
    let model = try c.write(".codex/models_cache.json", content)
    var dirs: [URL] = []
    for name in fixture.input(id, "cacheDirectories") as! [String] {
      dirs.append(
        try c.write(
          ".codex/cache/" + name + "/" + (fixture.input(id, "hashName") as! String), content
        ).deletingLastPathComponent())
    }
    var protected: [URL: Data] = [:]
    for stem in [
      "state_5", "thread_history_1", "goals_1", "memories_1", "queue_1", "logs_2",
      ".codex-global-state",
    ] {
      for suffix in [".sqlite", ".sqlite-wal", ".sqlite-shm"] {
        let p = try c.write(".codex/" + stem + suffix, secret)
        protected[p] = try Data(contentsOf: p)
      }
    }
    for name in ["cache/unknown/file", "auth.json", "shell_snapshots/session.sh"] {
      let p = try c.write(".codex/" + name, secret)
      protected[p] = try Data(contentsOf: p)
    }
    let scan = c.engine.scan()
    let codex = try unwrap(scan.rows.first { $0.path == c.layout.codexHome.path })
    expectEqual(codex.detail.count, fixture.expected(id, "targets") as! Int)
    expectEqual(Set(codex.detail.map(\.path)), Set([model.path] + dirs.map(\.path)))
    expectEqual(codex.measurement.logical, Int64(content.utf8.count * 4))
    expectTrue(scan.cleanupPlan(for: codex) == nil)
    expectTrue(codex.detail.allSatisfy { scan.cleanupPlan(for: $0) == nil })
    for (path, data) in protected {
      expectEqual(try Data(contentsOf: path) == data, bool(id, "protectedPreserved"))
    }
  }
  func test_TRASH_001() throws {
    let id = "TRASH_001"
    let c = try Context(fixture)
    let source = fixture.input(id, "source") as! String
    let output = fixture.input(id, "output") as! String
    try c.write("Workspace/fixture-project/source.txt", source)
    try c.write("Workspace/fixture-project/outputs/deliverable", output)
    try c.write("Workspace/fixture-project/.git/config", source)
    c.backend.value.sessions = [
      Session(id: "live-project", cwd: c.project.path, archived: false)
    ]
    c.backend.fail = true
    let scan = c.engine.scan()
    let row = try c.row(c.project)
    let plan = try unwrap(scan.cleanupPlan(for: row))
    let result = try unwrap(c.engine.execute(plan).first)
    let destination = URL(fileURLWithPath: try unwrap(result.trashPath))
    expectEqual(result.status, "Success")
    expectEqual(FileManager.default.fileExists(atPath: c.project.path), bool(id, "sourceExists"))
    let intact =
      try String(contentsOf: destination.appendingPathComponent("source.txt"), encoding: .utf8)
      == source
      && String(
        contentsOf: destination.appendingPathComponent("outputs/deliverable"), encoding: .utf8)
        == output
      && String(contentsOf: destination.appendingPathComponent(".git/config"), encoding: .utf8)
        == source
    expectEqual(intact, bool(id, "trashedIntact"))
    expectEqual(result.removedBytes, (fixture.expected(id, "removedBytes") as! NSNumber).int64Value)
    expectGreater(result.trashedBytes, 0)
  }
  func test_TRASH_002() throws {
    for symlink in [false, true] {
      let c = try Context(fixture)
      try c.write("Workspace/fixture-project/source", fixture.shared["sourceContent"]!)
      let scan = c.engine.scan()
      let plan = try unwrap(scan.cleanupPlan(for: try c.row(c.project)))
      let kept = c.home.appendingPathComponent("retained-original")
      try FileManager.default.moveItem(at: c.project, to: kept)
      if symlink {
        try FileManager.default.createSymbolicLink(at: c.project, withDestinationURL: kept)
      } else {
        try FileManager.default.createDirectory(at: c.project, withIntermediateDirectories: true)
      }
      expectTrue(c.engine.execute(plan).allSatisfy { $0.status != "Success" })
      expectEqual(c.trash.calls, fixture.expected("TRASH_002", "trashCalls") as! Int)
      expectTrue(FileManager.default.fileExists(atPath: kept.appendingPathComponent("source").path))
    }
  }
  func test_TRASH_003() throws {
    let c = try Context(fixture)
    _ = try c.cache()
    try c.write(".codex/models_cache.json", fixture.shared["cacheContent"]!)
    for name in [
      "Library/Application Support/Codex/state", "Library/Caches/com.openai.codex/state",
    ] { try c.write(name, fixture.shared["sourceContent"]!) }
    let scan = c.engine.scan()
    expectEqual(
      Array(Set(allRows(scan.rows).compactMap { scan.cleanupPlan(for: $0)?.kind.rawValue })).sorted(),
      fixture.expected("TRASH_003", "rowKinds") as! [String])
    for row in scan.rows {
      if row.role == .directory && row.measurement.isDirectory {
        expectEqual(scan.cleanupPlan(for: row)?.actionTitle, "Remove All")
      } else {
        expectTrue(scan.cleanupPlan(for: row) == nil)
      }
    }
    for row in allRows(scan.rows) where row.role != .directory {
      expectTrue(scan.cleanupPlan(for: row) == nil)
    }
    var cancelled = scan
    cancelled.cancelled = true
    for row in allRows(cancelled.rows) { expectTrue(cancelled.cleanupPlan(for: row) == nil) }
    var scanning = scan
    scanning.scanning = true
    for row in allRows(scan.rows) {
      expectTrue(scanning.cleanupPlan(for: row) == nil)
      expectEqual(scanning.pendingActionTitle(for: row), scan.cleanupPlan(for: row)?.actionTitle)
      expectTrue(scan.pendingActionTitle(for: row) == nil)
    }
    for var row in scan.rows where row.role == .directory && row.measurement.exists {
      row.measurement.scanning = true
      expectEqual(scanning.pendingActionTitle(for: row), "Remove All")
    }
  }
  func test_TAG_001() throws {
    let id = "TAG_001"
    let c = try Context(fixture)
    try c.write("Workspace/fixture-project/file", "x")
    let other = try c.write("Workspace/other/file", "x").deletingLastPathComponent()
    c.backend.value.sessions = [
      Session(id: "archived", cwd: c.project.path, archived: true),
      Session(id: "live", cwd: c.project.path + "/nested", archived: false),
      Session(id: "other", cwd: other.path, archived: false),
    ]
    let scan = c.engine.scan()
    let row = try c.row(c.project)
    let otherRow = try c.row(other)
    expectEqual(row.archivedCount, fixture.expected(id, "archivedCount") as! Int)
    expectEqual(row.activeCount, fixture.expected(id, "activeCount") as! Int)
    expectEqual(otherRow.archivedCount, fixture.expected(id, "otherArchivedCount") as! Int)
    expectTrue(scan.cleanupPlan(for: row) != nil)
    expectTrue(scan.cleanupPlan(for: otherRow) != nil)
  }
  func test_CLEAN_001() throws {
    let id = "CLEAN_001"
    let c = try Context(fixture)
    let root = try c.cache()
    let identity = Files.measure(root).identity
    for name in ["index", "data_0"] {
      try c.write("Library/Caches/Codex/GPUCache/js/" + name, fixture.shared["cacheContent"]!)
    }
    let model = try c.write(".codex/models_cache.json", fixture.shared["cacheContent"]!)
    let appCache = try c.write(".codex/cache/codex_apps_tools/" + String(repeating: "a", count: 40) + ".json", "{}")
    let serverCache = try c.write(".codex/cache/codex_apps_server_info/" + String(repeating: "b", count: 40) + ".json", "{}")
    let unknown = try c.write(".codex/cache/unknown/keep", "keep")
    let scan = c.engine.scan()
    let codex = try unwrap(scan.rows.first { $0.path == c.layout.codexHome.path })
    expectTrue(codex.canOpenInFinder)
    expectTrue(codex.detail.allSatisfy(\.canOpenInFinder))
    let folders = [appCache, serverCache].map { $0.deletingLastPathComponent().path }
    expectEqual(Set(codex.detail.map(\.path)), Set([model.path] + folders))
    let system = try unwrap(scan.rows.first { $0.path == c.layout.systemCache.path })
    expectEqual(system.detail.map(\.path), [root.path])
    expectTrue(system.canOpenInFinder)
    expectTrue(system.detail.allSatisfy(\.canOpenInFinder))
    var scanning = scan
    scanning.scanning = true
    for row in allRows([codex, system]) {
      expectTrue(scan.cleanupPlan(for: row) == nil)
      expectTrue(scanning.pendingActionTitle(for: row) == nil)
    }
    expectTrue(Files.measure(unknown).exists)
    expectEqual(Files.measure(root).identity == identity, bool(id, "directoryPreserved"))
    expectEqual(FileManager.default.fileExists(atPath: model.path), bool(id, "modelExists"))
    expectTrue(FileManager.default.fileExists(atPath: c.layout.codexHome.path))
  }
  func test_TRASH_004() throws {
    let id = "TRASH_004"
    let c = try Context(fixture)
    let target = c.home.appendingPathComponent(fixture.input(id, "target") as! String)
    let sibling = fixture.input(id, "sibling") as! String
    try c.write(sibling + "/file", fixture.input(id, "remainingContent") as! String)
    var scan = c.engine.scan()
    let date = scan.date
    let row = try unwrap(allRows(scan.rows).first { $0.path == target.path })
    let plan = try unwrap(scan.cleanupPlan(for: row))
    let originalAllocated = scan.totalAllocated
    let outcomes = c.engine.execute(plan)
    try c.write(sibling + "/unscanned", fixture.input(id, "unscannedContent") as! String)
    scan.applyCleanup(plan, outcomes: outcomes)
    expectEqual(outcomes.first?.status, "Success")
    expectEqual(allRows(scan.rows).contains { Files.contains(URL(fileURLWithPath: $0.path), within: target) }, bool(id, "targetVisible"))
    expectEqual(allRows(scan.rows).contains { $0.path == c.home.appendingPathComponent(sibling).path }, bool(id, "siblingVisible"))
    expectEqual(scan.totalLogical, (fixture.expected(id, "remainingLogical") as! NSNumber).int64Value)
    expectEqual(scan.totalAllocated, originalAllocated - row.measurement.allocated)
    let parent = try unwrap(scan.rows.first { $0.path == c.layout.chatRoot.path })
    expectEqual(parent.measurement.logical, scan.totalLogical)
    expectEqual(parent.measurement.allocated, scan.totalAllocated)
    expectEqual(parent.measurement.files, fixture.expected(id, "remainingFiles") as! Int)
    expectEqual(scan.date, date)
    expectEqual(c.backend.calls, fixture.expected(id, "backendCalls") as! Int)
  }
  func test_TRASH_005() throws {
    let id = "TRASH_005"
    let c = try Context(fixture)
    try c.write("Workspace/fixture-project/file", fixture.input(id, "content") as! String)
    var scan = c.engine.scan()
    let previous = scan
    let row = try unwrap(allRows(scan.rows).first { $0.path == c.project.path })
    let plan = try unwrap(scan.cleanupPlan(for: row))
    c.trash.fail = fixture.input(id, "rejectTrash") as! Bool
    let outcomes = c.engine.execute(plan)
    scan.applyCleanup(plan, outcomes: outcomes)
    expectEqual(outcomes.first?.status, fixture.expected(id, "status") as? String)
    expectEqual(allRows(scan.rows).map(\.path), allRows(previous.rows).map(\.path))
    expectEqual(allRows(scan.rows).map { $0.measurement.logical }, allRows(previous.rows).map { $0.measurement.logical })
    expectEqual(allRows(scan.rows).map { $0.measurement.allocated }, allRows(previous.rows).map { $0.measurement.allocated })
    expectEqual(scan.totalLogical, previous.totalLogical)
    expectEqual(scan.totalAllocated, previous.totalAllocated)
    expectEqual(scan.date, previous.date)
    expectEqual(Files.measure(c.project).exists, bool(id, "targetVisible"))
    expectEqual(c.trash.calls, fixture.expected(id, "trashCalls") as! Int)
    expectEqual(c.backend.calls, fixture.expected(id, "backendCalls") as! Int)
  }
  func test_TRASH_006() throws {
    let id = "TRASH_006"
    let c = try Context(fixture)
    try c.write("Workspace/fixture-project/file", fixture.input(id, "projectContent") as! String)
    let overlap = c.home.appendingPathComponent(fixture.input(id, "overlappingRoot") as! String)
    let layout = Layout(home: c.home, worktreeRoot: overlap, projectsRoot: c.projectsRoot)
    let engine = StorageEngine(layout: layout, backend: c.backend, trash: c.trash)
    var scan = engine.scan()
    let target = c.home.appendingPathComponent(fixture.input(id, "target") as! String)
    let row = try unwrap(scan.rows.first { $0.path == target.path })
    let plan = try unwrap(scan.cleanupPlan(for: row))
    expectTrue(scan.rows.contains { $0.path == overlap.path })
    let outcomes = engine.execute(plan)
    scan.applyCleanup(plan, outcomes: outcomes)
    expectEqual(outcomes.first?.status, "Success")
    expectEqual(scan.rows.contains { $0.path == target.path }, bool(id, "rootVisible"))
    expectFalse(allRows(scan.rows).contains { $0.path == overlap.path })
    expectTrue(Files.measure(target).isDirectory)
    expectEqual(allRows(scan.rows).contains { $0.path == c.project.path }, bool(id, "projectVisible"))
    expectEqual(scan.totalLogical, (fixture.expected(id, "remainingLogical") as! NSNumber).int64Value)
    expectEqual(c.backend.calls, fixture.expected(id, "backendCalls") as! Int)
  }

  func test_TRASH_007() throws {
    let c = try Context(fixture)
    let roots = ["Documents/Codex", "Workspace", ".codex/worktrees", ".codex/sessions", ".codex/archived_sessions"]
    let archiveFile = try c.write(".codex/archived_sessions/rollout-archived.jsonl", "archive")
    let archiveCompressed = try c.write(".codex/archived_sessions/rollout-archived.jsonl.zst", "archive-zst")
    let ignoredZst = try c.write(".codex/archived_sessions/keep.zst", "non-rollout-zst")
    for name in roots {
      try c.write(name + "/.hidden/nested", "hidden")
      try c.write(name + "/keep.txt", "loose file")
      try FileManager.default.createSymbolicLink(at: c.home.appendingPathComponent(name + "/linked"),
                                                 withDestinationURL: c.home)
    }
    var scan = c.engine.scan()
    for name in roots {
      let root = c.home.appendingPathComponent(name)
      let row = try unwrap(scan.rows.first { $0.path == root.path })
      let plan = try unwrap(scan.cleanupPlan(for: row))
      var paths = [root.appendingPathComponent(".hidden").path]
      if root.path == c.layout.chatRoot.path { paths.append(c.cwd.deletingLastPathComponent().path) }
      if root.path == c.layout.archivedSessions.path { paths.append(contentsOf: [archiveFile.path, archiveCompressed.path]) }
      expectEqual(plan.actionTitle, "Remove All")
      expectEqual(Set(plan.targets.map(\.path)), Set(paths))
      expectTrue(plan.scopeDescription(for: row, in: c.layout).contains("Keep ~/" + name))
      let help = plan.scopeDescription(for: row, in: c.layout, includePaths: false)
      expectTrue(help.contains("directly inside the category folder"))
      expectTrue(help.contains("Keep the category folder"))
      expectEqual(help.contains("rollout file"), root.path == c.layout.archivedSessions.path)
      expectFalse(help.contains("~/"))
      let keep = try c.write(name + "/added-after-scan/file", "new")
      let outcomes = c.engine.execute(plan)
      scan.applyCleanup(plan, outcomes: outcomes)
      expectTrue(outcomes.allSatisfy { $0.status == "Success" })
      expectTrue(paths.allSatisfy { !FileManager.default.fileExists(atPath: $0) })
      expectTrue(scan.rows.contains { $0.path == root.path })
      expectTrue(Files.measure(root).isDirectory)
      expectTrue(Files.measure(root.appendingPathComponent("keep.txt")).exists)
      expectTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("linked").path))
      expectTrue(Files.measure(keep).exists)
      if root.path == c.layout.archivedSessions.path { expectTrue(Files.measure(ignoredZst).exists) }
    }
  }

  func test_TRASH_008() throws {
    let c = try Context(fixture)
    let file = try c.write(".codex/sessions/2026/12/02/rollout-active.jsonl", "active")
    let other = try c.write(".codex/sessions/2026/12/02/rollout-other.jsonl", "other")
    let folder = try c.write(".codex/sessions/2026/12/02/rollout-folder/record", "folder").deletingLastPathComponent()
    let loose = try c.write(".codex/sessions/2026/12/02/keep.txt", "loose")
    let archive = try c.write(".codex/archived_sessions/rollout-archived.jsonl", "archived")
    let archiveZst = try c.write(".codex/archived_sessions/rollout-archived.jsonl.zst", "archived-zst")
    let day = file.deletingLastPathComponent(), month = day.deletingLastPathComponent(), year = month.deletingLastPathComponent()
    var scan = c.engine.scan()
    func row(_ path: URL) throws -> DiskRow { try unwrap(allRows(scan.rows).first { $0.path == path.path }) }
    expectTrue(try row(archive).canOpenInFinder)
    expectEqual(try row(c.layout.activeSessions).detail.map(\.path), [year.path])
    expectEqual(try row(year).detail.map(\.path), [month.path])
    expectEqual(try row(month).detail.map(\.path), [day.path])
    expectEqual(Set(try row(day).detail.map(\.path)), Set([file.path, other.path, folder.path, loose.path]))
    expectTrue(try row(folder).detail.isEmpty)
    let folderScopes = [(year, "year folder"), (month, "month folder"), (day, "day folder"),
                        (c.cwd.deletingLastPathComponent(), "date folder"), (c.cwd, "folder"), (folder, "folder")]
    for (path, scope) in folderScopes + [(file, "rollout file"), (archive, "rollout file"), (archiveZst, "rollout file")] {
      let item = try row(path)
      let plan = try unwrap(scan.cleanupPlan(for: item))
      expectEqual(plan.actionTitle, [year, month, day, c.cwd.deletingLastPathComponent()].contains(path) ? "Remove All" : "Remove")
      expectEqual(plan.targets.map(\.path), [path.path])
      expectTrue(plan.scopeDescription(for: item, in: c.layout).contains(c.layout.display(path.path)))
      let help = plan.scopeDescription(for: item, in: c.layout, includePaths: false)
      expectEqual(help, item.measurement.isDirectory ? "Move this \(scope) and everything inside it to Trash." : "Move this rollout file to Trash.")
    }
    expectTrue(scan.cleanupPlan(for: try row(loose)) == nil)
    for target in [file, archive, archiveZst, day] {
      let plan = try unwrap(scan.cleanupPlan(for: try row(target)))
      let outcomes = c.engine.execute(plan)
      scan.applyCleanup(plan, outcomes: outcomes)
      expectEqual(outcomes.map(\.status), ["Success"])
      expectFalse(Files.measure(target).exists)
      if target == file { expectTrue(Files.measure(other).exists) }
    }
    expectTrue(Files.measure(month).isDirectory)
    expectTrue(Files.measure(c.layout.archivedSessions).isDirectory)
  }

  func test_TRASH_009() throws {
    let c = try Context(fixture)
    let first = try c.write("Workspace/first/file", "first").deletingLastPathComponent()
    let second = try c.write("Workspace/second/file", "second").deletingLastPathComponent()
    var scan = c.engine.scan()
    let root = try unwrap(scan.rows.first { $0.path == c.projectsRoot.path })
    let plan = try unwrap(scan.cleanupPlan(for: root))
    c.trash.rejectedPath = second
    let outcomes = c.engine.execute(plan)
    scan.applyCleanup(plan, outcomes: outcomes)
    expectFalse(Files.measure(first).exists)
    expectTrue(Files.measure(second).isDirectory)
    let updated = try unwrap(scan.rows.first { $0.path == root.path })
    expectEqual(updated.detail.map(\.path), [second.path])
    expectEqual(updated.measurement.logical, 6)
    let retry = try unwrap(scan.cleanupPlan(for: updated))
    expectEqual(retry.targets.map(\.path), [second.path])
    c.trash.rejectedPath = nil
    expectEqual(c.engine.execute(retry).map(\.status), ["Success"])
    expectTrue(Files.measure(c.projectsRoot).isDirectory)
  }
  func test_SCAN_001() throws {
    let id = "SCAN_001"
    let c = try Context(fixture)
    for name in fixture.input(id, "projects") as! [String] {
      try c.write("Workspace/" + name + "/file", fixture.input(id, "content") as! String)
    }
    var partialBeforeTags = false
    var partialActions = false
    let final = c.engine.scan { event in
      guard event.scanning,
        let projects = event.rows.first(where: { $0.path == c.projectsRoot.path })
      else { return }
      let completed = projects.detail.filter { !$0.measurement.scanning }
      if projects.measurement.scanning && completed.count == 1 && c.backend.calls == 0 {
        partialBeforeTags = true
        partialActions =
          partialActions || event.cleanupPlan(for: completed[0]) != nil
          || allRows(event.rows).contains { event.cleanupPlan(for: $0) != nil }
      }
    }
    expectEqual(partialBeforeTags, bool(id, "partialBeforeTags"))
    expectEqual(partialActions, bool(id, "partialActions"))
    expectEqual(final.scanning, bool(id, "finalScanning"))
    expectEqual(
      final.rows.first { $0.path == c.projectsRoot.path }?.detail.count,
      (fixture.expected(id, "projectCount") as! Int))
    expectEqual(c.backend.calls, 1)
  }
  func test_SCAN_002() throws {
    let id = "SCAN_002"
    let c = try Context(fixture)
    let token = Cancellation()
    for name in fixture.input(id, "projects") as! [String] {
      try c.write("Workspace/" + name + "/file", fixture.input(id, "content") as! String)
    }
    let final = c.engine.scan(cancellation: token) { event in
      if let projects = event.rows.first(where: { $0.path == c.projectsRoot.path }),
        projects.measurement.scanning,
        projects.detail.contains(where: { !$0.measurement.scanning })
      {
        token.cancel()
      }
    }
    expectEqual(final.cancelled, bool(id, "cancelled"))
    expectFalse(final.scanning)
    expectEqual(c.backend.calls, fixture.expected(id, "backendCalls") as! Int)
    expectEqual(allRows(final.rows).contains { final.cleanupPlan(for: $0) != nil }, bool(id, "actions"))
    for row in final.rows {
      expectTrue(final.cleanupPlan(for: row) == nil)
      expectFalse(row.measurement.scanning)
    }
    expectTrue(
      final.rows.first { $0.path == c.projectsRoot.path }?.detail.contains {
        !$0.measurement.scanning
      } == true)
  }
  func test_PROJECTS_001() throws {
    let c = try Context(fixture)
    let untouched = try c.write("Workspace/personal-repo/secret.txt", "do not scan by default")
    let defaultLayout = Layout(home: c.home)
    expectTrue(defaultLayout.projects == nil)
    expectFalse(defaultLayout.roots.contains { $0.0 == "Local Projects" })
    let defaultEngine = StorageEngine(layout: defaultLayout, backend: c.backend, trash: c.trash)
    let defaultScan = defaultEngine.scan()
    expectFalse(allRows(defaultScan.rows).contains { $0.path == c.projectsRoot.path || $0.title == "Local Projects" })
    expectTrue(Files.measure(untouched).exists)

    expectTrue(Layout.optionalPath(nil, home: c.home) == nil)
    expectTrue(Layout.optionalPath("   ", home: c.home) == nil)
    expectEqual(Layout.optionalPath("~/CustomProjects", home: c.home)?.path,
                c.home.appendingPathComponent("CustomProjects").standardizedFileURL.path)

    let customRoot = try c.write("CustomProjects/demo/file.txt", "opt-in").deletingLastPathComponent().deletingLastPathComponent()
    let optInLayout = Layout(home: c.home, projectsRoot: Layout.optionalPath("~/CustomProjects", home: c.home))
    let optInEngine = StorageEngine(layout: optInLayout, backend: c.backend, trash: c.trash)
    let optInScan = optInEngine.scan()
    let row = try unwrap(optInScan.rows.first { $0.path == customRoot.path })
    expectEqual(row.title, "Local Projects")
    expectEqual(row.detail.map(\.title), ["demo"])
  }
  func test_PERF_001() throws {
    let id = "PERF_001"
    let c = try Context(fixture)
    let root = c.home.appendingPathComponent("performance")
    let projects = fixture.input(id, "projects") as! Int
    let depth = fixture.input(id, "depth") as! Int
    let fileCount = fixture.input(id, "filesPerDirectory") as! Int
    let content = fixture.input(id, "content") as! String
    var first: URL?
    var directories: [URL] = []
    for project in 0..<projects {
      var folder = root.appendingPathComponent("p-\(project)")
      directories.append(folder)
      for level in 0..<depth {
        folder.appendPathComponent("d-\(level)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for number in 0..<fileCount {
          let file = folder.appendingPathComponent("f-\(number)")
          try content.write(to: file, atomically: true, encoding: .utf8)
          if first == nil { first = file }
        }
      }
    }
    try FileManager.default.linkItem(
      at: try unwrap(first), to: root.appendingPathComponent("linked"))
    let outside = try c.write("outside/private", "outside bytes are excluded")
    try FileManager.default.createSymbolicLink(
      at: root.appendingPathComponent("outside-link"),
      withDestinationURL: outside.deletingLastPathComponent())
    let beforeStart = ProcessInfo.processInfo.systemUptime
    let before = Files.measure(root)
    for project in directories { _ = Files.measure(project) }
    let beforeTime = ProcessInfo.processInfo.systemUptime - beforeStart
    var seen = Set<String>()
    let afterStart = ProcessInfo.processInfo.systemUptime
    let row = TreeInventory.scan(root, title: "Projects", displayDepth: 1, seen: &seen)
    let afterTime = ProcessInfo.processInfo.systemUptime - afterStart
    expectEqual(row.measurement.logical, (fixture.expected(id, "logical") as! NSNumber).int64Value)
    expectEqual(row.measurement.logical, before.logical)
    expectEqual(row.measurement.allocated, before.allocated)
    expectEqual(row.measurement.inspectedEntries, fixture.expected(id, "entries") as! Int)
    let projectRows = row.detail.filter { $0.measurement.isDirectory }
    expectEqual(projectRows.count, fixture.expected(id, "projectRows") as! Int)
    for project in projectRows {
      expectEqual(project.detail.count, fixture.expected(id, "projectChildren") as! Int)
    }
    print(
      String(
        format:
          "  PERF_001: previous repeated/hash traversal %.4fs; one-pass metadata %.4fs; %d entries",
        beforeTime, afterTime, row.measurement.inspectedEntries))
  }
  func test_PERF_002() throws {
    let id = "PERF_002"
    let c = try Context(fixture)
    let root = c.projectsRoot
    let projects = fixture.input(id, "projects") as! Int
    let depth = fixture.input(id, "depth") as! Int
    let files = fixture.input(id, "filesPerDirectory") as! Int
    let content = fixture.input(id, "content") as! String
    var first: URL?
    for number in 0..<projects {
      var directory = root.appendingPathComponent("p-\(number)")
      for level in 0..<depth {
        directory.appendPathComponent("d-\(level)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for file in 0..<files {
          let path = directory.appendingPathComponent("f-\(file)")
          try Data(content.utf8).write(to: path)
          if first == nil { first = path }
        }
      }
    }
    try FileManager.default.linkItem(at: try unwrap(first), to: root.appendingPathComponent("p-1/shared"))
    try Data().write(to: root.appendingPathComponent("p-2/empty"))
    let sparse = root.appendingPathComponent("p-3/sparse")
    FileManager.default.createFile(atPath: sparse.path, contents: nil)
    let handle = try FileHandle(forWritingTo: sparse)
    try handle.truncate(atOffset: UInt64(fixture.input(id, "sparseBytes") as! Int))
    try handle.close()
    let outside = try c.write("outside/private", "excluded private data")
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("p-0/external"), withDestinationURL: outside)
    // Deliberately use the same un-hashed, per-entry POSIX metadata strategy as build 7.
    let start = ProcessInfo.processInfo.systemUptime
    let baseline = try serialMetadata(root)
    let serialTime = ProcessInfo.processInfo.systemUptime - start
    var seen = Set<String>()
    let bulkStart = ProcessInfo.processInfo.systemUptime
    let bulk = TreeInventory.scan(root, title: "Local Projects", displayDepth: 1, seen: &seen)
    let bulkTime = ProcessInfo.processInfo.systemUptime - bulkStart
    seen = []
    var peak = 0
    let parallelStart = ProcessInfo.processInfo.systemUptime
    let parallel = TreeInventory.scan(root, title: "Local Projects", displayDepth: 1, seen: &seen,
      concurrentChildren: true) { row, _ in
        peak = max(peak, row.detail.filter { $0.measurement.scanning }.count)
      }
    let parallelTime = ProcessInfo.processInfo.systemUptime - parallelStart
    for measurement in [bulk.measurement, parallel.measurement] {
      expectEqual(measurement.logical, baseline.logical)
      expectEqual(measurement.allocated, baseline.allocated)
      expectEqual(measurement.files, baseline.files)
      expectEqual(measurement.inspectedEntries, baseline.inspectedEntries)
      expectTrue(measurement.issues.isEmpty)
    }
    expectTrue(peak >= fixture.expected(id, "minOverlap") as! Int)
    expectTrue(peak <= fixture.expected(id, "maxOverlap") as! Int)
    expectEqual(parallel.detail.count, fixture.expected(id, "projectRows") as! Int)
    for project in parallel.detail {
      expectEqual(project.detail.count, fixture.expected(id, "projectChildren") as! Int)
    }
    print(String(format: "  PERF_002: POSIX serial %.4fs; bulk serial %.4fs; bulk parallel %.4fs; %d entries; peak %d projects",
      serialTime, bulkTime, parallelTime, parallel.measurement.inspectedEntries, peak))
  }

  func test_CODEX_005() throws {
    // Given a controlled metadata peer, both success and RPC failure must release its process.
    let c = try Context(fixture)
    let source = Bundle.module.url(forResource: "metadata-peer", withExtension: "py", subdirectory: "Fixtures")!
    let executable = c.home.appendingPathComponent("metadata-peer.py")
    try Data(contentsOf: source).write(to: executable)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
    try FileManager.default.createDirectory(at: c.layout.codexHome, withIntermediateDirectories: true)
    let previous = getenv("CODEX_STORAGE_CLI").map { String(cString: $0) }
    setenv("CODEX_STORAGE_CLI", executable.path, 1)
    defer {
      if let previous { setenv("CODEX_STORAGE_CLI", previous, 1) }
      else { unsetenv("CODEX_STORAGE_CLI") }
    }
    let backend = LocalBackend(layout: c.layout)
    for fails in [false, true] {
      let flag = c.layout.codexHome.appendingPathComponent("fail")
      if fails { try Data().write(to: flag) }
      if fails { expectThrows(try backend.inventory()) }
      else { expectTrue(try backend.inventory().sessions.isEmpty) }
      let pidText = try String(contentsOf: c.layout.codexHome.appendingPathComponent("peer.pid"), encoding: .utf8)
      let pid = try unwrap(Int32(pidText.trimmingCharacters(in: .whitespacesAndNewlines)))
      expectEqual(kill(pid, 0), -1)
      expectEqual(errno, ESRCH)
    }
  }
  func test_CODEX_004() throws {
    let rpc = FakeRPC()
    let token = Cancellation()
    rpc.onCall = { token.cancel() }
    expectThrows(try CodexBackend(rpc: rpc).inventory(cancellation: token))
    expectEqual(rpc.calls.count, fixture.expected("CODEX_004", "calls") as! Int)
  }

}

/// Independent serial baseline: no hashing, no Foundation resource lookups.
private func serialMetadata(_ root: URL) throws -> (logical: Int64, allocated: Int64, files: Int, inspectedEntries: Int) {
  var seen = Set<String>()
  var result = (logical: Int64(0), allocated: Int64(0), files: 0, inspectedEntries: 0)
  func visit(_ path: String) throws {
    var info = stat()
    guard lstat(path, &info) == 0 else { throw StorageError.message("Baseline stat failed") }
    result.inspectedEntries += 1
    if info.st_mode & S_IFMT == S_IFLNK { return }
    guard seen.insert("\(info.st_dev):\(info.st_ino)").inserted else { return }
    if info.st_mode & S_IFMT == S_IFREG {
      result.logical += Int64(info.st_size)
      result.allocated += Int64(info.st_blocks) * 512
      result.files += 1
    } else if info.st_mode & S_IFMT == S_IFDIR {
      guard let directory = opendir(path) else { throw StorageError.message("Baseline open failed") }
      defer { closedir(directory) }
      while let entry = readdir(directory) {
        let name = withUnsafePointer(to: &entry.pointee.d_name) {
          $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
        }
        if name != "." && name != ".." { try visit(path + "/" + name) }
      }
    }
  }
  try visit(root.path)
  return result
}

private final class FakeRPC: RPCTransport {
  var calls: [(String, [String: Any])] = []
  var onCall: (() -> Void)?
  func call(_ method: String, _ params: [String: Any]) throws -> [String: Any] {
    calls.append((method, params))
    onCall?()
    guard method == "thread/list" else { throw StorageError.message("Unexpected mutation") }
    if params["attachedToThreadId"] != nil || params["ancestorThreadId"] != nil {
      return ["data": [], "nextCursor": NSNull()]
    }
    let archived = params["archived"] as? Bool == true
    let second = params["cursor"] as? String != nil
    return [
      "data": [
        [
          "id": "\(archived)-\(second)", "name": "Synthetic", "cwd": "/synthetic",
          "status": ["type": "notLoaded"], "ephemeral": false,
        ]
      ],
      "nextCursor": second ? NSNull() : "second" as Any,
    ]
  }
}

private var failures = 0
private func fail(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
  failures += 1
  print(
    "  FAIL: \(text) [\(URL(fileURLWithPath: String(describing: file)).lastPathComponent):\(line)]")
}
private func expectEqual<T: Equatable>(
  _ a: T, _ b: T, _ message: String = "", file: StaticString = #filePath, line: UInt = #line
) { if a != b { fail("Expected \(b), got \(a). \(message)", file: file, line: line) } }
private func expectTrue(
  _ a: Bool, _ message: String = "", file: StaticString = #filePath, line: UInt = #line
) { if !a { fail("Expected true. \(message)", file: file, line: line) } }
private func expectFalse(
  _ a: Bool, _ message: String = "", file: StaticString = #filePath, line: UInt = #line
) { expectTrue(!a, message, file: file, line: line) }
private func expectNotNil<T>(_ a: T?, file: StaticString = #filePath, line: UInt = #line) {
  expectTrue(a != nil, file: file, line: line)
}
private func expectGreater<T: Comparable>(
  _ a: T, _ b: T, file: StaticString = #filePath, line: UInt = #line
) { expectTrue(a > b, file: file, line: line) }
private func unwrap<T>(_ a: T?, _ message: String = "Missing value") throws -> T {
  guard let a else { throw StorageError.message(message) }
  return a
}
private func expectThrows<T>(
  _ expression: @autoclosure () throws -> T, file: StaticString = #filePath, line: UInt = #line
) {
  do {
    _ = try expression()
    fail("Expected an error", file: file, line: line)
  } catch {}
}

@main
struct AcceptanceRunner {
  static func main() {
    let suite = AcceptanceTests()
    let cases: [(String, () throws -> Void)] = [
      ("STORAGE_001", suite.test_STORAGE_001),
      ("STORAGE_002", suite.test_STORAGE_002),
      ("CACHE_001", suite.test_CACHE_001),
      ("CACHE_002", suite.test_CACHE_002),
      ("CACHE_003", suite.test_CACHE_003),
      ("CODEX_001", suite.test_CODEX_001),
      ("CACHE_004", suite.test_CACHE_004),
      ("STORAGE_003", suite.test_STORAGE_003),
      ("STORAGE_004", suite.test_STORAGE_004),
      ("CACHE_005", suite.test_CACHE_005),
      ("LANGUAGE_002", suite.test_LANGUAGE_002),
      ("STORAGE_005", suite.test_STORAGE_005),
      ("CACHE_006", suite.test_CACHE_006),
      ("CACHE_007", suite.test_CACHE_007),
      ("STORAGE_006", suite.test_STORAGE_006),
      ("TRASH_001", suite.test_TRASH_001),
      ("TRASH_002", suite.test_TRASH_002),
      ("TRASH_003", suite.test_TRASH_003),
      ("TRASH_004", suite.test_TRASH_004),
      ("TRASH_005", suite.test_TRASH_005),
      ("TRASH_006", suite.test_TRASH_006),
      ("TRASH_007", suite.test_TRASH_007),
      ("TRASH_008", suite.test_TRASH_008),
      ("TRASH_009", suite.test_TRASH_009),
      ("TAG_001", suite.test_TAG_001),
      ("CLEAN_001", suite.test_CLEAN_001),
      ("SCAN_001", suite.test_SCAN_001),
      ("SCAN_002", suite.test_SCAN_002),
      ("PERF_001", suite.test_PERF_001),
      ("PERF_002", suite.test_PERF_002),
      ("CODEX_004", suite.test_CODEX_004),
      ("CODEX_005", suite.test_CODEX_005),
      ("PROJECTS_001", suite.test_PROJECTS_001),
    ]
    let selector = CommandLine.arguments.dropFirst().first
    let selected = cases.filter { selector == nil || $0.0 == selector }
    if selected.isEmpty {
      print("Unknown caseId")
      exit(2)
    }
    for (id, test) in selected {
      let before = failures
      do {
        try suite.setUpWithError()
        try test()
      } catch { fail(error.localizedDescription) }
      print("[\(id)] \(failures == before ? "PASS" : "FAIL")")
    }
    print("\(selected.count) cases, \(failures) failure(s)")
    exit(failures == 0 ? 0 : 1)
  }
}
