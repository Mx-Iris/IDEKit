import AppKit
import AppKitPlus
import UIFoundation

/// The header of a card in an exhibit gallery: a disclosure button, icon, title, subtitle and the
/// host's controls.
///
/// A card has one of its own; while that is scrolled out, another floats at the top of the page (see
/// `floatingBackground`). It takes no clicks itself but on the button and the controls: all others are
/// for `isTitleArea(at:)` and go up the responder chain. A header that is not inside the document view
/// needs its `nextResponder` set for them to get there.
///
/// Placed by hand in `layout()`: cards come and go while the page scrolls.
class ExhibitHeaderView: LayerBackedView {
    /// What the header shows. The controls count as the same only while they are the same views.
    struct Configuration: Equatable {
        var title = ""
        var subtitle = ""
        var icon: NSImage?
        var toolTip: String?
        var isExpanded = false
        var controls: [NSView] = []
    }

    /// The colors of a header that floats over other content.
    struct FloatingBackground: Equatable {
        /// The page's background. It is what makes the header opaque.
        var pageColor: NSColor
        /// The card's background, on top of the page's as it is in the card; it may be translucent.
        var cardColor: NSColor
    }

    private static let horizontalMargin: CGFloat = 10
    private static let iconSide: CGFloat = 18
    private static let buttonToIconSpacing: CGFloat = 2
    private static let iconToTitleSpacing: CGFloat = 3
    private static let buttonToTitleSpacing: CGFloat = 4
    private static let titleToSubtitleSpacing: CGFloat = 10
    private static let textToControlsSpacing: CGFloat = 10
    private static let controlSpacing: CGFloat = 4
    private static let minimumTitleWidth: CGFloat = 40
    private static let minimumSubtitleWidth: CGFloat = 20

    let disclosureButton = NSButton()
    let iconView = NSImageView()
    let titleLabel = NSTextField(labelWithString: "")
    let subtitleLabel = NSTextField(labelWithString: "")
    let controlsView = ControlsView()

    /// The card's color of a floating header, behind everything else.
    private(set) var floatingFillView: LayerBackedView?

    private(set) var configuration = Configuration()

    /// Called for a click on the disclosure button. The button goes on showing
    /// `configuration.isExpanded` until the next `update(_:)`.
    var onDisclosureClick: ((_ isCommandPressed: Bool) -> Void)?

    /// The modifier keys of the click being handled. Tests replace it.
    var currentModifierFlags: () -> NSEvent.ModifierFlags = {
        // There is no app object in a process that has not made one.
        NSApp?.currentEvent?.modifierFlags ?? []
    }

    /// Set on the header that floats over the page, `nil` on the one inside a card.
    ///
    /// The card's selection ring needs nothing from here: it lies outside the card's width, so it
    /// shows on both sides of a floating header as wide as the card.
    var floatingBackground: FloatingBackground? {
        didSet {
            guard floatingBackground != oldValue else { return }
            updateFloatingBackground()
        }
    }

    // MARK: - View

    override var isFlipped: Bool { true }

    override func setup() {
        super.setup()

        disclosureButton.bezelStyle = .disclosure
        disclosureButton.setButtonType(.pushOnPushOff)
        disclosureButton.title = ""
        disclosureButton.imagePosition = .imageOnly
        // The page has keys for this. A button that took the focus would lose it when its header is
        // hidden in favor of the floating one.
        disclosureButton.refusesFirstResponder = true
        disclosureButton.target = self
        disclosureButton.action = #selector(disclosureButtonWasClicked(_:))

        let titleFont = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        iconView.imageScaling = .scaleProportionallyDown
        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: titleFont.pointSize, weight: .medium)
        // What VoiceOver finds of a control is its cell; a label set on the button does not get there.
        iconView.cell?.setAccessibilityElement(false)

        titleLabel.font = titleFont
        titleLabel.textColor = .labelColor
        subtitleLabel.font = .systemFont(ofSize: NSFont.systemFontSize)
        subtitleLabel.textColor = .secondaryLabelColor
        for label in [titleLabel, subtitleLabel] {
            label.usesSingleLineMode = true
            label.lineBreakMode = .byTruncatingTail
            label.allowsExpansionToolTips = true
        }

        controlsView.rowStackView.spacing = Self.controlSpacing

        for subview in [disclosureButton, iconView, titleLabel, subtitleLabel, controlsView] {
            addSubview(subview)
        }
        applyConfiguration(replacing: nil)
    }

    override func setFrameSize(_ newSize: NSSize) {
        let hasChanged = newSize != frame.size
        super.setFrameSize(newSize)
        if hasChanged {
            needsLayout = true
        }
    }

    // MARK: - Content

    /// Shows new values; the same ones again change nothing.
    func update(_ configuration: Configuration) {
        guard configuration != self.configuration else { return }
        let previousConfiguration = self.configuration
        self.configuration = configuration
        applyConfiguration(replacing: previousConfiguration)
    }

    private func applyConfiguration(replacing previousConfiguration: Configuration?) {
        titleLabel.stringValue = configuration.title.onOneLine
        subtitleLabel.stringValue = configuration.subtitle.onOneLine
        iconView.image = configuration.icon
        iconView.isHidden = configuration.icon == nil
        toolTip = configuration.toolTip
        updateDisclosureButtonState()
        disclosureButton.cell?.setAccessibilityLabel(
            "\(configuration.isExpanded ? "Collapse" : "Expand") \(configuration.title)"
        )
        if configuration.controls != previousConfiguration?.controls {
            controlsView.rowStackView.setViews(configuration.controls, in: .leading)
            controlsView.isHidden = configuration.controls.isEmpty
        }
        needsLayout = true
    }

    private func updateDisclosureButtonState() {
        disclosureButton.state = configuration.isExpanded ? .on : .off
    }

    private func updateFloatingBackground() {
        backgroundColor = floatingBackground?.pageColor
        if let floatingBackground {
            let fillView = floatingFillView ?? LayerBackedView()
            fillView.backgroundColor = floatingBackground.cardColor
            if fillView.superview == nil {
                addSubview(fillView, positioned: .below, relativeTo: nil)
                floatingFillView = fillView
            }
        } else {
            floatingFillView?.removeFromSuperview()
            floatingFillView = nil
        }
        // The card, which VoiceOver finds as well, is already named after the title.
        titleLabel.cell?.setAccessibilityElement(floatingBackground == nil)
        needsLayout = true
    }

    // MARK: - Clicks

    /// Whether a click at `point`, in the header's coordinates, is one on the title: on the icon, the
    /// text or blank space, but not on the disclosure button or a control. Never while it is hidden.
    func isTitleArea(at point: NSPoint) -> Bool {
        hitTest(convert(point, to: superview)) === self
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hitView = super.hitTest(point) else { return nil }
        let rowStackView = controlsView.rowStackView
        let isOnControl = hitView !== rowStackView && hitView.isDescendant(of: rowStackView)
        return isOnControl || hitView.isDescendant(of: disclosureButton) ? hitView : self
    }

    @objc private func disclosureButtonWasClicked(_ sender: NSButton) {
        // The click has switched the button over already.
        updateDisclosureButtonState()
        onDisclosureClick?(currentModifierFlags().contains(.command))
    }

    // MARK: - Layout

    override func layout() {
        super.layout()
        floatingFillView?.frame = bounds

        var textLimit = bounds.maxX - Self.horizontalMargin
        if !controlsView.isHidden {
            let controlsWidth = controlsView.rowStackView.fittingSize.width.rounded(.up)
            controlsView.frame = NSRect(
                x: textLimit - controlsWidth,
                y: 0,
                width: controlsWidth,
                height: bounds.height
            )
            textLimit -= controlsWidth + Self.textToControlsSpacing
        }

        let buttonSize = disclosureButton.intrinsicContentSize
        place(disclosureButton, x: Self.horizontalMargin, size: buttonSize)
        let buttonMaxX = Self.horizontalMargin + buttonSize.width
        var titleX = buttonMaxX + Self.buttonToTitleSpacing
        if !iconView.isHidden {
            let iconX = buttonMaxX + Self.buttonToIconSpacing
            place(iconView, x: iconX, size: NSSize(width: Self.iconSide, height: Self.iconSide))
            titleX = iconX + Self.iconSide + Self.iconToTitleSpacing
        }
        layoutText(from: titleX, to: textLimit)
    }

    /// The subtitle is cut off first, then the title down to its minimum. Where both minimums do not
    /// fit, the subtitle goes and the title takes what there is.
    private func layoutText(from titleX: CGFloat, to textLimit: CGFloat) {
        let availableWidth = max(textLimit - titleX, 0)
        let titleSize = titleLabel.intrinsicContentSize
        let subtitleSize = subtitleLabel.intrinsicContentSize

        var titleWidth = min(titleSize.width, availableWidth)
        var subtitleWidth: CGFloat = 0
        if !configuration.subtitle.isEmpty {
            let widthBesideSubtitle = max(
                availableWidth - Self.minimumSubtitleWidth - Self.titleToSubtitleSpacing,
                Self.minimumTitleWidth
            )
            let shortenedTitleWidth = min(titleSize.width, widthBesideSubtitle)
            let remainingWidth = availableWidth - shortenedTitleWidth - Self.titleToSubtitleSpacing
            if remainingWidth >= min(subtitleSize.width, Self.minimumSubtitleWidth) {
                titleWidth = shortenedTitleWidth
                subtitleWidth = min(subtitleSize.width, remainingWidth)
            }
        }

        place(titleLabel, x: titleX, size: NSSize(width: titleWidth, height: titleSize.height))
        titleLabel.isHidden = titleWidth <= 0
        place(
            subtitleLabel,
            x: titleX + titleWidth + Self.titleToSubtitleSpacing,
            size: NSSize(width: subtitleWidth, height: subtitleSize.height)
        )
        subtitleLabel.isHidden = subtitleWidth <= 0
    }

    /// Places a view by its alignment rect, centered vertically on whole pixels.
    private func place(_ view: NSView, x: CGFloat, size: NSSize) {
        let scale = window?.backingScaleFactor ?? 2
        let y = ((bounds.midY - size.height / 2) * scale).rounded() / scale
        view.frame = view.frame(forAlignmentRect: NSRect(origin: NSPoint(x: x, y: y), size: size))
    }
}

/// The header that floats over the page.
final class FloatingExhibitHeaderView: ExhibitHeaderView {
    /// Goes up the responder chain, as it would anyway. But AppKit turns a tap into a click only for views
    /// that override this, or that are in one that does; the header of a card is in the document view.
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
    }
}

extension ExhibitHeaderView {
    /// Holds the host's controls in a row.
    ///
    /// The header sets its frame. The row inside keeps the width its controls ask for, so that a control
    /// that changes size by itself is noticed and the header makes room for it.
    final class ControlsView: NSView {
        let rowStackView = NSStackView()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)

            rowStackView.orientation = .horizontal
            rowStackView.alignment = .centerY
            rowStackView.translatesAutoresizingMaskIntoConstraints = false
            addSubview(rowStackView)
            NSLayoutConstraint.activate([
                rowStackView.topAnchor.constraint(equalTo: topAnchor),
                rowStackView.bottomAnchor.constraint(equalTo: bottomAnchor),
                rowStackView.trailingAnchor.constraint(equalTo: trailingAnchor),
            ])
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layout() {
            super.layout()
            if rowStackView.frame.width != bounds.width {
                superview?.needsLayout = true
            }
        }
    }
}
