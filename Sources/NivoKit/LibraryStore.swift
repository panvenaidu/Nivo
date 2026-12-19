import Darwin
import Foundation

/// The launcher owns this directory. Keep its contents private even when the
/// process inherits a permissive umask, including during atomic replacement.
package struct LibraryStore {
  private let directory: URL
  private let name = "Library.json"

  package init(directory: URL) {
    self.directory = directory
  }

  private func failure() -> POSIXError {
    POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
  }

  private func openDirectory() throws -> Int32 {
    if mkdir(directory.path, 0o700) != 0 && errno != EEXIST { throw failure() }
    let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard fd >= 0 else { throw failure() }
    do {
      var info = stat()
      guard fstat(fd, &info) == 0 else { throw failure() }
      guard info.st_uid == geteuid() else { throw POSIXError(.EPERM) }
      if info.st_mode & 0o7777 != 0o700 && fchmod(fd, 0o700) != 0 { throw failure() }
      return fd
    } catch {
      close(fd)
      throw error
    }
  }

  private func openExisting(in dir: Int32) throws -> Int32? {
    let fd = openat(dir, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
    if fd < 0 && errno == ENOENT { return nil }
    guard fd >= 0 else { throw failure() }
    do {
      var info = stat()
      guard fstat(fd, &info) == 0 else { throw failure() }
      guard info.st_uid == geteuid(), info.st_nlink == 1,
        info.st_mode & S_IFMT == S_IFREG
      else { throw POSIXError(.EPERM) }
      if info.st_mode & 0o7777 != 0o600 && fchmod(fd, 0o600) != 0 { throw failure() }
      return fd
    } catch {
      close(fd)
      throw error
    }
  }

  package func read() throws -> Data? {
    let dir = try openDirectory()
    defer { close(dir) }
    guard let fd = try openExisting(in: dir) else { return nil }
    defer { close(fd) }
    return try FileHandle(fileDescriptor: fd, closeOnDealloc: false).readToEnd() ?? Data()
  }

  package func save(_ data: Data) throws {
    let dir = try openDirectory()
    defer { close(dir) }
    if let old = try openExisting(in: dir) { close(old) }
    try write(data, in: dir, to: name)
  }

  package func preserveUnreadable(_ data: Data) throws {
    let dir = try openDirectory()
    defer { close(dir) }
    try write(data, in: dir, to: "unreadable-\(UUID().uuidString).json")
  }

  private func write(_ data: Data, in dir: Int32, to destination: String) throws {
    let temporary = ".nivo-\(UUID().uuidString).tmp"
    let fd = openat(dir, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard fd >= 0 else { throw failure() }
    defer { close(fd) }
    do {
      guard fchmod(fd, 0o600) == 0 else { throw failure() }
      try FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: data)
      guard renameat(dir, temporary, dir, destination) == 0 else { throw failure() }
    } catch {
      unlinkat(dir, temporary, 0)
      throw error
    }
  }
}
