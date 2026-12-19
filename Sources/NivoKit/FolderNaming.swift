import Foundation

/// Use only bundle metadata already read by the catalog. No usage history,
/// file contents or external classifier is needed.
package enum FolderNaming {
  private static let categories = [
    "business": "Business", "developer-tools": "Developer Tools", "education": "Education",
    "entertainment": "Entertainment", "finance": "Finance", "games": "Games",
    "graphics-design": "Design", "healthcare-fitness": "Health & Fitness",
    "lifestyle": "Lifestyle", "medical": "Medical", "music": "Music & Audio",
    "news": "News", "photography": "Photography", "productivity": "Productivity",
    "reference": "Reference", "books": "Books", "social-networking": "Communication",
    "sports": "Sports", "travel": "Travel", "utilities": "Utilities", "video": "Video",
    "weather": "Weather",
  ]
  // Some built-in apps have no category, and browsers often declare
  // "productivity". Match exact identifiers, independent of display language.
  private static let specific: [String: String] = {
    let families = [
      "Browsers": [
        "com.apple.safari", "com.apple.safaritechnologypreview", "com.google.chrome",
        "org.mozilla.firefox", "company.thebrowser.browser", "com.brave.browser",
        "com.microsoft.edgemac", "com.operasoftware.opera", "com.vivaldi.vivaldi",
        "company.thebrowser.dia", "app.zen-browser.zen", "com.openai.atlas",
      ],
      "Communication": [
        "com.apple.mail", "com.apple.facetime", "com.apple.mobilesms", "com.apple.mobilephone",
        "net.whatsapp.whatsapp", "com.tinyspeck.slackmacgap", "com.hnc.discord",
        "ru.keepcoder.telegram", "us.zoom.xos", "com.microsoft.teams2",
      ],
      "Utilities": [
        "com.apple.calculator", "com.apple.clock", "com.apple.mobiletimer",
        "com.apple.finder", "com.apple.systempreferences", "com.apple.shortcuts",
        "com.apple.passwords", "com.apple.screencaptureui",
      ],
      "Games": ["com.apple.chess", "com.apple.games", "com.valvesoftware.steam"],
      "Music & Audio": [
        "com.apple.music", "com.spotify.client", "com.apple.podcasts", "com.apple.voicememos",
      ],
      "Photography": ["com.apple.photos", "com.apple.photobooth", "com.apple.imagecapture"],
      "Developer Tools": [
        "com.apple.terminal", "com.apple.dt.xcode", "com.googlecode.iterm2",
        "com.microsoft.vscode", "com.todesktop.230313mzl4w4u92", "com.openai.codex",
      ],
      "Productivity": [
        "com.apple.notes", "com.apple.ical", "com.apple.reminders", "com.apple.freeform",
        "com.apple.textedit", "com.apple.iwork.pages", "com.apple.iwork.numbers",
        "com.apple.iwork.keynote",
      ],
    ]
    return Dictionary(
      uniqueKeysWithValues: families.flatMap { name, ids in ids.map { ($0, name) } })
  }()

  private static func category(of app: InstalledApp) -> String? {
    if let name = specific[app.bundleID.lowercased()] { return name }
    let prefix = "public.app-category."
    guard let raw = app.category?.lowercased(), raw.hasPrefix(prefix) else { return nil }
    let key = String(raw.dropFirst(prefix.count))
    return key.hasSuffix("-games") ? "Games" : categories[key]
  }

  package static func suggestion(for apps: [InstalledApp]) -> String? {
    guard apps.count > 1 else { return nil }
    let labels = apps.compactMap(category)
    // Many apps outside the Mac App Store omit their category. In a pair
    // the single known category is still a useful editable suggestion.
    if apps.count == 2, labels.count == 1 { return labels[0] }
    let counts = Dictionary(grouping: labels, by: { $0 })
    // Require a strict majority for a specific title in larger groups.
    if let majority = counts.first(where: { $0.value.count > apps.count / 2 }) {
      return majority.key
    }
    guard labels.count == apps.count else { return nil }
    let kinds = Set(labels)
    let entertainment: Set<String> = ["Video", "Music & Audio", "Entertainment"]
    if kinds.isSubset(of: entertainment) { return "Entertainment" }
    if kinds.isSubset(of: entertainment.union(["Photography", "News", "Books"])) { return "Media" }
    return nil
  }
}

extension Layout {
  package mutating func refreshSuggestedNames(using catalog: [String: InstalledApp]) {
    for (id, group) in folders where group.automaticName == true && group.apps.count > 1 {
      let items = group.apps.compactMap { catalog[$0] }
      guard items.count == group.apps.count else { continue }
      let name = FolderNaming.suggestion(for: items) ?? "Folder"
      if group.name != name { folders[id]?.name = name }
    }
  }
}
