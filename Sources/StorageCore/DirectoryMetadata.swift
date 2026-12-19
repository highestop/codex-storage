import Darwin
import Foundation

/// A single directory entry; sizes describe regular-file data, never a recursive total.
struct EntryMetadata {
  enum Kind { case file, directory, symlink, other }
  var name: String
  var device: dev_t = 0
  var inode: UInt64 = 0
  var kind: Kind = .other
  var logical: Int64 = 0
  var allocated: Int64 = 0
  var error: Int32 = 0

  static func read(_ path: String, name: String) -> EntryMetadata {
    var info = stat()
    guard lstat(path, &info) == 0 else { return EntryMetadata(name: name, error: errno) }
    return from(info, name: name)
  }

  static func from(_ info: stat, name: String) -> EntryMetadata {
    let kind: Kind
    switch info.st_mode & S_IFMT {
    case S_IFREG: kind = .file
    case S_IFDIR: kind = .directory
    case S_IFLNK: kind = .symlink
    default: kind = .other
    }
    return EntryMetadata(name: name, device: info.st_dev, inode: UInt64(info.st_ino),
      kind: kind, logical: Int64(info.st_size), allocated: Int64(info.st_blocks) * 512)
  }
}

/// getattrlistbulk packs metadata for many immediate children into one system call.
/// Unsupported filesystems use a fresh directory stream with per-entry fstatat.
final class DirectoryMetadata {
  private let path: String
  private let identity: EntryMetadata
  private var fd: Int32
  private var stream: UnsafeMutablePointer<DIR>?
  private var firstBatch = true
  private var buffer = [UInt8](repeating: 0, count: 64 * 1024)
  private let common = UInt32(ATTR_CMN_NAME | ATTR_CMN_DEVID | ATTR_CMN_OBJTYPE | ATTR_CMN_FILEID)
  private let files = UInt32(ATTR_FILE_ALLOCSIZE | ATTR_FILE_DATALENGTH)

  init(_ path: String, identity: EntryMetadata) throws {
    self.path = path
    self.identity = identity
    fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard fd >= 0 else { throw StorageError.message("Some entries could not be read.") }
    do { try validate(fd) }
    catch { close(fd); fd = -1; throw error }
  }

  private func validate(_ descriptor: Int32) throws {
    var info = stat()
    guard fstat(descriptor, &info) == 0 else { throw StorageError.message("Directory metadata could not be read.") }
    guard info.st_dev == identity.device else { throw DirectoryBoundary() }
    guard UInt64(info.st_ino) == identity.inode else {
      throw StorageError.message("Directory changed during scan; size is partial.")
    }
  }
  deinit {
    if let stream { closedir(stream) } else if fd >= 0 { close(fd) }
  }

  func next() throws -> [EntryMetadata] {
    if let stream { return try fallback(stream) }
    var attributes = attrlist()
    attributes.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
    attributes.commonattr = common | UInt32(ATTR_CMN_RETURNED_ATTRS) | UInt32(ATTR_CMN_ERROR)
    attributes.fileattr = files
    let count = buffer.withUnsafeMutableBytes {
      getattrlistbulk(fd, &attributes, $0.baseAddress!, $0.count, UInt64(FSOPT_PACK_INVAL_ATTRS))
    }
    if count < 0 {
      if firstBatch && [ENOTSUP, EINVAL, ENOSYS].contains(errno) {
        // Do not mix readdir and getattrlistbulk on the same directory description.
        let replacement = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard replacement >= 0 else { throw StorageError.message("Some entries could not be read.") }
        do { try validate(replacement) }
        catch { close(replacement); throw error }
        guard let newStream = fdopendir(replacement) else {
          close(replacement)
          throw StorageError.message("Some entries could not be read.")
        }
        close(fd)
        fd = replacement
        stream = newStream
        return try fallback(newStream)
      }
      throw StorageError.message("Some entries could not be read; size is partial.")
    }
    firstBatch = false
    return try buffer.withUnsafeBytes { bytes in
      var output: [EntryMetadata] = []
      output.reserveCapacity(Int(count))
      var offset = 0
      for _ in 0..<count {
        func load<T>(_ relative: Int, _ type: T.Type) -> T {
          bytes.loadUnaligned(fromByteOffset: offset + relative, as: type)
        }
        guard offset + 52 <= bytes.count else { throw malformed() }
        let length = Int(load(0, UInt32.self))
        guard length >= 52, length <= bytes.count - offset else { throw malformed() }
        // Returned attributes and the entry error precede the requested common fields.
        let returned = load(4, attribute_set_t.self)
        let error = load(24, Int32.self)
        let nameStart = 28 + Int(load(28, Int32.self))
        let nameLength = Int(load(32, UInt32.self))
        guard returned.commonattr & UInt32(ATTR_CMN_NAME) != 0,
          nameStart >= 52, nameLength > 0, nameStart <= length - nameLength,
          bytes[offset + nameStart + nameLength - 1] == 0
        else { throw malformed() }
        let name = String(decoding: bytes[(offset + nameStart)..<(offset + nameStart + nameLength - 1)], as: UTF8.self)
        guard !name.contains("/"), name != ".", name != "..", !name.isEmpty else { throw malformed() }
        let type = load(40, UInt32.self)
        // fsobj_type_t values VREG, VDIR and VLNK from sys/vnode.h.
        let kind: EntryMetadata.Kind = type == 1 ? .file : type == 2 ? .directory : type == 5 ? .symlink : .other
        if error != 0 {
          output.append(EntryMetadata(name: name, error: error))
        } else if returned.commonattr & common != common || (kind == .file && returned.fileattr & files != files) {
          output.append(EntryMetadata.read(path + "/" + name, name: name))
        } else {
          // File attributes are omitted for directories even with PACK_INVAL_ATTRS.
          guard kind != .file || (length >= 68 && nameStart >= 68) else { throw malformed() }
          output.append(EntryMetadata(name: name, device: load(36, dev_t.self),
            inode: load(44, UInt64.self), kind: kind, logical: kind == .file ? load(60, Int64.self) : 0,
            allocated: kind == .file ? load(52, Int64.self) : 0))
        }
        offset += length
      }
      return output
    }
  }

  private func malformed() -> StorageError { .message("Invalid directory metadata; size is partial.") }

  private func fallback(_ stream: UnsafeMutablePointer<DIR>) throws -> [EntryMetadata] {
    var entries: [EntryMetadata] = []
    for _ in 0..<256 {
      errno = 0
      guard let entry = readdir(stream) else {
        if errno != 0 { throw StorageError.message("Some entries could not be read; size is partial.") }
        break
      }
      let name = withUnsafePointer(to: &entry.pointee.d_name) {
        $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
      }
      if name == "." || name == ".." { continue }
      var info = stat()
      if fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 {
        entries.append(.from(info, name: name))
      } else {
        entries.append(EntryMetadata(name: name, error: errno))
      }
    }
    return entries
  }
}

struct DirectoryBoundary: Error {}
