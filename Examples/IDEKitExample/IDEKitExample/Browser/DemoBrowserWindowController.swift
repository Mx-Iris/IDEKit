import AppKit

/// The app's only window: the demo list on the left, the selected demo on the right.
final class DemoBrowserWindowController: NSWindowController {
    init(launchArguments: ExampleLaunchArguments) {
        let window = NSWindow(
            contentViewController: DemoBrowserSplitViewController(launchArguments: launchArguments)
        )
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
}
