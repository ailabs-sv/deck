import AppKit

protocol MovableWindow {
  /// Points, y down. Nil while the window is not ready.
  var frame: CGRect? { get }
  var isFullScreen: Bool { get }
  var canMove: Bool { get }
  func unminimise()
  /// May do nothing, or only part of it: reading `frame` back tells.
  func place(_ frame: CGRect)
}

enum FrontWindow {
  case found(MovableWindow)
  case none
  case noAnswer
}

/// Moves the front window of an app to a display.
struct WindowMover {
  struct Area {
    let frame: CGRect
    let visible: CGRect
  }

  /// Nil for the one after the area that the window is on.
  let target: Area?
  let areas: [Area]

  /// Waits for a window until the deadline, so never call it on the main thread.
  func moveWindow(until deadline: Date, find: () -> FrontWindow) -> ActionResult {
    var attempts = 0
    var last = FrontWindow.noAnswer
    // Worked out once: after a move, the next one would be somewhere else.
    var target = self.target
    while Date() < deadline {
      last = find()
      if case .found(let window) = last, let there = target ?? area(after: window),
        let result = move(window, to: there)
      {
        target = there
        guard result == .ok else { return result }
        // An app that has just started can still put its window back where it
        // was last time, so look again before believing it.
        Thread.sleep(forTimeInterval: 0.15)
        if isOn(there, window) { return .ok }
        attempts += 1
        if attempts == 5 { return .cannotMove }
      } else {
        Thread.sleep(forTimeInterval: 0.1)
      }
    }
    // An app without windows did all it could by opening.
    if case .none = last { return .ok }
    return .cannotMove
  }

  /// Nil if the window is not ready yet.
  private func move(_ window: MovableWindow, to target: Area) -> ActionResult? {
    window.unminimise()
    guard let frame = window.frame else { return nil }
    if WindowGeometry.isOn(target.frame, window: frame) { return .ok }
    if window.isFullScreen || !window.canMove { return .cannotMove }

    let source = areas.first { WindowGeometry.isOn($0.frame, window: frame) } ?? areas[0]
    window.place(WindowGeometry.moved(frame, from: source.visible, to: target.visible))
    return .ok
  }

  private func area(after window: MovableWindow) -> Area? {
    guard let frame = window.frame else { return nil }
    let index = areas.firstIndex { WindowGeometry.isOn($0.frame, window: frame) } ?? 0
    return areas[(index + 1) % areas.count]
  }

  private func isOn(_ target: Area, _ window: MovableWindow) -> Bool {
    window.frame.map { WindowGeometry.isOn(target.frame, window: $0) } ?? false
  }
}

extension WindowMover {
  /// To the next display without one. Nil if it is gone. Main thread only.
  init?(display: CGDirectDisplayID?) {
    let screens = NSScreen.unmirrored
    let areas = screens.map { Area(frame: $0.frameYDown, visible: $0.visibleFrameYDown) }
    guard !areas.isEmpty else { return nil }
    guard let display else {
      self.init(target: nil, areas: areas)
      return
    }
    guard let index = screens.firstIndex(where: { $0.displayId == display }) else { return nil }
    self.init(target: areas[index], areas: areas)
  }

  func moveFrontWindow(of pid: pid_t, until deadline: Date) -> ActionResult {
    // macOS does not let an app see its own windows this way.
    guard pid != getpid() else { return .cannotMove }
    let app = AccessibilityElement(pid: pid)
    return moveWindow(until: deadline) { app.frontWindow }
  }
}
