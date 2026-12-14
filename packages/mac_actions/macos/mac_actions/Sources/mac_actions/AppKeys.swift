import AppKit

/// Shortcuts for one app, whatever is in front. macOS gives keys to the app in
/// front, so it goes there for a moment and comes back.
enum AppKeys {
  private static let queue = DispatchQueue(label: "mac_actions.app_keys", qos: .userInitiated)
  private static let patience: TimeInterval = 1.5

  /// `windowTitle` is a regular expression. Replies on the main thread.
  static func send(
    _ combo: KeyCombo, to bundleId: String, windowTitle: String?,
    reply: @escaping (ActionResult) -> Void
  ) {
    queue.async {
      let result = sendNow(combo, to: bundleId, windowTitle: windowTitle)
      DispatchQueue.main.async { reply(result) }
    }
  }

  private static func sendNow(
    _ combo: KeyCombo, to bundleId: String, windowTitle: String?
  ) -> ActionResult {
    guard AXIsProcessTrusted() else { return .needsPermission }
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first
    else { return .appNotFound }

    let pid = app.processIdentifier
    let element = AccessibilityElement(pid: pid)
    func matches(_ title: String) -> Bool {
      windowTitle.map { title.range(of: $0, options: .regularExpression) != nil } ?? true
    }
    // The same keys mean something else in another window: in a browser, Cmd+D
    // adds a bookmark. So nothing is typed before the right one has the focus.
    func isReady() -> Bool {
      guard frontmost()?.processIdentifier == pid else { return false }
      return windowTitle == nil || element.focusedWindowTitle.map(matches) ?? false
    }

    if isReady() { return Keyboard.send(combo) }

    let before = frontmost()
    if windowTitle != nil {
      guard let window = element.window(where: matches) else { return .failed }
      window.raise()
    }
    bringToFront(app)
    defer {
      if let before, before.processIdentifier != pid {
        Thread.sleep(forTimeInterval: 0.15)  // The app still has to take the keys.
        AccessibilityElement(pid: before.processIdentifier).bringToFront()
        Thread.sleep(forTimeInterval: 0.2)
        if frontmost()?.processIdentifier == pid { bringToFront(before) }
      }
    }
    let deadline = Date(timeIntervalSinceNow: patience)
    while !isReady() {
      guard Date() < deadline else { return .failed }
      Thread.sleep(forTimeInterval: 0.03)
    }
    return Keyboard.send(combo)
  }

  /// Kept up to date by the main thread only.
  private static func frontmost() -> NSRunningApplication? {
    DispatchQueue.main.sync { NSWorkspace.shared.frontmostApplication }
  }

  /// Not `activate()`, which macOS may ignore when it comes from the background.
  private static func bringToFront(_ app: NSRunningApplication) {
    guard let url = app.bundleURL else { return }
    DispatchQueue.main.async {
      NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
  }
}
