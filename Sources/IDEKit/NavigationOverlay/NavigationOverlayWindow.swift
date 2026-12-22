import AppKit

/// What the user does while an overlay is up, whether with the keyboard, the pointer or an assistive
/// app. Locations are in the overlay window's coordinates.
enum NavigationOverlayInput {
    case move(MoveDirection, skippingEdges: Bool)
    case confirm
    case cancel
    case pointerMove(NSPoint)
    case press(NSPoint)
    case drag(NSPoint)
    case release(NSPoint)
    /// The system took the press back.
    case pressCancellation
}

/// The transparent window a navigation overlay puts over the window it covers.
///
/// It takes the keyboard while it is up, and leaves the covered window main and its first responder
/// alone. Everything the user does goes to `inputHandler`, and nothing gets past the overlay.
class NavigationOverlayWindow: NSWindow {
    /// How far the overlay reaches past the covered window on every side, for a bar along its edge.
    private static let parentWindowOutset: CGFloat = 10

    private static let fadeInDuration: TimeInterval = 0.2

    let highlightView = NavigationOverlayHighlightView()

    private let targetAccessibilityElement = NavigationOverlayAccessibilityElement()

    var inputHandler: ((NavigationOverlayInput) -> Void)?

    /// Whether a key went down while the overlay was up. Repeats before that come from the shortcut that
    /// brought it up, still held: ⌘J, say, whose J would run the highlight down.
    private var hasSeenKeyPress = false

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
        targetAccessibilityElement.pressHandler = { [weak self] in
            self?.inputHandler?(.confirm)
        }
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

    /// Takes the overlay down. With `returnsKeyStatus` the covered window becomes key first, so that
    /// AppKit does not choose another window for it.
    func dismiss(returningKeyStatus returnsKeyStatus: Bool) {
        if returnsKeyStatus {
            parent?.makeKey()
        }
        parent?.removeChildWindow(self)
        orderOut(nil)
    }

    // MARK: - Keyboard

    /// AppKit asks the key window this before the main menu. Answering `true` to every key keeps them
    /// all from the menu, and from coming again as `keyDown(with:)`.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handleKeyDown(event)
        return true
    }

    /// Does not call `super`, which would beep for the keys the overlay has no use for.
    override func keyDown(with event: NSEvent) {
        handleKeyDown(event)
    }

    override func cancelOperation(_ sender: Any?) {
        inputHandler?(.cancel)
    }

    private func handleKeyDown(_ event: NSEvent) {
        guard event.type == .keyDown else { return }
        if !event.isARepeat {
            hasSeenKeyPress = true
        }
        guard hasSeenKeyPress, let input = input(forKeyDown: event) else { return }
        inputHandler?(input)
    }

    /// Letters are matched as typed, wherever the keyboard layout has them. The special keys work with
    /// any modifier, since the user may still be holding those of the shortcut or click that brought up
    /// the overlay; ⌃ or ⌥ with a letter is another command, and does nothing.
    private func input(forKeyDown event: NSEvent) -> NavigationOverlayInput? {
        let isCommandHeld = event.modifierFlags.contains(.command)
        func move(_ direction: MoveDirection) -> NavigationOverlayInput {
            .move(direction, skippingEdges: isCommandHeld)
        }

        switch event.specialKey {
        case .upArrow: return move(.up)
        case .downArrow: return move(.down)
        case .leftArrow: return move(.left)
        case .rightArrow: return move(.right)
        case .carriageReturn, .enter: return .confirm
        default: break
        }

        let characters = event.charactersIgnoringModifiers?.lowercased()
        if characters == "\u{1B}" {
            return .cancel
        }
        guard event.modifierFlags.isDisjoint(with: [.control, .option]) else { return nil }
        return switch characters {
        case "h": move(.left)
        case "j": move(.down)
        case "k": move(.up)
        case "l": move(.right)
        case "." where isCommandHeld: .cancel
        default: nil
        }
    }

    // MARK: - Pointer

    // `highlightView` passes on what it gets. Right clicks and scrolls find no one to handle them, and
    // end here: a child window is not in its parent's responder chain.

    override func mouseMoved(with event: NSEvent) {
        inputHandler?(.pointerMove(event.locationInWindow))
    }

    override func mouseDown(with event: NSEvent) {
        inputHandler?(.press(event.locationInWindow))
    }

    override func mouseDragged(with event: NSEvent) {
        inputHandler?(.drag(event.locationInWindow))
    }

    override func mouseUp(with event: NSEvent) {
        inputHandler?(.release(event.locationInWindow))
    }

    @available(macOS 26.0, *)
    override func mouseCancelled(with event: NSEvent) {
        inputHandler?(.pressCancellation)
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
