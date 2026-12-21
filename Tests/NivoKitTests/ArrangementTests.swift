import Foundation
import Testing

@testable import NivoKit

private func item(_ id: String, name: String? = nil, path: String? = nil, category: String? = nil)
  -> InstalledApp
{
  let label = name ?? id
  return InstalledApp(
    id: id, url: URL(fileURLWithPath: path ?? "/Applications/\(id).app"),
    name: label, bundleID: id, category: category.map { "public.app-category." + $0 })
}

private let mixed = [
  item("io.example.racer", category: "racing-games"),
  item("com.apple.AUTOMATOR"), item("com.apple.games"), item("com.apple.Chess"),
  item("com.apple.ScriptEditor2"), item("com.apple.TextEdit"), item("com.apple.shortcuts"),
  item("com.apple.Safari"), item("com.apple.AppStore"), item("com.apple.systempreferences"),
  item("com.apple.mail"), item("com.apple.Notes"), item("com.apple.iBooksX"),
  item("com.apple.IPAInstaller"), item("com.apple.AboutThisMacLauncher"),
  item("org.example.b", name: "B"), item("org.example.a", name: "A"),
]

private func fixture(_ entries: [InstalledApp] = mixed, capacity: Int = 9) -> Layout {
  var layout = Layout(capacity: capacity)
  layout.reconcileCatalog(InstalledApp.organizedCatalog(entries), capacity: capacity)
  return layout
}

@Test func homeMatchesDefaultGroupsAndSystemOrder() throws {
  let l = fixture()
  #expect(
    l.pages == [
      [
        "com.apple.AppStore", "com.apple.Safari", "com.apple.mail", "com.apple.Notes",
        "com.apple.iBooksX", "com.apple.systempreferences", DefaultPlacement.otherID,
        DefaultPlacement.gamesID, "org.example.a",
      ], ["org.example.b"],
    ])
  let other = try #require(l.folders[DefaultPlacement.otherID])
  let games = try #require(l.folders[DefaultPlacement.gamesID])
  #expect(other.name == "Other")
  #expect(
    other.apps == [
      "com.apple.shortcuts", "com.apple.TextEdit", "com.apple.AUTOMATOR", "com.apple.ScriptEditor2",
    ])
  #expect(games.name == "Games")
  #expect(games.apps == ["com.apple.Chess", "com.apple.games", "io.example.racer"])
  #expect(l.searchOnly == ["com.apple.AboutThisMacLauncher"])
  #expect(l.hidden == ["com.apple.IPAInstaller"])
  #expect(l.allApps.count + l.searchOnly.count + l.hidden.count == mixed.count)
  #expect(fixture(mixed.reversed()) == l)
}

@Test func canonicalIdentitiesDoNotCollapseUnrelatedApps() {
  let siri = item("com.apple.siri.launcher", name: "Siri")
  let ai = item("com.apple.campo", name: "Siri")
  let other = item("org.example.assistant", name: "Siri")
  let a = item("org.example.a", name: "Reader")
  let b = item("com.example.b", name: "Reader")
  let copy = item("ORG.EXAMPLE.A", name: "Reader", path: "/Users/test/Applications/Reader.app")
  let list = InstalledApp.organizedCatalog([ai, other, a, b, copy, siri, ai])
  #expect(list.count == 4)
  #expect(list.map(\.id).contains(siri.id))
  #expect(list.map(\.id).contains(other.id))
  #expect(Set(list.map(\.id)).isSuperset(of: [a.id, b.id]))
  #expect(InstalledApp.organizedCatalog([ai]).first == ai)
  #expect(InstalledApp.organizedCatalog([siri, ai]) == [siri])
}

@Test func oldCatalogMigrationPreservesFoldersHiddenAppsAndCanonicalIDs() throws {
  let old =
    #"{"capacity":48,"hidden":["com.apple.IPAInstaller"],"pages":[["com.apple.campo","custom","com.apple.siri.launcher","com.apple.AboutThisMacLauncher","com.apple.AUTOMATOR"]],"folders":{"custom":{"name":"Media","apps":["org.example.b","com.apple.TextEdit","org.example.a"]}}}"#
  var layout = try JSONDecoder().decode(Layout.self, from: Data(old.utf8))
  let catalog = InstalledApp.organizedCatalog(mixed + [item("com.apple.siri.launcher")])
  layout.organize(catalog, capacity: 35, preservingFolders: true)
  #expect(
    layout.folders["custom"]
      == Group("Media", ["org.example.b", "com.apple.TextEdit", "org.example.a"]))
  #expect(layout.hidden == ["com.apple.IPAInstaller"])
  #expect(layout.searchOnly == ["com.apple.AboutThisMacLauncher"])
  #expect(layout.folders[DefaultPlacement.otherID]?.apps.contains("com.apple.TextEdit") == false)
  #expect(layout.allApps.filter({ $0 == "com.apple.siri.launcher" }).count == 1)
  #expect(layout.allApps.count + layout.searchOnly.count + layout.hidden.count == catalog.count)
  let saved = try JSONDecoder().decode(Layout.self, from: JSONEncoder().encode(layout))
  layout.reconcileCatalog(catalog, capacity: 35)
  #expect(saved == layout)
  layout.organize(catalog, capacity: 35, preservingFolders: false)
  #expect(layout.folders["custom"] == nil)
  #expect(layout.hidden == saved.hidden)
  #expect(layout.folders[DefaultPlacement.otherID]?.apps.contains("com.apple.TextEdit") == true)
}

@Test func searchOnlyItemsCanBePinnedGroupedAndHidden() {
  let finder = "com.apple.finder"
  let entries = mixed + [item(finder)]
  var layout = fixture(entries)
  let system = "com.apple.AboutThisMacLauncher"
  layout.move(system, to: 0)
  #expect(layout.page(of: system) == 0)
  #expect(!layout.searchOnly.contains(system))
  #expect(layout.searchOnly.contains(finder))
  layout.hide(finder)
  #expect(layout.hidden.contains(finder))
  #expect(!layout.searchOnly.contains(finder))
  layout.restore(finder)
  layout.group(finder, with: DefaultPlacement.otherID)
  layout.reconcileCatalog(InstalledApp.organizedCatalog(entries), capacity: 9)
  #expect(layout.folders[DefaultPlacement.otherID]?.apps.last == finder)
  #expect(layout.searchOnly.isEmpty)
  #expect(layout.allApps.count + layout.hidden.count == entries.count)
}

@Test func installersAreHiddenWithoutHidingTheirAppsOrSetupUtilities() {
  let installers = [
    item("com.openai.codex.installer", name: "Install ChatGPT"),
    item("com.apple.IPAInstaller", name: "Paquets"),
    item("org.suite.helper-UNINSTALLER", name: "Utility"),
    item("org.example.helper", name: "Install Editor", category: "games"),
    item("org.example.cleanup", name: "Uninstall Editor"),
    item("org.example.remove", name: "Editor Uninstaller"),
    item("org.example.localized", name: "Editeur", path: "/Applications/Editor Installer.app"),
  ]
  let apps = [
    item("com.openai.codex", name: "ChatGPT"),
    item("com.apple.audio.AudioMIDISetup", name: "Audio MIDI Setup"),
    item("com.apple.FolderActionsSetup", name: "Folder Actions Setup"),
    item("org.example.installer.tools", name: "Installer Tools"),
    item("org.example.installations", name: "Installations"),
  ]
  let layout = fixture(apps + installers)
  #expect(layout.hidden == Set(installers.map(\.id)))
  #expect(layout.searchOnly.isEmpty)
  #expect(Set(layout.allApps) == Set(apps.map(\.id)))
}

@Test func numberedCopiesPreferTheOriginalOnlyForTheSameAppInTheSameFolder() {
  let id = "org.example.browser"
  let app = item(id, name: "Browser", path: "/Applications/Browser.app")
  let numbered = item(id, name: "Browser 2", path: "/Applications/Browser 2.app")
  let copy = item(id, name: "Browser copy", path: "/Applications/Browser copy.app")
  let user = item(id, name: "Browser", path: "/Users/test/Applications/Browser.app")
  let other = item("com.example.other", name: "Browser 3", path: "/Applications/Browser 3.app")
  let installer = item(id, name: "Install Browser", path: "/Applications/Install Browser.app")
  #expect(InstalledApp.organizedCatalog([numbered, copy, app, other]) == [app, other])
  #expect(InstalledApp.organizedCatalog([app, numbered, copy]) == [app])
  #expect(InstalledApp.organizedCatalog([numbered, user]) == [numbered])
  #expect(InstalledApp.organizedCatalog([installer, app]) == [app])
  #expect(InstalledApp.organizedCatalog([app, installer]) == [app])
}

@Test func migrationKeepsPagesCustomFoldersAndUndoHistory() throws {
  let client = item("com.openai.codex", name: "ChatGPT")
  let installer = item("com.openai.codex.installer", name: "Install ChatGPT")
  let uninstaller = item("org.example.uninstaller")
  let ios = item("com.apple.IPAInstaller")
  let entries = InstalledApp.organizedCatalog([
    client, installer, uninstaller, ios, item("a"), item("b"), item("hidden"),
  ])
  var layout = Layout()
  layout.pages = [["group", client.id], [installer.id, "b"]]
  layout.folders["group"] = Group("Media", ["a", uninstaller.id])
  layout.searchOnly = [ios.id]
  layout.hidden = ["hidden"]
  var history = History(layout)
  history.edit { $0.rename("group", to: "Productivity") }
  history.edit { $0.move("b", to: 0) }
  history.undo()
  let helpers = Set(entries.filter(\.isInstaller).map(\.id))
  history.reconcileCatalog(entries, capacity: 35, hiding: helpers)
  #expect(history.layout.pages == [["group", client.id], ["b"]])
  #expect(history.layout.folders["group"] == Group("Productivity", ["a"]))
  #expect(history.layout.hidden == helpers.union(["hidden"]))
  #expect(history.layout.searchOnly.isEmpty)
  history.undo()
  #expect(history.layout.folders["group"] == Group("Media", ["a"]))
  #expect(history.layout.hidden == helpers.union(["hidden"]))
  history.redo()
  history.redo()
  #expect(history.layout.pages == [["group", client.id, "b"]])
  #expect(history.layout.hidden == helpers.union(["hidden"]))

  history.edit { $0.restore(installer.id) }
  var saved = try JSONDecoder().decode(Layout.self, from: JSONEncoder().encode(history.layout))
  let incoming = item("new.installer")
  let updated = InstalledApp.organizedCatalog(entries + [incoming])
  saved.reconcileCatalog(updated, capacity: 35)
  #expect(saved.allApps.filter { $0 == installer.id }.count == 1)
  #expect(!saved.hidden.contains(installer.id))
  #expect(saved.hidden.contains(incoming.id))
  saved.organize(updated, capacity: 35, preservingFolders: false)
  #expect(saved.hidden == helpers.union(["hidden", incoming.id]))
}

@Test func refreshRespectsUserChangesAndHandlesNewAppsAcrossUndo() {
  let catalog = InstalledApp.organizedCatalog(mixed)
  var history = History(fixture())
  history.edit { l in
    l.rename(DefaultPlacement.gamesID, to: "Arcade")
    l.move("com.apple.TextEdit", to: 0)
    l.dissolve(DefaultPlacement.otherID)
  }
  let newCatalog = InstalledApp.organizedCatalog(catalog + [item("new", category: "games")])
  history.reconcileCatalog(newCatalog, capacity: 12)
  #expect(history.layout.folders[DefaultPlacement.otherID] == nil)
  #expect(history.layout.folders[DefaultPlacement.gamesID]?.name == "Arcade")
  #expect(history.layout.folders[DefaultPlacement.gamesID]?.apps.last == "new")
  #expect(history.layout.pages[0].contains("com.apple.TextEdit"))
  let changed = history.layout
  history.undo()
  #expect(
    history.layout.folders[DefaultPlacement.otherID]?.apps.contains("com.apple.TextEdit") == true)
  #expect(history.layout.folders[DefaultPlacement.gamesID]?.apps.last == "new")
  history.redo()
  #expect(history.layout == changed)
  history.reconcileCatalog(catalog, capacity: 12)
  #expect(!history.layout.allApps.contains("new"))
  #expect(history.layout.searchOnly == changed.searchOnly)
}

@Test func specificSearchDropsUnrelatedSubsequences() {
  let terms = [
    "Siri", "System Information", "AirPort Utility", "Archive Utility", "App Store",
    "Visual Studio Code", "Safari",
  ].map { Term($0, $0) }
  #expect(Term.find("siri", in: terms, usage: [:]) == ["Siri"])
  #expect(Term.find("air", in: terms, usage: [:]) == ["AirPort Utility"])
  #expect(Term.find("vsc", in: terms, usage: [:]).first == "Visual Studio Code")
  #expect(Term.find("safrai", in: terms, usage: [:]).first == "Safari")
  #expect(Term.find("sfr", in: terms, usage: [:]).first == "Safari")
}

@Test func twoSiriShortcutsInsideOneLegacyGroupCollapseInPlace() throws {
  let siri = item("com.apple.siri.launcher", name: "Siri")
  let notes = item("com.apple.Notes")
  var model = Layout()
  model.pages = [["group"]]
  model.folders["group"] = Group("Work", ["com.apple.campo", notes.id, siri.id])
  model.organize([siri, notes], capacity: 35, preservingFolders: true)
  #expect(model.folders["group"]?.apps == [siri.id, notes.id])
  #expect(model.allApps == [siri.id, notes.id])
}

@Test func aSingleLetterFavorsNamesAndWordBoundaries() {
  let names = [
    "Safari", "Siri", "Stocks", "App Store", "MainStage", "ColorSync Utility", "Books",
    "About This Mac", "Music", "Visual Studio Code",
  ]
  let terms = names.map { Term($0, $0) }
  let matches = Term.find("s", in: terms, usage: [:])
  #expect(matches.first == "Safari")
  #expect(
    Set(matches)
      == Set([
        "Safari", "Siri", "Stocks", "App Store", "MainStage",
        "ColorSync Utility", "Visual Studio Code",
      ]))
  #expect(Term.find("s", in: terms, usage: ["Siri": 45]).first == "Siri")
  #expect(Term.find("sic", in: terms, usage: [:]).first == "Music")
  #expect(Term.find("k", in: terms, usage: [:]).contains("Books"))
}
