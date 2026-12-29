import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  // True while the app is asking about unsaved changes
  var isAskingToQuit = false

  // Flutter would quit at once if asked a second time, such as by pressing
  // Cmd+Q again, without waiting for the answer
  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    return isAskingToQuit ? .terminateCancel : super.applicationShouldTerminate(sender)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
