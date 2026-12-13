import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  override func applicationDidFinishLaunching(_ notification: Notification) {
    // Frek is dark-only: force the dark appearance so the window chrome and
    // native menus match the app even on a light system.
    NSApp.appearance = NSAppearance(named: .darkAqua)
    super.applicationDidFinishLaunching(notification)
  }
}
