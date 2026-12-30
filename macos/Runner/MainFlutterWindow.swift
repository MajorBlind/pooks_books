import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow, NSWindowDelegate {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.contentMinSize = NSSize(width: 480, height: 480)
    self.delegate = self
    restoreFrame()

    RegisterGeneratedPlugins(registry: flutterViewController)

    let channel = FlutterMethodChannel(
      name: "pooks_books/window",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "setAskingToQuit":
        let isAsking = call.arguments as? Bool ?? false
        (NSApp.delegate as? AppDelegate)?.isAskingToQuit = isAsking
        if isAsking {
          // The question can't be seen if the window is hidden or minimized
          NSApp.unhide(nil)
          self?.deminiaturize(nil)
          NSApp.activate(ignoringOtherApps: true)
        }
        result(nil)
      case "setDockIcon":
        // Without a picture, this goes back to the app's own icon
        let png = call.arguments as? FlutterStandardTypedData
        NSApp.applicationIconImage = png.flatMap { NSImage(data: $0.data) }
        result(nil)
      case "setAppearance":
        // Nil follows the computer
        switch call.arguments as? String {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    super.awakeFromNib()
  }

  // Opens where the window was last left. The first time, it's centered and
  // large enough to show the menu, the cover and the form side by side.
  private func restoreFrame() {
    let name = "MainWindow"
    if !self.setFrameUsingName(name) {
      var size = NSSize(width: 1200, height: 820)
      if let screen = NSScreen.main?.visibleFrame.size {
        size.width = min(size.width, screen.width)
        size.height = min(size.height, screen.height)
      }
      self.setFrame(NSRect(origin: .zero, size: size), display: true)
      self.center()
    }
    self.setFrameAutosaveName(name)
  }

  // Closing the only window quits the app. Quitting first, with the window
  // still open, lets the app ask about unsaved changes.
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    NSApp.terminate(nil)
    return false
  }
}
