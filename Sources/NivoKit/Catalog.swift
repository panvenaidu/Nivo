import Foundation

public struct InstalledApp: Sendable, Equatable {
  public let id: String
  public let url: URL
  public let name: String
  public let bundleID: String
  public let category: String?
  public init(id: String, url: URL, name: String, bundleID: String, category: String? = nil) {
    self.id = id
    self.url = url
    self.name = name
    self.bundleID = bundleID
    self.category = category
  }
  public static let roots = [
    "/System/Applications", "/Applications", NSHomeDirectory() + "/Applications",
    "/System/Library/CoreServices/Applications",
  ]
  public static func discover() -> [InstalledApp] {
    let manager = FileManager.default
    let ownID = Bundle.main.bundleIdentifier ?? "app.nivo.launcher"
    var result = [String: InstalledApp]()
    let keys: Set<URLResourceKey> = [
      .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .localizedNameKey,
    ]
    func visit(_ url: URL, depth: Int) {
      guard let info = try? url.resourceValues(forKeys: keys) else { return }
      if url.pathExtension.lowercased() == "app" {
        guard let bundle = Bundle(url: url), bundle.executableURL != nil,
          bundle.bundleIdentifier != ownID, bundle.bundleIdentifier != "app.nivo.launcher",
          bundle.object(forInfoDictionaryKey: "LSBackgroundOnly") as? Bool != true
        else { return }
        let bid = bundle.bundleIdentifier ?? ""
        let id = bid.isEmpty ? url.path : bid
        guard result[id] == nil else { return }
        var name = info.localizedName ?? url.lastPathComponent
        if name.lowercased().hasSuffix(".app") { name.removeLast(4) }
        result[id] = InstalledApp(
          id: id, url: url, name: name, bundleID: bid,
          category: bundle.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String)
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
    let order = [
      "com.apple.AppStore", "com.apple.Safari", "com.apple.mail", "com.apple.AddressBook",
      "com.apple.iCal", "com.apple.reminders", "com.apple.Notes", "com.apple.FaceTime",
      "com.apple.MobileSMS", "com.apple.Maps", "com.apple.findmy", "com.apple.PhotoBooth",
      "com.apple.Photos", "com.apple.Preview", "com.apple.weather", "com.apple.stocks",
      "com.apple.Music", "com.apple.podcasts", "com.apple.TV", "com.apple.clock",
      "com.apple.calculator", "com.apple.freeform", "com.apple.Home", "com.apple.Passwords",
      "com.apple.news", "com.apple.journal", "com.apple.systempreferences", "com.apple.shortcuts",
      "com.apple.tips", "com.apple.games", "com.apple.mobilephone", "com.apple.ScreenContinuity",
      "com.apple.finder", "com.apple.TextEdit", "com.apple.Terminal",
    ]
    let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1.lowercased(), $0) })
    return result.values.sorted {
      let lhs = rank[$0.id.lowercased()] ?? 1000
      let rhs = rank[$1.id.lowercased()] ?? 1000
      return lhs == rhs ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : lhs < rhs
    }
  }
}
