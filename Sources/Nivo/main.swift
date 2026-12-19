import AppKit
import Carbon.HIToolbox
import NivoKit
import SwiftUI

@MainActor
final class Runner: NSObject, NSApplicationDelegate, NSWindowDelegate {
  #if NIVO_SELFTEST
    let test = true
  #else
    let test = false
  #endif
  let deck: Deck
  let catalogWatch = CatalogWatch()
  let trackpad = Trackpad()
  lazy var pinchRecovery = PinchRecovery(device: trackpad) { [weak self] failed in
    self?.deck.pinchError = failed
  }
  let hotKey = ShortcutController()
  let launcher = LauncherWindow(
    contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
  var settings: NSWindow?
  var item: NSStatusItem?
  var cornerTask: Task<Void, Never>?
  var badgesTask: Task<Void, Never>?
  var scanTask: Task<Void, Never>?
  var skyTask: Task<Void, Never>?
  var wallpaperURL: URL?
  private var dismissal: Task<Void, Never>?
  var lastScan: Date = .distantPast
  var cornerEntered = false
  var showWhenReady = false
  override init() {
    let directory = FileManager.default.urls(
      for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Nivo", isDirectory: true)
    deck = Deck(store: test ? nil : LibraryStore(directory: directory))
    super.init()
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    launcher.deck = deck
    launcher.title = "Nivo"
    launcher.isReleasedWhenClosed = false
    launcher.isOpaque = false
    launcher.hasShadow = false
    launcher.backgroundColor = .clear
    launcher.acceptsMouseMovedEvents = true
    launcher.isRestorable = false
    launcher.collectionBehavior = [
      .canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle,
    ]
    launcher.animationBehavior = .none
    launcher.delegate = self
    deck.close = { [weak self] in self?.dismiss() }
    deck.preferences = { [weak self] in self?.showSettings() }
    deck.rescan = { [weak self] in self?.scan(manual: true) }
    #if NIVO_SELFTEST
      Task { await self.selfTest() }
    #else
      startLauncher()
    #endif
  }
  private func startLauncher() {
    installMenu()
    catalogWatch.begin { [weak self] in self?.scan() }
    observePowerChanges()
    if deck.prefs.pinch { pinchRecovery.start() }
    hotKey.action = { [weak self] in self?.toggle() }
    deck.shortcutError = !hotKey.register(deck.prefs.shortcut)
    deck.changed = { [weak self] previous in
      guard let self else { return }
      if self.deck.prefs.shortcut != previous.shortcut {
        self.deck.shortcutError = !self.hotKey.register(self.deck.prefs.shortcut)
      }
      if self.deck.prefs.pinch != previous.pinch {
        if self.deck.prefs.pinch { self.pinchRecovery.start() } else { self.pinchRecovery.stop() }
      }
      if self.deck.prefs.corner != previous.corner { self.configureCorner() }
      if self.deck.prefs.backdrop != previous.backdrop {
        self.wallpaperURL = nil
        self.deck.wallpaper = nil
      }
      if !self.deck.prefs.badges { self.deck.badges = [:] }
    }
    configureCorner()
    let workspace = NSWorkspace.shared.notificationCenter
    workspace.addObserver(
      self, selector: #selector(accessibilityChanged),
      name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    for name in [
      NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
    ] {
      workspace.addObserver(self, selector: #selector(runningChanged), name: name, object: nil)
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(displaysChanged),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
    let event = NSAppleEventManager.shared().currentAppleEvent
    let login =
      event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    showWhenReady = !login && !CommandLine.arguments.contains("--background")
    scan()
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if !test { if deck.loading { showWhenReady = true } else { toggle() } }
    return false
  }
  func applicationWillTerminate(_ n: Notification) {
    dismissal?.cancel()
    catalogWatch.end()
    NSWorkspace.shared.notificationCenter.removeObserver(self)
    pinchRecovery.stop()
    hotKey.stop()
    cornerTask?.cancel()
    scanTask?.cancel()
    skyTask?.cancel()
    badgesTask?.cancel()
    if !test { deck.save() }
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
  func windowDidResignKey(_ notification: Notification) {
    guard !test, deck.shown, (notification.object as? NSWindow) === launcher else { return }
    dismiss(restore: false)
  }
  @objc func runningChanged() { deck.refreshRunning() }
  @objc func accessibilityChanged() {
    deck.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    if !deck.motion { launcher.cancelSwipe() }
  }
  func observePowerChanges(_ workspace: NotificationCenter = NSWorkspace.shared.notificationCenter)
  {
    for name in [
      NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
      NSWorkspace.sessionDidResignActiveNotification,
    ] {
      workspace.addObserver(self, selector: #selector(sleepNow), name: name, object: nil)
    }
    for name in [
      NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
      NSWorkspace.sessionDidBecomeActiveNotification,
    ] {
      workspace.addObserver(self, selector: #selector(wakeNow), name: name, object: nil)
    }
  }
  @objc func sleepNow() {
    pinchRecovery.stop()
    if deck.shown {
      dismiss(restore: false)
    } else {
      dismissal?.cancel()
      launcher.orderOut(nil)
      launcher.contentView = nil
    }
  }
  @objc func wakeNow() {
    if deck.prefs.pinch { pinchRecovery.start(afterWake: true) }
  }
  @objc func displaysChanged() {
    guard deck.shown, let screen = pointerScreen else { return }
    configureScreen(screen)
  }
  var pointerScreen: NSScreen? {
    NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
  }
  func scan(manual: Bool = false) {
    guard scanTask == nil else { return }
    lastScan = .now
    scanTask = Task {
      let list = await Task.detached(priority: .userInitiated) { InstalledApp.discover() }.value
      deck.apply(list)
      deck.refreshRunning()
      scanTask = nil
      if showWhenReady {
        showWhenReady = false
        show()
      }
      if manual { deck.message("\(list.count) apps found") }
    }
  }
  func configureScreen(_ screen: NSScreen) {
    let b = screen.frame
    let v = screen.visibleFrame
    deck.safeTop = max(screen.safeAreaInsets.top, b.maxY - v.maxY, 12)
    deck.safeBottom = deck.prefs.dock ? max(12, v.minY - b.minY) : 12
    launcher.level = NSWindow.Level(
      rawValue: Int(CGWindowLevelForKey(.dockWindow)) + (deck.prefs.dock ? -1 : 1))
    launcher.setFrame(b, display: false)
    loadWallpaper(for: screen)
  }
  func loadWallpaper(for screen: NSScreen) {
    guard deck.prefs.backdrop == .desktop, !test else { return }
    let url = NSWorkspace.shared.desktopImageURL(for: screen)
    if url == wallpaperURL { return }
    wallpaperURL = url
    deck.wallpaper = nil
    skyTask?.cancel()
    guard let url, url.isFileURL, !url.hasDirectoryPath else { return }
    skyTask = Task {
      let image = await Task.detached(priority: .utility) { Wallpaper.blur(url) }.value
      if !Task.isCancelled, let image {
        deck.wallpaper = NSImage(cgImage: image, size: .zero)
      }
    }
  }
  func hostLauncher() {
    let host = NSHostingView(rootView: Launcher(deck: deck))
    host.sizingOptions = []
    host.frame = CGRect(origin: .zero, size: launcher.frame.size)
    launcher.contentView = host
  }
  @objc func toggle() {
    if deck.shown { dismiss() } else { show() }
  }
  func handlePinch(_ direction: Pinch.Result) {
    guard deck.prefs.pinch, settings?.isVisible != true else { return }
    switch direction {
    case .inward: show()
    case .outward: dismiss()
    }
  }
  func show() {
    guard !deck.shown, let screen = pointerScreen else { return }
    settings?.orderOut(nil)
    dismissal?.cancel()
    dismissal = nil
    let reversing = launcher.isVisible && launcher.contentView is NSHostingView<Launcher>
    if !deck.prefs.rememberPage { deck.page = 0 }
    deck.clearModes()
    if !test && Date().timeIntervalSince(lastScan) > 6 { scan() }
    deck.refreshRunning()
    configureScreen(screen)
    NSApp.unhideWithoutActivation()
    if launcher.contentView as? NSHostingView<Launcher> == nil { hostLauncher() }
    deck.shown = true
    deck.refreshToken += 1
    // Reverse an in-flight fade from its current presentation. Resetting the
    // opacity here made a rapid reopen flash transparent for another frame.
    if !reversing {
      deck.visibility = false
      launcher.alphaValue = deck.motion ? 0 : 1
    } else if !deck.motion {
      launcher.alphaValue = 1
    }
    NSApp.activate(ignoringOtherApps: true)
    launcher.makeKeyAndOrderFront(nil)
    launcher.orderFrontRegardless()
    withAnimation(deck.spring) { deck.visibility = true }
    if deck.motion {
      NSAnimationContext.runAnimationGroup { transaction in
        transaction.duration = 0.16
        launcher.animator().alphaValue = 1
      }
    }
    if deck.shortcutError { deck.message("Shortcut unavailable. Choose another in Settings.") }
    listenForBadges()
  }
  func dismiss(restore: Bool = true) {
    guard deck.shown else { return }
    dismissal?.cancel()
    deck.shown = false
    launcher.cancelSwipe()
    badgesTask?.cancel()
    deck.save()
    let duration = deck.motion && restore ? 0.13 : 0
    withAnimation(deck.motion ? .easeIn(duration: duration) : nil) { deck.visibility = false }
    if duration > 0 {
      NSAnimationContext.runAnimationGroup { context in
        context.duration = duration
        launcher.animator().alphaValue = 0
      }
    }
    dismissal = Task { [weak self] in
      if duration > 0 {
        do { try await Task.sleep(for: .milliseconds(135)) } catch { return }
      }
      guard !Task.isCancelled, let self, !self.deck.shown else { return }
      self.launcher.orderOut(nil)
      self.deck.clearModes()
      if restore && NSApp.isActive && self.settings?.isVisible != true { NSApp.hide(nil) }
      // Reuse the prepared grid during a burst of pinches. Release it promptly
      // afterwards so hidden clock views and icon layers don't stay alive.
      if restore {
        do { try await Task.sleep(for: .milliseconds(1500)) } catch { return }
      }
      guard !Task.isCancelled, !self.deck.shown else { return }
      self.launcher.contentView = nil
      self.dismissal = nil
    }
  }
  func configureCorner() {
    cornerTask?.cancel()
    let corner = deck.prefs.corner
    guard corner != .none else { return }
    cornerTask = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(125))
        guard !Task.isCancelled, let self, let screen = self.pointerScreen else { continue }
        let p = NSEvent.mouseLocation
        let x = corner == .tl || corner == .bl ? screen.frame.minX : screen.frame.maxX
        let y = corner == .tl || corner == .tr ? screen.frame.maxY : screen.frame.minY
        let distance = max(abs(p.x - x), abs(p.y - y))
        if distance <= 3 && !self.cornerEntered && NSEvent.pressedMouseButtons == 0 {
          self.cornerEntered = true
          self.toggle()
        } else if distance > 24 {
          self.cornerEntered = false
        }
      }
    }
  }
  func listenForBadges() {
    badgesTask?.cancel()
    guard !test, deck.prefs.badges, AXIsProcessTrusted() else {
      deck.badges = [:]
      return
    }
    badgesTask = Task {
      while !Task.isCancelled, deck.shown {
        if let pid = NSRunningApplication.runningApplications(
          withBundleIdentifier: "com.apple.dock"
        ).first?.processIdentifier {
          let labels = await Task.detached(priority: .utility) { DockLabels.read(pid: pid) }.value
          guard !Task.isCancelled else { return }
          var mapped = [String: String]()
          for item in deck.catalog { mapped[item.id] = labels[item.url.standardizedFileURL.path] }
          if deck.badges != mapped { deck.badges = mapped }
        }
        try? await Task.sleep(for: .seconds(3))
      }
    }
  }
  func installMenu() {
    let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item = status
    if let button = status.button {
      button.image = Brand.menuIcon
      button.setAccessibilityLabel("Nivo")
      button.toolTip = "Nivo · Right-click for settings"
      button.target = self
      button.action = #selector(statusClick)
      button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }
    let main = NSMenu()
    let root = main.addItem(withTitle: "Nivo", action: nil, keyEquivalent: "")
    root.submenu = menu()
    let edit = main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "")
    let submenu = NSMenu(title: "Edit")
    submenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    submenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    submenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    submenu.addItem(
      withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    edit.submenu = submenu
    NSApp.mainMenu = main
  }
  func menu() -> NSMenu {
    let menu = NSMenu(title: "Nivo")
    func add(_ title: String, _ action: Selector, _ key: String = "") {
      menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
    }
    let key =
      deck.prefs.shortcut == .none || deck.shortcutError
      ? "" : "     " + deck.prefs.shortcut.rawValue
    add(deck.shown ? "Hide Nivo" : "Show Nivo" + key, #selector(toggle))
    add("Settings…", #selector(showSettings), ",")
    add("Refresh Apps", #selector(refresh), "r")
    menu.addItem(.separator())
    add("About Nivo", #selector(about))
    add("Quit Nivo", #selector(quit), "q")
    return menu
  }
  @objc func refresh() { scan(manual: true) }
  @objc func about() {
    dismiss(restore: false)
    NSApp.unhideWithoutActivation()
    NSApp.activate(ignoringOtherApps: true)
    NSApp.orderFrontStandardAboutPanel(nil)
  }
  @objc func quit() { NSApp.terminate(nil) }
  @objc func statusClick() {
    if let e = NSApp.currentEvent, e.type == .rightMouseUp || e.modifierFlags.contains(.control) {
      guard let item, let button = item.button else { return }
      item.menu = menu()
      button.performClick(nil)
      item.menu = nil
    } else {
      toggle()
    }
  }
  @objc func showSettings() {
    dismiss(restore: false)
    if settings == nil {
      let win = NSWindow(
        contentViewController: NSHostingController(rootView: SettingsView(deck: deck)))
      win.title = "Nivo Settings"
      win.styleMask = [.titled, .closable, .miniaturizable]
      win.isReleasedWhenClosed = false
      win.isRestorable = false
      win.center()
      settings = win
    }
    NSApp.unhideWithoutActivation()
    NSApp.activate(ignoringOtherApps: true)
    settings?.makeKeyAndOrderFront(nil)
  }
}

let app = NSApplication.shared
let runner = Runner()
app.setActivationPolicy(.accessory)
app.delegate = runner
app.run()
