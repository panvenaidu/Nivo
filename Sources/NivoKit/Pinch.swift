import Foundation

/// One four-contact sequence. A light movement can be previewed and cancelled.
/// A flick completes early, even when the user keeps the fingers on the glass.
/// Never retain individual touches.
public struct Pinch: Sendable {
  public enum Result: Equatable, Sendable { case inward, outward }
  public enum Event: Equatable, Sendable {
    case change(Result, Double)
    case commit(Result)
    case cancel
  }
  private struct Sample: Sendable {
    var center: SIMD2<Double>
    var radius: Double
    var time: Double
  }
  private struct Preview: Sendable {
    let intent: Result
    let fraction: Double
    let willFinish: Bool
    let lastUpdate: Double
  }
  private var anchor: Sample?
  private var previous: Sample?
  private var direction: Result?
  private var preview: Preview?
  private var swiping = false
  public init() {}
  public mutating func clear() { self = Pinch() }

  /// Discrete interface for clients that only want completed gestures.
  public mutating func feed(center: SIMD2<Double>, radius: Double, at time: Double) -> Result? {
    if case .commit(let result) = update(center: center, radius: radius, at: time) {
      return result
    }
    return nil
  }

  public mutating func end() -> Event? {
    defer { clear() }
    guard let preview else { return nil }
    return preview.willFinish ? .commit(preview.intent) : .cancel
  }

  private mutating func cancelPreview() -> Event? {
    defer { preview = nil }
    return preview == nil ? nil : .cancel
  }

  public mutating func update(center: SIMD2<Double>, radius: Double, at time: Double) -> Event? {
    guard time.isFinite, center.x.isFinite, center.y.isFinite,
      (0.015...0.62).contains(radius)
    else {
      let cancelled = cancelPreview()
      clear()
      return cancelled
    }
    if time == previous?.time { return nil }
    let point = Sample(center: center, radius: radius, time: time)
    defer { previous = point }
    guard let last = previous, let start = anchor else {
      anchor = point
      return nil
    }
    let elapsed = time - last.time
    // A new hand pose can arrive without a lift frame. Do not mistake the
    // jump for a deliberate reversal.
    let allowance = max(0.085, 5.6 * elapsed)
    let maxStep = direction == nil ? allowance : min(0.105, allowance)
    if elapsed < 0 || elapsed > 0.15 || abs(radius - last.radius) > maxStep {
      anchor = point
      direction = nil
      swiping = false
      return cancelPreview()
    }
    let delta = radius - start.radius
    let distance = abs(delta)
    let movement = center - start.center
    let drift = (movement * movement).sum().squareRoot()
    if drift > 0.125 || (preview == nil && drift > max(0.035, distance * 1.65)) {
      swiping = true
    }
    guard !swiping else { return cancelPreview() }
    let age = time - start.time
    // After a commitment track the extreme. Allow one reversal from that
    // point, with a larger dead zone to reject a relaxed thumb.
    if (direction == .inward && delta <= 0) || (direction == .outward && delta >= 0)
      || (age > 0.95 && preview == nil)
    {
      anchor = point
      return cancelPreview()
    }
    let intent: Result = delta < 0 ? .inward : .outward
    let slack = max(direction == nil ? 0.013 : 0.034, start.radius * 0.055)
    if distance < slack * 0.60 || (preview != nil && preview?.intent != intent) {
      if distance < 0.004, age > 0.10 { anchor = point }
      return cancelPreview()
    }
    guard intent != direction, age >= 0.012, distance > slack || preview != nil else { return nil }
    guard drift <= max(0.012, distance * 1.28) else { return cancelPreview() }
    let span =
      intent == .inward
      ? min(0.146, max(0.070, start.radius * 0.51))
      : min(0.140, max(0.105, start.radius * 0.68))
    let progress = min(1, max(0, (distance - slack) / max(0.035, span - slack)))
    let release = max(direction == nil ? 0.040 : 0.054, start.radius * 0.205)
    let speed = distance / age
    let flick = age >= 0.022 && distance >= release && speed >= 0.44
    if flick || progress >= 0.965 {
      direction = intent
      preview = nil
      anchor = point
      return .commit(intent)
    }

    // Ignore tiny sensor changes while a gesture is being held. Emit a
    // periodic update so an interrupted connection can be detected.
    if let p = preview, abs(p.fraction - progress) < 0.002,
      time - p.lastUpdate < 0.125
    {
      return nil
    }
    preview = Preview(
      intent: intent, fraction: progress, willFinish: distance >= release || progress >= 0.50,
      lastUpdate: time)
    return .change(intent, progress)
  }
}
