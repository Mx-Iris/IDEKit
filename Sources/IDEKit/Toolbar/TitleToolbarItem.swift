import AppKit
import UIFoundation
import UIFoundationToolbox

/// Toolbar item showing a title, optional subtitle, and optional document icon or activity progress
/// ring without pushing trailing items into overflow or shifting a centered toolbar item off center.
///
/// The four layout priorities (`199`, `198`, `150`, `300`), non-zero `minimumWidthConstraint`, and
/// `@objc compressedMinSize` (including `4 * 2 = 8 pt` viewer horizontal padding) work together
/// against `NSToolbarItem._itemViewMinSize:maxSize:stretchesContent:`'s priority-200 solves.
@MainActor
public final class TitleToolbarItem: NSToolbarItem {
    /// Below NSToolbar's priority-200 measurement pull so minimum-width solves can compress labels.
    package static let labelCompressionResistance = NSLayoutConstraint.Priority(199)

    /// Below `labelCompressionResistance` so the vertical stack never narrows the wider label down
    /// to the narrower label's intrinsic width.
    package static let textStackHuggingPriority = NSLayoutConstraint.Priority(198)

    /// Below 200 so `containerStackView` fills `itemView` up to `maximumWidthConstraint` without
    /// giving `itemView` a finite maximum width that shifts the toolbar's centered item.
    package static let containerFillPriority = NSLayoutConstraint.Priority(150)

    /// Above 200 so `prefersWholeText` makes NSToolbar treat the full title as minimum width, and
    /// below 997 so `compressedMinSize` still wins when trailing items have overflowed.
    package static let wholeTextPriority = NSLayoutConstraint.Priority(300)

    /// Padding `NSToolbarItemViewer` adds on each side; must be included in `compressedMinSize`.
    package static let toolbarItemViewerHorizontalPadding: CGFloat = 4

    private static let activityHorizontalPadding: CGFloat = 10
    private static let activityIconSpacing: CGFloat = 8

    /// Hover-expanded activity width rounds up in 20 pt increments and never shrinks mid-hover.
    package static let activityWidthIncrement: CGFloat = 20

    private let imageView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let textStackView = NSStackView()
    private let containerStackView = ContainerStackView()
    private let itemView = ItemView()

    /// Activity progress indicator taking the icon slot when initialized with `showsActivity: true`.
    public let activityIndicator: TitleActivityIndicatorView?

    package lazy var minimumWidthConstraint = containerStackView.widthAnchor.constraint(greaterThanOrEqualToConstant: 0)
    package lazy var maximumWidthConstraint = containerStackView.widthAnchor.constraint(lessThanOrEqualToConstant: 0)
    package lazy var wholeTextWidthConstraint = containerStackView.widthAnchor.constraint(greaterThanOrEqualToConstant: 0)

    /// When `true`, keeps the full text visible until overflowable trailing items move into the
    /// overflow menu, then falls back to `compressedMinSize`.
    public var prefersWholeText = false {
        didSet {
            guard prefersWholeText != oldValue else { return }
            wholeTextWidthConstraint.isActive = prefersWholeText
            updateWidthLimits()
        }
    }

    /// Queried dynamically by `NSToolbarItemViewer` when the item's minimum width no longer fits.
    @objc public var compressedMinSize: NSSize {
        NSSize(width: minimumWidthConstraint.constant + Self.toolbarItemViewerHorizontalPadding * 2, height: 0)
    }

    private var ownSubtitle = ""
    private var activityText: String?
    private var activityReportIdentifier: UUID?
    private var isPointerInside = false
    private var hoverMaximumWidth: CGFloat = 0

    public var displayTitle: String {
        get { titleLabel.stringValue }
        set {
            titleLabel.stringValue = newValue
            updateWidthLimits()
        }
    }

    package var shownSubtitle: String {
        subtitleLabel.isHidden ? "" : subtitleLabel.stringValue
    }

    public var displaySubtitle: String {
        get { ownSubtitle }
        set {
            ownSubtitle = newValue
            updateSubtitle(animated: false)
        }
    }

    public var displayImage: NSImage? {
        get { activityIndicator?.icon ?? imageView.image }
        set {
            if let activityIndicator {
                activityIndicator.icon = newValue
            } else {
                imageView.image = newValue
                imageView.isHidden = newValue == nil
            }
            updateWidthLimits()
        }
    }

    public var insets: NSEdgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 0) {
        didSet {
            containerStackView.edgeInsets = insets
            updateWidthLimits()
        }
    }

    public convenience override init(itemIdentifier: NSToolbarItem.Identifier) {
        self.init(itemIdentifier: itemIdentifier, showsActivity: false)
    }

    public init(itemIdentifier: NSToolbarItem.Identifier, showsActivity: Bool) {
        self.activityIndicator = showsActivity ? TitleActivityIndicatorView() : nil
        super.init(itemIdentifier: itemIdentifier)
        isNavigational = true
        isBordered = false

        imageView.imageScaling = .scaleProportionallyDown
        imageView.isHidden = true
        imageView.setContentHuggingPriority(.required, for: .horizontal)

        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.alignment = .left
        titleLabel.setContentCompressionResistancePriority(Self.labelCompressionResistance, for: .horizontal)

        subtitleLabel.font = .systemFont(ofSize: 11, weight: .regular)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.alignment = .left
        subtitleLabel.isHidden = true
        subtitleLabel.setContentCompressionResistancePriority(Self.labelCompressionResistance, for: .horizontal)

        textStackView.setViews([titleLabel, subtitleLabel], in: .center)
        textStackView.orientation = .vertical
        textStackView.alignment = .leading
        textStackView.spacing = 0
        textStackView.setHuggingPriority(Self.textStackHuggingPriority, for: .horizontal)

        containerStackView.translatesAutoresizingMaskIntoConstraints = false
        containerStackView.orientation = .horizontal
        containerStackView.alignment = .centerY

        if let activityIndicator {
            subtitleLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            subtitleLabel.lineBreakMode = .byTruncatingMiddle
            textStackView.wantsLayer = true
            containerStackView.setViews([activityIndicator, textStackView], in: .center)
            containerStackView.spacing = Self.activityIconSpacing
            insets = NSEdgeInsets(
                top: 0,
                left: Self.activityHorizontalPadding,
                bottom: 0,
                right: Self.activityHorizontalPadding
            )
            containerStackView.pointerInsideDidChange = { [weak self] isInside in
                self?.setPointerInside(isInside, animated: true)
            }
            containerStackView.windowStateDidChange = { [weak self] in
                self?.updateActivityTextAppearance()
            }
        } else {
            containerStackView.setViews([imageView, textStackView], in: .center)
            containerStackView.spacing = 10
        }
        containerStackView.edgeInsets = insets

        maximumWidthConstraint.priority = .defaultLow
        wholeTextWidthConstraint.priority = Self.wholeTextPriority
        NSLayoutConstraint.activate([minimumWidthConstraint, maximumWidthConstraint])

        itemView.addSubview(containerStackView)
        let fillWidthConstraint = containerStackView.widthAnchor.constraint(equalTo: itemView.widthAnchor)
        fillWidthConstraint.priority = Self.containerFillPriority
        NSLayoutConstraint.activate([
            containerStackView.leadingAnchor.constraint(equalTo: itemView.leadingAnchor),
            containerStackView.topAnchor.constraint(equalTo: itemView.topAnchor),
            containerStackView.bottomAnchor.constraint(equalTo: itemView.bottomAnchor),
            containerStackView.trailingAnchor.constraint(lessThanOrEqualTo: itemView.trailingAnchor),
            fillWidthConstraint,
        ])

        updateTitleFont()
        updateActivityTextAppearance()
        updateWidthLimits()

        view = itemView
    }

    /// Updates the icon-slot progress ring and hover-shown activity subtitle.
    public func applyActivity(_ state: ToolbarActivityState, animated: Bool) {
        guard let activityIndicator else { return }
        activityIndicator.apply(state, animated: animated)
        let didChangeReport = state.reportIdentifier != activityReportIdentifier
        if didChangeReport {
            activityReportIdentifier = state.reportIdentifier
            hoverMaximumWidth = 0
        }
        let nextActivityText = state.reportIdentifier == nil ? nil : state.segments.plainText(primarySeparator: " \u{2022} ")
        guard nextActivityText != activityText else {
            if didChangeReport {
                updateWidthLimits()
            }
            return
        }
        activityText = nextActivityText
        updateSubtitle(animated: animated)
    }

    package func setPointerInside(_ isInside: Bool, animated: Bool) {
        isPointerInside = isInside
        if !isInside {
            hoverMaximumWidth = 0
        }
        updateSubtitle(animated: animated)
    }

    private func updateSubtitle(animated: Bool) {
        let shownText = (isPointerInside ? activityText : nil) ?? ownSubtitle
        let hadSubtitle = !subtitleLabel.isHidden
        let hasSubtitle = !shownText.isEmpty
        if animated, subtitleLabel.stringValue != shownText, let layer = textStackView.layer {
            let transition = CATransition()
            transition.type = .fade
            transition.duration = hasSubtitle ? 0.25 : 0.5
            layer.add(transition, forKey: "subtitle")
        }
        subtitleLabel.stringValue = shownText
        subtitleLabel.isHidden = !hasSubtitle
        if hadSubtitle != hasSubtitle {
            updateTitleFont()
        }
        updateWidthLimits()
    }

    private func updateTitleFont() {
        if activityIndicator != nil {
            titleLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .bold)
            return
        }
        let hasSubtitle = !subtitleLabel.isHidden
        titleLabel.font = hasSubtitle
            ? .systemFont(ofSize: 13, weight: .bold)
            : .systemFont(ofSize: 15, weight: .semibold)
    }

    private func updateActivityTextAppearance() {
        guard activityIndicator != nil else { return }
        let isKey = containerStackView.window?.isKeyWindow ?? true
        titleLabel.textColor = isKey ? .labelColor : .tertiaryLabelColor
        subtitleLabel.textColor = isKey ? .secondaryLabelColor : .tertiaryLabelColor
        #if AppleInternal
        textStackView.layer?.compositingFilter = containerStackView.effectiveAppearance.box.vibrancyCompositingFilter
        #else
        textStackView.layer?.compositingFilter = nil
        #endif
    }

    private func updateWidthLimits() {
        let ellipsisLabel = NSTextField(labelWithString: "\u{2026}")
        ellipsisLabel.font = titleLabel.font
        let insetsWidth = insets.left + insets.right
        let leadingWidth: CGFloat
        if let activityIndicator {
            leadingWidth = activityIndicator.intrinsicContentSize.width + containerStackView.spacing
        } else {
            leadingWidth = imageView.isHidden ? 0 : imageView.intrinsicContentSize.width + containerStackView.spacing
        }
        let subtitleWidth = subtitleLabel.isHidden ? 0 : subtitleLabel.intrinsicContentSize.width
        minimumWidthConstraint.constant = insetsWidth + leadingWidth + ellipsisLabel.intrinsicContentSize.width
        let wholeTextWidth = insetsWidth + leadingWidth + max(titleLabel.intrinsicContentSize.width, subtitleWidth)
        wholeTextWidthConstraint.constant = wholeTextWidth
        var maximumWidth = wholeTextWidth
        if activityIndicator != nil, isPointerInside, activityText != nil {
            maximumWidth = max(
                (maximumWidth / Self.activityWidthIncrement).rounded(.up) * Self.activityWidthIncrement,
                hoverMaximumWidth
            )
            hoverMaximumWidth = maximumWidth
        }
        maximumWidthConstraint.constant = maximumWidth
    }
}

extension TitleToolbarItem {
    /// Outer item view passing clicks on unused trailing space through to the toolbar for window dragging.
    private final class ItemView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? {
            let hitView = super.hitTest(point)
            return hitView === self ? nil : hitView
        }
    }

    /// Inner stack tracking pointer hover and window key state.
    private final class ContainerStackView: NSStackView {
        var pointerInsideDidChange: ((Bool) -> Void)?
        var windowStateDidChange: (() -> Void)?

        private var trackingArea: NSTrackingArea?
        nonisolated(unsafe) private var windowObservations: [NSObjectProtocol] = []

        deinit {
            for observer in windowObservations {
                NotificationCenter.default.removeObserver(observer)
            }
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            guard pointerInsideDidChange != nil else { return }
            if let trackingArea {
                removeTrackingArea(trackingArea)
            }
            let newTrackingArea = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self
            )
            addTrackingArea(newTrackingArea)
            trackingArea = newTrackingArea
        }

        override func mouseEntered(with event: NSEvent) {
            super.mouseEntered(with: event)
            pointerInsideDidChange?(true)
        }

        override func mouseExited(with event: NSEvent) {
            super.mouseExited(with: event)
            pointerInsideDidChange?(false)
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            for observer in windowObservations {
                NotificationCenter.default.removeObserver(observer)
            }
            windowObservations = []
            guard let newWindow, windowStateDidChange != nil else { return }
            for notificationName in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
                let observer = NotificationCenter.default.addObserver(
                    forName: notificationName,
                    object: newWindow,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.windowStateDidChange?()
                    }
                }
                windowObservations.append(observer)
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            windowStateDidChange?()
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            windowStateDidChange?()
        }
    }
}
