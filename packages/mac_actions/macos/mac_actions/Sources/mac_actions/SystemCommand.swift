import AppKit
import IOKit.hidsystem

/// Mirrors `SystemCommand` in Dart.
enum SystemCommand: String {
  case playPause, next, previous, volumeUp, volumeDown, mute, displayOff

  private static let queue = DispatchQueue(label: "mac_actions.commands", qos: .userInitiated)

  /// Main thread only, and replies there.
  func run(reply: @escaping (ActionResult) -> Void) {
    switch self {
    case .playPause: reply(MediaKey.press(NX_KEYTYPE_PLAY))
    case .next: reply(MediaKey.press(NX_KEYTYPE_NEXT))
    case .previous: reply(MediaKey.press(NX_KEYTYPE_PREVIOUS))
    case .volumeUp: changeSound(orPress: NX_KEYTYPE_SOUND_UP, reply) { Self.step($0, by: 1) }
    case .volumeDown: changeSound(orPress: NX_KEYTYPE_SOUND_DOWN, reply) { Self.step($0, by: -1) }
    case .mute:
      changeSound(orPress: NX_KEYTYPE_MUTE, reply) { output in
        output.isMuted.map { output.setMuted(!$0) }
      }
    case .displayOff: Self.sleepDisplays(reply)
    }
  }

  /// `change` gives nil if the output cannot do it. The key may still work then:
  /// some monitor tools listen for it.
  private func changeSound(
    orPress key: Int32, _ reply: @escaping (ActionResult) -> Void,
    _ change: @escaping (AudioDevice) -> Bool?
  ) {
    Self.queue.async {
      let done = AudioDevice.output.flatMap(change)
      DispatchQueue.main.async { reply(done.map { $0 ? .ok : .failed } ?? MediaKey.press(key)) }
    }
  }

  /// A sixteenth, as the keyboard does.
  private static func step(_ output: AudioDevice, by steps: Float) -> Bool? {
    guard let volume = output.volume else { return nil }
    let done = output.setVolume(volume + steps / 16)
    if steps > 0 && output.isMuted == true { return output.setMuted(false) && done }
    return done
  }

  private static func sleepDisplays(_ reply: @escaping (ActionResult) -> Void) {
    let pmset = Process()
    pmset.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    pmset.arguments = ["displaysleepnow"]
    pmset.terminationHandler = { process in
      DispatchQueue.main.async { reply(process.terminationStatus == 0 ? .ok : .failed) }
    }
    do { try pmset.run() } catch { reply(.failed) }
  }
}

enum MediaKey {
  static func press(_ key: Int32) -> ActionResult {
    guard AXIsProcessTrusted() else { return .needsPermission }
    guard let events = events(for: key) else { return .failed }
    events.forEach { $0.post(tap: .cghidEventTap) }
    return .ok
  }

  /// Key down, then key up. These keys have no key code, only this event.
  static func events(for key: Int32) -> [CGEvent]? {
    let events = [NX_KEYDOWN, NX_KEYUP].compactMap { state in
      NSEvent.otherEvent(
        with: .systemDefined, location: .zero,
        modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state) << 8), timestamp: 0,
        windowNumber: 0, context: nil, subtype: Int16(NX_SUBTYPE_AUX_CONTROL_BUTTONS),
        data1: Int(key) << 16 | Int(state) << 8, data2: -1)?.cgEvent
    }
    return events.count == 2 ? events : nil
  }
}
