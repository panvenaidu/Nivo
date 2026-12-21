#if NIVO_SELFTEST
  import AppKit
  import NivoKit
  import QuartzCore

  extension Runner {
    /// A synthetic background in a second window makes it possible to measure
    /// changing desktop colors without including other applications or files.
    func motionPreview(_ catalog: [InstalledApp], mode: String) async {
      guard let screen = pointerScreen else { exit(1) }
      if mode == "blur" {
        sampleFrame = CGRect(
          x: screen.frame.minX + 32, y: screen.frame.minY + 80,
          width: 596, height: 256)
      }
      let backdrop = NSWindow(
        contentRect: sampleFrame ?? screen.frame, styleMask: [.borderless],
        backing: .buffered, defer: false)
      backdrop.isReleasedWhenClosed = false
      backdrop.isRestorable = false
      backdrop.ignoresMouseEvents = true
      backdrop.hasShadow = false
      backdrop.animationBehavior = .none
      backdrop.collectionBehavior = [
        .stationary, .canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle,
      ]
      backdrop.title = "Generated gradient"
      backdrop.level = .init(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
      if sampleFrame != nil { backdrop.level = .floating }
      let gradient = CAGradientLayer()
      gradient.startPoint = CGPoint(x: 0, y: 0.08)
      gradient.endPoint = CGPoint(x: 0.97, y: 0.91)
      func changeColors(_ warm: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let palette: [Int] =
          warm
          ? [0x34245F, 0xA43A5D, 0xF99840, 0x8A3855]
          : [0x1D2663, 0x4B3999, 0x2978A1, 0x148684]
        gradient.colors = palette.map { rgb in
          NSColor(
            srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1
          ).cgColor
        }
        CATransaction.commit()
      }
      changeColors(false)
      if mode == "blur" {
        for column in 0..<20 {
          let line = CALayer()
          line.frame = CGRect(x: 20 + column * 5, y: 0, width: 4, height: Int(screen.frame.height))
          line.backgroundColor = (column.isMultiple(of: 2) ? NSColor.white : NSColor.black).cgColor
          gradient.addSublayer(line)
        }
      }
      backdrop.contentView?.layer = gradient
      backdrop.contentView?.wantsLayer = true
      backdrop.orderFrontRegardless()
      deck.prefs.pinch = true
      deck.prefs.live = false
      deck.prefs.backdrop = mode.hasPrefix("fixed") ? .aurora : .desktop
      deck.launchOverride = { _ in }
      deck.apply(catalog.filter { $0.bundleID.hasPrefix("com.apple.") })
      launcher.ignoresMouseEvents = true
      guard let page = deck.layout.page(of: DefaultPlacement.otherID)
      else { exit(1) }
      deck.page = page
      func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
      func mark(_ action: String) { print("MARK", action, CACurrentMediaTime()) }
      func pinch(_ intent: Pinch.Result, cancel: Bool = false) async {
        let start = CACurrentMediaTime()
        if intent == .inward { prepareGestureSurface() }
        var recognizer = Pinch()
        let length = cancel ? 0.033 : 0.104
        let sign: Double = intent == .inward ? -1 : 1
        let initial: Double = intent == .inward ? 0.23 : 0.14
        for i in 0...36 {
          let fraction = Double(i) / 36
          if let event = recognizer.update(
            center: SIMD2(0.51, 0.35),
            radius: initial + length * sign * fraction, at: start + fraction * 0.54)
          {
            handleGesture(event)
          }
          let delay = start + (Double(i) + 1) * 0.015 - CACurrentMediaTime()
          if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
        }
        if let event = recognizer.end() { handleGesture(event) }
      }
      print("READY", launcher.windowNumber, "mode", mode, screen.frame, deck.motion)
      if mode != "cold" { prepareGestureSurface() }
      await wait(mode == "idle" ? 2600 : 1020)
      if mode == "idle" {
        mark("contact")
        prepareGestureSurface()
        await wait(65)
      }
      if mode.hasSuffix("pinch") {
        mark("partial")
        await pinch(.inward, cancel: true)
        await wait(290)
        mark("inward")
        await pinch(.inward)
        await wait(440)
        mark("outward")
        await pinch(.outward)
        await wait(360)
        mark("flick")
        handlePinch(.inward)
        await wait(470)
        mark("spread")
        handlePinch(.outward)
        await wait(460)
      } else {
        mark("open")
        show()
        mark("show-returned")
        await wait(610)
        if mode == "blur" {
          mark("warm")
          changeColors(true)
          await wait(480)
          mark("scrub")
          handleGesture(.change(.outward, 0.55))
          await wait(380)
          handleGesture(.cancel)
          await wait(290)
        } else {
          mark("folder")
          deck.openFolder(DefaultPlacement.otherID)
          mark("folder-returned")
          await wait(755)
          print("OPEN", deck.folder == DefaultPlacement.otherID)
          mark("outside")
          deck.escape()
          await wait(570)
          print("HOME", deck.folder == nil && deck.shown)
          mark("folder2")
          deck.openFolder(DefaultPlacement.otherID)
          await wait(595)
          mark("outside2")
          deck.escape()
          await wait(475)
          if deck.count > 1 {
            mark("dot")
            deck.changePage(1, animated: false)
            await wait(325)
            print("DOT", deck.current == 1)
          }
        }
        mark("close")
        deck.escape()
        await wait(475)
        print("CLOSED", !deck.shown && !launcher.isVisible)
      }
      mark("finished")
      backdrop.orderOut(nil)
      NSApp.terminate(nil)
    }
  }
#endif
