import AppKit

/// The app's only window: the demo list on the left, the selected demo on the right.
final class DemoBrowserWindowController: NSWindowController {
    private let splitViewController: DemoBrowserSplitViewController

    init(launchArguments: ExampleLaunchArguments) {
        splitViewController = DemoBrowserSplitViewController(launchArguments: launchArguments)
        let window = NSWindow(contentViewController: splitViewController)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbar = NSToolbar()
        window.toolbarStyle = .unified
        window.minSize = NSSize(width: 720, height: 480)
        window.setContentSize(NSSize(width: 1000, height: 640))
        window.center()
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Lets the demo on screen handle menu commands wherever the focus is, the sidebar included.
    override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        if let demoViewController = splitViewController.demoViewController, demoViewController.responds(to: action) {
            return demoViewController
        }
        return super.supplementalTarget(forAction: action, sender: sender)
    }
}
