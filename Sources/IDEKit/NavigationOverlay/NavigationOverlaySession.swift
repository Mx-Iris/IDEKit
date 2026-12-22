import AppKit

/// What a selection needs before it begins.
enum NavigationOverlayRequirements {
    /// Off only in tests, whose windows are never on screen.
    @TaskLocal static var needsWindowOnScreen = true
}

/// One choice made with a navigation overlay: which target is highlighted, from the overlay's
/// appearance to the result.
///
/// Targets go by their index here, which keeps the identifiers' type out of everything but
/// `NavigationOverlay`.
@MainActor
final class NavigationOverlaySession: NSObject {
    /// The sessions in progress, by the window they cover, which has one at most.
    private static var presentedSessions: [ObjectIdentifier: NavigationOverlaySession] = [:]

    let targets: [NavigationOverlayTarget<Int>]

    let overlayWindow: NavigationOverlayWindow

    /// Which target an arrow key moves to, or `nil` to stay. The nearest one if this is not set.
    var targetIndexForMove: ((_ direction: MoveDirection, _ currentIndex: Int) -> Int?)?

    private(set) var highlightedTargetIndex: Int

    /// The target the mouse button went down on, until it is released.
    private var pressedTargetIndex: Int?

    /// The covered window, from `present(over:completionHandler:)` until the result is reported. Held
    /// on to, since a window that just went away would end nothing.
    private var parentWindow: NSWindow?

    /// Set as long as `parentWindow` is.
    private var completionHandler: ((Int?) -> Void)?

    private var parentWindowVisibilityObservation: NSKeyValueObservation?

    /// `false` until the overlay first becomes key: at once, or when the app is activated if it was not.
    private var hasOverlayBeenKey = false

    /// Expects at least one target, and `initialTargetIndex` to be the index of one.
    /// `overlayWindow` is given only by tests.
    init(
        targets: [NavigationOverlayTarget<Int>],
        initialTargetIndex: Int,
        accessibilityTitle: String,
        overlayWindow: NavigationOverlayWindow? = nil
    ) {
        self.targets = targets
        highlightedTargetIndex = initialTargetIndex
        self.overlayWindow = overlayWindow ?? NavigationOverlayWindow(title: accessibilityTitle)
        super.init()
        self.overlayWindow.inputHandler = { [weak self] input in
            self?.handle(input)
        }
    }

    // MARK: - Beginning and end

    /// Covers `parentWindow` until `finish(with:)`, which calls `completionHandler` once with the index
    /// of the picked target, or `nil`. A session that covers the window already is finished first.
    func present(over parentWindow: NSWindow, completionHandler: @escaping (Int?) -> Void) {
        Self.presentedSessions[ObjectIdentifier(parentWindow)]?.finish(with: nil)
        Self.presentedSessions[ObjectIdentifier(parentWindow)] = self
        self.parentWindow = parentWindow
        self.completionHandler = completionHandler
        startObserving(parentWindow)

        parentWindow.layoutIfNeeded()
        // The layout may have run code of the host's that ended the selection.
        guard self.parentWindow != nil else { return }
        overlayWindow.present(over: parentWindow)
        updateHighlight(animated: false)
    }

    /// Picks the highlighted target, unless its views are gone.
    func confirm() {
        updateHighlight(animated: false)
        guard overlayWindow.highlightView.highlight != nil else { return }
        finish(with: highlightedTargetIndex)
    }

    /// Takes the overlay down and reports `targetIndex`. Only the first call does anything.
    func finish(with targetIndex: Int?) {
        guard let parentWindow, let completionHandler else { return }
        self.parentWindow = nil
        self.completionHandler = nil
        Self.presentedSessions[ObjectIdentifier(parentWindow)] = nil
        NotificationCenter.default.removeObserver(self)
        parentWindowVisibilityObservation = nil
        overlayWindow.dismiss(returningKeyStatus: overlayWindow.isKeyWindow)
        completionHandler(targetIndex)
    }

    // MARK: - Input

    private func handle(_ input: NavigationOverlayInput) {
        switch input {
        case .move(let direction, let skipsEdges):
            move(direction, skippingEdges: skipsEdges)
        case .confirm:
            confirm()
        case .cancel:
            finish(with: nil)
        case .pointerMove(let location):
            if let targetIndex = targetIndex(at: location) {
                highlightTarget(at: targetIndex)
            }
        case .press(let location):
            press(at: location)
        case .drag(let location):
            overlayWindow.highlightView.isPressed = pressedTargetIndex != nil
                && targetIndex(at: location) == pressedTargetIndex
        case .release(let location):
            release(at: location)
        case .pressCancellation:
            endPress()
        }
    }

    /// Moves the highlight as an arrow key does. While the mouse button is down it stays.
    func move(_ direction: MoveDirection, skippingEdges skipsEdges: Bool) {
        guard pressedTargetIndex == nil else { return }
        let hitFrames = targets.map(hitFrame(of:))
        guard !hitFrames[highlightedTargetIndex].isEmpty else {
            // There is no direction to go from here.
            if let firstRegionIndex = targets.indices.first(where: {
                targets[$0].shape == .region && !hitFrames[$0].isEmpty
            }) {
                highlightTarget(at: firstRegionIndex)
            }
            return
        }

        let destinationIndex: Int?
        if let targetIndexForMove, !skipsEdges {
            destinationIndex = targetIndexForMove(direction, highlightedTargetIndex)
        } else {
            destinationIndex = NavigationOverlayGeometry.nearest(
                direction,
                from: hitFrames[highlightedTargetIndex],
                // An empty frame is never the nearest.
                among: targets.indices.map { skipsEdges && targets[$0].shape != .region ? .zero : hitFrames[$0] }
            )
        }
        if let destinationIndex, !hitFrames[destinationIndex].isEmpty {
            highlightTarget(at: destinationIndex)
        }
    }

    private func press(at location: NSPoint) {
        guard let targetIndex = targetIndex(at: location) else { return }
        highlightTarget(at: targetIndex)
        pressedTargetIndex = targetIndex
        overlayWindow.highlightView.isPressed = true
    }

    private func release(at location: NSPoint) {
        let isOnPressedTarget = pressedTargetIndex != nil && targetIndex(at: location) == pressedTargetIndex
        endPress()
        if isOnPressedTarget {
            confirm()
        }
    }

    private func endPress() {
        pressedTargetIndex = nil
        overlayWindow.highlightView.isPressed = false
    }

    /// The index of the target under a point of the overlay window.
    private func targetIndex(at location: NSPoint) -> Int? {
        guard let parentWindow else { return nil }
        let locationInParentWindow = parentWindow.convertPoint(fromScreen: overlayWindow.convertPoint(toScreen: location))
        return NavigationOverlayGeometry.hitTestOrder(targets.map(\.shape)).first {
            hitFrame(of: targets[$0]).contains(locationInParentWindow)
        }
    }

    /// In the covered window's coordinates.
    private func hitFrame(of target: NavigationOverlayTarget<Int>) -> NSRect {
        guard let parentWindow else { return .zero }
        return NavigationOverlayGeometry.hitFrame(
            area: NavigationOverlayGeometry.area(of: target.views, in: parentWindow),
            shape: target.shape
        )
    }

    // MARK: - What happens around the overlay

    private func startObserving(_ parentWindow: NSWindow) {
        func observe(_ notificationName: Notification.Name, of object: Any?, with selector: Selector) {
            NotificationCenter.default.addObserver(self, selector: selector, name: notificationName, object: object)
        }
        observe(NSWindow.didMoveNotification, of: parentWindow, with: #selector(parentWindowFrameDidChange(_:)))
        observe(NSWindow.didResizeNotification, of: parentWindow, with: #selector(parentWindowFrameDidChange(_:)))
        observe(NSWindow.didUpdateNotification, of: parentWindow, with: #selector(parentWindowDidUpdate(_:)))

        observe(NSWindow.willCloseNotification, of: parentWindow, with: #selector(selectionDidLoseItsPlace(_:)))
        observe(NSWindow.didMiniaturizeNotification, of: parentWindow, with: #selector(selectionDidLoseItsPlace(_:)))
        observe(NSApplication.didResignActiveNotification, of: nil, with: #selector(selectionDidLoseItsPlace(_:)))
        observe(NSMenu.didBeginTrackingNotification, of: nil, with: #selector(selectionDidLoseItsPlace(_:)))
        observe(NSWindow.didBecomeKeyNotification, of: nil, with: #selector(windowDidBecomeKey(_:)))

        // A window that is ordered out takes the overlay with it, and posts no notification of its own.
        // Its occlusion state is no sign either: it stays the same for a window that was covered.
        parentWindowVisibilityObservation = parentWindow.observe(\.isVisible) { [weak self] parentWindow, _ in
            MainActor.assumeIsolated {
                if !parentWindow.isVisible {
                    self?.finish(with: nil)
                }
            }
        }
    }

    @objc private func selectionDidLoseItsPlace(_ notification: Notification) {
        finish(with: nil)
    }

    @objc private func windowDidBecomeKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === overlayWindow {
            hasOverlayBeenKey = true
        } else if window === parentWindow, !hasOverlayBeenKey {
            // The app was not active when the overlay came up, and now it is.
            overlayWindow.makeKey()
        } else {
            finish(with: nil)
        }
    }

    @objc private func parentWindowFrameDidChange(_ notification: Notification) {
        guard let parentWindow else { return }
        overlayWindow.cover(parentWindow)
        updateHighlight(animated: false)
    }

    /// Posted after every event, and the only sign that a target's views left the window, were hidden
    /// or were laid out anew.
    @objc private func parentWindowDidUpdate(_ notification: Notification) {
        parentWindow?.layoutIfNeeded()
        updateHighlight(animated: false)
    }

    // MARK: - Highlight

    func highlightTarget(at index: Int) {
        guard index != highlightedTargetIndex else { return }
        highlightedTargetIndex = index
        updateHighlight(animated: true)
    }

    /// Reads the target's area again, since its views may have moved, or left the window.
    private func updateHighlight(animated: Bool) {
        guard let parentWindow else { return }
        let target = targets[highlightedTargetIndex]
        let highlightFrame = NavigationOverlayGeometry.highlightFrame(
            area: NavigationOverlayGeometry.area(of: target.views, in: parentWindow),
            shape: target.shape
        )
        guard !highlightFrame.isEmpty else {
            overlayWindow.highlightView.show(nil, animated: animated)
            overlayWindow.updateAccessibilityTarget(title: "", frame: .zero)
            return
        }

        let highlightScreenFrame = parentWindow.convertToScreen(highlightFrame)
        overlayWindow.highlightView.show(
            NavigationOverlayHighlightView.Highlight(
                frame: overlayWindow.convertFromScreen(highlightScreenFrame),
                shape: target.shape,
                label: target.label,
                visibleBounds: overlayWindow.convertFromScreen(parentWindow.frame.intersection(overlayWindow.frame))
            ),
            animated: animated
        )
        overlayWindow.updateAccessibilityTarget(title: target.accessibilityLabel, frame: highlightScreenFrame)
    }
}
