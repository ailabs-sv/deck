import AppKit
import Carbon.HIToolbox

/// Captures the next shortcut pressed in this app, before its menus see it.
/// Main thread only.
final class ComboRecorder {
  private var monitor: Any?
  private var reply: ((KeyCombo?) -> Void)?

  /// Ends any recording already running with nil.
  func start(_ reply: @escaping (KeyCombo?) -> Void) {
    cancel()
    self.reply = reply
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
      guard let self else { return event }
      return self.swallows(event) ? nil : event
    }
  }

  func cancel() {
    stopMonitoring()
    finish(nil)
  }

  private func swallows(_ event: NSEvent) -> Bool {
    // Repeats are swallowed even after the recording: a Cmd+Q held a moment too
    // long would still quit. Before it, they come from the key that started it.
    if event.type == .keyDown && event.isARepeat { return true }

    guard reply != nil else {
      stopMonitoring()
      return event.type == .keyUp
    }
    guard event.type == .keyDown else { return false }

    let combo = KeyCombo(event)
    let isCancel = Int(combo.keyCode) == kVK_Escape && combo.modifiers.isEmpty
    finish(isCancel ? nil : combo)
    return true
  }

  private func finish(_ combo: KeyCombo?) {
    let reply = self.reply
    self.reply = nil
    reply?(combo)
  }

  private func stopMonitoring() {
    monitor.map(NSEvent.removeMonitor)
    monitor = nil
  }
}
