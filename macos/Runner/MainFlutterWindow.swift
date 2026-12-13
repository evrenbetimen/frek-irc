import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    RegisterGeneratedPlugins(registry: flutterViewController)

    // Frek draws its own chrome: content runs edge to edge under a transparent
    // title bar, with the traffic lights floating over the sidebar header.
    self.title = "Frek IRC"
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.styleMask.insert(.fullSizeContentView)
    self.backgroundColor = NSColor(srgbRed: 0.039, green: 0.043, blue: 0.055, alpha: 1)
    self.isMovableByWindowBackground = false
    self.minSize = NSSize(width: 940, height: 620)
    self.setContentSize(NSSize(width: 1320, height: 840))
    self.center()

    super.awakeFromNib()
  }
}
