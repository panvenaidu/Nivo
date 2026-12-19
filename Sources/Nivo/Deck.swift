import NivoKit
import SwiftUI

enum Density: String, Codable, CaseIterable {
  case compact = "Compact"
  case regular = "Standard"
  case large = "Large"
  var columns: Int {
    switch self {
    case .compact: 8
    case .regular: 7
    case .large: 6
    }
  }
  var rows: Int { columns - 2 }
  var capacity: Int { rows * columns }
}
enum Backdrop: String, Codable, CaseIterable {
  case desktop = "Desktop wallpaper"
  case aurora = "Aurora"
  case sunset = "Dusk"
  case graphite = "Graphite"
}
enum Style: String, Codable, CaseIterable {
  case normal = "Original"
  case clear = "Glass"
  case tinted = "Tinted"
}
enum Corner: String, Codable, CaseIterable {
  case none = "Off"
  case tl = "Top left"
  case tr = "Top right"
  case bl = "Bottom left"
  case br = "Bottom right"
}
enum Shortcut: String, Codable, CaseIterable {
  case option = "⌥ Space"
  case control = "⌃ Space"
  case both = "⌃ ⌥ Space"
  case shift = "⇧ ⌥ Space"
  case command = "⌘ ⇧ L"
  case none = "Off"
}
struct Preferences: Codable, Equatable {
  var density = Density.regular
  var backdrop = Backdrop.desktop
  var style = Style.normal
  var dim = 0.21
  var dock = true
  var labels = true
  var live = true
  var running = true
  var badges = false
  var pinch = false
  var motion = true
  var rememberPage = true
  var corner = Corner.none
  var shortcut = Shortcut.option
}
struct Library: Codable {
  var layout = NivoKit.Layout()
  var prefs = Preferences()
  var usage: [String: Int] = [:]
  var fresh: Set<String> = []
  var page = 0
}
@Observable
final class Deck {
  var history: History
  var prefs: Preferences {
    didSet {
      if prefs.density != oldValue.density, !apps.isEmpty {
        history.reconcile(ordered, capacity: prefs.density.capacity)
        page = 0
        clearModes()
      }
      save()
      changed?(oldValue)
    }
  }
  var catalog: [InstalledApp] = []
  var apps: [String: InstalledApp] = [:]
  var fresh: Set<String>
  var usage: [String: Int]
  var badges: [String: String] = [:]
  var running: Set<String> = []
  var page: Int
  var query = "" {
    didSet {
      guard oldValue != query else { return }
      resultsPage = 0
      if !query.isEmpty {
        folder = nil
        overview = false
      }
      results = Term.find(query, in: terms, usage: usage).filter { !layout.hidden.contains($0) }
      selection = results.isEmpty ? nil : 0
    }
  }
  var results: [String] = []
  var resultsPage = 0
  var folder: String?
  var folderPage = 0
  var renaming = false
  var overview = false
  var selection: Int?
  var notice = ""
  var shortcutError = false
  var pinchError = false
  var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
  var loading = true
  var shown = false
  var swipe: CGFloat = 0
  var wallpaper: NSImage?
  var safeTop: CGFloat = 32
  var safeBottom: CGFloat = 72
  var refreshToken = 0
  var visibility = false
  #if NIVO_SELFTEST
    var forceMotionOff = false
    @ObservationIgnored var launchOverride: ((URL) -> Void)?
  #endif
  @ObservationIgnored private var terms: [Term] = []
  @ObservationIgnored private var icons = [String: NSImage]()
  @ObservationIgnored private var tipTask: Task<Void, Never>?
  @ObservationIgnored private var saved: LibraryStore?
  @ObservationIgnored private var initial: Bool
  @ObservationIgnored var close: () -> Void = {}
  @ObservationIgnored var preferences: () -> Void = {}
  @ObservationIgnored var rescan: () -> Void = {}
  @ObservationIgnored var changed: ((Preferences) -> Void)?
  init(store: LibraryStore?) {
    var payload = Library()
    var isFirst = true
    saved = store
    do {
      if let store, let data = try store.read() {
        do {
          payload = try JSONDecoder().decode(Library.self, from: data)
          isFirst = false
        } catch {
          try store.preserveUnreadable(data)
        }
      }
    } catch {
      // Never replace data we could not read or safely preserve.
      saved = nil
      notice = "Nivo couldn’t open its library safely. Changes won’t be saved."
    }
    history = History(payload.layout)
    usage = payload.usage
    fresh = payload.fresh
    page = payload.prefs.rememberPage ? payload.page : 0
    initial = isFirst
    prefs = payload.prefs
  }
  var motion: Bool {
    #if NIVO_SELFTEST
      if forceMotionOff { return false }
    #endif
    return prefs.motion && !reduceMotion
  }
  var spring: Animation? { motion ? .spring(duration: 0.33, bounce: 0.10) : nil }
  var layout: NivoKit.Layout { history.layout }
  var ordered: [String] { catalog.map(\.id) }
  var searching: Bool { !query.isEmpty }
  var columns: Int { folder == nil ? prefs.density.columns : 3 }
  var current: Int { folder != nil ? folderPage : searching ? resultsPage : page }
  var count: Int {
    if let folder { return max(1, ((layout.folders[folder]?.apps.count ?? 0) + 8) / 9) }
    if searching {
      return max(1, (results.count + prefs.density.capacity - 1) / prefs.density.capacity)
    }
    return max(1, layout.pages.count)
  }
  func slots(_ index: Int, home: Bool = false) -> [String] {
    if !home {
      if let folder {
        return Array((layout.folders[folder]?.apps ?? []).dropFirst(index * 9).prefix(9))
      }
      if searching {
        return Array(
          results.dropFirst(index * prefs.density.capacity).prefix(prefs.density.capacity))
      }
    }
    return layout.pages.indices.contains(index) ? layout.pages[index] : []
  }
  var visible: [String] { slots(current) }
  func title(_ id: String) -> String { layout.folders[id]?.name ?? apps[id]?.name ?? "" }
  func icon(_ id: String) -> NSImage {
    let cacheKey = prefs.style.rawValue + "|" + id
    if let cached = icons[cacheKey] { return cached }
    guard let app = apps[id] else { return NSImage() }
    let original = NSWorkspace.shared.icon(forFile: app.url.resolvingSymlinksInPath().path)
    let image = prefs.style == .normal ? original : Frost.make(original, style: prefs.style)
    icons[cacheKey] = image
    return image
  }
  func apply(_ entries: [InstalledApp]) {
    loading = false
    guard !entries.isEmpty else {
      message("Couldn’t read your apps. Try refreshing.")
      return
    }
    guard entries != catalog else { return }
    let ids = entries.map(\.id)
    if !initial {
      let known = Set(layout.allApps).union(layout.hidden)
      fresh.formUnion(Set(ids).subtracting(known))
      fresh.formIntersection(ids)
    }
    initial = false
    catalog = entries
    apps = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
    terms = entries.map { Term($0.id, $0.name) }
    icons.removeAll()
    history.reconcile(ids, capacity: prefs.density.capacity)
    history.refreshSuggestedNames(using: apps)
    validate()
    save()
  }
  func refreshRunning() {
    running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    let before = fresh
    fresh.subtract(running)
    if fresh != before { save() }
  }
  func validate() {
    page = min(max(page, 0), max(0, layout.pages.count - 1))
    if let folder, layout.folders[folder] == nil {
      self.folder = nil
      renaming = false
    }
    if searching {
      results = Term.find(query, in: terms, usage: usage).filter { !layout.hidden.contains($0) }
    }
    resultsPage = min(resultsPage, count - 1)
    folderPage = min(folderPage, count - 1)
    if let selection, !visible.indices.contains(selection) { self.selection = nil }
  }
  func save() {
    guard let saved else { return }
    let value = Library(layout: layout, prefs: prefs, usage: usage, fresh: fresh, page: page)
    do {
      try saved.save(JSONEncoder().encode(value))
    } catch { message("Couldn’t save your layout on this Mac.") }
  }
  func message(_ text: String) {
    tipTask?.cancel()
    notice = text
    tipTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(2.4))
      if !Task.isCancelled { self?.notice = "" }
    }
  }
  func clearModes() {
    query = ""
    folder = nil
    folderPage = 0
    overview = false
    selection = nil
    renaming = false
    swipe = 0
  }
  func escape() {
    if renaming {
      renaming = false
    } else if folder != nil || searching || overview {
      clearModes()
      refreshToken += 1
    } else {
      close()
    }
  }
  func changePage(_ index: Int) {
    let i = min(count - 1, max(0, index))
    withAnimation(motion ? .smooth(duration: 0.24) : nil) {
      swipe = 0
      if folder != nil { folderPage = i } else if searching { resultsPage = i } else { page = i }
      selection = searching && !visible.isEmpty ? 0 : nil
    }
  }
  func navigate(_ delta: Int) {
    guard !visible.isEmpty else { return }
    guard let selected = selection else {
      selection = 0
      return
    }
    let proposed = selected + delta
    if proposed >= visible.count && current + 1 < count {
      changePage(current + 1)
      selection = min(visible.count - 1, proposed % columns)
    } else if proposed < 0 && current > 0 {
      changePage(current - 1)
      selection = max(0, visible.count + proposed)
    } else {
      selection = max(0, min(visible.count - 1, proposed))
    }
  }
  func edit(_ body: (inout NivoKit.Layout) -> Void, follow id: String? = nil) {
    let catalog = apps
    history.edit { layout in
      body(&layout)
      layout.refreshSuggestedNames(using: catalog)
    }
    if let id, let p = layout.page(of: id) { page = p }
    selection = nil
    validate()
    save()
  }
  func undo(_ redo: Bool = false) {
    guard redo ? history.canRedo : history.canUndo else {
      NSSound.beep()
      return
    }
    if redo { history.redo() } else { history.undo() }
    validate()
    save()
    message(redo ? "Redone" : "Undone")
  }
  func openFolder(_ id: String, rename: Bool = false) {
    clearModes()
    folder = id
    folderPage = 0
    renaming = rename
  }
  func activate(_ id: String) {
    if layout.folders[id] != nil {
      openFolder(id)
      return
    }
    guard let app = apps[id] else { return }
    #if NIVO_SELFTEST
      if let launchOverride {
        launchOverride(app.url)
        return
      }
    #endif
    close()
    let config = NSWorkspace.OpenConfiguration()
    config.activates = true
    NSWorkspace.shared.openApplication(at: app.url, configuration: config) { [weak self] _, error in
      Task { @MainActor in
        if let error {
          let alert = NSAlert(error: error)
          NSApp.activate(ignoringOtherApps: true)
          alert.runModal()
          self?.rescan()
        } else {
          self?.usage[id, default: 0] += 1
          self?.fresh.remove(id)
          self?.save()
        }
      }
    }
  }
  func reveal(_ id: String) {
    if let url = apps[id]?.url {
      close()
      NSWorkspace.shared.activateFileViewerSelecting([url])
    }
  }
  func showPages() {
    clearModes()
    overview = true
  }
  func reset() {
    let ids = ordered
    let size = prefs.density.capacity
    edit { l in
      let hidden = l.hidden
      l = NivoKit.Layout(capacity: size)
      l.hidden = hidden
      l.reconcile(ids, capacity: size)
    }
    page = 0
    clearModes()
    save()
  }
}
