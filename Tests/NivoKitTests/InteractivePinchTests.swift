import Testing

@testable import NivoKit

private struct Hand {
  private var time = 1.0
  var pinch = Pinch()
  var events: [Pinch.Event] = []
  @discardableResult
  mutating func move(_ radius: Double, _ drift: Double = 0, dt: Double = 1.0 / 60) -> Pinch.Event? {
    time += dt
    let event = pinch.update(center: .init(0.5 + drift, 0.37), radius: radius, at: time)
    if let event { events.append(event) }
    return event
  }
  var positions: [Double] {
    events.compactMap {
      if case .change(_, let fraction) = $0 { return fraction }
      return nil
    }
  }
}

@Test func slowPinchScrubsAndCanHold() {
  var h = Hand()
  for i in 0...17 { h.move(0.26 - Double(i) * 0.004) }
  #expect(h.positions.count > 10)
  #expect(h.positions == h.positions.sorted())
  #expect(
    h.events.allSatisfy {
      if case .change(.inward, _) = $0 { return true }
      return false
    })
  for _ in 0..<110 { h.move(0.192) }
  #expect(h.positions.last.map { (0.40...0.50).contains($0) } == true)
  #expect(h.pinch.end() == .commit(.inward))
  #expect(h.pinch.end() == nil)
}

@Test func partialSpreadCancelsAtLift() {
  var h = Hand()
  for i in 0...10 { h.move(0.13 + Double(i) * 0.003) }
  #expect(h.positions.count > 3)
  #expect(h.pinch.end() == .cancel)
  #expect(h.pinch.end() == nil)
}

@Test func slowSpreadReversesBeforeCommitting() {
  var h = Hand()
  for i in 0...20 { h.move(0.12 + Double(i) * 0.003) }
  let peak = h.positions.last ?? 0
  for i in (6...19).reversed() { h.move(0.12 + Double(i) * 0.003) }
  #expect(peak > 0.5)
  #expect((h.positions.last ?? 1) < 0.09)
  #expect(h.pinch.end() == .cancel)
}

@Test func briefInwardAndOutwardCommitWithoutLift() {
  var h = Hand()
  for i in 0...7 { h.move(0.25 - Double(i) * 0.02) }
  for i in 1...7 { h.move(0.11 + Double(i) * 0.02) }
  #expect(
    h.events.filter {
      if case .commit = $0 { return true }
      return false
    } == [.commit(.inward), .commit(.outward)])
  #expect(h.pinch.end() == nil)
}

@Test func swipeDoesNotFlashTheLauncher() {
  var h = Hand()
  for i in 0...24 { h.move(0.21 - Double(i) * 0.004, Double(i) * 0.012) }
  #expect(h.events.isEmpty)
  #expect(h.pinch.end() == nil)
}

@Test func incompleteContactStreamReleasesPreview() {
  var h = Hand()
  for i in 0...12 { h.move(0.26 - Double(i) * 0.0025) }
  #expect(!h.positions.isEmpty)
  #expect(h.move(0.17, dt: 0.28) == .cancel)
  #expect(h.pinch.end() == nil)
}

@Test func liftAndReconnectClearAllContactState() {
  var h = Hand()
  for i in 0...12 { h.move(0.24 - Double(i) * 0.003) }
  #expect(h.move(.nan) == .cancel)
  #expect(h.move(0.122) == nil)
  h.pinch.clear()
  #expect(h.move(0.30) == nil)
  #expect(h.pinch.end() == nil)
}
