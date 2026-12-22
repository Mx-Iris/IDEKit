import AppKit

/// One choice made with a navigation overlay: which target is highlighted, from the overlay's
/// appearance to the result.
///
/// Targets go by their index here, which keeps the identifiers' type out of everything but
/// `NavigationOverlay`.
@MainActor
final class NavigationOverlaySession: NSObject {
    let targets: [NavigationOverlayTarget<Int>]

    let overlayWindow: NavigationOverlayWindow

    private(set) var highlightedTargetIndex: Int

    private weak var parentWindow: NSWindow?

    /// Set from `present(over:completionHandler:)` until the result is reported.
    private var completionHandler: ((Int?) -> Void)?

    /// Expects at least one target, and `initialTargetIndex` to be the index of one.
    init(targets: [NavigationOverlayTarget<Int>], initialTargetIndex: Int, accessibilityTitle: String) {
        self.targets = targets
        highlightedTargetIndex = initialTargetIndex
        overlayWindow = NavigationOverlayWindow(title: accessibilityTitle)
        super.init()
        overlayWindow.accessibilityPressHandler = { [weak self] in
            self?.confirm()
        }
    }

    // MARK: - Beginning and end

    /// Covers `parentWindow` until `finish(with:)`, which calls `completionHandler` once with the index
    /// of the picked target, or `nil`.
    func present(over parentWindow: NSWindow, completionHandler: @escaping (Int?) -> Void) {
        self.parentWindow = parentWindow
        self.completionHandler = completionHandler

        parentWindow.layoutIfNeeded()
        overlayWindow.present(over: parentWindow)
        updateHighlight(animated: false)

        for notificationName in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(parentWindowFrameDidChange(_:)),
                name: notificationName,
                object: parentWindow
            )
        }
    }

    /// Picks the highlighted target, unless its views are gone.
    func confirm() {
        guard overlayWindow.highlightView.highlight != nil else { return }
        finish(with: highlightedTargetIndex)
    }

    /// Takes the overlay down and reports `targetIndex`. Only the first call does anything.
    func finish(with targetIndex: Int?) {
        guard let completionHandler else { return }
        self.completionHandler = nil
        NotificationCenter.default.removeObserver(self)
        overlayWindow.dismiss()
        completionHandler(targetIndex)
    }

    // MARK: - Highlight

    func highlightTarget(at index: Int) {
        guard index != highlightedTargetIndex else { return }
        highlightedTargetIndex = index
        updateHighlight(animated: true)
    }

    @objc private func parentWindowFrameDidChange(_ notification: Notification) {
        guard let parentWindow else { return }
        overlayWindow.cover(parentWindow)
        updateHighlight(animated: false)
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
