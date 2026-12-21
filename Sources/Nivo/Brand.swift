import AppKit

enum Brand {
  // Use a high-contrast template in the menu bar so macOS can tint it
  // independently of the full-color app icon.
  static let menuIcon: NSImage = {
    let image = NSImage(size: NSSize(width: 16, height: 16), flipped: true) { _ in
      NSColor.black.setFill()
      for y in [0, 6, 12] {
        for x in [0, 6, 12] {
          let tile = NSRect(x: x, y: y, width: 4, height: 4)
          NSBezierPath(roundedRect: tile, xRadius: 1.25, yRadius: 1.25).fill()
        }
      }
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "Nivo"
    return image
  }()
}
