import AppKit
import CoreAudio

/// An app with a Dock icon that uses sound right now.
struct AudioApp: Equatable {
  let bundleId: String
  let name: String
  var isPlaying = false
  var isRecording = false
  var windowTitles: [String] = []

  var asMap: [String: Any] {
    [
      "bundleId": bundleId, "name": name, "playing": isPlaying, "recording": isRecording,
      "windowTitles": windowTitles,
    ]
  }
}

/// Only asks Core Audio who is using it, so it needs no permission. Waits for
/// other apps, so use it off the main thread.
enum AudioApps {
  static func now() -> [AudioApp] {
    guard #available(macOS 14.2, *) else { return [] }
    var found: [pid_t: AudioApp] = [:]
    for process in processes() {
      let plays = number(process, kAudioProcessPropertyIsRunningOutput) == 1
      let records = number(process, kAudioProcessPropertyIsRunningInput) == 1
      guard plays || records, let raw = number(process, kAudioProcessPropertyPID),
        let app = owner(of: pid_t(bitPattern: raw)), let bundleId = app.bundleIdentifier
      else { continue }
      let pid = app.processIdentifier
      var entry = found[pid] ?? AudioApp(bundleId: bundleId, name: app.localizedName ?? bundleId)
      entry.isPlaying = entry.isPlaying || plays
      entry.isRecording = entry.isRecording || records
      found[pid] = entry
    }
    if AXIsProcessTrusted() {
      for (pid, entry) in found where entry.isRecording && pid != getpid() {
        found[pid]?.windowTitles = AccessibilityElement(pid: pid).windowTitles
      }
    }
    return found.values.sorted { $0.bundleId < $1.bundleId }
  }

  /// Browsers and the like make their sound in a helper process.
  private static func owner(of pid: pid_t) -> NSRunningApplication? {
    for candidate in [responsible?(pid), pid].compactMap({ $0 }) {
      if let app = NSRunningApplication(processIdentifier: candidate),
        app.activationPolicy == .regular
      {
        return app
      }
    }
    return nil
  }

  /// Not in any header. Without it, only apps that play sound themselves count.
  private static let responsible: (@convention(c) (pid_t) -> pid_t)? = {
    let everywhere = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
    return dlsym(everywhere, "responsibility_get_pid_responsible_for_pid").map {
      unsafeBitCast($0, to: (@convention(c) (pid_t) -> pid_t).self)
    }
  }()

  private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(
      mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
  }

  @available(macOS 14.2, *)
  private static func processes() -> [AudioObjectID] {
    let system = AudioObjectID(kAudioObjectSystemObject)
    var list = address(kAudioHardwarePropertyProcessObjectList)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr else { return [] }
    let one = MemoryLayout<AudioObjectID>.size
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / one)
    guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &ids) == noErr else { return [] }
    return Array(ids.prefix(Int(size) / one))
  }

  private static func number(
    _ object: AudioObjectID, _ selector: AudioObjectPropertySelector
  ) -> UInt32? {
    var property = address(selector)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    return AudioObjectGetPropertyData(object, &property, 0, nil, &size, &value) == noErr ? value : nil
  }
}
