import Foundation

extension ScanResult {
    /// Update completed actions without remeasuring the snapshot.
    public mutating func applyCleanup(_ plan: CleanupPlan, outcomes: [CleanupOutcome]) {
        guard !scanning, !cancelled else { return }
        let removed = Set(zip(plan.targets, outcomes).compactMap { target, outcome in
            outcome.status == "Success" ? URL(fileURLWithPath: target.path).standardizedFileURL.path : nil
        })
        guard !removed.isEmpty else { return }
        func wasRemoved(_ path: String) -> Bool {
            var url = URL(fileURLWithPath: path).standardizedFileURL
            while url.path != "/" {
                if removed.contains(url.path) { return true }
                url.deleteLastPathComponent()
            }
            return false
        }
        func prune(_ row: DiskRow) -> DiskRow? {
            guard !wasRemoved(row.path) else { return nil }
            var updated = row
            updated.detail = row.detail.compactMap(prune)
            // Visible child measurements already include their descendants; subtract each delta once.
            let logical = row.detail.reduce(0) { $0 + $1.measurement.logical }
                - updated.detail.reduce(0) { $0 + $1.measurement.logical }
            let allocated = row.detail.reduce(0) { $0 + $1.measurement.allocated }
                - updated.detail.reduce(0) { $0 + $1.measurement.allocated }
            let files = row.detail.reduce(0) { $0 + $1.measurement.files }
                - updated.detail.reduce(0) { $0 + $1.measurement.files }
            let entries = row.detail.reduce(0) { $0 + $1.measurement.inspectedEntries }
                - updated.detail.reduce(0) { $0 + $1.measurement.inspectedEntries }
            updated.measurement.logical = max(0, row.measurement.logical - logical)
            updated.measurement.allocated = max(0, row.measurement.allocated - allocated)
            updated.measurement.files = max(0, row.measurement.files - files)
            updated.measurement.inspectedEntries = max(0, row.measurement.inspectedEntries - entries)
            return updated
        }
        rows = rows.compactMap(prune)
        totalLogical = rows.reduce(0) { $0 + $1.measurement.logical }
        totalAllocated = rows.reduce(0) { $0 + $1.measurement.allocated }
    }
}
