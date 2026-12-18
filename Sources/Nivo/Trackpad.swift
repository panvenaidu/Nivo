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

// A queued gesture belongs only to the connection that recognized it.
private nonisolated let pinchState = Mutex<(pinch: Pinch, session: UUID?)>((Pinch(), nil))
private nonisolated func receiveFrame(
  _ device: Device?, _ bytes: UnsafeRawPointer?, _ count: Int32, _ time: Double, _ frame: Int32
) {
  guard count == 4, let bytes, time.isFinite else {
    if count < 3 { pinchState.withLock { $0.pinch.clear() } }
    return
  }
  guard let session = pinchState.withLock({ $0.session }) else { return }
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
    else { return }
    let p = SIMD2<Double>(x, y * 0.68)
    total += p
    sumSquares += (p * p).sum()
  }
  let center = total / 4
  let spread = max(0, sumSquares / 4 - (center * center).sum()).squareRoot()
  let result = pinchState.withLock { state -> Pinch.Result? in
    guard state.session == session else { return nil }
    return state.pinch.feed(center: center, radius: spread, at: time)
  }
  guard let result else { return }
  Task { @MainActor in
    guard pinchState.withLock({ $0.session == session }),
      let owner = NSApp.delegate as? Runner, owner.deck.prefs.pinch,
      owner.trackpad.active, owner.settings?.isVisible != true
    else { return }
    if result == .inward && !owner.deck.shown { owner.show() }
    if result == .outward && owner.deck.shown { owner.dismiss() }
  }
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
    pinchState.withLock { $0 = (Pinch(), UUID()) }
    return true
  }
  func disable() {
    guard let current = connection else { return }
    pinchState.withLock { $0 = (Pinch(), nil) }
    connection = nil
    current.close()
  }
}
