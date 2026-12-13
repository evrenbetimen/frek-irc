import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  // NSWindow receives these because registerForDraggedTypes makes it a drag
  // destination; the protocol is informal, so there is nothing to override.
  func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    return acceptsFiles(sender) ? .copy : []
  }

  func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    guard let urls = sender.draggingPasteboard.readObjects(
      forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
      !urls.isEmpty
    else {
      return false
    }
    (NSApp.delegate as? AppDelegate)?.forwardDropped(paths: urls.map { $0.path })
    return true
  }

  private func acceptsFiles(_ sender: NSDraggingInfo) -> Bool {
    guard let urls = sender.draggingPasteboard.readObjects(
      forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
    else {
      return false
    }
    return !urls.isEmpty
  }
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    RegisterGeneratedPlugins(registry: flutterViewController)

    if let appDelegate = NSApp.delegate as? AppDelegate {
      appDelegate.registerNotificationChannel(
        messenger: flutterViewController.engine.binaryMessenger)
      appDelegate.registerAttachmentChannel(
        messenger: flutterViewController.engine.binaryMessenger)
    }

    registerForDraggedTypes([.fileURL])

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
