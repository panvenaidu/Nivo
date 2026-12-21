import Foundation

public struct InstalledApp: Sendable, Equatable {
  public let id: String
  public let url: URL
  public let name: String
  public let bundleID: String
  public let category: String?
  package let isInstaller: Bool
  public init(id: String, url: URL, name: String, bundleID: String, category: String? = nil) {
    self.id = id
    self.url = url
    self.name = name
    self.bundleID = bundleID
    self.category = category
    let key = bundleID.lowercased()
    let role = key.split(whereSeparator: { ".-_".contains($0) }).last
    isInstaller =
      key == "com.apple.ipainstaller" || role == "installer" || role == "uninstaller"
      || Self.installerName(name)
      || Self.installerName(url.deletingPathExtension().lastPathComponent)
  }

  // Check the localized label and the filename. A bare "Setup" suffix also
  // belongs to regular macOS utilities, such as Audio MIDI Setup.
  private static func installerName(_ label: String) -> Bool {
    let words = label.lowercased().split(whereSeparator: \.isWhitespace)
    return words.first == "install" || words.first == "uninstall"
      || words.last == "installer" || words.last == "uninstaller"
  }

  public static let roots = [
    "/System/Applications", "/Applications", NSHomeDirectory() + "/Applications",
    "/System/Library/CoreServices/Applications",
  ]
  public static func discover() -> [InstalledApp] {
    let manager = FileManager.default
    let ownID = Bundle.main.bundleIdentifier ?? "app.nivo.launcher"
    var result: [InstalledApp] = []
    let keys: Set<URLResourceKey> = [
      .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .localizedNameKey,
    ]
    func visit(_ url: URL, depth: Int) {
      guard let info = try? url.resourceValues(forKeys: keys) else { return }
      if url.pathExtension.lowercased() == "app" {
        guard let bundle = Bundle(url: url), bundle.executableURL != nil,
          bundle.bundleIdentifier != ownID, bundle.bundleIdentifier != "app.nivo.launcher",
          bundle.object(forInfoDictionaryKey: "NivoLauncher") as? Bool != true,
          bundle.object(forInfoDictionaryKey: "LSBackgroundOnly") as? Bool != true
        else { return }
        let bid = bundle.bundleIdentifier ?? ""
        let id = bid.isEmpty ? url.resolvingSymlinksInPath().path : bid
        var name = info.localizedName ?? url.lastPathComponent
        if name.lowercased().hasSuffix(".app") { name.removeLast(4) }
        result.append(
          InstalledApp(
            id: id, url: url, name: name, bundleID: bid,
            category: bundle.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String))
      } else if depth > 0, info.isSymbolicLink != true, info.isDirectory == true,
        info.isPackage != true
      {
        let children =
          (try? manager.contentsOfDirectory(
            at: url, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])) ?? []
        for child in children.sorted(by: { $0.path < $1.path }) { visit(child, depth: depth - 1) }
      }
    }
    for path in roots { visit(URL(fileURLWithPath: path), depth: 3) }
    // macOS can hide the Safari symlink in the Applications directory.
    visit(URL(fileURLWithPath: "/Applications/Safari.app"), depth: 0)
    visit(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"), depth: 0)
    return organizedCatalog(result)
  }

  // Match copies by bundle identity. A display name alone cannot identify an app.
  // The system installs a Siri entry point and a separate service under the same label.
  package static func identity(_ id: String) -> String {
    if id.hasPrefix("/") { return id }
    let key = id.lowercased()
    return key == "com.apple.campo" ? "com.apple.siri.launcher" : key
  }

  private func preferred(over other: InstalledApp) -> Bool {
    if isInstaller != other.isInstaller { return !isInstaller }
    if other.id.lowercased() == "com.apple.campo" && id.lowercased() == "com.apple.siri.launcher" {
      return true
    }
    // Directory sorting puts "App 2.app" before "App.app". Prefer the original
    // only among siblings with the same identity. Otherwise keep root priority.
    guard url.deletingLastPathComponent() == other.url.deletingLastPathComponent() else {
      return false
    }
    let prefix = url.deletingPathExtension().lastPathComponent + " "
    let sibling = other.url.deletingPathExtension().lastPathComponent
    guard sibling.hasPrefix(prefix) else { return false }
    let suffix = sibling.dropFirst(prefix.count)
    return suffix.lowercased() == "copy" || (!suffix.isEmpty && suffix.allSatisfy(\.isNumber))
  }

  package static func organizedCatalog(_ entries: [InstalledApp]) -> [InstalledApp] {
    var unique: [String: InstalledApp] = [:]
    for app in entries {
      let key = identity(app.id)
      if let old = unique[key], !app.preferred(over: old) { continue }
      unique[key] = app
    }
    return unique.values.sorted { a, b in
      let left = DefaultPlacement.rank(a)
      let right = DefaultPlacement.rank(b)
      if left != right { return left < right }
      let order = a.name.localizedStandardCompare(b.name)
      return order == .orderedSame ? a.id < b.id : order == .orderedAscending
    }
  }
}
