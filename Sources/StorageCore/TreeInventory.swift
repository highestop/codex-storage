import Darwin
import Foundation

/// Scan metadata once. Only visible levels retain rows; deeper levels contribute totals.
public enum TreeInventory {
  public static func scan(
    _ root: URL, title: String, displayDepth: Int, seen: inout Set<String>,
    cancellation: Cancellation = Cancellation(), concurrentChildren: Bool = false,
    onUpdate: @escaping (DiskRow, Bool) -> Void = { _, _ in }
  ) -> DiskRow {
    let rootInfo = EntryMetadata.read(root.path, name: title)
    let state = InventoryState(seen: seen)
    let safeRoot = Files.noSymlinks(root)
    func walk(_ path: String, info: EntryMetadata, depth: Int,
      update: @escaping (DiskRow, Bool) -> Void) -> DiskRow
    {
      var row = DiskRow(title: info.name, path: path, measurement: Measurement())
      row.measurement.inspectedEntries = 1
      guard info.error == 0 else {
        row.measurement.exists = info.error != ENOENT
        row.measurement.issues = [row.measurement.exists ? "Cannot access this path." : "Folder not found"]
        update(row, true)
        return row
      }
      let identity = "\(info.device):\(info.inode)"
      row.measurement.identity = identity
      row.measurement.isDirectory = info.kind == .directory
      row.measurement.isRegularFile = info.kind == .file
      if !safeRoot || info.kind == .symlink || info.device != rootInfo.device {
        row.measurement.excluded = true
        update(row, true)
        return row
      }
      guard state.claim(identity) else {
        row.measurement.countedElsewhere = true
        update(row, true)
        return row
      }
      if info.kind == .file {
        row.measurement.logical = info.logical
        row.measurement.allocated = info.allocated
        row.measurement.files = 1
        update(row, false)
        return row
      }
      guard row.measurement.isDirectory else {
        row.measurement.issues = ["Special-file allocation is not included."]
        update(row, true)
        return row
      }
      row.measurement.scanning = true
      update(row, true)
      guard depth < 512 else {
        row.measurement.scanning = false
        row.measurement.issues = ["Directory depth limit reached; size is partial."]
        update(row, true)
        return row
      }
      let mergeLock = NSLock()
      var positions: [String: Int] = [:]
      var childSizes: [String: Measurement] = [:]
      func accept(_ child: DiskRow, force: Bool, retained: Bool) {
        mergeLock.lock()
        defer { mergeLock.unlock() }
        let prior = retained ? childSizes[child.path] ?? Measurement() : Measurement()
        row.measurement.logical += child.measurement.logical - prior.logical
        row.measurement.allocated += child.measurement.allocated - prior.allocated
        row.measurement.files += child.measurement.files - prior.files
        row.measurement.inspectedEntries += child.measurement.inspectedEntries - prior.inspectedEntries
        for issue in child.measurement.issues
        where !row.measurement.issues.contains(issue) && row.measurement.issues.count < 8 {
          row.measurement.issues.append(issue)
        }
        if retained {
          childSizes[child.path] = child.measurement
          if let index = positions[child.path] { row.detail[index] = child }
          else { positions[child.path] = row.detail.count; row.detail.append(child) }
        }
        update(row, force)
      }
      func visit(_ child: EntryMetadata) {
        guard !cancellation.cancelled else { return }
        let retained = depth < displayDepth
          && (child.kind == .directory || ![".DS_Store", ".metadata_never_index"].contains(child.name))
        let final = walk(path + "/" + child.name, info: child, depth: depth + 1) { patch, force in
          if retained { accept(patch, force: force, retained: true) }
        }
        if !retained { accept(final, force: false, retained: false) }
      }
      do {
        let directory = try DirectoryMetadata(path, identity: info)
        if depth == 0 && concurrentChildren {
          // Each worker owns a project subtree. The directory iterator is shared only to claim work.
          let iteratorLock = NSLock()
          var pending: [EntryMetadata] = []
          var next = 0
          var finished = false
          var readError: Error?
          func take() -> EntryMetadata? {
            iteratorLock.lock()
            defer { iteratorLock.unlock() }
            guard !cancellation.cancelled, !finished else { return nil }
            if next == pending.count {
              do { pending = try directory.next(); next = 0 }
              catch { readError = error; finished = true; return nil }
              if pending.isEmpty { finished = true; return nil }
            }
            defer { next += 1 }
            return pending[next]
          }
          DispatchQueue.concurrentPerform(iterations: 4) { _ in
            while let child = take() { visit(child) }
          }
          if let readError { throw readError }
        } else {
          while !cancellation.cancelled {
            let batch = try directory.next()
            if batch.isEmpty { break }
            for child in batch {
              if cancellation.cancelled { break }
              visit(child)
            }
          }
        }
      } catch is DirectoryBoundary {
        row.measurement.excluded = true
      } catch {
        row.measurement.issues.append(englishError(error))
      }
      row.measurement.scanning = false
      if cancellation.cancelled { row.measurement.issues.append("Scan cancelled; this size is partial.") }
      row.detail.sort {
        $0.measurement.allocated == $1.measurement.allocated
          ? $0.path < $1.path : $0.measurement.allocated > $1.measurement.allocated
      }
      update(row, true)
      return row
    }
    let result = walk(root.path, info: rootInfo, depth: 0, update: onUpdate)
    seen = state.seen
    return result
  }
}

private final class InventoryState {
  private let lock = NSLock()
  var seen: Set<String>
  init(seen: Set<String>) { self.seen = seen }
  func claim(_ identity: String) -> Bool {
    lock.lock(); defer { lock.unlock() }
    return seen.insert(identity).inserted
  }
}
