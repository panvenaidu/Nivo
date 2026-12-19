import Testing

@testable import NivoKit

@Test func swipeFollowsTheFullGestureAndCanReverse() {
  var swipe = PageSwipe()
  swipe.add(x: -110, y: 1, at: 1)
  let first = swipe.translation(page: 1, count: 3, width: 1200)
  swipe.add(x: -160, y: 2, at: 1.03)
  #expect(swipe.translation(page: 1, count: 3, width: 1200) < first)
  swipe.add(x: 270, y: 2, at: 1.07)
  #expect(swipe.translation(page: 1, count: 3, width: 1200) == 0)
  #expect(swipe.destination(page: 1, count: 3, width: 1200, at: 1.08) == 1)
  swipe.add(x: 150, y: 0, at: 1.11)
  #expect(swipe.destination(page: 1, count: 3, width: 1200, at: 1.12) == 0)
}

@Test func horizontalDragIgnoresVerticalJitter() {
  var swipe = PageSwipe()
  swipe.add(x: -20, y: 4, at: 1)
  swipe.add(x: -50, y: 80, at: 1.04)
  swipe.add(x: -55, y: 75, at: 1.10)
  #expect(swipe.destination(page: 1, count: 3, width: 1400, at: 1.12) == 2)
  var vertical = PageSwipe()
  vertical.add(x: 1, y: 60, at: 1)
  vertical.add(x: -100, y: 45, at: 1.03)
  #expect(vertical.destination(page: 1, count: 3, width: 1400, at: 1.05) == 0)
}

@Test func flickVersusSlowAndCancelledSwipe() {
  var swipe = PageSwipe()
  swipe.add(x: -8, y: 1, at: 1)
  swipe.add(x: -24, y: 2, at: 1.02)
  #expect(swipe.destination(page: 0, count: 3, width: 1400, at: 1.03) == 1)
  #expect(swipe.destination(page: 0, count: 3, width: 1400, at: 1.40) == 0)
  swipe.add(x: -100, y: 0, at: 1.45)
  #expect(swipe.destination(page: 0, count: 3, width: 1400, at: 1.46, cancelled: true) == 0)
}

@Test func edgesResistAndClampToOnePage() {
  var swipe = PageSwipe()
  swipe.add(x: -9000, y: 0, at: 1)
  let dx = swipe.translation(page: 2, count: 3, width: 1400)
  #expect(dx < 0 && dx > -180)
  #expect(swipe.translation(page: 0, count: 3, width: 1400) == -1400)
  #expect(swipe.destination(page: 2, count: 3, width: 1400, at: 1.02) == 2)
  #expect(swipe.destination(page: 0, count: 3, width: 1400, at: 1.02) == 1)
  #expect(swipe.translation(page: 0, count: 1, width: 1400) == 0)
}
