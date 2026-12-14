import Foundation
import IOKit.pwr_mgt

/// Main thread only. macOS lets go by itself if the app dies.
final class KeepAwake {
  private var assertions: [IOPMAssertionID] = []

  deinit { set(false) }

  var isOn: Bool { !assertions.isEmpty }

  /// Whether it is now as asked.
  @discardableResult
  func set(_ on: Bool) -> Bool {
    guard on != isOn else { return true }
    if on {
      // The second keeps the Mac running after its screens are switched off by hand.
      assertions = [
        kIOPMAssertPreventUserIdleDisplaySleep, kIOPMAssertPreventUserIdleSystemSleep,
      ].compactMap(Self.hold)
    } else {
      assertions.forEach { IOPMAssertionRelease($0) }
      assertions = []
    }
    return on == isOn
  }

  private static func hold(_ type: String) -> IOPMAssertionID? {
    var id = IOPMAssertionID(0)
    let status = IOPMAssertionCreateWithName(
      type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
      "Kept awake by the user" as CFString, &id)
    return status == kIOReturnSuccess ? id : nil
  }
}
