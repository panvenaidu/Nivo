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
  // Keep the storage key used by older layouts.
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
  var dim = 0.0
  var dock = true
  var labels = true
  var live = true
  var running = false
  var badges = false
  var pinch = false
  var motion = true
  // Optional keys let the synthesized decoder read every existing library.
  private var zoomOnOpen: Bool?
  private var feedback: Bool?
  var flyIn: Bool {
    get { zoomOnOpen ?? true }
    set { zoomOnOpen = newValue }
  }
  var haptics: Bool {
    get { feedback ?? true }
    set { feedback = newValue }
  }
  var rememberPage = true
  var corner = Corner.none
  var shortcut = Shortcut.option
}
struct Library: Codable {
  static let installerFilterVersion = 2
  var layout = NivoKit.Layout()
  var prefs = Preferences()
  var usage: [String: Int] = [:]
  var fresh: Set<String> = []
  var page = 0
  var organizationVersion: Int?
}
@Observable
final class Deck {
  var history: History
  var prefs: Preferences {
    didSet {
      if prefs.density != oldValue.density, !apps.isEmpty {
        history.reconcileCatalog(catalog, capacity: prefs.density.capacity)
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
      if searching {
        folder = nil
        overview = false
      }
      results = findApps()
      selection = results.isEmpty ? nil : 0
    }
  }
  private func findApps() -> [String] {
    let hidden = layout.hidden
    return Term.find(
      query, in: hidden.isEmpty ? terms : terms.filter { !hidden.contains($0.id) },
      usage: usage)
  }
  var results: [String] = []
  var resultsPage = 0
  var folder: String? {
    didSet {
      if folder != oldValue { folderChanged?(folder) }
    }
  }
  var folderPage = 0
  var draftName = ""
  var renaming = false {
    didSet {
      if renaming, !oldValue, let folder { draftName = title(folder) }
    }
  }
  var overview = false
  var selection: Int?
  var notice = ""
  var shortcutError = false
  var pinchError = false
  var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
  var loading = true
  var shown = false
  var swipe: CGFloat = 0
  var safeTop: CGFloat = 32
  var safeBottom: CGFloat = 72
  var refreshToken = 0
  #if NIVO_SELFTEST
    var forceMotionOff = false
    @ObservationIgnored var launchOverride: ((URL) -> Void)?
  #endif
  @ObservationIgnored private var terms: [Term] = []
  @ObservationIgnored private var icons = [String: NSImage]()
  @ObservationIgnored private var tipTask: Task<Void, Never>?
  @ObservationIgnored private var saved: LibraryStore?
  @ObservationIgnored private var initial: Bool
  @ObservationIgnored private var organizationVersion: Int?
  @ObservationIgnored var folderChanged: ((String?) -> Void)?
  @ObservationIgnored var closeFolder: (() -> Bool)?
  @ObservationIgnored var close: () -> Void = {}
  @ObservationIgnored var closeForLaunch: () -> Void = {}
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
    organizationVersion = payload.organizationVersion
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
  var searching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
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
  /// SwiftUI resolves NSImage at its intrinsic size before resizing a
  /// composited page. A default 32-point workspace icon looks soft at 120
  /// points. Size a private copy so AppKit selects the correct Retina artwork.
  func icon(_ id: String, points: CGFloat = 32) -> NSImage {
    let side = points <= 32 ? 32 : points <= 128 ? 128 : 160
    let key = "\(prefs.style.rawValue)|\(side)|\(id)"
    if let cached = icons[key] { return cached }
    guard let app = apps[id] else { return NSImage() }
    let shared = NSWorkspace.shared.icon(forFile: app.url.resolvingSymlinksInPath().path)
    guard let original = shared.copy() as? NSImage else { return shared }
    original.size = NSSize(width: side, height: side)
    let image = prefs.style == .normal ? original : Frost.make(original, style: prefs.style)
    icons[key] = image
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
    let upgrade = !initial && organizationVersion == nil
    if !initial && !upgrade {
      let known = Set(layout.allApps).union(layout.hidden).union(layout.searchOnly)
      fresh.formUnion(Set(ids).subtracting(known))
    }
    let installers = Set(entries.lazy.filter(\.isInstaller).map(\.id))
    fresh.formIntersection(ids)
    fresh.subtract(installers)
    initial = false
    catalog = entries
    apps = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
    terms = entries.map { Term($0.id, $0.name) }
    icons.removeAll()
    let capacity = prefs.density.capacity
    // Migrate existing placements once. After that, Show in Settings wins
    // across refreshes and restarts, while new installers start hidden.
    let migrate = (organizationVersion ?? 0) < Library.installerFilterVersion
    history.reconcileCatalog(entries, capacity: capacity, hiding: migrate ? installers : [])
    if upgrade {
      history.edit { $0.organize(entries, capacity: capacity, preservingFolders: true) }
      page = 0
    }
    if migrate { organizationVersion = Library.installerFilterVersion }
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
      results = findApps()
    }
    resultsPage = min(resultsPage, count - 1)
    folderPage = min(folderPage, count - 1)
    if let selection, !visible.indices.contains(selection) { self.selection = nil }
  }
  func save() {
    guard let saved else { return }
    let value = Library(
      layout: layout, prefs: prefs, usage: usage, fresh: fresh, page: page,
      organizationVersion: organizationVersion)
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
  func feedback(_ pattern: NSHapticFeedbackManager.FeedbackPattern = .alignment) {
    guard prefs.haptics else { return }
    #if NIVO_SELFTEST
      feedbackCount += 1
    #else
      NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    #endif
  }
  #if NIVO_SELFTEST
    @ObservationIgnored var feedbackCount = 0
  #endif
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
    } else if folder != nil, closeFolder?() == true {
      return
    } else if folder != nil || searching || overview {
      clearModes()
      refreshToken += 1
    } else {
      close()
    }
  }
  func changePage(_ index: Int, animated: Bool = true) {
    let i = min(count - 1, max(0, index))
    withAnimation(animated && motion ? .smooth(duration: 0.24) : nil) {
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
    folderPage = 0
    folder = id
    renaming = rename
    feedback(.levelChange)
  }
  func finishRename() {
    guard renaming, let folder else { return }
    edit { $0.rename(folder, to: draftName) }
    renaming = false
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
    closeForLaunch()
    let config = NSWorkspace.OpenConfiguration()
    #if NIVO_SELFTEST
      config.activates = false
    #else
      config.activates = true
    #endif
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
      closeForLaunch()
      NSWorkspace.shared.activateFileViewerSelecting([url])
    }
  }
  func showPages() {
    clearModes()
    overview = true
  }
  func reset() {
    let entries = catalog
    let size = prefs.density.capacity
    edit { $0.organize(entries, capacity: size, preservingFolders: false) }
    page = 0
    clearModes()
    save()
  }
}
