import Foundation

/// A four-contact pinch changes the hand's radius more than its center.
/// Keep only the anchor and most recent aggregate, never individual touches.
public struct Pinch: Sendable {
  public enum Result: Sendable { case inward, outward }

  private struct Sample: Sendable {
    var center: SIMD2<Double>
    var radius: Double
    var time: Double
  }
  private var anchor: Sample?
  private var previous: Sample?
  private var direction: Result?
  private var swiping = false
  public init() {}
  public mutating func clear() { self = Pinch() }

  public mutating func feed(center: SIMD2<Double>, radius: Double, at time: Double) -> Result? {
    guard time.isFinite, center.x.isFinite, center.y.isFinite,
      (0.015...0.62).contains(radius)
    else {
      clear()
      return nil
    }
    if time == previous?.time { return nil }
    let point = Sample(center: center, radius: radius, time: time)
    defer { previous = point }
    guard let last = previous, let start = anchor else {
      anchor = point
      return nil
    }
    let elapsed = time - last.time
    // A lift can be missing between two fast gestures. Do not interpret a
    // discontinuous jump back to the starting radius as a reverse pinch.
    // After a match require a continuous reversal, even if several device
    // frames were skipped. An initial gesture can arrive sparsely sampled.
    // Allow a peak step of about 0.093 at 60 Hz for a fast, uneven pinch.
    let allowance = max(0.085, 5.6 * elapsed)
    let maxStep = direction == nil ? allowance : min(0.105, allowance)
    if elapsed < 0 || elapsed > 0.15 || abs(radius - last.radius) > maxStep {
      anchor = point
      direction = nil
      swiping = false
      return nil
    }

    let delta = radius - start.radius
    let movement = center - start.center
    let drift = (movement * movement).sum().squareRoot()
    // A sideways desktop gesture owns these contacts until they lift.
    // Closing fingers at the end of that swipe must not open the grid.
    if drift > 0.125 { swiping = true }
    guard !swiping else { return nil }
    let age = time - start.time
    // Follow the extreme after firing. Continuing in that direction can't
    // fire twice, but a deliberate reversal can fire without lifting.
    if (direction == .inward && delta <= 0) || (direction == .outward && delta >= 0)
      || age > 0.95
    {
      anchor = point
      return nil
    }
    let next: Result = delta < 0 ? .inward : .outward
    let threshold = max(direction == nil ? 0.044 : 0.058, start.radius * 0.23)
    guard next != direction, age >= 0.028, abs(delta) >= threshold,
      drift < abs(delta) * 1.28
    else { return nil }
    anchor = point
    direction = next
    return next
  }
}
