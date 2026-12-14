import AppKit

struct App: Equatable {
  let bundleId: String
  let name: String
  let path: String
}

enum Apps {
  static let folders = [
    URL(fileURLWithPath: "/Applications"),
    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
    URL(fileURLWithPath: "/System/Applications"),
  ]
  static let finder = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")

  static func list(in folders: [URL] = folders) -> [App] {
    var seen = Set<String>()
    return (folders.flatMap { bundles(in: $0) } + [finder])
      .compactMap { url in
        guard let id = Bundle(url: url)?.bundleIdentifier, seen.insert(id).inserted else {
          return nil
        }
        return App(bundleId: id, name: name(of: url), path: url.path)
      }
      .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  /// Looks one folder down too: Utilities, and vendor folders such as Adobe's.
  private static func bundles(in folder: URL, lookInside: Bool = true) -> [URL] {
    // Hidden files are included because Safari is a hidden link in /Applications.
    let items = try? FileManager.default.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: nil)
    return (items ?? []).flatMap { item -> [URL] in
      switch item.pathExtension {
      case "app": return [item]
      case "", "localized": return lookInside ? bundles(in: item, lookInside: false) : []
      default: return []
      }
    }
  }

  private static func name(of url: URL) -> String {
    let name = FileManager.default.displayName(atPath: url.path)
    // Present when Finder is set to show all extensions.
    return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
  }

  static func icon(bundleId: String, size: Int) -> Data? {
    // Launch Services can remember an app for a while after it is deleted.
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId),
      FileManager.default.fileExists(atPath: url.path),
      // Drawing into our own bitmap fixes the size in pixels on any display.
      let canvas = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }

    canvas.interpolationQuality = .high
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: canvas, flipped: false)
    NSWorkspace.shared.icon(forFile: url.path)
      .draw(in: NSRect(x: 0, y: 0, width: size, height: size))
    NSGraphicsContext.restoreGraphicsState()

    return canvas.makeImage().flatMap {
      NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:])
    }
  }
}
