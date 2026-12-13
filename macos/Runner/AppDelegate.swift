import Cocoa
import FlutterMacOS
import UserNotifications

@main
class AppDelegate: FlutterAppDelegate, UNUserNotificationCenterDelegate {
  private var notificationChannel: FlutterMethodChannel?
  private var attachmentChannel: FlutterMethodChannel?
  private var pendingPayloads: [String: String] = [:]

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
    UNUserNotificationCenter.current().delegate = self
    super.applicationDidFinishLaunching(notification)
  }

  /// Called from MainFlutterWindow once the engine exists.
  func registerNotificationChannel(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "frek/notifications", binaryMessenger: messenger)
    notificationChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterError(code: "gone", message: nil, details: nil))
        return
      }
      switch call.method {
      case "requestPermission":
        self.requestPermission(result: result)
      case "show":
        let args = call.arguments as? [String: Any] ?? [:]
        self.deliver(
          title: args["title"] as? String ?? "Frek",
          body: args["body"] as? String ?? "",
          payload: args["payload"] as? String ?? "")
        result(nil)
      case "badge":
        let args = call.arguments as? [String: Any] ?? [:]
        let count = args["count"] as? Int ?? 0
        NSApp.dockTile.badgeLabel = count > 0 ? "\(count)" : nil
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// File picking, clipboard images and drop forwarding for uploads.
  func registerAttachmentChannel(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "frek/attachments", binaryMessenger: messenger)
    attachmentChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "pickFile":
        self?.pickFile(result: result)
      case "clipboardImage":
        result(self?.clipboardImagePath())
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func forwardDropped(paths: [String]) {
    attachmentChannel?.invokeMethod("dropped", arguments: paths)
  }

  private func pickFile(result: @escaping FlutterResult) {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    panel.canChooseFiles = true
    panel.allowedContentTypes = [.image, .movie, .mpeg4Movie, .png, .jpeg, .gif]
    panel.begin { response in
      guard response == .OK, let url = panel.url else {
        result(nil)
        return
      }
      result(url.path)
    }
  }

  private func clipboardImagePath() -> String? {
    let pasteboard = NSPasteboard.general
    guard let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff)
    else {
      return nil
    }
    var png = data
    if pasteboard.data(forType: .png) == nil,
      let image = NSImage(data: data),
      let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let encoded = rep.representation(using: .png, properties: [:])
    {
      png = encoded
    }
    let directory = FileManager.default.temporaryDirectory
    let target = directory.appendingPathComponent("frek-paste-\(UUID().uuidString).png")
    do {
      try png.write(to: target)
      return target.path
    } catch {
      return nil
    }
  }

  private func requestPermission(result: @escaping FlutterResult) {
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) {
      granted, _ in
      DispatchQueue.main.async { result(granted) }
    }
  }

  private func deliver(title: String, body: String, payload: String) {
    let center = UNUserNotificationCenter.current()
    center.getNotificationSettings { settings in
      guard settings.authorizationStatus == .authorized
        || settings.authorizationStatus == .provisional
      else {
        return
      }
      let content = UNMutableNotificationContent()
      content.title = title
      content.body = body
      if !payload.isEmpty {
        content.userInfo = ["payload": payload]
      }
      let request = UNNotificationRequest(
        identifier: UUID().uuidString, content: content, trigger: nil)
      center.add(request, withCompletionHandler: nil)
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    NSApp.dockTile.badgeLabel = nil
    completionHandler([.banner, .sound])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let payload = response.notification.request.content.userInfo["payload"] as? String ?? ""
    NSApp.activate(ignoringOtherApps: true)
    if let window = NSApp.windows.first(where: { $0 is MainFlutterWindow }) {
      window.makeKeyAndOrderFront(nil)
    }
    if !payload.isEmpty, let channel = notificationChannel {
      channel.invokeMethod("clicked", arguments: payload)
    }
    completionHandler()
  }
}
