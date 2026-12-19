import Foundation
import Testing

@testable import NivoKit

private func isolatedStore(_ run: (LibraryStore, URL, URL) throws -> Void) throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
  defer { try? FileManager.default.removeItem(at: folder) }
  let dir = folder.appendingPathComponent("Nivo")
  try run(LibraryStore(directory: dir), dir, dir.appendingPathComponent("Library.json"))
}

private func mode(_ file: URL) throws -> Int {
  let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
  return try #require(attributes[.posixPermissions] as? Int)
}

@Test func privateStorageAcrossReplacements() throws {
  try isolatedStore { store, dir, file in
    #expect(try store.read() == nil)
    for bytes in [Data("first".utf8), Data("second".utf8), Data()] {
      try store.save(bytes)
      #expect(try store.read() == bytes)
      #expect(try mode(dir) == 0o700)
      #expect(try mode(file) == 0o600)
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == ["Library.json"])
  }
}

@Test func upgradeRestrictsExistingFilesWithoutChangingData() throws {
  try isolatedStore { store, dir, file in
    let payload = Data("old layout".utf8)
    let fm = FileManager.default
    try fm.createDirectory(at: dir, withIntermediateDirectories: false)
    try payload.write(to: file)
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
    try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
    #expect(try store.read() == payload)
    #expect(try mode(dir) == 0o700)
    #expect(try mode(file) == 0o600)
  }
}

@Test func recoveryCopyIsPrivate() throws {
  try isolatedStore { store, dir, file in
    let original = Data("unreadable".utf8)
    try store.save(original)
    try store.preserveUnreadable(original)
    try store.save(Data("recovered".utf8))
    let items = try FileManager.default.contentsOfDirectory(
      at: dir, includingPropertiesForKeys: nil)
    let backup = try #require(items.first { $0.lastPathComponent.hasPrefix("unreadable-") })
    #expect(try Data(contentsOf: backup) == original)
    #expect(try mode(backup) == 0o600)
    #expect(try mode(file) == 0o600)
  }
}

@Test func storeRejectsLinksWithoutChangingTheirTargets() throws {
  try isolatedStore { store, dir, file in
    let fm = FileManager.default
    let other = dir.deletingLastPathComponent().appendingPathComponent("Other")
    let target = other.appendingPathComponent("Library.json")
    try fm.createDirectory(at: other, withIntermediateDirectories: false)
    let original = Data("keep".utf8)
    try original.write(to: target)
    let permissions = try mode(target)
    try fm.createSymbolicLink(at: dir, withDestinationURL: other)
    #expect(throws: Error.self) { try store.read() }
    #expect(throws: Error.self) { try store.save(Data()) }
    try fm.removeItem(at: dir)
    try fm.createDirectory(at: dir, withIntermediateDirectories: false)
    try fm.createSymbolicLink(at: file, withDestinationURL: target)
    #expect(throws: Error.self) { try store.read() }
    #expect(throws: Error.self) { try store.save(Data()) }
    try fm.removeItem(at: file)
    try fm.linkItem(at: target, to: file)
    #expect(throws: Error.self) { try store.read() }
    #expect(throws: Error.self) { try store.save(Data()) }
    #expect(try Data(contentsOf: target) == original)
    #expect(try mode(target) == permissions)
  }
}
