// This tiny test target records one successful system launch, then exits.
import AppKit

class Probe: NSObject, NSApplicationDelegate {
  func applicationDidFinishLaunching(_ notification: Notification) {
    let out = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("opened.txt")
    try? Data("opened".utf8).write(to: out, options: .atomic)
    NSApp.terminate(nil)
  }
}
let app = NSApplication.shared
let probe = Probe()
app.delegate = probe
app.setActivationPolicy(.accessory)
app.run()
