import ServiceManagement

/// Whether macOS opens this app at login. Always false before macOS 13.
enum LoginItem {
  static var isOn: Bool {
    guard #available(macOS 13, *) else { return false }
    return SMAppService.mainApp.status == .enabled
  }

  /// Returns what it is afterwards, which says all there is to know about an
  /// error: the user can forbid it in System Settings.
  static func set(_ on: Bool) -> Bool {
    guard #available(macOS 13, *) else { return false }
    if on {
      try? SMAppService.mainApp.register()
    } else {
      try? SMAppService.mainApp.unregister()
    }
    return isOn
  }
}
