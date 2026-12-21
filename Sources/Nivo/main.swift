import AppKit
import Carbon.HIToolbox
import NivoKit
import SwiftUI

@MainActor
final class Runner: NSObject, NSApplicationDelegate, NSWindowDelegate {
  #if NIVO_SELFTEST
    let test = true
    var sampleFrame: CGRect?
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
  private(set) var launcher = LauncherWindow(
    contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
  var settings: NSWindow?
  var item: NSStatusItem?
  var cornerTask: Task<Void, Never>?
  var badgesTask: Task<Void, Never>?
  var scanTask: Task<Void, Never>?
  private var dismissal: Task<Void, Never>?
  private var presentation: Task<Void, Never>?
  private struct Preview {
    let intent: Pinch.Result
    let start: Float
    let ignoredMouse: Bool
  }
  private var preview: Preview?
  private var previewTimeout: Timer?
  private var trackpadWatch: Timer?
  private var previousApp: NSRunningApplication?
  private var surface: LauncherSurface? { launcher.contentView as? LauncherSurface }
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
  private func configureLauncher() {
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
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    configureLauncher()
    deck.close = { [weak self] in self?.dismiss() }
    deck.closeForLaunch = { [weak self] in self?.dismiss(launching: true) }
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
    if deck.prefs.pinch { startTrackpad() }
    hotKey.action = { [weak self] in self?.toggle() }
    deck.shortcutError = !hotKey.register(deck.prefs.shortcut)
    deck.changed = { [weak self] previous in
      guard let self else { return }
      if self.deck.prefs.shortcut != previous.shortcut {
        self.deck.shortcutError = !self.hotKey.register(self.deck.prefs.shortcut)
      }
      if self.deck.prefs.pinch != previous.pinch {
        if self.deck.prefs.pinch { self.startTrackpad() } else { self.stopTrackpad() }
      }
      if self.deck.prefs.corner != previous.corner { self.configureCorner() }
      if self.deck.prefs.backdrop != previous.backdrop { self.surface?.updateBackdrop() }
      if !self.deck.prefs.pinch || !self.deck.motion || self.deck.prefs.flyIn != previous.flyIn {
        self.cancelPreview()
      }
      if !self.deck.prefs.badges { self.deck.badges = [:] }
    }
    configureCorner()
    let workspace = NSWorkspace.shared.notificationCenter
    rememberFrontmostApp()
    workspace.addObserver(
      self, selector: #selector(rememberFrontmostApp),
      name: NSWorkspace.didActivateApplicationNotification, object: nil)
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
    stopTrackpad()
    hotKey.stop()
    cornerTask?.cancel()
    scanTask?.cancel()
    presentation?.cancel()
    previewTimeout?.invalidate()
    badgesTask?.cancel()
    if !test { deck.save() }
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
  func windowDidResignKey(_ notification: Notification) {
    guard !test, deck.shown, (notification.object as? NSWindow) === launcher else { return }
    dismiss(restore: false)
  }
  // An accessory process can stay active after its last window is ordered
  // out. Remember only the immediately preceding foreground application.
  @objc private func rememberFrontmostApp() {
    guard let app = NSWorkspace.shared.frontmostApplication,
      app != NSRunningApplication.current, app.activationPolicy == .regular
    else { return }
    previousApp = app
  }
  private func returnFocus() {
    guard !test, !deck.shown, NSApp.isActive else { return }
    if let app = previousApp, !app.isTerminated, !app.isHidden {
      NSApp.yieldActivation(to: app)
      if app.activate(from: .current, options: []) { return }
    }
    NSApp.deactivate()
  }
  func windowWillClose(_ notification: Notification) {
    if let settings, (notification.object as? NSWindow) === settings { returnFocus() }
  }
  @objc func runningChanged() { deck.refreshRunning() }
  @objc func accessibilityChanged() {
    deck.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    surface?.updateBackdrop()
    if !deck.motion {
      cancelPreview()
      launcher.cancelSwipe()
      if deck.shown { surface?.transition(open: true, animated: false) }
    }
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
  func applicationDidHide(_ notification: Notification) {
    resetWindow()
  }
  private func resetWindow() {
    presentation?.cancel()
    dismissal?.cancel()
    badgesTask?.cancel()
    endPreview()
    let savePage = deck.shown
    deck.shown = false
    launcher.cancelSwipe()
    launcher.makeFirstResponder(nil)
    launcher.orderOut(nil)
    deck.clearModes()
    launcher.contentView = nil
    if savePage && !test { deck.save() }
  }
  private func startTrackpad(afterWake: Bool = false) {
    guard !test else { return }
    pinchRecovery.start(afterWake: afterWake)
    if trackpadWatch == nil {
      // A trackpad can disconnect long after the initial wake checks finish.
      // Never interrupt an active stream or an existing recovery attempt.
      let timer = Timer(
        timeInterval: 30, target: self,
        selector: #selector(checkTrackpad), userInfo: nil, repeats: true)
      timer.tolerance = 6
      trackpadWatch = timer
      RunLoop.main.add(timer, forMode: .common)
    }
  }
  @objc private func checkTrackpad() {
    if deck.prefs.pinch && pinchRecovery.recoverIfDisconnected() { cancelPreview() }
  }
  private func stopTrackpad() {
    trackpadWatch?.invalidate()
    trackpadWatch = nil
    pinchRecovery.stop()
  }
  @objc func sleepNow() {
    stopTrackpad()
    resetWindow()
  }
  @objc func wakeNow() {
    if !test && deck.prefs.pinch {
      startTrackpad(afterWake: true)
      prepareGestureSurface()
    }
  }
  @objc func displaysChanged() {
    cancelPreview()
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
      let firstScan = deck.loading
      deck.apply(list)
      deck.refreshRunning()
      scanTask = nil
      if showWhenReady {
        guard !Task.isCancelled else { return }
        showWhenReady = false
        show()
      } else if firstScan {
        prepareGestureSurface()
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
    #if NIVO_SELFTEST
      if let sampleFrame {
        launcher.level = .init(rawValue: NSWindow.Level.floating.rawValue + 1)
        launcher.setFrame(sampleFrame, display: false)
        return
      }
      if launcher.ignoresMouseEvents
        && ProcessInfo.processInfo.environment["NIVO_PINCH_PREVIEW"] != "1"
      {
        launcher.level = .init(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 2)
      }
    #endif
    launcher.setFrame(b, display: false)
  }
  func hostLauncher() {
    launcher.contentView = LauncherSurface(deck: deck, size: launcher.frame.size)
  }
  // WindowServer can withdraw an accessory window during sleep, hiding or
  // Space changes without delivering the expected key-window notification.
  private var windowPresented: Bool {
    launcher.isVisible && !NSApp.isHidden && !launcher.isMiniaturized
      && launcher.isOnActiveSpace && launcher.alphaValue > 0
      && surface != nil && (surface?.layer?.opacity ?? 0) > 0
  }
  @objc func toggle() {
    if deck.shown && windowPresented { dismiss() } else { show() }
  }
  func handlePinch(_ direction: Pinch.Result) { handleGesture(.commit(direction)) }

  func handleGesture(_ event: Pinch.Event) {
    guard deck.prefs.pinch else {
      cancelPreview()
      return
    }
    switch event {
    case .cancel:
      cancelPreview()
    case .commit(let intent):
      if let preview, preview.intent != intent { cancelPreview() }
      if intent == .inward {
        guard !deck.shown || !windowPresented else { return }
        show()
        if deck.shown { deck.feedback() }
      } else if deck.shown {
        dismiss()
        deck.feedback()
      }
    case .change(let intent, let fraction):
      // Do not cover preferences on a stray touch. An intentional, completed
      // pinch still opens the launcher when Settings was left in the background.
      guard deck.motion, fraction.isFinite,
        settings?.isVisible != true || settings?.isKeyWindow != true
      else { return }
      if let preview, preview.intent != intent { cancelPreview() }
      if preview == nil {
        guard let screen = pointerScreen else { return }
        let inward = intent == .inward
        if inward && deck.shown && !windowPresented { resetWindow() }
        guard inward != deck.shown else { return }
        let ignored = launcher.ignoresMouseEvents
        let start = launcher.isVisible ? (surface?.progress ?? 0) : 0
        if inward {
          prepareOpening(screen)
          launcher.ignoresMouseEvents = true
        }
        launcher.cancelSwipe()
        launcher.trackingPinch = true
        preview = Preview(intent: intent, start: start, ignoredMouse: ignored)
      }
      guard let preview, let surface else { return }
      let end: Float = intent == .inward ? 1 : 0
      surface.scrub(to: preview.start + (end - preview.start) * Float(min(1, max(0, fraction))))
      // Do not activate the app or intercept a click until an opening commits.
      if intent == .inward && !launcher.isVisible { launcher.orderFrontRegardless() }
      if let previewTimeout {
        previewTimeout.fireDate = Date(timeIntervalSinceNow: 0.9)
      } else {
        let timer = Timer(
          timeInterval: 0.9, target: self, selector: #selector(cancelPreview),
          userInfo: nil, repeats: false)
        previewTimeout = timer
        RunLoop.main.add(timer, forMode: .common)
      }
    }
  }

  private func endPreview() {
    previewTimeout?.invalidate()
    previewTimeout = nil
    if let preview { launcher.ignoresMouseEvents = preview.ignoredMouse }
    launcher.trackingPinch = false
    preview = nil
  }
  @objc private func cancelPreview() {
    guard let preview else { return }
    if preview.intent == .inward {
      dismiss()
    } else {
      endPreview()
      surface?.transition(open: true, animated: deck.motion)
    }
  }

  /// First-use SwiftUI initialization and icon lookups should not block the
  /// gesture. Prepare one page without activating or ordering in the window.
  func prepareGestureSurface() {
    guard deck.prefs.pinch, !deck.loading, !deck.shown, preview == nil, surface == nil,
      settings?.isVisible != true, !launcher.isVisible, !NSApp.isHidden,
      let screen = pointerScreen
    else { return }
    configureScreen(screen)
    hostLauncher()
    surface?.layoutSubtreeIfNeeded()
    launcher.displayIfNeeded()
    releaseIdleSurface()
  }

  private func prepareOpening(_ screen: NSScreen) {
    dismissal?.cancel()
    dismissal = nil
    presentation?.cancel()
    if !deck.prefs.rememberPage { deck.page = 0 }
    deck.clearModes()
    configureScreen(screen)
    if NSApp.isHidden { NSApp.unhideWithoutActivation() }
    if launcher.isMiniaturized { launcher.deminiaturize(nil) }
    if surface == nil { hostLauncher() }
    launcher.alphaValue = 1
    surface?.updateBackdrop()
    surface?.layoutSubtreeIfNeeded()
  }

  private func bringForward() {
    if !launcher.ignoresMouseEvents {
      rememberFrontmostApp()
      NSApp.activate(ignoringOtherApps: true)
      launcher.makeKeyAndOrderFront(nil)
    }
    launcher.orderFrontRegardless()
  }

  private func replaceWindow(on screen: NSScreen) {
    let ignored = launcher.ignoresMouseEvents
    launcher.delegate = nil
    launcher.orderOut(nil)
    launcher.contentView = nil
    launcher = LauncherWindow(
      contentRect: .zero, styleMask: [.borderless],
      backing: .buffered, defer: false)
    launcher.ignoresMouseEvents = ignored
    configureLauncher()
    configureScreen(screen)
    hostLauncher()
  }

  func show() {
    guard let screen = pointerScreen else { return }
    if deck.shown && windowPresented {
      cancelPreview()
      return
    }
    let stale = deck.shown
    let reversing = !stale && launcher.isVisible && surface != nil
    let tracked = preview?.intent == .inward
    endPreview()
    settings?.orderOut(nil)
    if stale {
      resetWindow()
      replaceWindow(on: screen)
    }
    if !tracked { prepareOpening(screen) }
    guard let surface else { return }
    deck.shown = true
    deck.refreshToken += 1
    surface.transition(open: true, animated: deck.motion, fromHidden: !reversing)
    bringForward()
    if deck.shortcutError { deck.message("Shortcut unavailable. Choose another in Settings.") }
    // Give WindowServer one opportunity to recover a lost presentation.
    // Cancelling this task also prevents a late repair from stealing focus.
    presentation = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(135)) } catch { return }
      guard let self, self.deck.shown, self.preview == nil else { return }
      if !self.windowPresented
        || (!self.launcher.ignoresMouseEvents && NSApp.isActive
          && !self.launcher.occlusionState.contains(.visible))
      {
        guard let screen = self.pointerScreen else { return }
        self.replaceWindow(on: screen)
        self.deck.refreshToken += 1
        self.surface?.transition(open: true, animated: false)
        self.bringForward()
      }
      guard !self.test else { return }
      do { try await Task.sleep(for: .milliseconds(70)) } catch { return }
      guard self.deck.shown else { return }
      self.deck.refreshRunning()
      if Date().timeIntervalSince(self.lastScan) > 6 { self.scan() }
      self.listenForBadges()
    }
  }

  func dismiss(restore: Bool = true, launching: Bool = false) {
    let speculative = preview?.intent == .inward
    guard deck.shown || speculative else {
      if !restore { resetWindow() }
      return
    }
    endPreview()
    presentation?.cancel()
    dismissal?.cancel()
    deck.shown = false
    launcher.cancelSwipe()
    badgesTask?.cancel()
    let duration = surface?.transition(open: false, animated: deck.motion && restore) ?? 0
    if duration == 0 {
      finishDismissal(restore: restore, speculative: speculative, launching: launching)
    } else {
      dismissal = Task { [weak self] in
        do { try await Task.sleep(for: .seconds(duration)) } catch { return }
        guard !Task.isCancelled else { return }
        self?.finishDismissal(restore: restore, speculative: speculative, launching: launching)
      }
    }
  }
  private func finishDismissal(restore: Bool, speculative: Bool, launching: Bool) {
    guard !deck.shown, preview == nil else { return }
    launcher.makeFirstResponder(nil)
    launcher.orderOut(nil)
    deck.clearModes()
    // Hiding the whole process can race a new activation from the Dock.
    if !speculative && restore && !launching && settings?.isVisible != true { returnFocus() }
    if !test && !speculative { deck.save() }
    if !restore {
      launcher.contentView = nil
      dismissal = nil
      return
    }
    releaseIdleSurface()
  }

  private func releaseIdleSurface() {
    dismissal?.cancel()
    dismissal = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(1500)) } catch { return }
      guard !Task.isCancelled, let self, !self.deck.shown, self.preview == nil else { return }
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
      win.delegate = self
      win.styleMask = [.titled, .closable, .miniaturizable]
      win.isReleasedWhenClosed = false
      win.isRestorable = false
      win.center()
      settings = win
    }
    #if NIVO_SELFTEST
      if launcher.ignoresMouseEvents {
        settings?.alphaValue = 0
        settings?.orderBack(nil)
        return
      }
    #endif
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
