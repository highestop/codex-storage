import Foundation
import CryptoKit

public struct AppSnapshot: Sendable {
    public var measuredAt: Date
    public var codexHome: String
    public var workspace: String?
    public var total: Int64
    public var workspaceBytes: Int64
    public var categories: [String: Int64]
    public static let categoryNames = ["threads", "subagents", "archived", "unclassified", "historyDatabase", "worktrees", "visualizations", "other"]
    public static func path(in layout: Layout) -> URL {
        let key = SHA256.hash(data: Data(layout.codexHome.path.utf8)).map { String(format: "%02x", $0) }.joined()
        return layout.support.appendingPathComponent("storage-cache/" + key + ".json")
    }
    public static func read(in layout: Layout) -> AppSnapshot? {
        struct Category: Decodable { var category: String; var bytes: Int64 }
        struct Usage: Decodable { var codexHome: String; var workspacesRoot: String?; var workspaceBytes: Int64; var totalBytes: Int64; var categories: [Category] }
        struct Record: Decodable { var version: Int; var measuredAt: Double; var usage: Usage }
        let url = path(in: layout)
        guard Files.noSymlinks(url), Files.measure(url).logical <= 2 * 1024 * 1024,
              let data = try? Data(contentsOf: url), let record = try? JSONDecoder().decode(Record.self, from: data),
              record.version == 5, record.measuredAt.isFinite, record.measuredAt >= 0,
              record.usage.codexHome == layout.codexHome.path,
              record.usage.categories.count == categoryNames.count,
              Set(record.usage.categories.map(\.category)) == Set(categoryNames),
              record.usage.categories.allSatisfy({ $0.bytes >= 0 }), record.usage.totalBytes >= 0,
              record.usage.workspaceBytes >= 0, record.usage.workspaceBytes <= record.usage.totalBytes else { return nil }
        var total: Int64 = 0
        for row in record.usage.categories {
            let sum = total.addingReportingOverflow(row.bytes); if sum.overflow { return nil }; total = sum.partialValue
        }
        guard total == record.usage.totalBytes else { return nil }
        return AppSnapshot(measuredAt: Date(timeIntervalSince1970: record.measuredAt / 1000), codexHome: record.usage.codexHome,
                           workspace: record.usage.workspacesRoot, total: total, workspaceBytes: record.usage.workspaceBytes,
                           categories: Dictionary(uniqueKeysWithValues: record.usage.categories.map { ($0.category, $0.bytes) }))
    }
}
