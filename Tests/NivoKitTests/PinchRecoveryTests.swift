import Foundation
import Testing

@testable import NivoKit

@MainActor
private final class FakeTrackpad: PinchDevice {
  var active = false
  var attempts = 0
  var closes = 0
  var failures = 0
  var delays: [Duration] = []
  var error = false
  var duringWait: () -> Void = {}

  func enable() -> Bool {
    #expect(!active)
    attempts += 1
    active = attempts > failures
    return active
  }
  func disable() {
    if active { closes += 1 }
    active = false
  }
  func makeRecovery() -> PinchRecovery {
    PinchRecovery(
      device: self,
      pause: { delay in
        self.delays.append(delay)
        guard self.delays.count < 25 else {
          Issue.record("Recovery did not settle")
          throw CancellationError()
        }
        self.duringWait()
      },
      reportError: { self.error = $0 })
  }
}

@Test @MainActor func lateTrackpadAfterWake() async {
  let pad = FakeTrackpad()
  pad.failures = 10
  let recovery = pad.makeRecovery()
  recovery.start(afterWake: true)
  await recovery.recovery?.value
  #expect(pad.attempts == 11)
  #expect(pad.active && !pad.error)
  #expect(
    pad.delays == [
      .milliseconds(120), .milliseconds(250), .milliseconds(500), .seconds(1),
      .seconds(2), .seconds(4), .seconds(8), .seconds(16), .seconds(30),
      .seconds(30), .seconds(30), .seconds(1), .seconds(3),
    ])
}

@Test @MainActor func staleHandleAndOverlappingWakes() async {
  let pad = FakeTrackpad()
  let recovery = pad.makeRecovery()
  recovery.start()
  await recovery.recovery?.value
  #expect(pad.active && pad.attempts == 1)
  for _ in 0..<3 { recovery.start(afterWake: true) }
  await recovery.recovery?.value
  #expect(pad.active && pad.attempts == 2 && pad.closes == 1)
  recovery.stop()
  recovery.stop()
  #expect(!pad.active && pad.closes == 2)
}

@Test @MainActor func trackpadDropsShortlyAfterConnecting() async {
  let pad = FakeTrackpad()
  pad.duringWait = { [weak pad] in
    if pad?.delays.count == 2 { pad?.active = false }
  }
  let recovery = pad.makeRecovery()
  recovery.start()
  await recovery.recovery?.value
  #expect(pad.active && pad.attempts == 2)
  #expect(pad.delays == [.seconds(1), .seconds(3), .seconds(1), .seconds(3)])
}

@Test @MainActor func disablingPinchCancelsPendingRetry() async {
  let pad = FakeTrackpad()
  pad.failures = 1
  let recovery = pad.makeRecovery()
  pad.duringWait = { [weak recovery, weak pad] in
    #expect(pad?.error == true)
    recovery?.stop()
  }
  recovery.start()
  await recovery.recovery?.value
  #expect(!pad.active && !pad.error && pad.attempts == 1)
  pad.duringWait = {}
  recovery.start(afterWake: true)
  let pending = recovery.recovery
  recovery.stop()
  await pending?.value
  #expect(!pad.active && pad.attempts == 1)
}

@Test @MainActor func disconnectedLongAfterWake() async {
  let pad = FakeTrackpad()
  let recovery = pad.makeRecovery()
  #expect(!recovery.recoverIfDisconnected())
  recovery.start()
  #expect(!recovery.recoverIfDisconnected())
  await recovery.recovery?.value
  #expect(!recovery.recoverIfDisconnected())
  pad.active = false
  #expect(recovery.recoverIfDisconnected())
  #expect(!recovery.recoverIfDisconnected())
  await recovery.recovery?.value
  #expect(pad.active && pad.attempts == 2)
  recovery.stop()
  #expect(!recovery.recoverIfDisconnected())
}
