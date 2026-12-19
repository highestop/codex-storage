import Foundation

enum RemovalScope: Equatable, Sendable {
    case children, directoryTree, item
}

extension Layout {
    func displayDepth(for root: URL) -> Int {
        switch root.standardizedFileURL.path {
        case activeSessions.standardizedFileURL.path: return 4
        case chatRoot.standardizedFileURL.path: return 2
        default: return 1
        }
    }

    func removalScope(at url: URL, measurement: Measurement) -> RemovalScope? {
        guard measurement.exists, !measurement.scanning, !measurement.excluded,
              !measurement.identity.isEmpty else { return nil }
        let path = url.standardizedFileURL
        let roots = roots.map { $0.1.standardizedFileURL }
        if roots.contains(where: { $0.path == path.path }) {
            return measurement.isDirectory ? .children : nil
        }
        guard ![support, systemCacheBundle].contains(where: {
            Files.contains(path, within: $0) || Files.contains($0, within: path)
        }) else { return nil }
        let name = path.lastPathComponent
        let isRollout = measurement.isRegularFile && name.hasPrefix("rollout-")
            && (name.hasSuffix(".jsonl") || name.hasSuffix(".jsonl.zst"))
        for root in roots where Files.contains(path, within: root) {
            let depth = path.pathComponents.count - root.pathComponents.count
            let limit = displayDepth(for: root)
            guard depth <= limit else { continue }
            if measurement.isDirectory { return depth < limit ? .directoryTree : .item }
            if isRollout && (root.path == archivedSessions.standardizedFileURL.path
                || (root.path == activeSessions.standardizedFileURL.path && depth == limit)) {
                return .item
            }
        }
        return nil
    }
}

extension ScanResult {
    public func cleanupPlan(for row: DiskRow) -> CleanupPlan? {
        scanning ? nil : measuredPlan(for: row)
    }

    /// Title of the action a row will offer once the scan finishes. The panel shows it disabled
    /// while scanning so the action column does not stay blank. Measured rows use their current
    /// plan; top-level categories still being measured always offer Remove All.
    public func pendingActionTitle(for row: DiskRow) -> String? {
        guard scanning, !cancelled else { return nil }
        if let plan = measuredPlan(for: row) { return plan.actionTitle }
        let path = URL(fileURLWithPath: row.path).standardizedFileURL.path
        let isRoot = layout.roots.contains { $0.1.standardizedFileURL.path == path }
        return row.role == .directory && isRoot && row.measurement.scanning && row.measurement.exists
            ? "Remove All" : nil
    }

    private func measuredPlan(for row: DiskRow) -> CleanupPlan? {
        guard !cancelled, !row.measurement.scanning, row.measurement.exists else { return nil }
        switch row.role {
        case .directory:
            let path = URL(fileURLWithPath: row.path).standardizedFileURL
            guard let scope = layout.removalScope(at: path, measurement: row.measurement) else { return nil }
            let targets: [DiskRow]
            if scope == .children {
                let includesRollouts = path.path == layout.archivedSessions.standardizedFileURL.path
                targets = row.detail.filter { child in
                    let url = URL(fileURLWithPath: child.path).standardizedFileURL
                    guard url.deletingLastPathComponent().path == path.path,
                          child.measurement.isDirectory || includesRollouts,
                          let childScope = layout.removalScope(at: url, measurement: child.measurement) else { return false }
                    return childScope != .children
                }
            } else {
                targets = [row]
            }
            guard !targets.isEmpty else { return nil }
            return CleanupPlan(kind: .remove,
                               targets: targets.map { Resource(path: $0.path, measurement: $0.measurement) },
                               removalScope: scope)
        case .cache, .sizeOnly:
            return nil
        }
    }
}

extension CleanupPlan {
    public var actionTitle: String {
        removalScope == .children || removalScope == .directoryTree ? "Remove All" : "Remove"
    }

    public func scopeDescription(for row: DiskRow, in layout: Layout, includePaths: Bool = true) -> String {
        let path = layout.display(row.path)
        if removalScope == .children {
            let folders = targets.filter { $0.measurement.isDirectory }.count
            let files = targets.count - folders
            var contents: [String] = []
            if folders > 0 { contents.append(folders == 1 ? "1 scanned subfolder with all its contents" : "\(folders) scanned subfolders with all their contents") }
            if files > 0 { contents.append(files == 1 ? "1 scanned rollout file" : "\(files) scanned rollout files") }
            let folder = includePaths ? path : "the category folder"
            return "Move \(contents.joined(separator: " and ")) directly inside \(folder) to Trash. Keep \(folder) and its other entries."
        }
        if row.measurement.isDirectory {
            let folder = includePaths ? path : "this " + folderLevel(for: row, in: layout)
            return "Move \(folder) and everything inside it to Trash."
        }
        return includePaths ? "Move the rollout file \(path) to Trash." : "Move this rollout file to Trash."
    }

    private func folderLevel(for row: DiskRow, in layout: Layout) -> String {
        guard removalScope == .directoryTree else { return "folder" }
        let path = URL(fileURLWithPath: row.path).standardizedFileURL
        let sessions = layout.activeSessions.standardizedFileURL
        if Files.contains(path, within: sessions) {
            switch path.pathComponents.count - sessions.pathComponents.count {
            case 1: return "year folder"
            case 2: return "month folder"
            case 3: return "day folder"
            default: break
            }
        }
        return "date folder"
    }
}
