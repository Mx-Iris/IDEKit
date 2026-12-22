import AppKit

/// The transparent window a navigation overlay puts over the window it covers.
///
/// It takes the keyboard while it is up, and leaves the covered window main and its first responder
/// alone.
final class NavigationOverlayWindow: NSWindow {
    /// How far the overlay reaches past the covered window on every side, for a bar along its edge.
    private static let parentWindowOutset: CGFloat = 10

    private static let fadeInDuration: TimeInterval = 0.2

    let highlightView = NavigationOverlayHighlightView()

    private let targetAccessibilityElement = NavigationOverlayAccessibilityElement()

    /// Called when an assistive app presses the highlighted target.
    var accessibilityPressHandler: (() -> Void)? {
        get { targetAccessibilityElement.pressHandler }
        set { targetAccessibilityElement.pressHandler = newValue }
    }

    /// `title` tells what the choice is for. Only VoiceOver reads it, since the window has no title bar.
    init(title: String) {
        super.init(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        self.title = title
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isExcludedFromWindowsMenu = true
        isRestorable = false
        animationBehavior = .none
        collectionBehavior = [.ignoresCycle, .fullScreenAuxiliary]
        acceptsMouseMovedEvents = true
        // Until this is set, clicks on the transparent parts go to the window below.
        ignoresMouseEvents = false
        contentView = highlightView
        targetAccessibilityElement.setAccessibilityParent(self)
    }

    override var canBecomeKey: Bool { true }

    override var canBecomeMain: Bool { false }

    /// Keeps the overlay over its window where that one sticks out of the screen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    // MARK: - Covering a window

    /// Puts the overlay over `parentWindow`, fading in, and makes it key.
    func present(over parentWindow: NSWindow) {
        appearanceSource = parentWindow
        cover(parentWindow)
        alphaValue = 0
        parentWindow.addChildWindow(self, ordered: .above)
        makeKey()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fadeInDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animator().alphaValue = 1
        }
    }

    /// Lines the overlay up with `parentWindow`, after that one moved or was resized.
    func cover(_ parentWindow: NSWindow) {
        setFrame(
            parentWindow.frame.insetBy(dx: -Self.parentWindowOutset, dy: -Self.parentWindowOutset),
            display: true
        )
    }

    func dismiss() {
        parent?.removeChildWindow(self)
        orderOut(nil)
    }

    // MARK: - Accessibility

    override func accessibilityChildren() -> [Any]? {
        [targetAccessibilityElement]
    }

    /// Names the highlighted target to assistive apps. `frame` is in screen coordinates.
    func updateAccessibilityTarget(title: String, frame: NSRect) {
        targetAccessibilityElement.setAccessibilityFrame(frame)
        guard targetAccessibilityElement.accessibilityTitle() != title else { return }
        targetAccessibilityElement.setAccessibilityTitle(title)
        NSAccessibility.post(element: targetAccessibilityElement, notification: .titleChanged)
    }
}

/// Stands for the highlighted target, whichever that is; pressing it picks the target.
private final class NavigationOverlayAccessibilityElement: NSAccessibilityElement {
    var pressHandler: (() -> Void)?

    override init() {
        super.init()
        setAccessibilityRole(.button)
        setAccessibilityEnabled(true)
    }

    override func isAccessibilityElement() -> Bool {
        true
    }

    override func accessibilityPerformPress() -> Bool {
        guard let pressHandler else { return false }
        pressHandler()
        return true
    }
}
