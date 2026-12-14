import ApplicationServices

/// An app, or a window of one, through the Accessibility API. Every call waits
/// for the other app, so use it off the main thread.
struct AccessibilityElement {
  private let raw: AXUIElement

  init(pid: pid_t) { self.init(AXUIElementCreateApplication(pid)) }

  private init(_ raw: AXUIElement) {
    self.raw = raw
    // Holds for this object only. The default is 6 s, for every call to a hung app.
    AXUIElementSetMessagingTimeout(raw, 0.25)
  }

  /// Of an app.
  var frontWindow: FrontWindow {
    for name in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
      if let window = element(name), window.string(kAXRoleAttribute) == kAXWindowRole {
        return .found(window)
      }
    }
    guard let windows = windows() else { return .noAnswer }
    let standard = windows.first { $0.string(kAXSubroleAttribute) == kAXStandardWindowSubrole }
    return standard.map { .found($0) } ?? .none
  }

  /// Of an app.
  var windowTitles: [String] { windows()?.compactMap(\.title) ?? [] }
  var focusedWindowTitle: String? { element(kAXFocusedWindowAttribute)?.title }

  /// Of an app.
  func window(where matches: (String) -> Bool) -> AccessibilityElement? {
    windows()?.first { $0.title.map(matches) ?? false }
  }

  /// Of an app. Unlike opening it, this does not ask it for a new window.
  func bringToFront() { set(kAXFrontmostAttribute, kCFBooleanTrue) }

  /// Of a window.
  var title: String? { string(kAXTitleAttribute) }

  /// In front of the other windows of its app.
  func raise() {
    unminimise()
    set(kAXMainAttribute, kCFBooleanTrue)
    AXUIElementPerformAction(raw, kAXRaiseAction as CFString)
  }

  /// Empty if there are none, nil if the app does not answer.
  private func windows() -> [AccessibilityElement]? {
    var value: CFTypeRef?
    switch AXUIElementCopyAttributeValue(raw, kAXWindowsAttribute as CFString, &value) {
    case .success: return (value as? [AXUIElement])?.map(AccessibilityElement.init)
    case .noValue, .attributeUnsupported: return []
    default: return nil
    }
  }

  private func value(_ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(raw, name as CFString, &value) == .success ? value : nil
  }

  private func string(_ name: String) -> String? { value(name) as? String }
  private func bool(_ name: String) -> Bool { value(name) as? Bool ?? false }

  private func element(_ name: String) -> AccessibilityElement? {
    guard let value = value(name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return AccessibilityElement(value as! AXUIElement)
  }

  private func axValue(_ name: String) -> AXValue? {
    guard let value = value(name), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
    return (value as! AXValue)
  }

  private func set(_ name: String, _ value: CFTypeRef?) {
    if let value { AXUIElementSetAttributeValue(raw, name as CFString, value) }
  }
}

extension AccessibilityElement: MovableWindow {
  var frame: CGRect? {
    var frame = CGRect.zero
    guard let position = axValue(kAXPositionAttribute), let size = axValue(kAXSizeAttribute),
      AXValueGetValue(position, .cgPoint, &frame.origin),
      AXValueGetValue(size, .cgSize, &frame.size)
    else { return nil }
    return frame
  }

  var isFullScreen: Bool { bool("AXFullScreen") }

  var canMove: Bool {
    var settable = DarwinBoolean(false)
    return AXUIElementIsAttributeSettable(raw, kAXPositionAttribute as CFString, &settable)
      == .success && settable.boolValue
  }

  func unminimise() {
    if bool(kAXMinimizedAttribute) { set(kAXMinimizedAttribute, kCFBooleanFalse) }
  }

  func place(_ frame: CGRect) {
    var origin = frame.origin
    var size = frame.size
    // macOS limits each step to what fits on the display the window is on at
    // that moment, hence the position twice.
    set(kAXPositionAttribute, AXValueCreate(.cgPoint, &origin))
    set(kAXSizeAttribute, AXValueCreate(.cgSize, &size))
    set(kAXPositionAttribute, AXValueCreate(.cgPoint, &origin))
  }
}
