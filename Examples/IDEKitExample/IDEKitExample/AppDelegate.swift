import AppKit

/// Hand-written entry point: without a storyboard, `@main` on the delegate would launch an
/// application that never creates it.
@main
@MainActor
enum IDEKitExampleApplication {
    private static let applicationDelegate = AppDelegate()

    static func main() {
        let application = autoreleasepool {
            let application = NSApplication.shared
            application.delegate = applicationDelegate
            application.setActivationPolicy(.regular)
            application.mainMenu = makeMainMenu()
            return application
        }
        application.run()
    }

    private static func makeMainMenu() -> NSMenu {
        let applicationMenu = NSMenu()
        applicationMenu.addItem(
            withTitle: "Hide IDEKitExample",
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        applicationMenu.addItem(.separator())
        applicationMenu.addItem(
            withTitle: "Quit IDEKitExample",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )

        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSResponder.selectAll(_:)), keyEquivalent: "a")

        // No target: `DemoBrowserWindowController` finds the page on screen, if it has these.
        let navigateMenu = NSMenu(title: "Navigate")
        navigateMenu.addItem(
            withTitle: "Open Entry…",
            action: #selector(NavigationOverlayDemoViewController.openEntry(_:)),
            keyEquivalent: ""
        )
        navigateMenu.addItem(
            withTitle: "Move Focus…",
            action: #selector(NavigationOverlayDemoViewController.moveFocus(_:)),
            keyEquivalent: "j"
        )

        let mainMenu = NSMenu()
        for submenu in [applicationMenu, fileMenu, editMenu, navigateMenu] {
            let menuItem = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
            menuItem.submenu = submenu
            mainMenu.addItem(menuItem)
        }
        return mainMenu
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var browserWindowController: DemoBrowserWindowController?

    /// Shows the window without activating the application, so that `open -g` keeps it in the
    /// background for screenshots. An ordinary launch is activated by the system.
    func applicationDidFinishLaunching(_ notification: Notification) {
        let browserWindowController = DemoBrowserWindowController(launchArguments: .current)
        browserWindowController.showWindow(nil)
        self.browserWindowController = browserWindowController
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationSupportsSecureRestorableState(_ application: NSApplication) -> Bool {
        true
    }
}
