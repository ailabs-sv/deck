import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.title = "Deck"
    // The page's own background runs up to the top edge, in both themes.
    self.styleMask.insert(.fullSizeContentView)
    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden
    self.contentMinSize = NSSize(width: 860, height: 640)
    self.setContentSize(NSSize(width: 1060, height: 900))
    self.center()
    // After centering: restores the size and place from last time, if any.
    self.setFrameAutosaveName("Deck")

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }

  // Only hide, so that the same window and its Flutter view can come back.
  override func close() {
    orderOut(nil)
  }
}
