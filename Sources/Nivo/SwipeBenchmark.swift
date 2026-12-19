#if NIVO_SELFTEST
  import AppKit
  import NivoKit
  import QuartzCore
  import os

  /// Drives the actual scroll handler once per display tick, without registering
  /// a hotkey or writing to the personal library. A delayed callback measures
  /// main-thread pacing. It cannot tell us which frame reached the panel.
  @MainActor
  final class SwipeBenchmark: NSObject {
    private let window: LauncherWindow
    private let deck: Deck
    private let hz: Int
    private var samples: [Double] = []
    private var work: [Double] = []
    private var step = 0
    private var last = 0.0
    private var cpu: clock_t = 0
    private var passed = 0
    private var first = 0.0
    private var done = false
    private static let targets = [1, 2, 1, 0, 1, 0, 1, 2, 1, 2, 1, 0, 1, 2, 1, 0]
    init(window: LauncherWindow, deck: Deck, screen: NSScreen) {
      self.window = window
      self.deck = deck
      hz = min(60, max(1, screen.maximumFramesPerSecond))
      super.init()
    }

    func run(screen: NSScreen) async {
      let link = screen.displayLink(target: self, selector: #selector(tick(_:)))
      let rate = Float(hz)
      link.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
      link.add(to: .main, forMode: .common)
      defer { link.invalidate() }
      for _ in 0..<250 {
        if done { return }
        try? await Task.sleep(for: .milliseconds(100))
      }
      print("FAIL display link timed out")
      exit(1)
    }

    @objc private func tick(_ link: CADisplayLink) {
      guard !done else { return }
      let now = CACurrentMediaTime()
      if last == 0 {
        first = now
        cpu = clock()
      } else {
        samples.append((now - last) * 1000)
      }
      last = now
      let turn = step / 20
      let frame = step % 20
      if turn == Self.targets.count {
        done = true
        let elapsed = now - first
        let totalCPU = Double(clock() - cpu) / Double(CLOCKS_PER_SEC)
        func quantile(_ values: [Double], _ p: Double) -> Double {
          let sorted = values.sorted()
          return sorted[Int((Double(values.count - 1) * p).rounded())]
        }
        let budget = 1000 / Double(hz)
        let gaps = samples.filter { $0 > 1.5 * budget }.count
        print("BENCH hz=\(hz) events=\(samples.count) correct=\(passed)/\(turn) slow=\(gaps)")
        print(
          String(
            format: "PACING median_ms=%.2f p95_ms=%.2f max_ms=%.2f callbacks_s=%.2f cpu_s=%.2f",
            quantile(samples, 0.5), quantile(samples, 0.95), samples.max()!,
            Double(samples.count) / elapsed, totalCPU))
        guard !work.isEmpty else {
          print("FAIL run loop observer")
          exit(1)
        }
        print(String(format: "RUNLOOP p95_ms=%.2f max_ms=%.2f", quantile(work, 0.95), work.max()!))
        if passed != turn {
          print("FAIL page transitions")
          exit(1)
        }
        return
      }
      let previous = turn == 0 ? 0 : Self.targets[turn - 1]
      let direction: CGFloat = Self.targets[turn] > previous ? -1 : 1
      let deltas: [CGFloat] = [8, 16, 32, 55, 62, 60, 52, 28, 15, 0]
      if frame < deltas.count {
        let phase: NSEvent.Phase = frame == 0 ? .began : frame == 9 ? .ended : .changed
        window.scroll(
          x: direction * deltas[frame], y: 0, phase: phase, momentum: [],
          precise: true, time: now)
      } else if frame == 10 {
        window.scroll(
          x: direction * 32, y: 0, phase: [], momentum: .changed, precise: true, time: now)
      } else if frame == 19 && deck.current == Self.targets[turn] {
        passed += 1
      }
      let completion = CFRunLoopObserverCreateWithHandler(
        nil, CFRunLoopActivity.beforeWaiting.rawValue,
        false, CFIndex.max
      ) { [weak self] _, _ in
        MainActor.assumeIsolated { self?.work.append((CACurrentMediaTime() - now) * 1000) }
      }
      CFRunLoopAddObserver(CFRunLoopGetMain(), completion, .commonModes)
      step += 1
    }
  }

  extension Runner {
    func benchmark(_ list: [InstalledApp]) async {
      guard let screen = pointerScreen else { exit(1) }
      deck.prefs.density = .compact
      deck.prefs.backdrop = .aurora
      deck.forceMotionOff = false
      deck.launchOverride = { _ in }
      deck.apply(list)
      guard deck.motion, deck.count >= 3 else {
        print("SKIP benchmark requires three pages and animations enabled")
        NSApp.terminate(nil)
        return
      }
      if ProcessInfo.processInfo.environment["NIVO_PROFILE"] == "1" {
        // Leave time for Instruments to attach to this isolated process by PID.
        try? await Task.sleep(for: .seconds(3))
      }
      launcher.ignoresMouseEvents = true
      // Keep this measurement window non-interactive and faint so it does not
      // cover the user’s workspace or capture their input.
      launcher.alphaValue = 0.025
      launcher.level = .floating
      launcher.setFrame(screen.frame, display: false)
      deck.shown = true
      deck.visibility = true
      let t = CACurrentMediaTime()
      hostLauncher()
      launcher.orderFrontRegardless()
      let mark = CFRunLoopObserverCreateWithHandler(
        nil, CFRunLoopActivity.beforeWaiting.rawValue,
        false, CFIndex.max
      ) { _, _ in
        print(String(format: "FIRST_COMMIT_MS %.2f", (CACurrentMediaTime() - t) * 1000))
      }
      CFRunLoopAddObserver(CFRunLoopGetMain(), mark, .commonModes)
      try? await Task.sleep(for: .milliseconds(900))
      print("START", deck.count, "pages", deck.layout.pages.map(\.count), "size", screen.frame.size)
      let monitor = SwipeBenchmark(window: launcher, deck: deck, screen: screen)
      let log = OSSignposter(subsystem: "app.nivo.launcher.SelfTest", category: .pointsOfInterest)
      let interval = log.beginInterval("NivoPaging")
      await monitor.run(screen: screen)
      log.endInterval("NivoPaging", interval)
      try? await Task.sleep(for: .milliseconds(350))
      launcher.orderOut(nil)
      NSApp.terminate(nil)
    }
  }
#endif
