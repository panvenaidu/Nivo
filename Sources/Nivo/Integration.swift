import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreImage
import NivoKit
import SwiftUI

final class ShortcutController {
  private var hotkey: EventHotKeyRef?
  private var handler: EventHandlerRef?
  var action: () -> Void = {}
  init() {
    var type = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, context in
        guard let context, let event else { return OSStatus(eventNotHandledErr) }
        var key = EventHotKeyID()
        let status = GetEventParameter(
          event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
          MemoryLayout<EventHotKeyID>.size, nil, &key)
        guard status == noErr, key.signature == 0x4c55_4d41, key.id == 1 else {
          return OSStatus(eventNotHandledErr)
        }
        let owner = Unmanaged<ShortcutController>.fromOpaque(context).takeUnretainedValue()
        MainActor.assumeIsolated { owner.action() }
        return noErr
      }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
  }
  func register(_ key: Shortcut) -> Bool {
    if let hotkey {
      UnregisterEventHotKey(hotkey)
      self.hotkey = nil
    }
    guard key != .none else { return true }
    guard handler != nil else { return false }
    let modifiers: Int
    switch key {
    case .option: modifiers = optionKey
    case .control: modifiers = controlKey
    case .both: modifiers = controlKey | optionKey
    case .shift: modifiers = shiftKey | optionKey
    case .command: modifiers = cmdKey | shiftKey
    case .none: return true
    }
    return RegisterEventHotKey(
      UInt32(key == .command ? kVK_ANSI_L : kVK_Space), UInt32(modifiers),
      EventHotKeyID(signature: 0x4c55_4d41, id: 1), GetApplicationEventTarget(), 0, &hotkey)
      == noErr
  }
  func stop() {
    if let hotkey { UnregisterEventHotKey(hotkey) }
    if let handler { RemoveEventHandler(handler) }
  }
}
enum Wallpaper {
  nonisolated static func blur(_ url: URL) -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceThumbnailMaxPixelSize: 720,
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else {
      return nil
    }
    let input = CIImage(cgImage: image)
    let output = input.clampedToExtent().applyingFilter(
      "CIGaussianBlur", parameters: [kCIInputRadiusKey: 23.0]
    )
    .cropped(to: input.extent)
    return CIContext(options: [.cacheIntermediates: false]).createCGImage(
      output, from: input.extent)
  }
}
/// Opt-in only. Read the Dock's visible status text; never inspect app windows,
/// request accessibility on startup or store badge contents on disk.
enum DockLabels {
  nonisolated static func read(pid: pid_t) -> [String: String] {
    guard AXIsProcessTrusted() else { return [:] }
    func attribute(_ object: AXUIElement, _ name: String) -> CFTypeRef? {
      var value: CFTypeRef?
      guard AXUIElementCopyAttributeValue(object, name as CFString, &value) == .success else {
        return nil
      }
      return value
    }
    let dock = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(dock, 0.15)
    var result: [String: String] = [:]
    let lists = attribute(dock, "AXChildren") as? [AXUIElement] ?? []
    for list in lists {
      let children = attribute(list, "AXChildren") as? [AXUIElement] ?? []
      for item in children {
        guard let text = attribute(item, "AXStatusLabel") as? String, !text.isEmpty,
          let url = attribute(item, "AXURL") as? URL, url.pathExtension == "app"
        else { continue }
        result[url.standardizedFileURL.path] = text.count > 4 ? "•" : text
      }
    }
    return result
  }
}
final class LauncherWindow: NSWindow {
  weak var deck: Deck?
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
  private var scrollTotal: CGFloat = 0
  private var pinch: CGFloat = 0
  private var lastWheel: TimeInterval = 0
  private var crossed = false
  private var reset: Task<Void, Never>?
  override func sendEvent(_ event: NSEvent) {
    guard let deck else {
      super.sendEvent(event)
      return
    }
    switch event.type {
    case .keyDown:
      if key(event, deck) { return }
    case .scrollWheel:
      if !deck.overview && !deck.renaming {
        scroll(
          x: event.scrollingDeltaX, y: event.scrollingDeltaY, phase: event.phase,
          momentum: event.momentumPhase,
          precise: event.hasPreciseScrollingDeltas, time: event.timestamp)
        return
      }
    case .magnify:
      if event.phase == .began { pinch = 0 }
      pinch += event.magnification
      if pinch > 0.23 {
        deck.escape()
        pinch = -10
      }
      return
    default: break
    }
    super.sendEvent(event)
  }
  func scroll(
    x: CGFloat, y: CGFloat, phase: NSEvent.Phase, momentum: NSEvent.Phase, precise: Bool,
    time: TimeInterval
  ) {
    guard let deck, momentum.isEmpty else { return }
    let d = abs(x) > abs(y) ? x : y
    if !precise || phase.isEmpty {
      guard time - lastWheel > 0.24, abs(d) > 0 else { return }
      lastWheel = time
      deck.changePage(deck.current + (d < 0 ? 1 : -1))
      return
    }
    if phase.contains(.began) || time - lastWheel > 0.32 {
      scrollTotal = 0
      crossed = false
    }
    lastWheel = time
    guard !crossed else { return }
    scrollTotal += d
    let block =
      (scrollTotal > 0 && deck.current == 0) || (scrollTotal < 0 && deck.current == deck.count - 1)
    if deck.motion { deck.swipe = scrollTotal * (block ? 0.28 : 1) }
    reset?.cancel()
    if abs(scrollTotal) > max(46, min(90, frame.width * 0.06)) || phase.contains(.ended)
      || phase.contains(.cancelled)
    {
      let hop = abs(scrollTotal) > 32 && !phase.contains(.cancelled)
      let next = deck.current + (hop ? (scrollTotal < 0 ? 1 : -1) : 0)
      deck.changePage(next)
      crossed = true
      scrollTotal = 0
    } else {
      reset = Task { [weak self] in
        try? await Task.sleep(for: .milliseconds(240))
        if !Task.isCancelled, let self {
          withAnimation(deck.spring) { deck.swipe = 0 }
          self.scrollTotal = 0
        }
      }
    }
  }
  func key(_ e: NSEvent, _ deck: Deck) -> Bool {
    let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
    let command = flags.contains(.command)
    let character = e.charactersIgnoringModifiers?.lowercased()
    if e.keyCode == 53 {
      deck.escape()
      return true
    }
    if command {
      switch character {
      case "q":
        NSApp.terminate(nil)
        return true
      case ",":
        deck.preferences()
        return true
      case "w":
        deck.close()
        return true
      case "p":
        if deck.overview { deck.escape() } else { deck.showPages() }
        return true
      case "r":
        deck.rescan()
        return true
      case "f":
        deck.clearModes()
        deck.refreshToken += 1
        return true
      case "z" where !deck.renaming && !deck.searching:
        deck.undo(flags.contains(.shift))
        return true
      case "a", "v", "c", "x", "z":
        if let text = firstResponder as? NSTextView {
          switch character {
          case "a": text.selectAll(nil)
          case "v": text.paste(nil)
          case "c": text.copy(nil)
          case "x": text.cut(nil)
          default:
            if flags.contains(.shift) { text.undoManager?.redo() } else { text.undoManager?.undo() }
          }
          return true
        }
      default: break
      }
    }
    if deck.renaming || (firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
    if deck.overview {
      if e.keyCode == 36 {
        deck.escape()
        return true
      }
      return false
    }
    switch Int(e.keyCode) {
    case kVK_PageDown: deck.changePage(deck.current + 1)
    case kVK_PageUp: deck.changePage(deck.current - 1)
    case kVK_LeftArrow, kVK_RightArrow:
      let n = Int(e.keyCode) == kVK_LeftArrow ? -1 : 1
      if command || flags.contains(.option) || (deck.selection == nil && !deck.searching) {
        deck.changePage(deck.current + n)
      } else if deck.searching && flags.contains(.shift) {
        return false
      } else {
        deck.navigate(n)
      }
    case kVK_UpArrow: deck.navigate(-deck.columns)
    case kVK_DownArrow: deck.navigate(deck.columns)
    case kVK_Tab: deck.navigate(flags.contains(.shift) ? -1 : 1)
    case kVK_Return, kVK_ANSI_KeypadEnter:
      let i = deck.selection ?? 0
      if deck.visible.indices.contains(i) { deck.activate(deck.visible[i]) }
    case kVK_Delete:
      if !(firstResponder is NSTextView), !deck.query.isEmpty {
        deck.query.removeLast()
      } else {
        return false
      }
    default:
      if !command && !flags.contains(.control), !(firstResponder is NSTextView),
        let value = e.characters, !value.isEmpty,
        value.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value < 0xf700 })
      {
        deck.query += value
        deck.refreshToken += 1
      } else {
        return false
      }
    }
    return true
  }
}

/// Observe only the application directories. Keep the last catalog intact while
/// Finder copies a new app, then reconcile once the directory settles.
final class CatalogWatch {
  private var sources: [DispatchSourceFileSystemObject] = []
  private var pending: Task<Void, Never>?
  func begin(_ refresh: @escaping @MainActor () -> Void) {
    end()
    for path in InstalledApp.roots where !path.hasPrefix("/System/") {
      let fd = open(path, O_EVTONLY | O_CLOEXEC)
      guard fd >= 0 else { continue }
      let src = DispatchSource.makeFileSystemObjectSource(
        fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
      src.setCancelHandler { close(fd) }
      src.setEventHandler { [weak self] in
        self?.pending?.cancel()
        self?.pending = Task {
          try? await Task.sleep(for: .milliseconds(1100))
          if !Task.isCancelled { refresh() }
        }
      }
      sources.append(src)
      src.resume()
    }
  }
  func end() {
    pending?.cancel()
    for source in sources { source.cancel() }
    sources.removeAll()
  }
}
