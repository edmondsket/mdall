import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    configureMdAllWindow()

    super.awakeFromNib()
  }

  private func configureMdAllWindow() {
    title = "mdAll"
    minSize = NSSize(width: 780, height: 620)
    styleMask.insert(.fullSizeContentView)
    titlebarAppearsTransparent = true
    titleVisibility = .hidden
    toolbar = nil
    isMovableByWindowBackground = true
    isOpaque = true
    backgroundColor = NSColor(
      calibratedRed: 248.0 / 255.0,
      green: 246.0 / 255.0,
      blue: 241.0 / 255.0,
      alpha: 1
    )
    if #available(macOS 11.0, *) {
      titlebarSeparatorStyle = .none
      toolbarStyle = .unifiedCompact
    }

    if let contentView {
      contentView.wantsLayer = true
      contentView.layer?.backgroundColor = backgroundColor.cgColor
    }
  }
}
