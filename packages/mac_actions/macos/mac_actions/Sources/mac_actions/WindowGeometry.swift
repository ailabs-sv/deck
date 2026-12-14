import CoreGraphics

/// All in points with y down, except the input of `flipped`.
enum WindowGeometry {
  /// From AppKit's space, where y goes up from the bottom of the main display.
  static func flipped(_ rect: CGRect, mainHeight: CGFloat) -> CGRect {
    CGRect(x: rect.minX, y: mainHeight - rect.maxY, width: rect.width, height: rect.height)
  }

  static func isOn(_ display: CGRect, window: CGRect) -> Bool {
    display.contains(CGPoint(x: window.midX, y: window.midY))
  }

  /// Where `window` goes when it moves between two visible frames. It keeps its
  /// share of the free space on each side, so a window against an edge or in
  /// the middle stays so, and it shrinks only if it would not fit.
  static func moved(_ window: CGRect, from source: CGRect, to target: CGRect) -> CGRect {
    let width = min(window.width, target.width)
    let height = min(window.height, target.height)
    func share(_ offset: CGFloat, of free: CGFloat) -> CGFloat {
      free > 0 ? min(max(offset / free, 0), 1) : 0
    }
    let x = share(window.minX - source.minX, of: source.width - window.width)
    let y = share(window.minY - source.minY, of: source.height - window.height)
    return CGRect(
      x: target.minX + ((target.width - width) * x).rounded(.down),
      y: target.minY + ((target.height - height) * y).rounded(.down),
      width: width, height: height)
  }
}
