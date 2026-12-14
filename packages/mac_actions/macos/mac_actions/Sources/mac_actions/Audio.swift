import AudioToolbox
import Foundation

/// The current output or input. None of this opens a stream, so it needs no
/// microphone permission.
struct AudioDevice {
  let id: AudioDeviceID
  private let scope: AudioObjectPropertyScope

  static var output: AudioDevice? {
    AudioDevice(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeOutput)
  }
  static var input: AudioDevice? {
    AudioDevice(kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeInput)
  }

  private init?(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) {
    let system = AudioObjectID(kAudioObjectSystemObject)
    var address = AudioObjectPropertyAddress(
      mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var id = AudioDeviceID(kAudioObjectUnknown)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &id) == noErr,
      id != kAudioObjectUnknown
    else { return nil }
    self.id = id
    self.scope = scope
  }

  /// 0 to 1, or nil if it has none we can set, as with many HDMI monitors.
  var volume: Float? {
    // The same one as the volume keys: it also works on devices that only have
    // a volume for each channel.
    adjustable(kAudioHardwareServiceDeviceProperty_VirtualMainVolume).flatMap { read($0, as: Float(0)) }
  }

  func setVolume(_ volume: Float) -> Bool {
    adjustable(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
      .map { write($0, min(max(volume, 0), 1)) } ?? false
  }

  /// Nil if it has no mute switch.
  var isMuted: Bool? {
    adjustable(kAudioDevicePropertyMute).flatMap { read($0, as: UInt32(0)) }.map { $0 != 0 }
  }

  func setMuted(_ muted: Bool) -> Bool {
    adjustable(kAudioDevicePropertyMute).map { write($0, UInt32(muted ? 1 : 0)) } ?? false
  }

  /// Names the same device again after it was unplugged.
  var uid: String? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyDeviceUID, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var uid: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &uid) == noErr else { return nil }
    return uid?.takeRetainedValue() as String?
  }

  private func adjustable(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress? {
    var address = AudioObjectPropertyAddress(
      mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    var settable = DarwinBoolean(false)
    guard AudioObjectHasProperty(id, &address),
      AudioObjectIsPropertySettable(id, &address, &settable) == noErr, settable.boolValue
    else { return nil }
    return address
  }

  private func read<T: BitwiseCopyable>(_ address: AudioObjectPropertyAddress, as start: T) -> T? {
    var address = address
    var value = start
    var size = UInt32(MemoryLayout<T>.size)
    return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr ? value : nil
  }

  private func write<T: BitwiseCopyable>(_ address: AudioObjectPropertyAddress, _ value: T) -> Bool {
    var address = address
    var value = value
    let size = UInt32(MemoryLayout<T>.size)
    return AudioObjectSetPropertyData(id, &address, 0, nil, size, &value) == noErr
  }
}

enum Microphone {
  /// Nil without a microphone.
  static var isMuted: Bool? {
    AudioDevice.input.map { $0.isMuted ?? ($0.volume == 0) }
  }

  static func setMuted(_ muted: Bool) -> ActionResult {
    guard let device = AudioDevice.input else { return .failed }
    if device.isMuted != nil { return device.setMuted(muted) ? .ok : .failed }

    // No mute switch: turn it all the way down. The earlier volume is saved to
    // disk, or a restart of the app in between would leave the microphone dead.
    guard let volume = device.volume else { return .failed }
    if muted == (volume == 0) { return .ok }
    let key = "mac_actions.micVolume.\(device.uid ?? "")"
    if muted { UserDefaults.standard.set(volume, forKey: key) }
    let earlier = UserDefaults.standard.object(forKey: key) as? Float ?? 0.5
    return device.setVolume(muted ? 0 : earlier) ? .ok : .failed
  }
}
