import AppKit

enum Opener {
  typealias Reply = (ActionResult) -> Void

  static func openApp(bundleId: String, reply: @escaping Reply) {
    guard let url = appUrl(bundleId) else { return reply(.appNotFound) }

    // Like a Dock click: a running app is activated and told to reopen, which
    // is what brings back a closed or minimised window.
    let once = replyOnce(reply)
    NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, error in
      once(error == nil ? .ok : .failed)
    }
  }

  /// Opens the app whatever happens, then moves its front window if it can:
  /// to the next display without one.
  static func openApp(bundleId: String, display: CGDirectDisplayID?, reply: @escaping Reply) {
    guard let url = appUrl(bundleId) else { return reply(.appNotFound) }

    let isTrusted = AXIsProcessTrusted()
    let mover = WindowMover(display: display)
    let deadline = Date(timeIntervalSinceNow: 3.3)
    // Later than the deadline, for an app that hangs while it is being asked.
    let once = replyOnce(patience: 3.8, otherwise: isTrusted ? .cannotMove : .needsPermission, reply)
    NSWorkspace.shared.openApplication(at: url, configuration: .init()) { app, error in
      guard let app, error == nil else { return once(.failed) }
      guard isTrusted else { return once(.needsPermission) }
      guard let mover else { return once(.cannotMove) }
      DispatchQueue.global(qos: .userInitiated).async {
        once(mover.moveFrontWindow(of: app.processIdentifier, until: deadline))
      }
    }
  }

  private static func appUrl(_ bundleId: String) -> URL? {
    NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)
      .flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
  }

  static func openUrl(_ text: String, reply: @escaping Reply) {
    guard let url = webUrl(text) else { return reply(.failed) }
    let once = replyOnce(reply)
    NSWorkspace.shared.open(url, configuration: .init()) { _, error in
      once(error == nil ? .ok : .failed)
    }
  }

  static func webUrl(_ text: String) -> URL? {
    guard let url = URL(string: text), let host = url.host, !host.isEmpty,
      ["http", "https"].contains(url.scheme?.lowercased())
    else { return nil }
    return url
  }

  /// Passes on the first result, on the main thread. A launch that is still
  /// going after `patience` counts as `late`, because the phone will not wait for it.
  static func replyOnce(
    patience: TimeInterval = 0.9, otherwise late: ActionResult = .ok, _ reply: @escaping Reply
  ) -> Reply {
    var waiting = true
    let once: Reply = { result in
      DispatchQueue.main.async {
        guard waiting else { return }
        waiting = false
        reply(result)
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + patience) { once(late) }
    return once
  }
}
