import Foundation

/// Consumes only a center and radius per frame. A parallel desktop swipe
/// moves the center, while a pinch changes the radius around a stable point.
public struct Pinch: Sendable {
  public enum Result: Sendable { case inward, outward }
  private var origin: SIMD2<Double> = .zero
  private var startRadius = 0.0
  private var began = 0.0
  private var last = 0.0
  private var spent = false
  public init() {}
  public mutating func clear() { self = Pinch() }
  public mutating func feed(center: SIMD2<Double>, radius: Double, at time: Double) -> Result? {
    if time <= last || time - last > 0.15 { clear() }
    last = time
    guard !spent, radius.isFinite, (0.015...0.62).contains(radius) else { return nil }
    if startRadius == 0 {
      origin = center
      startRadius = radius
      began = time
      return nil
    }
    let displacement = center - origin
    let drift = (displacement * displacement).sum().squareRoot()
    if time - began > 0.95 || drift > 0.125 {
      spent = true
      return nil
    }
    let delta = radius - startRadius
    guard time - began > 0.065, abs(delta) > max(0.052, startRadius * 0.29),
      drift < abs(delta) * 1.28
    else { return nil }
    spent = true
    return delta < 0 ? .inward : .outward
  }
}
