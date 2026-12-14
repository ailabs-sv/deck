import AppKit
import Carbon.HIToolbox

/// Mirrors `KeyCombo` in Dart, including its JSON form.
struct KeyCombo: Equatable {
  /// Names as in Dart's `KeyModifier`.
  static let modifierNames: [(name: String, cocoa: NSEvent.ModifierFlags, quartz: CGEventFlags)] = [
    ("command", .command, .maskCommand),
    ("shift", .shift, .maskShift),
    ("option", .option, .maskAlternate),
    ("control", .control, .maskControl),
  ]

  let keyCode: CGKeyCode
  let keyLabel: String
  let modifiers: Set<String>

  var flags: CGEventFlags {
    CGEventFlags(Self.modifierNames.filter { modifiers.contains($0.name) }.map(\.quartz))
  }

  var asMap: [String: Any] {
    ["keyCode": Int(keyCode), "keyLabel": keyLabel, "modifiers": Array(modifiers)]
  }
}

extension KeyCombo {
  init?(_ map: [String: Any]) {
    guard let code = map["keyCode"] as? Int, (0...0x7F).contains(code),
      let label = map["keyLabel"] as? String, let modifiers = map["modifiers"] as? [String],
      modifiers.allSatisfy({ name in Self.modifierNames.contains { $0.name == name } })
    else { return nil }
    self.init(keyCode: CGKeyCode(code), keyLabel: label, modifiers: Set(modifiers))
  }

  init(_ event: NSEvent) {
    self.init(
      keyCode: event.keyCode,
      keyLabel: Keyboard.label(for: event.keyCode),
      modifiers: Set(
        Self.modifierNames.filter { event.modifierFlags.contains($0.cocoa) }.map(\.name)))
  }
}

enum Keyboard {
  static func send(_ combo: KeyCombo) -> ActionResult {
    guard AXIsProcessTrusted() else { return .needsPermission }
    guard let events = events(for: combo) else { return .failed }
    events.forEach { $0.post(tap: .cghidEventTap) }
    return .ok
  }

  /// Key down, then key up.
  static func events(for combo: KeyCombo) -> [CGEvent]? {
    // A private source starts with no keys held, so nothing the user is
    // holding down joins the shortcut.
    guard let source = CGEventSource(stateID: .privateState) else { return nil }
    // Otherwise the real keyboard and mouse go dead for 0.25 s after each shortcut.
    source.localEventsSuppressionInterval = 0

    let events = [true, false].compactMap {
      CGEvent(keyboardEventSource: source, virtualKey: combo.keyCode, keyDown: $0)
    }
    // Added to, not replaced: arrows and F-keys come with flags that system
    // shortcuts such as Ctrl+Left need.
    events.forEach { $0.flags.formUnion(combo.flags) }
    return events.count == 2 ? events : nil
  }

  static func requestAccessibility() {
    let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    NSWorkspace.shared.open(
      URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
  }

  /// What the key says on the user's current keyboard layout. Main thread only.
  static func label(for keyCode: CGKeyCode) -> String {
    if let name = specialKeys[Int(keyCode)] { return name }
    let typed = character(for: keyCode) ?? ""
    let isPrintable = !typed.isEmpty
      && typed.unicodeScalars.allSatisfy {
        !CharacterSet.controlCharacters.contains($0) && !CharacterSet.whitespaces.contains($0)
      }
    guard isPrintable else { return "Key \(keyCode)" }
    let upper = typed.uppercased()
    return upper.count == typed.count ? upper : typed  // "ß" would become "SS"
  }

  private static func character(for keyCode: CGKeyCode) -> String? {
    guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
      let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
    else { return nil }
    let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data

    var deadKeys: UInt32 = 0
    var characters = [UniChar](repeating: 0, count: 4)
    var length = 0
    let status = data.withUnsafeBytes {
      UCKeyTranslate(
        $0.bindMemory(to: UCKeyboardLayout.self).baseAddress, keyCode,
        UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
        OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys,
        characters.count, &length, &characters)
    }
    return status == noErr ? String(utf16CodeUnits: characters, count: length) : nil
  }

  private static let specialKeys: [Int: String] = [
    kVK_Return: "Return", kVK_ANSI_KeypadEnter: "Enter", kVK_Tab: "Tab", kVK_Space: "Space",
    kVK_Delete: "Delete", kVK_ForwardDelete: "Forward Delete", kVK_Escape: "Esc",
    kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
    kVK_Home: "Home", kVK_End: "End", kVK_PageUp: "Page Up", kVK_PageDown: "Page Down",
    kVK_Help: "Help", kVK_ANSI_KeypadClear: "Clear",
    kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5",
    kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
    kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
    kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
  ]
}
