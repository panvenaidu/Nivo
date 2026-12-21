import Foundation

/// Only the initial placement uses these rules. Ordinary refreshes place new
/// apps, leaving moves, renames and dissolved folders alone.
package enum DefaultPlacement {
  package static let otherID = "folder:automatic.other"
  package static let gamesID = "folder:automatic.games"
  private static let home = ranks([
    "AppStore", "Safari", "mail", "AddressBook", "iCal", "reminders", "Notes",
    "FaceTime", "MobileSMS", "Maps", "findmy", "PhotoBooth", "GenerativePlaygroundApp", "Photos",
    "Music", "podcasts", "TV", "VoiceMemos", "weather", "news", "stocks",
    "iBooksX", "clock", "calculator", "freeform", "Home", "siri.launcher", "ScreenContinuity",
    "Passwords", "systempreferences",
  ])
  private static let other = ranks([
    "shortcuts", "QuickTimePlayerX", "Dictionary", "TextEdit", "FontBook", "ScreenSharing",
    "exposelauncher", "backup.launcher", "Preview",
    "screenshot.launcher", "Image_Capture", "DigitalColorMeter", "ColorSyncUtility", "Stickies",
    "grapher", "VoiceOverUtility", "printcenter", "Automator",
    "ScriptEditor2", "audio.AudioMIDISetup", "BluetoothFileExchange", "DiskUtility",
    "SystemProfiler", "ActivityMonitor", "Console", "Terminal", "airport.airportutility",
    "MigrateAssistant", "helpviewer", "Magnifier", "tips",
  ])
  private static let games = ranks(["Chess", "games"])
  private static let helpers: Set<String> = [
    "com.apple.finder", "com.apple.apps.launcher", "com.apple.aboutthismaclauncher",
  ]

  private static func ranks(_ names: [String]) -> [String: Int] {
    Dictionary(
      uniqueKeysWithValues: names.enumerated().map { ("com.apple." + $1.lowercased(), $0) })
  }

  enum Destination: Equatable {
    case home
    case other
    case games
    case search
    case hidden
  }

  static func destination(_ app: InstalledApp) -> Destination {
    if app.isInstaller { return .hidden }
    let id = InstalledApp.identity(app.id)
    if home[id] != nil { return .home }
    if other[id] != nil { return .other }
    if games[id] != nil || FolderNaming.category(of: app) == "Games" { return .games }
    if helpers.contains(id) || app.url.path.hasPrefix("/System/Library/CoreServices/") {
      return .search
    }
    if app.url.path.hasPrefix("/System/Applications/Utilities/") { return .other }
    return .home
  }

  static func rank(_ app: InstalledApp) -> Int {
    let id = InstalledApp.identity(app.id)
    if let index = home[id] { return index }
    switch destination(app) {
    case .other: return 100 + (other[id] ?? 99)
    case .games: return 200 + (games[id] ?? 99)
    case .home: return 300
    case .search: return 400
    case .hidden: return 500
    }
  }
}

extension Layout {
  /// Rebuild a default layout. An upgrade keeps the user's groups intact and
  /// places them together after the standard folders, in their previous order.
  package mutating func organize(
    _ catalog: [InstalledApp], capacity: Int, preservingFolders: Bool
  ) {
    canonicalize(catalog)
    let old = self
    self = Layout(capacity: capacity)
    let valid = Set(catalog.map(\.id))
    hidden = old.hidden.intersection(valid)
    hidden.formUnion(catalog.lazy.filter(\.isInstaller).map(\.id))
    var memberships = Set<String>()
    var custom: [String] = []
    if preservingFolders {
      for key in old.pages.joined() {
        guard key != DefaultPlacement.otherID && key != DefaultPlacement.gamesID,
          var group = old.folders[key]
        else { continue }
        group.apps = group.apps.filter {
          valid.contains($0) && !hidden.contains($0) && memberships.insert($0).inserted
        }
        guard !group.apps.isEmpty else { continue }
        custom.append(key)
        folders[key] = group
      }
    }
    // When a custom folder takes apps out of the four native rows, fill
    // the openings with other built-in apps before placing the folders.
    let loose = catalog.filter { !hidden.contains($0.id) && !memberships.contains($0.id) }
    let native = loose.filter { DefaultPlacement.rank($0) < 100 }
    let extras = loose.filter {
      ["com.apple.journal", "com.apple.mobilephone"].contains($0.id.lowercased())
    }
    .prefix(max(0, 28 - native.count))
    for app in native + extras { append(app.id) }
    var placed = Set<String>()
    for app in loose where DefaultPlacement.rank(app) >= 100 && !extras.contains(app) {
      if !custom.isEmpty && DefaultPlacement.rank(app) >= 300 {
        for key in custom { append(key) }
        custom.removeAll()
      }
      place(app, placed: &placed)
    }
    for key in custom { append(key) }
  }

  private mutating func place(_ app: InstalledApp, placed: inout Set<String>) {
    let key: String
    let title: String
    switch DefaultPlacement.destination(app) {
    case .home:
      append(app.id)
      return
    case .hidden:
      hidden.insert(app.id)
      return
    case .search:
      searchOnly.insert(app.id)
      return
    case .other:
      key = DefaultPlacement.otherID
      title = "Other"
    case .games:
      key = DefaultPlacement.gamesID
      title = "Games"
    }
    if placed.insert(key).inserted { append(key) }
    folders[key, default: Group(title, [])].apps.append(app.id)
  }

  /// Carry existing placements across bundle case changes or a macOS update
  /// that replaces the visible Siri launcher with the service (or vice versa).
  private mutating func canonicalize(_ catalog: [InstalledApp]) {
    let lookup = Dictionary(
      catalog.map { (InstalledApp.identity($0.id), $0.id) }, uniquingKeysWith: { first, _ in first }
    )
    func canonical(_ id: String) -> String { lookup[InstalledApp.identity(id)] ?? id }
    hidden = Set(hidden.map(canonical))
    searchOnly = Set(searchOnly.map(canonical))
    pages = pages.map { $0.map(canonical) }
    for key in folders.keys {
      if let ids = folders[key]?.apps { folders[key]?.apps = ids.map(canonical) }
    }
  }

  package mutating func reconcileCatalog(
    _ catalog: [InstalledApp], capacity: Int, hiding: Set<String> = []
  ) {
    canonicalize(catalog)
    hidden.formUnion(hiding)
    let known = Set(allApps).union(searchOnly).union(hidden)
    let existing = catalog.map(\.id).filter(known.contains)
    reconcile(existing, capacity: capacity)
    var placed = Set(folders.keys)
    for app in catalog where !known.contains(app.id) {
      place(app, placed: &placed)
    }
  }
}
