import Foundation
import Darwin

public enum Files {
    public static func contains(_ path: URL, within root: URL) -> Bool {
        let p = path.standardizedFileURL.path, r = root.standardizedFileURL.path
        return p == r || p.hasPrefix(r + "/")
    }
    public static func noSymlinks(_ url: URL) -> Bool {
        var current = url.standardizedFileURL
        while current.path != "/" {
            var s = stat()
            if lstat(current.path, &s) != 0 || s.st_mode & S_IFMT == S_IFLNK { return false }
            current.deleteLastPathComponent()
        }
        return true
    }
    public static func measure(_ root: URL, excluding: Set<String> = [], seen: inout Set<String>, cancellation: Cancellation? = nil) -> Measurement {
        var result = Measurement()
        var first = stat()
        guard lstat(root.path, &first) == 0 else {
            result.exists = errno != ENOENT
            result.issues = [result.exists ? "Cannot access: \(root.lastPathComponent)" : "Folder not found"]
            return result
        }
        guard noSymlinks(root) else { result.issues = ["Symlink paths are not traversed."]; return result }
        result.isDirectory = first.st_mode & S_IFMT == S_IFDIR
        result.isRegularFile = first.st_mode & S_IFMT == S_IFREG
        result.identity = "\(first.st_dev):\(first.st_ino)"
        let device = first.st_dev
        func walk(_ url: URL) {
            if cancellation?.cancelled == true { result.issues.append("Scan cancelled"); return }
            if excluding.contains(url.path) { return }
            var s = stat()
            guard lstat(url.path, &s) == 0 else { result.issues.append("Some entries could not be read."); return }
            guard s.st_dev == device, s.st_mode & S_IFMT != S_IFLNK else { return }
            let identity = "\(s.st_dev):\(s.st_ino)"
            guard seen.insert(identity).inserted else { return }
            if s.st_mode & S_IFMT == S_IFDIR {
                do {
                    for child in try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil).sorted(by: { $0.path < $1.path }) { walk(child) }
                } catch { result.issues.append("Folder measurement is incomplete: \(url.lastPathComponent)") }
            } else if s.st_mode & S_IFMT == S_IFREG {
                result.logical += Int64(s.st_size); result.allocated += Int64(s.st_blocks) * 512; result.files += 1
            } else { result.issues.append("Special files were found; retain this item.") }
        }
        walk(root)
        return result
    }
    public static func measure(_ url: URL, cancellation: Cancellation? = nil) -> Measurement {
        var seen = Set<String>(); return measure(url, seen: &seen, cancellation: cancellation)
    }
}

public protocol TrashMoving: AnyObject {
    func move(_ path: URL) throws -> URL
}
public final class SystemTrash: TrashMoving {
    public init() {}
    public func move(_ path: URL) throws -> URL {
        var result: NSURL?
        try FileManager.default.trashItem(at: path, resultingItemURL: &result)
        guard let result else { throw StorageError.message("The system did not return the Trash location.") }
        return result as URL
    }
}
