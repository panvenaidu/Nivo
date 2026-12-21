import AppKit
import NivoKit
import Synchronization

// Optional, local-only integration. macOS has no stable public four-contact
// global gesture API. Do not open a device or load this framework by default.
// The native callback computes a transient radius and drops the frame.
// See README for ABI references and compatibility limits.
private typealias Device = UnsafeMutableRawPointer
private typealias Frame = @convention(c) (Device?, UnsafeRawPointer?, Int32, Double, Int32) -> Void
private typealias Connection = @convention(c) (Device, Frame) -> Void
private typealias Start = @convention(c) (Device, Int32) -> Int32
private typealias Stop = @convention(c) (Device) -> Int32
private typealias IsActive = @convention(c) (Device) -> Bool
private typealias Create = @convention(c) () -> Device?
private typealias Release = @convention(c) (Device) -> Void

// Move only aggregate gesture updates to the main actor. If the display is
// busy, replace a pending position. Never discard a reversal or a lift.
private nonisolated struct ConnectionState: Sendable {
  var pinch = Pinch()
  var session: UUID?
  var fourContacts = false
  var pending: [Pinch.Event] = []
}
private nonisolated let pinchState = Mutex(ConnectionState())

private nonisolated func updatePinch(
  _ session: UUID, ended: Bool = false, with next: (inout Pinch) -> Pinch.Event?
) {
  let wake = pinchState.withLock { state in
    guard state.session == session else { return false }
    if ended {
      guard state.fourContacts else { return false }
      state.fourContacts = false
    } else if !state.fourContacts {
      state.fourContacts = true
      // Stage an invisible first page while establishing the hand pose.
      DispatchQueue.main.async {
        guard pinchState.withLock({ $0.session == session && $0.fourContacts }),
          let owner = NSApp.delegate as? Runner, owner.trackpad.active
        else { return }
        owner.prepareGestureSurface()
      }
    }
    guard let event = next(&state.pinch) else { return false }
    if case .change(let direction, _) = event, case .change(direction, _) = state.pending.last {
      state.pending[state.pending.endIndex - 1] = event
      return false
    }
    state.pending.append(event)
    return state.pending.count == 1
  }
  guard wake else { return }
  DispatchQueue.main.async {
    let batch: [Pinch.Event] = pinchState.withLock { state in
      guard state.session == session else { return [] }
      defer { state.pending.removeAll(keepingCapacity: true) }
      return state.pending
    }
    guard !batch.isEmpty, let owner = NSApp.delegate as? Runner, owner.trackpad.active else {
      return
    }
    for event in batch { owner.handleGesture(event) }
  }
}

private nonisolated func receiveFrame(
  _ device: Device?, _ bytes: UnsafeRawPointer?, _ count: Int32, _ time: Double, _ frame: Int32
) {
  guard let session = pinchState.withLock({ $0.session }) else { return }
  guard count == 4, let bytes, time.isFinite else {
    // Lifting just the thumb ends a four-contact gesture too.
    updatePinch(session, ended: true) { $0.end() }
    return
  }
  var total = SIMD2<Double>.zero
  var sumSquares = 0.0
  for i in 0..<4 {
    let contact = bytes.advanced(by: 96 * i)
    let stamp = contact.loadUnaligned(fromByteOffset: 8, as: Double.self)
    let phase = contact.loadUnaligned(fromByteOffset: 20, as: Int32.self)
    let x = Double(contact.loadUnaligned(fromByteOffset: 32, as: Float.self))
    let y = Double(contact.loadUnaligned(fromByteOffset: 36, as: Float.self))
    guard abs(stamp - time) < 1, phase == 3 || phase == 4,
      (-0.05...1.05).contains(x), (-0.05...1.05).contains(y)
    else {
      if phase > 4 { updatePinch(session, ended: true) { $0.end() } }
      return
    }
    let p = SIMD2<Double>(x, y * 0.68)
    total += p
    sumSquares += (p * p).sum()
  }
  let center = total / 4
  let spread = max(0, sumSquares / 4 - (center * center).sum()).squareRoot()
  updatePinch(session) { $0.update(center: center, radius: spread, at: time) }
}
final class Trackpad: PinchDevice {
  private var connection: (running: () -> Bool, close: () -> Void)?
  var active: Bool { connection?.running() == true }
  private static let library = dlopen(
    "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",
    RTLD_NOW | RTLD_LOCAL)
  func enable() -> Bool {
    if active { return true }
    disable()
    guard let lib = Self.library else { return false }
    func symbol<T>(_ name: String, _ type: T.Type) -> T? {
      guard let address = dlsym(lib, name) else { return nil }
      return unsafeBitCast(address, to: T.self)
    }
    guard let create = symbol("MTDeviceCreateDefault", Create.self),
      let release = symbol("MTDeviceRelease", Release.self),
      let register = symbol("MTRegisterContactFrameCallback", Connection.self),
      let unregister = symbol("MTUnregisterContactFrameCallback", Connection.self),
      let start = symbol("MTDeviceStart", Start.self),
      let stop = symbol("MTDeviceStop", Stop.self),
      let running = symbol("MTDeviceIsRunning", IsActive.self),
      let device = create()
    else { return false }
    register(device, receiveFrame)
    _ = start(device, 0)
    connection = (
      running: { running(device) },
      close: {
        unregister(device, receiveFrame)
        _ = stop(device)
        release(device)
      }
    )
    guard active else {
      disable()
      return false
    }
    pinchState.withLock { $0 = ConnectionState(session: UUID()) }
    return true
  }
  func disable() {
    guard let current = connection else { return }
    pinchState.withLock { $0 = ConnectionState() }
    connection = nil
    current.close()
  }
}
