import Foundation

/// Exact, source-verified regenerable caches displayed read-only. Persistent state is never a candidate.
enum CacheCatalog {
    struct Target {
        let title: String
        let path: URL
        let codexHome: Bool
    }
    static let browserNames = ["Cache", "Code Cache", "GPUCache", "DawnCache", "DawnGraphiteCache", "DawnWebGPUCache", "ShaderCache", "GrShaderCache"]
    static let appCacheNames = ["codex_app_directory", "codex_apps_tools", "codex_apps_server_info"]

    static func targets(in layout: Layout) -> [Target] {
        let model = layout.codexHome.appendingPathComponent("models_cache.json")
        var targets: [Target] = []
        if regular(model) {
            targets.append(Target(title: "Model Catalog", path: model, codexHome: true))
        }
        for name in appCacheNames {
            let path = layout.codexHome.appendingPathComponent("cache/" + name)
            if appMetadata(path) {
                targets.append(Target(title: name, path: path, codexHome: true))
            }
        }
        for name in browserNames {
            let path = layout.systemCache.appendingPathComponent(name)
            if browser(path) {
                targets.append(Target(title: name, path: path, codexHome: false))
            }
        }
        return targets.filter { target in
            ![layout.support, layout.systemCacheBundle].contains { Files.contains(target.path, within: $0) }
        }
    }
    static func regular(_ path: URL) -> Bool {
        Files.noSymlinks(path) && (try? FileManager.default.attributesOfItem(atPath: path.path)[.type] as? FileAttributeType) == .typeRegular
    }
    private static func appMetadata(_ root: URL) -> Bool {
        guard Files.noSymlinks(root), let entries = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil), !entries.isEmpty else { return false }
        return entries.allSatisfy { path in
            path.lastPathComponent.range(of: "^[0-9a-f]{40}\\.json$", options: .regularExpression) != nil && regular(path)
        }
    }
    private static func browser(_ root: URL) -> Bool {
        let fm = FileManager.default
        func valid(_ folder: URL, depth: Int = 0) -> Bool {
            guard Files.noSymlinks(folder), let names = try? fm.contentsOfDirectory(atPath: folder.path), !names.isEmpty else { return false }
            var structure = Set(names).contains("index") && (names.contains("index-dir") || names.contains("data_0"))
            for name in names {
                let child = folder.appendingPathComponent(name)
                guard Files.noSymlinks(child), let attributes = try? fm.attributesOfItem(atPath: child.path), let type = attributes[.type] as? FileAttributeType else { return false }
                if type == .typeDirectory {
                    if name == "index-dir" {
                        guard let indexNames = try? fm.contentsOfDirectory(atPath: child.path), !indexNames.isEmpty,
                              indexNames.allSatisfy({ $0 == "the-real-index" && regular(child.appendingPathComponent($0)) }) else { return false }
                    } else {
                        guard depth == 0, ["js", "wasm", "Cache_Data"].contains(name), valid(child, depth: depth + 1) else { return false }
                        structure = true
                    }
                } else if type == .typeRegular {
                    let generated = ["index", "data_0", "data_1", "data_2", "data_3", ".DS_Store"].contains(name)
                        || name.range(of: "^(f_[0-9a-fA-F]+|[0-9a-fA-F]{16}_[0-2])$", options: .regularExpression) != nil
                    if !generated { return false }
                } else { return false }
            }
            return structure
        }
        return valid(root)
    }
}
