import Foundation

public final class StorageEngine: @unchecked Sendable {
  public let layout: Layout
  public let backend: SessionBackend
  private let trash: TrashMoving
  public init(layout: Layout, backend: SessionBackend, trash: TrashMoving = SystemTrash()) {
    self.layout = layout
    self.backend = backend
    self.trash = trash
  }

  public func scan(
    cancellation: Cancellation = Cancellation(), onUpdate: @escaping (ScanResult) -> Void = { _ in }
  ) -> ScanResult {
    var rows: [DiskRow] = []
    var seen = Set<String>()
    var inventory = SessionInventory(
      sessions: [], complete: false, issue: "Session tags have not been loaded yet")
    let snapshot = AppSnapshot.read(in: layout)
    let date = Date()
    var lastPublish = Date.distantPast
    func result(scanning: Bool) -> ScanResult {
      ScanResult(
        date: date, layout: layout, rows: rows,
        totalLogical: rows.reduce(0) { $0 + $1.measurement.logical },
        totalAllocated: rows.reduce(0) { $0 + $1.measurement.allocated },
        inventory: inventory, snapshot: snapshot, cancelled: cancellation.cancelled,
        scanning: scanning)
    }
    func publish(force: Bool = false) {
      if force || Date().timeIntervalSince(lastPublish) >= 0.1 {
        lastPublish = Date()
        onUpdate(result(scanning: true))
      }
    }
    publish(force: true)
    for (title, path) in layout.roots {
      if cancellation.cancelled { break }

      let index = rows.count
      rows.append(DiskRow(title: title, path: path.path, measurement: Measurement(scanning: true)))
      let final = TreeInventory.scan(
        path, title: title, displayDepth: layout.displayDepth(for: path),
        seen: &seen, cancellation: cancellation, concurrentChildren: path == layout.projects,
        onUpdate: { row, force in
          if force || Date().timeIntervalSince(lastPublish) >= 0.1 {
            rows[index] = row
            publish(force: true)
          }
        })
      rows[index] = final
      publish(force: true)
    }
    let targets = cancellation.cancelled ? [] : CacheCatalog.targets(in: layout)
    for (title, root, codexHome) in [
      ("Codex Caches", layout.codexHome, true), ("System Cache", layout.systemCache, false),
    ] {
      let selected = targets.filter { $0.codexHome == codexHome }
      if cancellation.cancelled || selected.isEmpty { continue }
      let index = rows.count
      rows.append(
        DiskRow(
          title: title, path: root.path, measurement: Measurement(isDirectory: true, scanning: true),
          role: .cache))
      for target in selected {
        if cancellation.cancelled { break }

        let childIndex = rows[index].detail.count
        rows[index].detail.append(
          DiskRow(
            title: target.title, path: target.path.path, measurement: Measurement(scanning: true),
            role: .cache))
        let final = TreeInventory.scan(
          target.path, title: target.title, displayDepth: 0, seen: &seen,
          cancellation: cancellation,
          onUpdate: { row, force in
            if force || Date().timeIntervalSince(lastPublish) >= 0.1 {
              var row = row
              row.role = .cache
              rows[index].detail[childIndex] = row
              publish(force: true)
            }
          })
        var child = final
        child.role = .cache
        rows[index].detail[childIndex] = child
        rows[index].measurement.logical += final.measurement.logical
        rows[index].measurement.allocated += final.measurement.allocated
        rows[index].measurement.files += final.measurement.files
        rows[index].measurement.inspectedEntries += final.measurement.inspectedEntries
        publish(force: true)
      }
      rows[index].measurement.scanning = false
      publish(force: true)
    }
    for (title, path) in [
      ("Application Data", layout.support), ("System Cache Bundle", layout.systemCacheBundle),
    ] {
      if cancellation.cancelled { break }

      let index = rows.count
      rows.append(
        DiskRow(
          title: title, path: path.path, measurement: Measurement(scanning: true), role: .sizeOnly))
      let final = TreeInventory.scan(
        path, title: title, displayDepth: 0, seen: &seen, cancellation: cancellation,
        onUpdate: { row, force in
          if force || Date().timeIntervalSince(lastPublish) >= 0.1 {
            var row = row
            row.role = .sizeOnly
            rows[index] = row
            publish(force: true)
          }
        })
      var completed = final
      completed.role = .sizeOnly
      rows[index] = completed
      publish(force: true)
    }
    if !cancellation.cancelled {

      publish(force: true)
      do { inventory = try backend.inventory(cancellation: cancellation) } catch {
        inventory = SessionInventory(sessions: [], complete: false, issue: englishError(error))
      }
      var paths = Set<String>()
      func collect(_ row: DiskRow) {
        if row.role == .directory { paths.insert(URL(fileURLWithPath: row.path).standardizedFileURL.path) }
        row.detail.forEach(collect)
      }
      rows.forEach(collect)
      var counts: [String: (Int, Int)] = [:]
      for session in inventory.sessions {
        var matched = Set<String>()
        for value in [session.cwd, session.transcript].compactMap({ $0 }) where value.hasPrefix("/")
        {
          var path = URL(fileURLWithPath: value).standardizedFileURL
          while path.path != "/" {
            if paths.contains(path.path) { matched.insert(path.path) }
            path.deleteLastPathComponent()
          }
        }
        for path in matched {
          let prior = counts[path] ?? (0, 0)
          counts[path] = (
            prior.0 + (session.archived ? 1 : 0), prior.1 + (session.archived ? 0 : 1)
          )
        }
      }
      func annotate(_ row: DiskRow) -> DiskRow {
        var row = row
        let count = counts[URL(fileURLWithPath: row.path).standardizedFileURL.path] ?? (0, 0)
        row.archivedCount = count.0
        row.activeCount = count.1
        row.detail = row.detail.map(annotate)
        return row
      }
      rows = rows.map(annotate)
    }
    let final = result(scanning: false)
    onUpdate(final)
    return final
  }
  public func execute(_ plan: CleanupPlan)
    -> [CleanupOutcome]
  {
    guard plan.actionable else { return [] }
    return plan.targets.map { target in
      do {
        let path = URL(fileURLWithPath: target.path)
        let current = Files.measure(path)
        guard current.exists, Files.noSymlinks(path) else {
          throw StorageError.message("The selected path is missing or a symlink; it was kept.")
        }
        guard plan.kind == .remove,
          current.identity == target.measurement.identity,
          current.isDirectory == target.measurement.isDirectory,
          let scope = layout.removalScope(at: path, measurement: current), scope != .children
        else {
          throw StorageError.message(
            "The item identity or allowed scope changed; it was kept.")
        }
        let destination = try trash.move(path)
        return CleanupOutcome(
          target: layout.display(target.path), status: "Success",
          detail:
            current.isDirectory
              ? "Folder and all contents moved to Trash. This does not immediately free disk space."
              : "Rollout file moved to Trash. This does not immediately free disk space.",
          trashedBytes: current.allocated, trashPath: destination.path)
      } catch {
        return CleanupOutcome(
          target: layout.display(target.path), status: "Skipped / Incomplete",
          detail: englishError(error))
      }
    }
  }
}
