import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    var windowFrame = self.frame
    self.contentViewController = flutterViewController
    
    // Set a minimum window size
    self.minSize = NSSize(width: 400, height: 600)
    
    // Set the default initial size
    windowFrame.size = NSSize(width: 1000, height: 800)
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
