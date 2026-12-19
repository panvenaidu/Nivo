import Foundation
import Testing

@testable import NivoKit

private func app(_ id: String, _ category: String? = nil) -> InstalledApp {
  InstalledApp(
    id: id, url: URL(fileURLWithPath: "/test/\(id).app"), name: id, bundleID: id,
    category: category.map { "public.app-category." + $0 })
}

private let chess = app("com.apple.Chess", "board-games")
private let games = app("com.apple.games", "games")
private let notes = app("com.apple.Notes", "productivity")
private let mail = app("com.apple.mail", "productivity")

@Test func folderSuggestions() {
  let browsers = [app("com.apple.Safari", "productivity"), app("com.google.Chrome")]
  let cases: [([InstalledApp], String?)] = [
    ([chess, games], "Games"),
    ([app("indie", "puzzle-games"), app("racer", "racing-games")], "Games"),
    (
      [app("com.apple.Terminal", "utilities"), app("com.apple.dt.Xcode", "developer-tools")],
      "Developer Tools"
    ),
    ([notes, app("reminders", "productivity")], "Productivity"),
    ([mail, app("com.apple.MobileSMS", "social-networking")], "Communication"),
    (browsers, "Browsers"),
    ([app("com.apple.Music", "music"), app("com.apple.podcasts")], "Music & Audio"),
    ([app("com.apple.TV", "video"), app("com.apple.Music", "music")], "Entertainment"),
    ([app("player", "video"), app("reader", "news"), app("camera", "photography")], "Media"),
    ([app("editor", "productivity"), app("unclassified")], "Productivity"),
    ([app("editor", "productivity"), app("unclassified"), app("unclassified2")], nil),
    ([app("player", "video"), app("camera", "photography")], "Media"),
    ([app("reader", "news"), app("calculator", "utilities")], nil),
    ([app("com.apple.calculator"), app("com.apple.clock")], "Utilities"),
    ([chess, games, notes], "Games"),
    ([chess, games, notes, app("reminders", "productivity")], nil),
    ([chess, notes], nil),
    ([app("unknown"), app("unknown2")], nil),
    ([app("com.apple.SafariBeta"), app("not.a.browser")], nil),
    ([app("com.example.not-games", "invalid"), app("nil")], nil),
    ([app("one", "games")], nil),
  ]
  for (apps, expected) in cases {
    #expect(FolderNaming.suggestion(for: apps) == expected)
    #expect(FolderNaming.suggestion(for: apps.reversed()) == expected)
  }
}

@Test func automaticNamesFollowMembershipAndPreserveRenames() throws {
  let apps = [chess, games, notes, mail]
  let catalog = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
  var h = History()
  h.reconcile(apps.map(\.id), capacity: 35)
  func mutate(_ action: (inout Layout) -> Void) {
    h.edit { layout in
      action(&layout)
      layout.refreshSuggestedNames(using: catalog)
    }
  }
  mutate { $0.group(notes.id, with: chess.id) }
  let id = try #require(h.layout.folders.keys.first)
  #expect(h.layout.folders[id]?.name == "Folder")
  mutate { $0.group(games.id, with: id) }
  #expect(h.layout.folders[id]?.name == "Games")
  h.undo()
  #expect(h.layout.folders[id]?.name == "Folder")
  h.redo()
  #expect(h.layout.folders[id]?.name == "Games")
  mutate { $0.rename(id, to: "My Picks") }
  mutate { $0.group(mail.id, with: id) }
  mutate { $0.move(mail.id, to: 0) }
  #expect(h.layout.folders[id]?.name == "My Picks")
  var decoded = try JSONDecoder().decode(Layout.self, from: JSONEncoder().encode(h.layout))
  decoded.refreshSuggestedNames(using: catalog)
  #expect(decoded.folders[id]?.name == "My Picks")
}

@Test func savedFoldersWithoutNamingMetadataRemainUntouched() throws {
  let json = #"{"name":"Sunday","apps":["com.apple.Chess","com.apple.games"]}"#
  var layout = Layout()
  layout.pages = [["saved"]]
  layout.folders["saved"] = try JSONDecoder().decode(Group.self, from: Data(json.utf8))
  layout.refreshSuggestedNames(using: [chess.id: chess, games.id: games])
  #expect(layout.folders["saved"]?.name == "Sunday")
}

@Test func catalogRefreshNamesOnlyAutomaticFoldersAcrossUndoAndRedo() throws {
  let list = [
    app("movie", "video"), app("paper", "news"), app("camera", "photography"),
    app("unclassified"), app("office", "productivity"), chess, games,
  ]
  let catalog = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
  var layout = Layout()
  layout.reconcile(list.map(\.id), capacity: 35)
  let mediaID = layout.group("movie", with: "paper")
  let media = try #require(mediaID)
  layout.group("camera", with: media)
  let officeID = layout.group("unclassified", with: "office")
  let manualID = layout.group(chess.id, with: games.id, name: "Folder")
  let office = try #require(officeID)
  let manual = try #require(manualID)
  let persisted = try JSONDecoder().decode(Layout.self, from: JSONEncoder().encode(layout))
  var history = History(persisted)
  history.edit { $0.rename(media, to: "Watch") }
  history.edit { $0.rename(office, to: "Write") }
  history.undo()
  history.refreshSuggestedNames(using: catalog)
  #expect(history.layout.folders[media]?.name == "Watch")
  #expect(history.layout.folders[office]?.name == "Productivity")
  history.redo()
  #expect(history.layout.folders[office]?.name == "Write")
  history.undo()
  history.undo()
  #expect(!history.canUndo)
  #expect(history.layout.folders[media]?.name == "Media")
  #expect(history.layout.folders[manual]?.name == "Folder")
  #expect(history.layout.pages == persisted.pages)
  #expect(history.layout.allApps == persisted.allApps)
}
