import AppKit
import SwiftUI

/// Geometry in a plane uses the same top-left origin as the SwiftUI grid.
private final class Plane: NSView {
  override var isFlipped: Bool { true }
  override init(frame: CGRect) {
    super.init(frame: frame)
    wantsLayer = true
  }
  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }
}

/// Animate just the inactive grid. Its rendering is separate from the panel,
/// which uses the same timing curve but has its own transform and hit testing.
@Observable
private final class HomeEffect {
  var radius: CGFloat = 0
  var motion: Animation?
}

private struct HomeGrid: View {
  let deck: Deck
  let effect: HomeEffect
  var body: some View {
    // Scope animation to the blur. Changing the folder no longer forces
    // an extra layout pass on the entire home grid during the click.
    Launcher(deck: deck).animation(effect.motion) { home in
      home.blur(radius: effect.radius)
    }
  }
}

/// macOS composites the live backdrop. Only launcher controls are scaled or
/// rasterized. We never need to read the desktop image or capture the screen.
final class LauncherSurface: NSView {
  private let deck: Deck
  private let blur = NSVisualEffectView()
  private let grid = Plane()
  private let effect = HomeEffect()
  private var panel: Plane?
  private var shade: Plane?
  private var heading: NSHostingView<FolderHeading>?
  private var folderGeneration = 0
  private(set) var closingFolder = false
  private let key = "launcherTransition"
  private var tracking = false
  override var isFlipped: Bool { true }

  init(deck: Deck, size: CGSize) {
    self.deck = deck
    super.init(frame: CGRect(origin: .zero, size: size))
    wantsLayer = true
    blur.blendingMode = .behindWindow
    blur.state = .active
    blur.material = .hudWindow
    blur.appearance = NSAppearance(named: .darkAqua)
    attach(blur, to: self)
    updateBackdrop()
    let sky = NSHostingView(rootView: Sky(deck: deck))
    let icons = NSHostingView(rootView: HomeGrid(deck: deck, effect: effect))
    sky.sizingOptions = []
    icons.sizingOptions = []
    attach(sky, to: self)
    attach(grid, to: self)
    attach(icons, to: grid)
    deck.folderChanged = { [weak self] id in self?.presentFolder(id) }
    deck.closeFolder = { [weak self] in self?.closeFolder() ?? false }
    if let id = deck.folder { presentFolder(id) }
  }
  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  private func attach(_ view: NSView, to parent: NSView) {
    view.frame = parent.bounds
    view.autoresizingMask = [.width, .height]
    parent.addSubview(view)
  }

  func updateBackdrop() {
    blur.isHidden =
      deck.prefs.backdrop != .desktop
      || NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
  }

  var progress: Float {
    guard let layer else { return 0 }
    if !tracking, layer.animation(forKey: key) != nil, let visible = layer.presentation() {
      return visible.opacity
    }
    return layer.opacity
  }

  private func transform(_ progress: Float) -> CATransform3D {
    guard deck.prefs.flyIn, let content = grid.layer else { return CATransform3DIdentity }
    let factor = 1 + CGFloat(1 - progress) * (LauncherStyle.expansion - 1)
    let dx = (0.5 - content.anchorPoint.x) * content.bounds.width
    let dy = (0.5 - content.anchorPoint.y) * content.bounds.height
    var value = CATransform3DMakeScale(factor, factor, 1)
    value.m41 = dx * (1 - factor)
    value.m42 = dy * (1 - factor)
    return value
  }

  private func animate(
    _ layer: CALayer, _ property: String, from: Any, to: Any, duration: Double,
    delay: Double = 0, curve: CAMediaTimingFunction = CAMediaTimingFunction(name: .easeOut)
  ) {
    guard duration > 0 else { return }
    let animation = CABasicAnimation(keyPath: property)
    animation.fromValue = from
    animation.toValue = to
    let hz = Float(max(1, window?.screen?.maximumFramesPerSecond ?? 60))
    animation.preferredFrameRateRange = CAFrameRateRange(
      minimum: min(60, hz), maximum: hz, preferred: hz)
    animation.duration = duration
    animation.timingFunction = curve
    if delay > 0 {
      animation.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
      animation.fillMode = .backwards
    }
    layer.add(animation, forKey: key)
  }

  /// Set one absolute sample without queuing an animation for each finger frame.
  func scrub(to value: Float) {
    guard let surface = layer, let content = grid.layer else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    if !tracking {
      surface.removeAnimation(forKey: key)
      content.removeAnimation(forKey: key)
      tracking = true
    }
    surface.opacity = min(1, max(0, value))
    content.transform = transform(surface.opacity)
  }

  /// A finger lift uses the last direct sample. A reversal during automatic
  /// motion starts from the presentation layer, including its current zoom.
  @discardableResult
  func transition(open: Bool, animated: Bool, fromHidden: Bool = false) -> Double {
    guard let surface = layer, let content = grid.layer else { return 0 }
    let start: Float = fromHidden ? 0 : progress
    let end: Float = open ? 1 : 0
    let interval = open ? LauncherStyle.openTime : LauncherStyle.closeTime
    let duration = animated ? interval * Double(abs(start - end)) : 0
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    tracking = false
    surface.removeAnimation(forKey: key)
    content.removeAnimation(forKey: key)
    surface.opacity = end
    content.transform = CATransform3DIdentity
    guard duration > 0 else { return 0 }
    if deck.prefs.flyIn {
      // The pages are already composited. An extra full-screen texture here
      // would delay the first frame of a flick or a cold open.
      animate(content, "transform", from: transform(start), to: transform(end), duration: duration)
    }
    animate(surface, "opacity", from: start, to: end, duration: duration)
    return duration
  }

  override func layout() {
    super.layout()
    layoutHeading()
  }

  private func layoutHeading() {
    guard let heading, let id = deck.folder else { return }
    let geometry = Grid(bounds.size, deck: deck, folder: true)
    let box = geometry.enclosure
    let inset = 37 * geometry.scale
    let height = max(48, 72 * geometry.scale)
    if geometry.scale != heading.rootView.scale {
      heading.rootView = FolderHeading(deck: deck, id: id, scale: geometry.scale)
    }
    let frame = CGRect(
      x: box.minX + inset, y: geometry.headerY - height / 2,
      width: box.width - 2 * inset, height: height)
    if frame != heading.frame { heading.frame = frame }
  }

  private func presentFolder(_ id: String?) {
    folderGeneration &+= 1
    closingFolder = false
    panel?.removeFromSuperview()
    shade?.removeFromSuperview()
    heading?.removeFromSuperview()
    panel = nil
    shade = nil
    heading = nil
    guard let id else {
      effect.motion = nil
      effect.radius = 0
      return
    }
    let tint = Plane()
    shade = tint
    attach(tint, to: grid)
    tint.layer?.backgroundColor =
      NSColor(
        srgbRed: 0.16, green: 0.16, blue: 0.17,
        alpha: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 0.72 : 0.25
      ).cgColor
    let container = Plane()
    panel = container
    attach(container, to: grid)
    let icons = NSHostingView(rootView: Launcher(deck: deck, panel: true))
    icons.sizingOptions = []
    attach(icons, to: container)
    let title = NSHostingView(
      rootView: FolderHeading(
        deck: deck, id: id,
        scale: Grid(bounds.size, deck: deck, folder: true).scale))
    title.sizingOptions = []
    title.wantsLayer = true
    heading = title
    grid.addSubview(title)
    layoutHeading()
    moveFolder(id, opening: true)
  }

  private func closeFolder() -> Bool {
    if closingFolder { return true }
    guard let id = deck.folder, panel != nil, deck.motion else { return false }
    closingFolder = true
    folderGeneration &+= 1
    moveFolder(id, opening: false)
    return true
  }

  /// Transform one fully laid out panel. Keep the source cell masked until
  /// the return completes, including when the user cancels half way through.
  private func moveFolder(_ id: String, opening: Bool) {
    guard let card = panel?.layer, let dim = shade?.layer,
      let title = heading?.layer
    else {
      if !opening { finishFolderClose() }
      return
    }
    let homeGrid = Grid(bounds.size, deck: deck, folder: false)
    let box = Grid(bounds.size, deck: deck, folder: true).enclosure
    let slot = deck.slots(deck.page, home: true).firstIndex(of: id)
    let origin = slot.map { homeGrid.center($0) } ?? CGPoint(x: box.midX, y: box.midY + 14)
    let scale = homeGrid.edge / box.width
    let ax = card.anchorPoint.x * card.bounds.width
    let ay = card.anchorPoint.y * card.bounds.height
    var folded = CATransform3DMakeScale(scale, scale, 1)
    folded.m41 = origin.x - ax + (ax - box.midX) * scale
    folded.m42 = origin.y - 14 - ay + (ay - box.midY) * scale
    let start = opening ? folded : (card.presentation()?.transform ?? card.transform)
    let end = opening ? CATransform3DIdentity : folded
    let fraction = opening ? 1 : min(1, max(0.12, (start.m11 - scale) / (1 - scale)))
    let duration =
      deck.motion
      ? (opening ? LauncherStyle.folderOpenTime : LauncherStyle.folderCloseTime) * fraction : 0
    let curve =
      opening
      ? CAMediaTimingFunction(controlPoints: 0.18, 0.76, 0.25, 1)
      : CAMediaTimingFunction(controlPoints: 0.18, 0.43, 0.38, 1)
    let alpha: Float = opening ? 1 : 0
    let shadeStart: Float = opening ? 0 : (dim.presentation()?.opacity ?? dim.opacity)
    let titleStart: Float = opening ? 0 : (title.presentation()?.opacity ?? title.opacity)
    let blur: Animation =
      opening
      ? .timingCurve(0.18, 0.76, 0.25, 1, duration: duration)
      : .timingCurve(0.18, 0.43, 0.38, 1, duration: duration)
    effect.motion = duration > 0 ? blur : nil
    effect.radius = opening ? 12.5 * homeGrid.scale : 0
    let active = folderGeneration
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    for layer in [dim, card, title] { layer.removeAnimation(forKey: key) }
    card.transform = end
    dim.opacity = alpha
    title.opacity = alpha
    guard duration > 0 else {
      if !opening { finishFolderClose() }
      return
    }
    CATransaction.setCompletionBlock { [weak self] in
      Task { @MainActor in
        guard let self, self.folderGeneration == active else { return }
        if !opening { self.finishFolderClose() }
      }
    }
    animate(card, "transform", from: start, to: end, duration: duration, curve: curve)
    animate(dim, "opacity", from: shadeStart, to: alpha, duration: duration, curve: curve)
    animate(
      title, "opacity", from: titleStart, to: alpha,
      duration: min(duration, opening ? 0.15 : 0.08), delay: opening ? 0.10 : 0)
  }

  private func finishFolderClose() {
    guard closingFolder, window?.contentView === self else { return }
    deck.clearModes()
    deck.refreshToken += 1
  }
}
