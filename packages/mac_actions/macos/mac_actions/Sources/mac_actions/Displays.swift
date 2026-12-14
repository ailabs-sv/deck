import AppKit

struct Display: Equatable {
  let id: CGDirectDisplayID
  let name: String
  /// Points, y down from the top left of the main display.
  let frame: CGRect

  /// The main display first. Main thread only.
  static func now() -> [Display] {
    let screens = NSScreen.unmirrored
    return zip(screens, numbered(screens.map(\.localizedName))).map { screen, name in
      Display(id: screen.displayId, name: name, frame: screen.frameYDown)
    }
  }

  /// Tells monitors of the same model apart: "LG", "LG 2".
  static func numbered(_ names: [String]) -> [String] {
    var counts: [String: Int] = [:]
    return names.map { name in
      counts[name, default: 0] += 1
      return counts[name] == 1 ? name : "\(name) \(counts[name]!)"
    }
  }

  var asMap: [String: Any] {
    [
      "id": Int(id), "name": name,
      "x": Double(frame.minX), "y": Double(frame.minY),
      "width": Double(frame.width), "height": Double(frame.height),
    ]
  }
}

extension NSScreen {
  static var unmirrored: [NSScreen] {
    screens.filter { CGDisplayMirrorsDisplay($0.displayId) == kCGNullDirectDisplay }
  }

  var displayId: CGDirectDisplayID {
    let key = NSDeviceDescriptionKey("NSScreenNumber")
    return (deviceDescription[key] as? NSNumber)?.uint32Value ?? kCGNullDirectDisplay
  }

  var frameYDown: CGRect { Self.yDown(frame) }
  var visibleFrameYDown: CGRect { Self.yDown(visibleFrame) }

  /// The first screen, not `main`, which is the one with the keyboard focus.
  private static func yDown(_ rect: CGRect) -> CGRect {
    WindowGeometry.flipped(rect, mainHeight: screens.first?.frame.height ?? 0)
  }
}

/// Reports the displays at once, then on every change. Main thread only.
final class DisplaysWatcher {
  private var observer: NSObjectProtocol?

  deinit { stop() }

  func start(_ onChange: @escaping ([Display]) -> Void) {
    stop()
    var last = Display.now()
    onChange(last)
    // Also sent when nothing we report changes, such as when the Dock moves.
    observer = NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { _ in
      let now = Display.now()
      guard now != last else { return }
      last = now
      onChange(now)
    }
  }

  func stop() {
    observer.map(NotificationCenter.default.removeObserver)
    observer = nil
  }
}
