import AppKit
import Testing

/// Hosts AppKit views off-screen inside a real borderless/titled window so layout, appearance,
/// toolbar measurement, and first-responder behavior can be verified deterministically in tests.
@MainActor
package final class TestWindowHost {
    package let window: NSWindow

    package init(
        contentRect: NSRect = NSRect(x: 0, y: 0, width: 900, height: 600),
        styleMask: NSWindow.StyleMask = [.titled, .closable, .resizable],
        appearanceName: NSAppearance.Name = .aqua
    ) {
        let window = NSWindow(
            contentRect: contentRect,
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearanceName)
        self.window = window
    }

    package func host(_ view: NSView) {
        window.contentView = view
        // With a content view that has constraints, `contentLayoutRect` is off by the window's height until
        // the first layout.
        window.layoutIfNeeded()
        view.frame = window.contentLayoutRect
        view.layoutSubtreeIfNeeded()
    }

    package func host(_ viewController: NSViewController) {
        window.contentViewController = viewController
        window.layoutIfNeeded()
    }

    package func layout() {
        window.layoutIfNeeded()
        window.contentView?.layoutSubtreeIfNeeded()
    }

    package func drainMainRunLoop(cycles: Int = 2) {
        for _ in 0..<cycles {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005))
        }
    }

    package func tearDown() {
        window.contentViewController = nil
        window.contentView = nil
        window.orderOut(nil)
    }
}
