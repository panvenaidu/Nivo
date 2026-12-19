/// One precise scroll gesture moves at most one page. Keep following the
/// fingers until lift, so reversing before release can cancel the move.
package struct PageSwipe {
  private var horizontal: Bool?
  private var delta = 0.0
  private var lastMove: Double?
  private var speed = 0.0

  package init() {}

  package mutating func add(x: Double, y: Double, at time: Double) {
    guard x.isFinite, y.isFinite, time.isFinite else { return }
    if horizontal == nil {
      guard max(abs(x), abs(y)) >= 1 else { return }
      horizontal = abs(x) >= abs(y)
    }
    let movement = horizontal == true ? x : y
    guard movement != 0 else { return }
    if let lastMove, time > lastMove, time - lastMove < 0.10 {
      speed = movement / max(0.005, time - lastMove)
    } else {
      speed = 0
    }
    lastMove = time
    delta += movement
  }

  package func translation(page: Int, count: Int, width: Double) -> Double {
    guard count > 1, width > 0 else { return 0 }
    if (page == 0 && delta > 0) || (page == count - 1 && delta < 0) {
      let resistance = 0.3 * delta
      return resistance / (1 + abs(resistance) / (width * 0.10))
    }
    return max(-width, min(width, delta * 1.45))
  }

  package func destination(
    page: Int, count: Int, width: Double, at time: Double, cancelled: Bool = false
  ) -> Int {
    guard !cancelled, count > 1, let lastMove else { return page }
    let flick = time - lastMove < 0.09 && abs(speed) >= 420 && delta * speed > 0
    let threshold = flick ? 24 : min(68, max(40, width * 0.045))
    guard abs(delta) >= threshold else { return page }
    return max(0, min(count - 1, page + (delta < 0 ? 1 : -1)))
  }
}
