import AppKit

/// Draws the icon of a website in the shape and size of an app icon, so that it
/// looks at home next to one.
enum SiteTile {
  static func png(from data: Data, size: Int) -> Data? {
    guard let image = NSImage(data: data), image.isValid, image.size.width > 0, image.size.height > 0,
      let best = image.representations.max(by: { $0.pixelsWide < $1.pixelsWide }),
      let canvas = canvas(size)
    else { return nil }

    // As in an app icon of 1024: a tile of 824 with an empty margin.
    let side = CGFloat(size)
    let tile = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: side * 0.098, dy: side * 0.098)
    let corner = tile.width * 0.2237
    canvas.addPath(
      CGPath(roundedRect: tile, cornerWidth: corner, cornerHeight: corner, transform: nil))
    canvas.clip()
    let isTile = fillsItsFrame(best)
    if !isTile {
      canvas.setFillColor(.white)
      canvas.fill(tile)
    }

    let scale = isTile ? 1 : 0.66
    let longest = max(image.size.width, image.size.height)
    let width = tile.width * scale * image.size.width / longest
    let height = tile.height * scale * image.size.height / longest
    let frame = CGRect(
      x: tile.midX - width / 2, y: tile.midY - height / 2, width: width, height: height)
    draw(best, in: frame, on: canvas)
    return canvas.makeImage().flatMap {
      NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:])
    }
  }

  private static func canvas(_ size: Int) -> CGContext? {
    let canvas = CGContext(
      data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    canvas?.interpolationQuality = .high
    return canvas
  }

  private static func draw(_ image: NSImageRep, in frame: CGRect, on canvas: CGContext) {
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: canvas, flipped: false)
    image.draw(
      in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
    NSGraphicsContext.restoreGraphicsState()
  }

  /// Whether it is a tile itself, coloured up to its edges, or only a logo.
  private static func fillsItsFrame(_ image: NSImageRep) -> Bool {
    let side = 32
    guard image.pixelsWide == image.pixelsHigh, let canvas = canvas(side) else { return false }
    draw(image, in: CGRect(x: 0, y: 0, width: side, height: side), on: canvas)
    guard let data = canvas.data else { return false }
    let middle = side / 2
    let far = side - 2
    return [(1, middle), (far, middle), (middle, 1), (middle, far)].allSatisfy { x, y in
      data.load(fromByteOffset: y * canvas.bytesPerRow + x * 4 + 3, as: UInt8.self) > 240
    }
  }
}
