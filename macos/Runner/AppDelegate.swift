import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private let clipboardChannelName = "mdall/clipboard"

  override func applicationDidFinishLaunching(_ notification: Notification) {
    if let controller = mainFlutterWindow?.contentViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: clipboardChannelName,
        binaryMessenger: controller.engine.binaryMessenger)
      channel.setMethodCallHandler { [weak self] call, result in
        guard call.method == "readClipboard" else {
          result(FlutterMethodNotImplemented)
          return
        }
        result(self?.readClipboardPayload() ?? ["texts": [], "files": []])
      }
    }
    super.applicationDidFinishLaunching(notification)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  private func readClipboardPayload() -> [String: Any] {
    let pasteboard = NSPasteboard.general
    var texts: [String] = []
    var files: [String] = []

    if let string = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
      !string.isEmpty
    {
      texts.append(string)
    }

    if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] {
      for url in urls where url.isFileURL {
        files.append(url.path)
      }
    }

    if files.isEmpty, let image = firstClipboardImage(from: pasteboard),
      let path = saveClipboardImage(image)
    {
      files.append(path)
    }

    return ["texts": Array(Set(texts)), "files": Array(Set(files))]
  }

  private func firstClipboardImage(from pasteboard: NSPasteboard) -> NSImage? {
    if let images = pasteboard.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage],
      let image = images.first
    {
      return image
    }
    if let data = pasteboard.data(forType: .png), let image = NSImage(data: data) {
      return image
    }
    if let data = pasteboard.data(forType: .tiff), let image = NSImage(data: data) {
      return image
    }
    return nil
  }

  private func saveClipboardImage(_ image: NSImage) -> String? {
    guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:])
    else {
      return nil
    }
    let directory = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("mdall-clipboard", isDirectory: true)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let file = directory.appendingPathComponent("clipboard-\(Int(Date().timeIntervalSince1970 * 1000)).png")
    do {
      try png.write(to: file, options: .atomic)
      return file.path
    } catch {
      return nil
    }
  }
}
