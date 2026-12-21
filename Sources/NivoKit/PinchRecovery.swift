import Foundation

@MainActor
package protocol PinchDevice: AnyObject {
  var active: Bool { get }
  func enable() -> Bool
  func disable()
}

/// Owns a single connection attempt and its follow-up checks. A trackpad can
/// become available later than the display, or drop out just after startup.
@MainActor
package final class PinchRecovery {
  private let device: any PinchDevice
  private let reportError: (Bool) -> Void
  private let pause: @MainActor (Duration) async throws -> Void
  private(set) var recovery: Task<Void, Never>?
  private var enabled = false

  package init(
    device: any PinchDevice,
    pause: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
    reportError: @escaping (Bool) -> Void
  ) {
    self.device = device
    self.pause = pause
    self.reportError = reportError
  }

  package func stop() {
    enabled = false
    recovery?.cancel()
    recovery = nil
    device.disable()
    reportError(false)
  }

  /// Catch a disconnect that happens after the initial post-wake checks.
  /// Health checks cannot revive a stream that was explicitly stopped.
  @discardableResult
  package func recoverIfDisconnected() -> Bool {
    guard enabled, recovery == nil, !device.active else { return false }
    start()
    return true
  }

  package func start(afterWake: Bool = false) {
    // Even a device reporting "running" can be the old, silent handle.
    stop()
    enabled = true
    recovery = Task { [weak self, device, pause, reportError] in
      var delay: Duration = afterWake ? .milliseconds(120) : .zero
      var retry: Duration = .milliseconds(250)
      var checks = 0
      while !Task.isCancelled {
        // Coalesce overlapping system, screen and session wake notifications.
        if delay > .zero {
          do { try await pause(delay) } catch { return }
          guard !Task.isCancelled else { return }
        }
        if device.active {
          checks += 1
          if checks == 2 {
            self?.recovery = nil
            return
          }
          delay = .seconds(3)
          continue
        }
        checks = 0
        let connected = device.enable()
        reportError(!connected)
        if connected {
          delay = .seconds(1)
          retry = .milliseconds(250)
        } else {
          delay = retry
          retry = min(retry * 2, .seconds(30))
        }
      }
    }
  }
}
