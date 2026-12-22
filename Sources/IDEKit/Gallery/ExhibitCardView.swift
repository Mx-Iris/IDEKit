import AppKit
import AppKitPlus
import UIFoundation

/// One card of an exhibit gallery: a platter with a header and, while it is expanded, content.
///
/// The page sets its frame; it is as high as `ExhibitGalleryLayout` makes it. The card itself has no
/// corner radius and does not clip: on macOS 27.2 a corner radius turns clipping on, which would cut
/// off the selection ring around the card.
///
/// Placed by hand in `layout()`: cards come and go while the page scrolls.
final class ExhibitCardView: LayerBackedView {
    enum Selection {
        case none
        /// The page has the keyboard focus in the key window.
        case emphasized
        /// The focus is elsewhere, inside the card's content for one.
        case unemphasized
    }

    /// Runs downward, so that content that sizes itself, as a text view does, grows from the header.
    private final class ContentContainerView: LayerBackedView {
        override var isFlipped: Bool { true }
    }

    private static let metrics = ExhibitGalleryMetrics()
    private static let platterCornerRadius: CGFloat = 18
    private static let contentCornerRadius: CGFloat = 13
    private static let ringWidth: CGFloat = 2
    private static let unemphasizedRingOpacity: CGFloat = 0.34

    // MARK: - Pieces, back to front

    /// Has the card's background color.
    let platterView = LayerBackedView()

    /// Rounds and clips the content. There is one only while there is content.
    private(set) var contentContainerView: LayerBackedView?

    let headerView = ExhibitHeaderView()

    /// Lies outside the card, so it covers none of its pieces.
    let selectionRingLayer = CALayer()

    // MARK: - State

    var selection: Selection = .none {
        didSet {
            guard selection != oldValue else { return }
            updateSelectionRing()
        }
    }

    /// Whether a floating header stands in for the card's own, which then leaves its place empty.
    var isHeaderFloating: Bool {
        get { headerView.isHidden }
        set { headerView.isHidden = newValue }
    }

    /// The view of the card's content, which fills the room below the header. Only an expanded card
    /// has one: `update(_:)` lets go of it when the card is collapsed.
    var contentView: NSView? {
        didSet {
            guard contentView !== oldValue else { return }
            assert(contentView == nil || headerView.configuration.isExpanded, "A collapsed card shows no content.")
            updateContentContainer(removing: oldValue)
        }
    }

    /// Shows new values in the header and brings the card in line with them.
    func update(_ configuration: ExhibitHeaderView.Configuration) {
        headerView.update(configuration)
        setAccessibilityLabel(configuration.title)
        if !configuration.isExpanded {
            contentView = nil
        }
    }

    private func updateContentContainer(removing previousContentView: NSView?) {
        // It may have moved on to another card already.
        if let previousContentView, previousContentView.superview === contentContainerView {
            previousContentView.removeFromSuperview()
        }
        guard let contentView else {
            contentContainerView?.removeFromSuperview()
            contentContainerView = nil
            return
        }

        let containerView = contentContainerView ?? makeContentContainerView()
        contentView.translatesAutoresizingMaskIntoConstraints = true
        containerView.addSubview(contentView)
        needsLayout = true
    }

    private func makeContentContainerView() -> LayerBackedView {
        let containerView = ContentContainerView()
        containerView.cornerRadius = Self.contentCornerRadius
        containerView.cornerCurve = .continuous
        containerView.clipsToBounds = true
        addSubview(containerView, positioned: .below, relativeTo: headerView)
        contentContainerView = containerView
        return containerView
    }

    // MARK: - Clicks

    /// Whether a click at `point`, in the card's coordinates, is one on the card itself: on the title area
    /// of its header or on the rim around the content.
    func isTitleArea(at point: NSPoint) -> Bool {
        guard bounds.contains(point) else { return false }
        if headerView.frame.contains(point) {
            return headerView.isTitleArea(at: convert(point, to: headerView))
        }
        return contentContainerView?.frame.contains(point) != true
    }

    // MARK: - Accessibility

    /// Called when an assistive app selects the card.
    var onAccessibilitySelection: (() -> Void)?

    /// Makes what an assistive app offers to do with the card.
    var makeAccessibilityActions: (() -> [NSAccessibilityCustomAction])?

    override func isAccessibilitySelected() -> Bool {
        selection != .none
    }

    override func setAccessibilitySelected(_ isAccessibilitySelected: Bool) {
        if isAccessibilitySelected {
            onAccessibilitySelection?()
        }
    }

    override func isAccessibilityExpanded() -> Bool {
        headerView.configuration.isExpanded
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        makeAccessibilityActions?()
    }

    // MARK: - View

    override var isFlipped: Bool { true }

    override func setup() {
        super.setup()

        platterView.cornerRadius = Self.platterCornerRadius
        platterView.cornerCurve = .continuous
        platterView.backgroundColor = .quaternarySystemFill
        addSubview(platterView)
        addSubview(headerView)

        selectionRingLayer.borderWidth = Self.ringWidth
        selectionRingLayer.cornerRadius = Self.platterCornerRadius + Self.ringWidth
        selectionRingLayer.cornerCurve = .continuous
        selectionRingLayer.isHidden = true
        layer?.addSublayer(selectionRingLayer)

        setAccessibilityElement(true)
        setAccessibilityRole(.group)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(systemColorsDidChange(_:)),
            name: NSColor.systemColorsDidChangeNotification,
            object: nil
        )
    }

    override func setFrameSize(_ newSize: NSSize) {
        let hasChanged = newSize != frame.size
        super.setFrameSize(newSize)
        if hasChanged {
            needsLayout = true
        }
    }

    override func layout() {
        super.layout()

        platterView.frame = bounds
        headerView.frame = NSRect(x: 0, y: 0, width: bounds.width, height: Self.metrics.headerHeight)
        if let contentContainerView {
            contentContainerView.frame = NSRect(
                x: Self.metrics.contentInset,
                y: Self.metrics.headerHeight,
                width: max(bounds.width - Self.metrics.contentInset * 2, 0),
                height: max(bounds.height - Self.metrics.headerHeight - Self.metrics.contentInset, 0)
            )
            contentView?.frame = contentContainerView.bounds
        }
        updateSelectionRing()
    }

    /// Runs when the appearance changes, too.
    override func updateLayer() {
        super.updateLayer()
        updateSelectionRing()
    }

    /// The accent color is one of the system colors.
    @objc private func systemColorsDidChange(_ notification: Notification) {
        needsDisplay = true
    }

    private func updateSelectionRing() {
        CATransaction.begin()
        defer { CATransaction.commit() }
        CATransaction.setDisableActions(true)

        selectionRingLayer.isHidden = selection == .none
        guard selection != .none else { return }
        selectionRingLayer.frame = bounds.insetBy(dx: -Self.ringWidth, dy: -Self.ringWidth)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let ringColor: NSColor = selection == .emphasized
                ? .selectedContentBackgroundColor
                : .controlAccentColor.withAlphaComponent(Self.unemphasizedRingOpacity)
            selectionRingLayer.borderColor = ringColor.cgColor
        }
    }
}
