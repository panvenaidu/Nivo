// Compiled only for the isolated UI test bundle.
#if NIVO_SELFTEST
import AppKit
import NivoKit
import SwiftUI

extension Runner {
  func selfTest() async {
    setvbuf(stdout, nil, _IOLBF, 0)
    let destination = ProcessInfo.processInfo.environment["APP_SNAPSHOT"].map {
      URL(fileURLWithPath: $0, isDirectory: true)
    }
    let fixture = ProcessInfo.processInfo.environment["APP_INTERACTIVE"] == "1"
    let quick = ProcessInfo.processInfo.environment["APP_QUICK"] == "1"
    var failures = 0
    func check(_ value: Bool, _ text: String) {
      print((value ? "PASS " : "FAIL ") + text)
      if !value { failures += 1 }
    }
    func wait(_ ms: Int = 120) async { try? await Task.sleep(for: .milliseconds(ms)) }
    func shot(_ window: NSWindow, _ title: String) async {
      guard let destination, let view = window.contentView else { return }
      try? FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
      await wait(175)
      window.displayIfNeeded()
      view.layoutSubtreeIfNeeded()
      let url = destination.appendingPathComponent(title + ".png")
      guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
        check(false, "Snapshot " + title)
        return
      }
      view.cacheDisplay(in: view.bounds, to: rep)
      do {
        guard let data = rep.representation(using: .png, properties: [:]) else {
          check(false, "Encode " + title)
          return
        }
        try data.write(to: url)
        print("SNAPSHOT", title, rep.pixelsWide, rep.pixelsHigh)
      } catch { check(false, error.localizedDescription) }
    }
    func key(_ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags = []) {
      guard
        let e = NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: flags,
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: launcher.windowNumber,
          context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false,
          keyCode: code)
      else { return }
      launcher.sendEvent(e)
    }
    var list = await Task.detached { InstalledApp.discover() }.value
    check(
      list.count > 10 && Set(list.map(\.id)).count == list.count,
      "Catalog · \(list.count) unique applications")
    guard list.count > 10 else { exit(1) }
    if ProcessInfo.processInfo.environment["NIVO_SWIPE_BENCHMARK"] == "1" {
      await benchmark(list)
      return
    }
    if let mode = ProcessInfo.processInfo.environment["NIVO_MOTION_PREVIEW"] {
      await motionPreview(list, mode: mode)
      return
    }
    let preview = ProcessInfo.processInfo.environment["NIVO_CATALOG_PREVIEW"]
    if preview == "1" || preview == "system" {
      if preview == "system" {
        // Documentation captures only Apple apps on a built-in background.
        list = list.filter { $0.bundleID.hasPrefix("com.apple.") }
        deck.prefs.backdrop = .aurora
        launcher.ignoresMouseEvents = true
      }
      deck.launchOverride = { [weak self] url in
        self?.deck.message("Open " + url.deletingPathExtension().lastPathComponent)
      }
      deck.apply(list)
      if ProcessInfo.processInfo.environment["NIVO_PINCH_PREVIEW"] == "1" {
        deck.prefs.pinch = true
        launcher.ignoresMouseEvents = true
        print("READY", launcher.windowNumber)
        await wait(1650)
        for _ in 1...2 {
          handlePinch(.inward)
          await wait(550)
          handlePinch(.outward)
          await wait(410)
        }
        await wait(250)
        NSApp.terminate(nil)
        return
      }
      show()
      print("PREVIEW", deck.layout.pages.map(\.count), launcher.windowNumber)
      try? await Task.sleep(for: .seconds(90))
      NSApp.terminate(nil)
      return
    }

    // Verify the first-run groups before preparing a flat drag fixture.
    let gameIDs = ["com.apple.chess", "com.apple.games"]
    let games = gameIDs.compactMap { id in list.first { $0.id.lowercased() == id } }
    deck.forceMotionOff = !fixture
    deck.prefs.backdrop = .aurora
    deck.apply(list)
    let grouped = deck.layout
    let classified = grouped.allApps + grouped.searchOnly + grouped.hidden
    check(classified.count == list.count && Set(classified) == Set(list.map(\.id)), "Each installed app has exactly one placement")
    deck.query = " "
    check(!deck.searching && !deck.visible.isEmpty, "A stray space keeps the grid visible")
    deck.clearModes()
    if games.count == 2 {
      check(grouped.folders[DefaultPlacement.gamesID]?.apps.prefix(2).map({$0.lowercased()}) == gameIDs, "First run groups Chess and Games")
    }
    if list.contains(where: {$0.id == "com.apple.TextEdit"}) {
      check(grouped.folders[DefaultPlacement.otherID]?.apps.contains("com.apple.TextEdit") == true, "TextEdit starts inside Other")
    }
    let installers = Set(list.filter(\.isInstaller).map(\.id))
    check(grouped.hidden.isSuperset(of: installers), "First run hides installer helpers")
    deck.query = "install"
    check(installers.isDisjoint(with: deck.results), "Installer helpers stay out of search")
    deck.clearModes()
    if !fixture {
      if games.count == 2 {
        list = games + list.filter { !gameIDs.contains($0.id.lowercased()) }
      }
      var flat = NivoKit.Layout(capacity: 35)
      flat.reconcile(list.map(\.id), capacity: 35)
      deck.history = History(flat)
    }
    let original = deck.layout
    check(
      list.allSatisfy { FileManager.default.fileExists(atPath: $0.url.path) },
      "All catalog URLs exist")
    check(
      list.filter { $0.name == "Calendar" || $0.name == "Clock" }.map { $0.id.lowercased() }
        .allSatisfy {
          ["com.apple.ical", "com.apple.clock", "com.apple.mobiletimer"].contains($0)
        }, "Live icon IDs")
    var opened: URL?
    deck.launchOverride = { url in opened = url }
    let displays = [
      CGSize(width: 1280, height: 800), CGSize(width: 1440, height: 900),
      CGSize(width: 1512, height: 982), CGSize(width: 1024, height: 640),  // grid: ok real Mac display sizes
      CGSize(width: 1920, height: 1080),
    ]
    var valid = true
    for density in Density.allCases {
      deck.prefs.density = density
      for size in displays {
        for folder in [true, false] {
          let g = Grid(size, deck: deck, folder: folder)
          valid = valid && g.headerY > 16 && g.dotsY < size.height - 16 && g.edge > 24
          let last = g.center(g.columns * g.rows - 1)
          valid = valid && last.y + g.edge / 2 + 14 <= g.dotsY - 16
          if folder {
            valid = valid && g.enclosure.minY > g.headerY + 12
              && g.enclosure.maxY < size.height - g.bottom
          }
          for i in 0..<(g.columns * g.rows) {
            let center = g.center(i)
            valid =
              valid && g.slot(center) == i && center.y - g.edge / 2 - 14 > 0
              && g.step.height >= g.edge + 28
          }
        }
      }
    }
    check(valid, "Grid dimensions, clipping and hit tests across 30 configurations")
    deck.prefs.density = .regular
    deck.history = History(original)
    if fixture {
      deck.launchOverride = { [weak self] url in
        self?.deck.message("Open " + url.deletingPathExtension().lastPathComponent)
      }
      hotKey.action = { [weak self] in self?.toggle() }
      let registered = hotKey.register(.option)
      check(registered, "Option–Space registered")
      if !registered { deck.shortcutError = true }
      installMenu()
      show()
      try? await Task.sleep(for: .seconds(180))
      NSApp.terminate(nil)
      return
    }
    let size = CGSize(width: 1440, height: 900)
    launcher.setFrame(CGRect(origin: CGPoint(x: 0, y: 0), size: size), display: false)
    deck.safeTop = 28
    deck.safeBottom = 72
    deck.shown = true
    hostLauncher()
    launcher.alphaValue = 0
    launcher.makeKeyAndOrderFront(nil)
    await wait(300)
    check(launcher.frame.size == size, "Launcher takes requested dimensions")
    deck.history = History(grouped)
    await shot(launcher, "home")
    if let app = list.first(where: { $0.bundleID.lowercased() == "com.apple.safari" }) ?? list.first {
      let small = deck.icon(app.id, points: 24)
      let tile = deck.icon(app.id, points: 120)
      let large = deck.icon(app.id, points: 148)
      check(small.size.width == 32 && tile.size.width >= 120 && large.size.width >= 148
            && small !== tile && tile !== large && tile === deck.icon(app.id, points: 120),
            "Folder thumbnails and full-size icons have independent caches")
      let pixels = tile.cgImage(forProposedRect: nil, context: nil, hints: nil)?.width ?? 0
      let scale = min(2, launcher.backingScaleFactor)
      check(CGFloat(pixels) >= 120 * scale, "Launcher requests native icon resolution for the display")
      for style in [Style.clear, .tinted] {
        let alt = Frost.make(tile, style: style)
        let px = alt.cgImage(forProposedRect: nil, context: nil, hints: nil)?.width ?? 0
        check(px >= 240 && alt.size == tile.size, "\(style.rawValue) keeps full Retina artwork")
      }
    }
    let groupedGrid = Grid(size, deck: deck, folder: false)
    if let slot = deck.visible.firstIndex(of: DefaultPlacement.otherID) {
      deck.activate(deck.visible[slot])
      await wait()
      check(deck.folder == DefaultPlacement.otherID && deck.visible.count <= 9, "Default folder opens on its first page")
      await shot(launcher, "other")
      deck.escape()
      await wait()
      check(deck.folder == nil && groupedGrid.slot(groupedGrid.center(slot)) == slot, "Default folder returns to its original slot")
    }
    deck.history = History(original)
    await wait()
    let g = Grid(size, deck: deck, folder: false)
    let first = list[0].id
    let second = list[1].id
    // Route events through this window only. The launch sink above prevents
    // dispatching a real app while checking the SwiftUI gesture handlers.
    func mouse(_ kind: NSEvent.EventType, _ point: CGPoint) {
      let location = CGPoint(x: point.x, y: size.height - point.y)
      if let e = NSEvent.mouseEvent(
        with: kind, location: location, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: launcher.windowNumber,
        context: nil, eventNumber: 1, clickCount: 1, pressure: kind == .leftMouseUp ? 0 : 1)
      {
        launcher.sendEvent(e)
      }
    }
    func click(_ pos: CGPoint) async {
      mouse(.leftMouseDown, pos)
      await wait(35)
      mouse(.leftMouseUp, pos)
      await wait(80)
    }
    func drag(_ a: CGPoint, _ b: CGPoint) async {
      mouse(.leftMouseDown, a)
      await wait(50)
      for i in 1...8 {
        let t = CGFloat(i) / 8
        mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        await wait(28)
      }
      mouse(.leftMouseUp, b)
      await wait(100)
    }
    // SwiftUI's TapGesture and DragGesture require an active test application.
    let previous = NSWorkspace.shared.frontmostApplication
    NSApp.activate(ignoringOtherApps: true)
    launcher.makeKeyAndOrderFront(nil)
    await wait(220)
    check(NSApp.isActive && launcher.isKeyWindow, "Launcher owns the pointer test window")
    opened = nil
    await click(g.center(2))
    check(opened == list[2].url, "Pointer click activates the correct icon")
    opened = nil
    await drag(g.center(0), g.center(1))
    check(
      deck.folder != nil && deck.renaming && opened == nil,
      "Pointer drag onto another icon opens a folder")
    if let created = deck.folder {
      if games.count == 2 {
        check(deck.title(created) == "Games", "Chess and Games receive an automatic Games title")
      }
      // SwiftUI mounts the name field after the drop. Wait for its field editor
      // before sending keys, even when the first layout pass takes extra time.
      func editingFolder() -> Bool {
        guard let editor = launcher.firstResponder as? NSTextView else { return false }
        return editor.string == deck.title(created)
      }
      for _ in 0..<60 {
        if editingFolder() { break }
        await wait(25)
      }
      check(editingFolder(), "New folder receives keyboard focus")
      if games.count == 2 { await shot(launcher, "auto-name") }
      key(0, "a", .command)
      for c in "Favorites" {
        key(0, String(c))
        await wait(12)
      }
      key(36, "\r")
      for _ in 0..<40 {
        if !deck.renaming { break }
        await wait(25)
      }
      await wait()
      check(
        deck.title(created) == "Favorites" && !deck.renaming,
        "Typing and Return rename the new folder")
      if games.count == 2 {
        let snapshot = deck.history
        deck.edit { $0.group(list[2].id, with: created) }
        check(deck.title(created) == "Favorites", "Adding an app preserves a manual folder title")
        deck.history = snapshot
      }
      let fg = Grid(size, deck: deck, folder: true)
      opened = nil
      await click(fg.center(0))
      check(opened == list[1].url, "Folder click routes to the correct child")
      await drag(fg.center(0), CGPoint(x: fg.rect.maxX + 64, y: fg.rect.midY))
      check(
        deck.folder == nil && deck.visible.contains(second),
        "Pointer drag out of folder returns an app to the grid")
      if deck.folder == nil {
        deck.openFolder(created)
        await wait()
      }
      key(53, "\u{1b}")
      await wait()
      check(deck.folder == nil && deck.shown, "Escape steps out of folder")
    }
    deck.history = History(original)
    deck.clearModes()
    await wait()
    if deck.count > 1 {
      await click(g.dot(1, count: deck.count))
      check(deck.page == 1, "Pointer changes page via dots")
      if let target = deck.visible.first, let app = deck.apps[target] {
        opened = nil
        await click(g.center(0))
        check(opened == app.url, "A click on the next page opens its own first app")
        opened = nil
      }
      deck.changePage(0)
      await wait()
    }
    let edge = CGPoint(x: g.center(1).x + g.edge * 0.56, y: g.center(1).y)
    await drag(g.center(0), edge)
    check(
      deck.visible[1] == first && deck.layout.folders.isEmpty,
      "Pointer drop between tiles reorders them")
    deck.history = History(original)
    await wait()
    if deck.count > 1 {
      await drag(g.center(0), g.dot(1, count: deck.count))
      check(
        deck.page == 1 && deck.visible.contains(first),
        "Pointer drop on a dot moves apps across pages")
      deck.history = History(original)
      deck.page = 0
      await wait()
    }
    var didClose = false
    let closeAction = deck.close
    deck.close = { didClose = true }
    await click(CGPoint(x: 32, y: size.height / 2))
    check(didClose, "Empty space dismisses the launcher")
    if NSApp.isActive { _ = previous?.activate() }
    deck.close = closeAction
    deck.refreshToken += 1
    await wait()
    key(125, "\u{f701}")
    key(124, "\u{f703}")
    key(36, "\r")
    check(opened == list[1].url, "Arrow keys and Return route to the selected application")
    deck.selection = nil
    for char in "safrai" { key(0, String(char)) }
    await wait()
    check(
      deck.query == "safrai" && deck.results.first?.lowercased() == "com.apple.safari",
      "Keystrokes and typo search")
    await shot(launcher, "search")
    key(53, "\u{1b}")
    check(!deck.searching, "Escape clears search")
    launcher.scroll(x: -100, y: 0, phase: .began, momentum: [], precise: true, time: 10)
    launcher.scroll(x: -125, y: 0, phase: .changed, momentum: [], precise: true, time: 10.02)
    check(deck.page == 0, "Swipe stays interactive until lift")
    launcher.scroll(x: 0, y: 0, phase: .ended, momentum: [], precise: true, time: 10.05)
    launcher.scroll(x: -140, y: 0, phase: [], momentum: .changed, precise: true, time: 10.1)
    check(deck.page == min(1, deck.count - 1), "Single page per swipe, momentum ignored")
    deck.changePage(0)
    if deck.count >= 2 {
      deck.forceMotionOff = false
      var correct = true
      for turn in 0..<12 {
        let t = 11.0 + Double(turn) * 0.09
        let d: CGFloat = turn % 2 == 0 ? -1 : 1
        launcher.scroll(x: 30*d, y: 1, phase: .began, momentum: [], precise: true, time: t)
        launcher.scroll(x: 87*d, y: 0, phase: .changed, momentum: [], precise: true, time: t+0.04)
        launcher.scroll(x: 0, y: 0, phase: .ended, momentum: [], precise: true, time: t+0.06)
        launcher.scroll(x: 115*d, y: 0, phase: [], momentum: .began, precise: true, time: t+0.07)
        correct = correct && deck.page == (turn + 1) % 2 && deck.swipe == 0
      }
      check(correct, "Rapid back-and-forth swipes land on every expected page")
      launcher.scroll(x: -145, y: 0, phase: .began, momentum: [], precise: true, time: 14)
      launcher.scroll(x: 0, y: 0, phase: .cancelled, momentum: [], precise: true, time: 14.04)
      check(deck.page == 0 && deck.swipe == 0, "Cancelled swipe restores the current page")
      launcher.scroll(x: -95, y: 0, phase: .began, momentum: [], precise: true, time: 15)
      await wait(380)
      check(deck.page == 1 && deck.swipe == 0, "A missing end event cannot leave the grid offset")
      deck.forceMotionOff = true
      deck.changePage(0)
      launcher.scroll(x: -100, y: 0, phase: .began, momentum: [], precise: true, time: 16)
      check(deck.swipe == 0, "Reduce Motion avoids interactive page movement")
      launcher.scroll(x: 0, y: 0, phase: .ended, momentum: [], precise: true, time: 16.07)
      check(deck.current == 1, "Pages remain reachable with Reduce Motion")
      deck.changePage(0)
    }
    deck.drop(Carry(id: first, start: g.center(0), point: g.center(1)), grid: g)
    check(deck.folder != nil && deck.renaming, "Center drop creates an editable folder")
    guard let group = deck.folder else { exit(1) }
    await wait()
    deck.renaming = false
    await wait()
    deck.edit { l in
      l.rename(group, to: "Everyday")
      for id in list[2...10].map(\.id) { l.group(id, with: group) }
    }
    check(deck.count == 2 && deck.visible.count == 9, "Folder displays nine icons with overflow")
    await shot(launcher, "folder")
    deck.changePage(1)
    check(deck.visible.count == 2, "Second folder page")
    deck.removeFromFolder(first, folder: group)
    check(deck.folder == nil && deck.visible.contains(first), "Drop out of folder")
    key(6, "z", .command)
    check(deck.layout.folders[group]?.apps.contains(first) == true, "Keyboard undo")
    key(6, "z", [.command, .shift])
    check(deck.layout.folders[group]?.apps.contains(first) == false, "Keyboard redo")
    deck.notice = ""
    key(35, "p", .command)
    check(deck.overview, "Page overview")
    await shot(launcher, "pages")
    deck.clearModes()
    deck.history = History(original)
    deck.drop(
      Carry(
        id: second, start: g.center(1),
        point: CGPoint(x: g.center(0).x - g.edge * 0.55, y: g.center(0).y)), grid: g)
    check(
      deck.visible[0] == second && deck.layout.folders.isEmpty,
      "Edge drop reorders without grouping")
    let testDir = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: testDir) }
    let db = LibraryStore(directory: testDir)
    let one = Deck(store: db)
    one.apply(list)
    one.edit { $0.hide(first) }
    let two = Deck(store: db)
    two.apply(list)
    check(
      two.layout.hidden.contains(first) && !two.layout.allApps.contains(first),
      "Layout survives a fresh library load")
    do {
      func entry(_ id: String, _ label: String) -> InstalledApp {
        InstalledApp(
          id: id, url: URL(fileURLWithPath: "/Applications/\(label).app"),
          name: label, bundleID: id)
      }
      let client = entry("com.openai.codex", "ChatGPT")
      let setup = entry("com.openai.codex.installer", "Install ChatGPT")
      let helper = entry("com.apple.IPAInstaller", "iOS App Installer")
      let apps = [client, setup, helper]
      var old = Library()
      old.organizationVersion = 1
      old.layout.pages = [[client.id, setup.id]]
      old.layout.searchOnly = [helper.id]
      old.fresh = [setup.id]
      try db.save(JSONEncoder().encode(old))
      let upgraded = Deck(store: db)
      upgraded.apply(apps)
      upgraded.query = "chatgpt"
      check(
        upgraded.layout.pages == [[client.id]] && upgraded.results == [client.id]
          && upgraded.layout.hidden == [setup.id, helper.id] && upgraded.fresh.isEmpty,
        "Existing libraries keep just ChatGPT on the grid and in search")
      upgraded.edit { $0.restore(setup.id) }
      let reloaded = Deck(store: db)
      reloaded.apply(apps)
      reloaded.query = "install"
      check(
        reloaded.results == [setup.id] && reloaded.layout.hidden == [helper.id],
        "Show in Settings survives a restart")
      let incoming = entry("org.example.remover", "Editor Uninstaller")
      reloaded.apply(apps + [incoming])
      check(
        reloaded.layout.hidden == [helper.id, incoming.id] && reloaded.results == [setup.id]
          && !reloaded.fresh.contains(incoming.id),
        "Refresh hides new installers without changing an explicit Show")
    } catch {
      check(false, "Installer migration fixture failed to save")
    }
    try? FileManager.default.removeItem(at: testDir)
    if !quick && destination != nil {
      deck.history = History(original)
      deck.prefs.style = .clear
      deck.prefs.density = .large
      deck.prefs.backdrop = .sunset
      await shot(launcher, "glass")
      deck.prefs.style = .tinted
      deck.prefs.density = .compact
      deck.prefs.backdrop = .graphite
      await shot(launcher, "tint")
      deck.query = "zzzzzzz"
      await shot(launcher, "empty")
      deck.clearModes()
      deck.prefs = Preferences()
      // Settings should show the actual hidden and search-only sections.
      deck.history = History(grouped)
      for mode in ["light", "dark"] {
        for pane in Pane.allCases {
          let win = NSWindow(
            contentViewController: NSHostingController(
              rootView: SettingsView(deck: deck, pane: pane)))
          win.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
          win.alphaValue = 0
          win.makeKeyAndOrderFront(nil)
          await shot(win, pane.rawValue + "-" + mode)
          if pane == .general {
            deck.prefs.pinch = true
            deck.prefs.badges = true
            await shot(win, "General-active-" + mode)
            deck.prefs = Preferences()
          }
          win.orderOut(nil)
        }
      }
    }
    deck.clearModes()
    deck.prefs = Preferences()
    deck.forceMotionOff = true
    if let directory = ProcessInfo.processInfo.environment["NIVO_TEST_PROBE"] {
      let dir = URL(fileURLWithPath: directory)
      let probe = InstalledApp(
        id: "app.nivo.launcher.Probe", url: dir.appendingPathComponent("NivoProbe.app"),
        name: "NivoProbe", bundleID: "app.nivo.launcher.Probe")
      deck.clearModes()
      deck.apply(list + [probe])
      deck.query = "NivoProbe"
      check(deck.results.first == probe.id, "Lookup of disposable launch target")
      deck.launchOverride = nil
      if deck.results.first == probe.id { key(36, "\r") }
      let marker = dir.appendingPathComponent("opened.txt")
      for _ in 0..<60 {
        if FileManager.default.fileExists(atPath: marker.path), deck.usage[probe.id] == 1 { break }
        await wait(75)
      }
      check(
        (try? String(contentsOf: marker, encoding: .utf8)) == "opened" && deck.usage[probe.id] == 1,
        "NSWorkspace opened a separate app and recorded its successful launch")
      check(!deck.shown, "Launcher dismisses after launch")
      deck.apply(list)
    } else {
      dismiss()
    }
    await wait(250)
    check(!launcher.isVisible, "Dismissal removes the window")
    launcher.ignoresMouseEvents = true
    if ProcessInfo.processInfo.environment["NIVO_TEST_REOPEN"] == "1" {
      deck.forceMotionOff = false
      deck.prefs.pinch = true
      deck.launchOverride = { _ in }
      handlePinch(.inward)
      await wait(280)
      let prepared = launcher.contentView
      check(prepared?.subviews.last?.layer.map { CATransform3DIsIdentity($0.transform) && !$0.shouldRasterize } == true,
            "Opening settles on the live grid at its original scale")
      handlePinch(.outward)
      await wait(65)
      if deck.motion {
        let alpha = prepared?.layer?.presentation()?.opacity ?? -1
        check(alpha > 0 && alpha < 1, "Spread fades the visible surface")
      }
      handlePinch(.inward)
      await wait(280)
      check(deck.shown && launcher.isVisible && (prepared?.layer?.opacity ?? 0) > 0.97,
            "An interrupted fade cannot hide a reopened launcher")
      check(prepared?.subviews.last?.layer.map { CATransform3DIsIdentity($0.transform) && $0.animation(forKey: "launcherTransition") == nil } == true,
            "Reversing a pinch leaves no unfinished zoom")
      handlePinch(.outward)
      await wait(330)
      check(!deck.shown && !launcher.isVisible, "Spread hides the launcher")
      handlePinch(.inward)
      await wait(215)
      check(deck.shown && launcher.isVisible && prepared === launcher.contentView,
            "Rapid reopen reuses the existing grid")
      handlePinch(.outward)
      await wait(1950)
      check(!deck.shown && !launcher.isVisible && launcher.contentView == nil,
            "Idle launcher releases the hidden grid")
      deck.history = History(grouped)
      deck.page = 0
      await verifyInteractiveMotion(check)
      deck.prefs.pinch = false
      deck.forceMotionOff = true
    }
    if destination != nil {
      show()
      await wait(250)
      check(
        deck.shown && launcher.isVisible && launcher.frame == pointerScreen?.frame,
        "Reopen on the active screen")
      await shot(launcher, "display")
      showSettings()
      await wait(250)
      check(settings?.isVisible == true && !launcher.isVisible, "Settings replaces launcher")
      settings?.orderOut(nil)
    }
    launcher.orderOut(nil)
    print("RESULT", failures, "failures")
    if failures > 0 { exit(1) }
    NSApp.terminate(nil)
  }
}
#endif
