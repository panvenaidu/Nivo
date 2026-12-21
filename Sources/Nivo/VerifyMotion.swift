#if NIVO_SELFTEST
  import AppKit
  import NivoKit

  extension Runner {
    func verifyInteractiveMotion(_ check: (Bool, String) -> Void) async {
      func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
      var surface: LauncherSurface? { launcher.contentView as? LauncherSurface }
      let before = deck.feedbackCount
      let wasReduced = deck.reduceMotion
      deck.reduceMotion = false
      deck.forceMotionOff = false
      deck.prefs.pinch = true
      deck.prefs.motion = true
      deck.prefs.backdrop = .desktop
      prepareGestureSurface()
      await wait(120)
      check(
        !launcher.isVisible && !launcher.isKeyWindow && !deck.shown && surface != nil,
        "Preparing a four-finger touch never orders in the launcher")
      if let effect = surface?.subviews.compactMap({ $0 as? NSVisualEffectView }).first {
        check(
          effect.blendingMode == .behindWindow && effect.state == .active
            && effect.isHidden == NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,
          "Live blur is native, active and respects Reduce Transparency")
      } else {
        check(false, "Missing live background")
      }
      handleGesture(.change(.inward, 0.23))
      await wait(75)
      check(
        !deck.shown && launcher.isVisible && !launcher.isKeyWindow
          && abs((surface?.progress ?? -1) - 0.23) < 0.01, "A partial pinch previews without focus")
      handleGesture(.change(.inward, 0.48))
      check(
        abs((surface?.progress ?? -1) - 0.48) < 0.01,
        "A slow pinch follows finger position without a queued tween")
      func verifyZoom(_ visible: CGFloat, _ description: String) {
        guard let grid = surface?.subviews.last?.layer,
          let background = surface?.subviews.first?.layer
        else {
          check(false, description)
          return
        }
        let expected = 1 + (1 - visible) * 0.05
        let t = grid.transform
        check(
          abs(t.m11 - expected) < 0.0001 && abs(t.m22 - expected) < 0.0001
            && abs(t.m41 - (0.5 - grid.anchorPoint.x) * grid.bounds.width * (1 - expected)) < 0.01
            && abs(t.m42 - (0.5 - grid.anchorPoint.y) * grid.bounds.height * (1 - expected)) < 0.01
            && !grid.shouldRasterize && CATransform3DIsIdentity(background.transform),
          description)
      }
      verifyZoom(0.48, "Pinching in scales the grid about its center over a stationary blur")
      handleGesture(.change(.inward, 0.13))
      verifyZoom(0.13, "Reversing changes zoom and opacity together")
      check(abs((surface?.progress ?? -1) - 0.13) < 0.01, "Pinch direction reverses before lift")
      handleGesture(.cancel)
      await wait(135)
      check(
        !deck.shown && !launcher.isVisible && deck.feedbackCount == before,
        "An aborted pinch leaves no window or haptic")
      handleGesture(.change(.inward, 0.35))
      handleGesture(.commit(.inward))
      await wait(250)
      check(
        deck.shown && launcher.isVisible && deck.feedbackCount == before + 1,
        "A committed pinch opens and gives one haptic")
      handleGesture(.change(.outward, 0.38))
      verifyZoom(0.62, "Spreading follows the same scale in reverse")
      check(
        deck.shown && abs((surface?.progress ?? -1) - 0.62) < 0.01,
        "A partial spread drives the fade backwards")
      handleGesture(.cancel)
      await wait(155)
      check(
        deck.shown && surface?.progress == 1 && deck.feedbackCount == before + 1,
        "Cancelling a spread restores the current page")
      if let p = deck.layout.page(of: DefaultPlacement.otherID) {
        deck.page = p
        let id = DefaultPlacement.otherID
        deck.openFolder(id)
        await wait(80)
        deck.escape()
        check(
          surface?.closingFolder == true && deck.folder == id,
          "An interrupted folder keeps its contents during collapse")
        await wait(450)
        check(
          deck.folder == nil && surface?.closingFolder == false && deck.shown,
          "Folder collapse completes without dismissing the launcher")
        deck.openFolder(id)
        await wait(430)
        deck.escape()
        await wait(65)
        deck.openFolder(id)
        await wait(365)
        check(
          deck.folder == id && surface?.closingFolder == false,
          "An old collapse cannot remove a reopened folder")
        deck.clearModes()
      }
      let original = launcher
      launcher.orderOut(nil)
      check(deck.shown && !launcher.isVisible, "Reproduced stale visible flag")
      toggle()
      await wait(270)
      check(
        deck.shown && launcher.isVisible && original !== launcher && surface?.progress == 1,
        "Toggle repairs a missing window in one request")
      launcher.alphaValue = 0
      handlePinch(.inward)
      await wait(275)
      check(
        deck.shown && launcher.isVisible && launcher.alphaValue > 0.99 && surface?.progress == 1,
        "Inward pinch repairs an invisible window")
      showSettings()
      handleGesture(.change(.inward, 0.65))
      handleGesture(.cancel)
      await wait(220)
      check(
        settings?.isVisible == true && !launcher.isVisible && !deck.shown,
        "Cancelling a preview preserves Settings")
      handlePinch(.inward)
      await wait(275)
      check(
        settings?.isVisible == false && launcher.isVisible && deck.shown,
        "A deliberate pinch can open Nivo even with Settings left open")
      showSettings()
      settings?.orderOut(nil)
      handlePinch(.inward)
      await wait(275)
      check(launcher.isVisible && deck.shown, "Pinch opens immediately after Settings")
      handleGesture(.change(.outward, 0.45))
      sleepNow()
      wakeNow()
      check(
        !launcher.isVisible && !deck.shown && surface == nil && !launcher.trackingPinch,
        "Sleep discards an incomplete gesture without retaining a window")
      handleGesture(.change(.inward, 0.29))
      await wait(1180)
      check(
        !launcher.isVisible && !deck.shown && !launcher.trackingPinch,
        "A dropped contact stream clears the temporary preview")
      deck.prefs.flyIn = false
      deck.prefs.haptics = false
      let muted = deck.feedbackCount
      handleGesture(.change(.inward, 0.46))
      let transform = surface?.subviews.last?.layer?.transform ?? CATransform3DIdentity
      check(
        surface?.progress == 0.46 && CATransform3DIsIdentity(transform),
        "Fly-in can be disabled while retaining the fade")
      handlePinch(.inward)
      await wait(225)
      handleGesture(.change(.outward, 0.67))
      handlePinch(.outward)
      await wait(235)
      check(
        !launcher.isVisible && !deck.shown && deck.feedbackCount == muted,
        "A spread closes without feedback when haptics are off")
      deck.reduceMotion = true
      handleGesture(.change(.inward, 0.62))
      check(!launcher.isVisible, "Reduce Motion suppresses partial gestures")
      handlePinch(.inward)
      check(
        launcher.isVisible && deck.shown && surface?.progress == 1,
        "Reduce Motion still allows a completed pinch")
      handlePinch(.outward)
      check(!launcher.isVisible && !deck.shown, "Reduced-motion dismissal is immediate")
      deck.reduceMotion = wasReduced
      deck.prefs = Preferences()
    }
  }
#endif
