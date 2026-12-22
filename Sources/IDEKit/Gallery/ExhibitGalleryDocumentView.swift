import AppKit
import IDEKitCore
import UIFoundation

/// The page an exhibit gallery scrolls. It holds the cards and asks the gallery to lay them out,
/// also when the clip view around it scrolls or changes size.
///
/// The gallery is generic, so what AppKit calls by selector or by overriding is here.
final class ExhibitGalleryDocumentView: LayerBackedView {
    /// Lays out the page: this view's own size, too.
    var layoutHandler: (() -> Void)?

    /// Called when the clip view scrolls or changes size, but not for what the layout does to it.
    var clipViewChangeHandler: (() -> Void)?

    private var isLayingOutPage = false
    private var needsAnotherPageLayout = false

    override var isFlipped: Bool { true }

    override func setup() {
        super.setup()
        autoresizesSubviews = false
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
    }

    /// Has AppKit scroll the page on the main thread.
    ///
    /// In a page made for responsive scrolling, a second thread moves the clip view's layer, and the main
    /// thread follows with the scroll position and the layout it causes. The header floating at the top would
    /// come, go and be pushed out a frame or more after the card it belongs to. This way a new position and
    /// its layout reach the screen together. It also is what makes AppKit pick up the position from the
    /// clip view for every step, so that the layout may correct it under a scroll in progress.
    override class var isCompatibleWithResponsiveScrolling: Bool { false }

    // MARK: - Layout

    /// Has the page laid out; during a layout, once more after it.
    func setNeedsPageLayout() {
        if isLayingOutPage {
            needsAnotherPageLayout = true
        } else {
            needsLayout = true
        }
    }

    override func layout() {
        super.layout()
        guard !isLayingOutPage else { return }

        isLayingOutPage = true
        layoutHandler?()
        isLayingOutPage = false

        if needsAnotherPageLayout {
            needsAnotherPageLayout = false
            // AppKit ignores `needsLayout` on a view until its `layout()` has returned.
            RunLoop.main.perform(inModes: [.common]) { [weak self] in
                MainActor.assumeIsolated {
                    self?.needsLayout = true
                }
            }
        }
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        let notificationCenter = NotificationCenter.default
        for name in [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification] {
            notificationCenter.removeObserver(self, name: name, object: nil)
        }
        guard let clipView = superview as? NSClipView else { return }
        clipView.postsBoundsChangedNotifications = true
        clipView.postsFrameChangedNotifications = true
        for name in [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification] {
            notificationCenter.addObserver(
                self,
                selector: #selector(clipViewGeometryDidChange(_:)),
                name: name,
                object: clipView
            )
        }
    }

    @objc private func clipViewGeometryDidChange(_ notification: Notification) {
        // What the page's own layout does to the clip view it takes into account itself.
        guard !isLayingOutPage else { return }
        clipViewChangeHandler?()
        needsLayout = true
    }

    // MARK: - Clicks

    /// Called for a click that no control and no content took. Returns whether it was one for the page.
    var clickHandler: ((NSEvent) -> Bool)?

    /// Clicks on a header come up the responder chain, also from the one that floats over the page.
    ///
    /// No gesture recognizer: that would select only when the button is released, and could not see the
    /// clicks on the floating header, which is not a subview. For direct touches AppKit turns a tap
    /// into this event, because the method is overridden.
    ///
    /// On macOS 27 a control that tracks the mouse with a gesture recognizer passes the event on as well,
    /// so arriving here does not mean that nothing else took the click.
    override func mouseDown(with event: NSEvent) {
        if clickHandler?(event) != true {
            super.mouseDown(with: event)
        }
    }

    // MARK: - Keys

    enum Command: Equatable {
        case move(ExhibitGalleryMovement, isExtending: Bool)
        case setSelectedExpanded(Bool)
        case setAllExpanded(Bool)
        case open
        case selectAll
        case scrollToEnd
    }

    /// Returns whether there was something to carry out the command on.
    var commandHandler: ((Command) -> Bool)?

    /// Whether there are cards to select.
    var hasCards = false

    /// Whether the key being handled did something, here or further up the responder chain.
    private var hasHandledKey = false

    override var acceptsFirstResponder: Bool { true }

    /// Whether the page itself has the focus. What the content of a card has no use for comes up the responder
    /// chain, too, but is not meant for the page.
    private var isFirstResponder: Bool { window?.firstResponder === self }

    override func keyDown(with event: NSEvent) {
        guard isFirstResponder else {
            super.keyDown(with: event)
            return
        }
        hasHandledKey = false
        interpretKeyEvents([event])
        if !hasHandledKey {
            super.keyDown(with: event)
        }
    }

    /// Commands that are not for the page go up the responder chain. `super` would beep where nothing takes
    /// them, before the key itself has been passed on.
    override func doCommand(by selector: Selector) {
        guard isFirstResponder else {
            nextResponder?.doCommand(by: selector)
            return
        }
        if responds(to: selector) {
            perform(selector, with: nil)
        } else if nextResponder?.tryToPerform(selector, with: nil) == true {
            hasHandledKey = true
        }
    }

    /// The page takes no text. `super` would beep.
    override func insertText(_ insertString: Any) {}

    private func carryOut(_ command: Command) {
        if commandHandler?(command) == true {
            hasHandledKey = true
        }
    }

    override func moveUp(_ sender: Any?) {
        carryOut(.move(.previous, isExtending: false))
    }

    override func moveDown(_ sender: Any?) {
        carryOut(.move(.next, isExtending: false))
    }

    override func moveUpAndModifySelection(_ sender: Any?) {
        carryOut(.move(.previous, isExtending: true))
    }

    override func moveDownAndModifySelection(_ sender: Any?) {
        carryOut(.move(.next, isExtending: true))
    }

    /// Option-Up; AppKit sends `moveBackward(_:)` before it, which nothing here answers.
    override func moveToBeginningOfParagraph(_ sender: Any?) {
        carryOut(.move(.first, isExtending: false))
    }

    /// Option-Down, after `moveForward(_:)`.
    override func moveToEndOfParagraph(_ sender: Any?) {
        carryOut(.move(.last, isExtending: false))
    }

    /// Option-Shift-Up.
    override func moveParagraphBackwardAndModifySelection(_ sender: Any?) {
        carryOut(.move(.first, isExtending: true))
    }

    /// Option-Shift-Down.
    override func moveParagraphForwardAndModifySelection(_ sender: Any?) {
        carryOut(.move(.last, isExtending: true))
    }

    override func moveLeft(_ sender: Any?) {
        carryOut(.setSelectedExpanded(false))
    }

    override func moveRight(_ sender: Any?) {
        carryOut(.setSelectedExpanded(true))
    }

    /// Command-Left.
    override func moveToLeftEndOfLine(_ sender: Any?) {
        carryOut(.setAllExpanded(false))
    }

    /// Command-Right.
    override func moveToRightEndOfLine(_ sender: Any?) {
        carryOut(.setAllExpanded(true))
    }

    /// Return and Enter.
    override func insertNewline(_ sender: Any?) {
        carryOut(.open)
    }

    /// Also what the menu item sends, which finds the page when the content does not answer it.
    override func selectAll(_ sender: Any?) {
        if isFirstResponder {
            carryOut(.selectAll)
        } else {
            nextResponder?.tryToPerform(#selector(selectAll(_:)), with: sender)
        }
    }

    // The keys that scroll. A scroll view does not take them for a page of its own accord: Page Up and
    // Page Down send it a command that it does not know.

    override func scrollPageUp(_ sender: Any?) {
        enclosingScrollView?.pageUp(sender)
        hasHandledKey = true
    }

    override func scrollPageDown(_ sender: Any?) {
        enclosingScrollView?.pageDown(sender)
        hasHandledKey = true
    }

    /// Home.
    override func scrollToBeginningOfDocument(_ sender: Any?) {
        scrollToVisible(NSRect(x: 0, y: 0, width: 1, height: 1))
        hasHandledKey = true
    }

    /// End. The page only knows where that is once the last cards have been on screen.
    override func scrollToEndOfDocument(_ sender: Any?) {
        carryOut(.scrollToEnd)
    }

    // MARK: - Focus

    /// Called when the first responder of the window changes, or whether the window is key, and when the
    /// page moves to another window.
    var focusChangeHandler: (() -> Void)?

    private var firstResponderObservation: NSKeyValueObservation?

    /// Whether keys go to the page itself, not to something in it.
    var hasKeyboardFocus: Bool {
        guard let window else { return false }
        return window.isKeyWindow && window.firstResponder === self
    }

    /// The view with the keyboard focus or, when something other than a view has it, the nearest one up the
    /// responder chain.
    var focusedView: NSView? {
        var responder = window?.firstResponder
        while let currentResponder = responder, !(currentResponder is NSView) {
            responder = currentResponder.nextResponder
        }
        return responder as? NSView
    }

    /// Whether `view` or something in it has the keyboard focus.
    func isFocus(in view: NSView) -> Bool {
        focusedView?.isDescendant(of: view) == true
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        firstResponderObservation = nil
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.removeObserver(self, name: name, object: nil)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            firstResponderObservation = window.observe(\.firstResponder) { [weak self] _, _ in
                MainActor.assumeIsolated {
                    self?.focusChangeHandler?()
                }
            }
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
                NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(windowKeyStateDidChange(_:)),
                    name: name,
                    object: window
                )
            }
        }
        focusChangeHandler?()
    }

    @objc private func windowKeyStateDidChange(_ notification: Notification) {
        focusChangeHandler?()
    }

    /// Takes the keyboard focus over from `view` or what is in it, before that is hidden or removed: AppKit
    /// would leave the focus to the window, and the keys of the page would stop working.
    func takeFocus(from view: NSView) {
        guard isFocus(in: view), let window, !window.makeFirstResponder(self) else { return }
        // A text field can refuse to end editing, for a value that is not valid. The view goes all the same.
        window.endEditing(for: nil)
        window.makeFirstResponder(self)
    }

    // MARK: - Frames

    /// Called for every frame of the display with its time, between `startReceivingFrames()` and
    /// `stopReceivingFrames()`.
    var frameHandler: ((TimeInterval) -> Void)?

    /// Retains this view while it runs.
    private var frameDisplayLink: CADisplayLink?

    var isReceivingFrames: Bool { frameDisplayLink != nil }

    func startReceivingFrames() {
        guard frameDisplayLink == nil else { return }
        let displayLink = displayLink(target: self, selector: #selector(displayLinkDidFire(_:)))
        displayLink.add(to: .main, forMode: .common)
        frameDisplayLink = displayLink
    }

    func stopReceivingFrames() {
        frameDisplayLink?.invalidate()
        frameDisplayLink = nil
    }

    @objc private func displayLinkDidFire(_ displayLink: CADisplayLink) {
        frameHandler?(displayLink.targetTimestamp)
    }

    // MARK: - Accessibility

    /// The cards in page order; the subviews are in the order they were made.
    private var sortedCardViews: [ExhibitCardView] {
        subviews.compactMap { $0 as? ExhibitCardView }.sorted { $0.frame.minY < $1.frame.minY }
    }

    override func accessibilityChildren() -> [Any]? {
        NSAccessibility.unignoredChildren(from: sortedCardViews)
    }

    /// Of the selected cards those that have a view, as with the children.
    override func accessibilitySelectedChildren() -> [Any]? {
        sortedCardViews.filter { $0.selection != .none }
    }
}

extension ExhibitGalleryDocumentView: NSUserInterfaceValidations {
    func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        item.action == #selector(selectAll(_:)) ? hasCards && isFirstResponder : true
    }
}
