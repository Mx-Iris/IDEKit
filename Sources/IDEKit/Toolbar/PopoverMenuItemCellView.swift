import AppKit
import UIFoundation

/// Popover menu row displaying a fixed 12 pt checkmark slot, 16 pt icon slot, and 13 pt title with
/// bold filter-match highlighting matching Xcode 27's `ActivityViewPopoverTableCellView`.
@MainActor
public final class PopoverMenuItemCellView: TableCellView {
    public static let checkmarkSize: CGFloat = 12
    public static let iconSize: CGFloat = 16
    public static let checkmarkIconSpacing: CGFloat = 2
    public static let iconTitleSpacing: CGFloat = 6
    public static let titleFontSize = NSFont.systemFontSize
    public static let selectedNonMatchingAlpha: CGFloat = 0.75

    private let checkmarkView = NSImageView()
    private let iconView = NSImageView()
    private let titleField = NSTextField(labelWithString: "")

    public var title: String = "" {
        didSet {
            guard title != oldValue else { return }
            updateTitle()
        }
    }

    public var icon: NSImage? {
        get { iconView.image }
        set { iconView.image = newValue }
    }

    public var isChecked = false {
        didSet { checkmarkView.isHidden = !isChecked }
    }

    public var isEnabled = true {
        didSet {
            guard isEnabled != oldValue else { return }
            updateTitle()
        }
    }

    public var filterMatchRanges: [NSRange] = [] {
        didSet {
            guard filterMatchRanges != oldValue else { return }
            updateTitle()
        }
    }

    public override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            checkmarkView.cell?.backgroundStyle = backgroundStyle
            updateTitle()
        }
    }

    package var displayedTitle: NSAttributedString {
        titleField.attributedStringValue
    }

    package var checkmarkFrame: NSRect { checkmarkView.alignmentRect(forFrame: checkmarkView.frame) }
    package var iconFrame: NSRect { iconView.alignmentRect(forFrame: iconView.frame) }
    package var titleFrame: NSRect { titleField.alignmentRect(forFrame: titleField.frame) }

    public override func setup() {
        super.setup()
        let checkmarkConfiguration = NSImage.SymbolConfiguration(pointSize: 0, weight: .semibold, scale: .small)
        checkmarkView.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: "Selected")?
            .withSymbolConfiguration(checkmarkConfiguration)
        checkmarkView.isHidden = true
        checkmarkView.translatesAutoresizingMaskIntoConstraints = false

        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: Self.titleFontSize, weight: .regular)
        iconView.translatesAutoresizingMaskIntoConstraints = false

        titleField.font = .systemFont(ofSize: Self.titleFontSize)
        titleField.lineBreakMode = .byTruncatingTail
        titleField.allowsExpansionToolTips = true
        titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleField.translatesAutoresizingMaskIntoConstraints = false

        textField = titleField
        imageView = iconView

        addSubview(checkmarkView)
        addSubview(iconView)
        addSubview(titleField)

        NSLayoutConstraint.activate([
            checkmarkView.leadingAnchor.constraint(equalTo: leadingAnchor),
            checkmarkView.centerYAnchor.constraint(equalTo: centerYAnchor),
            checkmarkView.widthAnchor.constraint(equalToConstant: Self.checkmarkSize),
            checkmarkView.heightAnchor.constraint(equalToConstant: Self.checkmarkSize),

            iconView.leadingAnchor.constraint(equalTo: checkmarkView.trailingAnchor, constant: Self.checkmarkIconSpacing),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: Self.iconSize),
            iconView.heightAnchor.constraint(equalToConstant: Self.iconSize),

            titleField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: Self.iconTitleSpacing),
            titleField.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            titleField.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        updateTitle()
    }

    private func updateTitle() {
        let baseColor: NSColor = isEnabled ? .labelColor : .secondaryLabelColor
        let font = NSFont.systemFont(ofSize: Self.titleFontSize)
        guard !filterMatchRanges.isEmpty else {
            titleField.textColor = baseColor
            titleField.stringValue = title
            return
        }
        let isEmphasized = backgroundStyle == .emphasized
        let nonMatchingColor: NSColor = isEmphasized
            ? .alternateSelectedControlTextColor.withAlphaComponent(Self.selectedNonMatchingAlpha)
            : .secondaryLabelColor
        let matchingColor: NSColor = isEmphasized ? .alternateSelectedControlTextColor : .textColor
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byTruncatingTail
        let attributedTitle = NSMutableAttributedString(string: title, attributes: [
            .font: font,
            .foregroundColor: nonMatchingColor,
            .paragraphStyle: paragraphStyle,
        ])
        let boldFont = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        let titleLength = (title as NSString).length
        for range in filterMatchRanges {
            guard range.location != NSNotFound,
                  range.location >= 0,
                  range.length >= 0,
                  range.location <= titleLength - range.length
            else { continue }
            attributedTitle.addAttributes([.font: boldFont, .foregroundColor: matchingColor], range: range)
        }
        titleField.attributedStringValue = attributedTitle
    }
}
