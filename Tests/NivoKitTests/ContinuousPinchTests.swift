import Testing

@testable import NivoKit

private struct Trace {
  var recognizer = Pinch()
  var time = 1.0
  var events: [Pinch.Result] = []

  mutating func point(_ radius: Double, dx: Double = 0, dy: Double = 0, dt: Double = 0.01) {
    time += dt
    if let event = recognizer.feed(center: SIMD2(0.44 + dx, 0.33 + dy), radius: radius, at: time) {
      events.append(event)
    }
  }

  mutating func ramp(_ a: Double, _ b: Double, steps: Int) {
    for tick in 0...steps {
      let f = Double(tick) / Double(steps)
      point(a + (b - a) * f, dx: 0.018 * f, dy: 0.011 * f)
    }
  }
}

@Test func alternatingPinchesWithoutLifting() {
  var t = Trace()
  for _ in 0..<10 {
    t.ramp(0.28, 0.11, steps: 12)
    t.ramp(0.11, 0.28, steps: 12)
  }
  #expect(t.events == Array(repeating: [Pinch.Result.inward, .outward], count: 10).flatMap { $0 })
}

@Test func quickPinchesAfterLift() {
  var t = Trace()
  for _ in 0..<12 {
    t.recognizer.clear()
    t.ramp(0.23, 0.10, steps: 5)
    t.recognizer.clear()
    t.ramp(0.10, 0.23, steps: 5)
  }
  #expect(t.events == Array(repeating: [Pinch.Result.inward, .outward], count: 12).flatMap { $0 })
}

@Test func quickPinchWithUnevenSpeedAtLowSampleRate() {
  // A 50 ms gesture may arrive in just three intervals. The middle one
  // carries most of the travel as the hand accelerates and then slows.
  var t = Trace()
  let radius = [0.29, 0.246, 0.159, 0.115]
  for _ in 0..<5 {
    for r in radius { t.point(r, dt: 1.0 / 60) }
    for r in radius.reversed() { t.point(r, dt: 1.0 / 60) }
  }
  #expect(t.events == Array(repeating: [Pinch.Result.inward, .outward], count: 5).flatMap { $0 })
}

@Test func restingThenPinching() {
  var t = Trace()
  for _ in 0..<155 { t.point(0.265) }
  t.ramp(0.265, 0.13, steps: 14)
  for _ in 0..<140 { t.point(0.13) }
  t.ramp(0.13, 0.26, steps: 15)
  #expect(t.events == [.inward, .outward])
}

@Test func restartsAcrossMissingLiftFrame() {
  for gap in [0.012, 0.05, 0.10] {
    var t = Trace()
    for _ in 0..<4 {
      t.ramp(0.29, 0.11, steps: 10)
      // Four contacts reappear far apart, without a sample showing the lift.
      t.time += gap
    }
    #expect(t.events == [.inward, .inward, .inward, .inward])
  }
}

@Test func duplicateFrameCannotReverseOrCancelAPinch() {
  var t = Trace()
  t.point(0.26)
  t.point(0.24)
  t.point(0.22)
  t.point(0.32, dt: 0)
  t.point(0.18)
  t.point(0.28, dt: 0)
  t.point(0.14)
  #expect(t.events == [.inward])
}

@Test func settlingDoesNotToggleOrRepeat() {
  var t = Trace()
  t.ramp(0.31, 0.13, steps: 17)
  for _ in 0..<5 {
    t.ramp(0.13, 0.162, steps: 10)
    t.ramp(0.162, 0.127, steps: 10)
  }
  t.ramp(0.127, 0.067, steps: 10)
  #expect(t.events == [.inward])
}

@Test func parallelSwipesAndNoiseStayQuiet() {
  var t = Trace()
  for s in [-1.0, 1.0] {
    t.recognizer.clear()
    for i in 0...20 {
      let f = Double(i) / 20
      t.point(0.21 + f * 0.09, dx: 0.24 * s * f, dy: 0.03 * f)
    }
  }
  t.recognizer.clear()
  for i in 0...300 { t.point(0.165 + Double(i % 4) * 0.004, dx: Double(i % 8) * 0.003) }
  #expect(t.events.isEmpty)
}

@Test func gapsAndDiscontinuousFramesAreNotGestures() {
  var t = Trace()
  t.point(0.30)
  t.point(0.08, dt: 0.20)
  t.point(0.08)
  t.point(0.31, dt: 0.008)
  t.point(0.31, dt: 0.10)
  t.point(0.05, dt: -0.1)
  t.point(0.05, dt: 0.10)
  #expect(t.events.isEmpty)
}
