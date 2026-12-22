import AppKit
import UIFoundation

/// The page an exhibit gallery scrolls. It holds the cards and asks the gallery to lay them out,
/// also when the clip view around it scrolls or changes size.
///
/// The gallery is generic, so what AppKit calls by selector or by overriding is here.
final class ExhibitGalleryDocumentView: LayerBackedView {
    /// Lays out the page: this view's own size, too.
    var layoutHandler: (() -> Void)?

    private var isLayingOutPage = false
    private var needsAnotherPageLayout = false

    override var isFlipped: Bool { true }

    override func setup() {
        super.setup()
        autoresizesSubviews = false
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
    }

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
        needsLayout = true
    }

    // MARK: - Accessibility

    /// The cards in page order; the subviews are in the order they were made.
    override func accessibilityChildren() -> [Any]? {
        NSAccessibility.unignoredChildren(from: subviews.sorted { $0.frame.minY < $1.frame.minY })
    }
}
