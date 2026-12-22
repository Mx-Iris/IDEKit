import AppKit
import IDEKitCore

/// Customizable fonts and colors used by `RowTextStyle.findResult(_:)`.
@MainActor
public struct FindResultRowStyleMetrics {
    public var titleFont: NSFont
    public var subtitleFont: NSFont
    public var titleColor: NSColor
    public var subtitleColor: NSColor
    public var unresolvedTitleColor: NSColor
    public var hitLineFont: NSFont
    public var hitLineColor: NSColor
    public var emphasisFont: NSFont
    public var emphasisColor: NSColor
    public var titleParagraphStyle: NSParagraphStyle

    public init(
        titleFont: NSFont = .systemFont(ofSize: 13),
        subtitleFont: NSFont = .systemFont(ofSize: 11),
        titleColor: NSColor = .labelColor,
        subtitleColor: NSColor = .secondaryLabelColor,
        unresolvedTitleColor: NSColor = .secondaryLabelColor,
        hitLineFont: NSFont = .monospacedSystemFont(ofSize: 11, weight: .regular),
        hitLineColor: NSColor = .secondaryLabelColor,
        emphasisFont: NSFont = .monospacedSystemFont(ofSize: 11, weight: .bold),
        emphasisColor: NSColor = .labelColor,
        titleParagraphStyle: NSParagraphStyle = FindResultRowStyleMetrics.defaultTitleParagraphStyle
    ) {
        self.titleFont = titleFont
        self.subtitleFont = subtitleFont
        self.titleColor = titleColor
        self.subtitleColor = subtitleColor
        self.unresolvedTitleColor = unresolvedTitleColor
        self.hitLineFont = hitLineFont
        self.hitLineColor = hitLineColor
        self.emphasisFont = emphasisFont
        self.emphasisColor = emphasisColor
        self.titleParagraphStyle = titleParagraphStyle
    }

    public static let `default` = FindResultRowStyleMetrics()

    public static let defaultTitleParagraphStyle: NSParagraphStyle = {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = .left
        paragraphStyle.lineBreakMode = .byTruncatingTail
        return paragraphStyle
    }()
}

/// Maps `RowText.Role` runs to AppKit `NSAttributedString` attributes for sidebars, Open Quickly,
/// and Find result lists.
@MainActor
public struct RowTextStyle {
    fileprivate let attributesProvider: (_ role: RowText.Role, _ fontSize: CGFloat?) -> [NSAttributedString.Key: Any]

    public init(attributes: @escaping (_ role: RowText.Role, _ fontSize: CGFloat?) -> [NSAttributedString.Key: Any]) {
        self.attributesProvider = attributes
    }

    /// Standard navigator/inspector row style: system font (default 13 pt), semibold for matched
    /// runs, left-aligned with tail truncation.
    public static let list = RowTextStyle { role, fontSize in
        let pointSize = fontSize ?? 13
        let color: NSColor
        var font = NSFont.systemFont(ofSize: pointSize)
        switch role {
        case .primary, .hitLine:
            color = .labelColor
        case .secondary, .unresolved:
            color = .secondaryLabelColor
        case .tertiary:
            color = .tertiaryLabelColor
        case .emphasized:
            color = .labelColor
            font = NSFont.systemFont(ofSize: pointSize, weight: .semibold)
        }
        return [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: rowParagraphStyle,
        ]
    }

    /// Open Quickly result style matching Xcode 27.2: 17 pt monospaced-digit system font, `-0.2`
    /// tracking, middle truncation, medium weight on matched characters, and 75% selected unmatched
    /// color when highlighted.
    public static func openQuicklyResult(isSelected: Bool) -> RowTextStyle {
        RowTextStyle { role, _ in
            let font: NSFont
            let color: NSColor
            switch role {
            case .emphasized:
                font = OpenQuicklyResultText.matchFont
                color = isSelected ? .alternateSelectedControlTextColor : .textColor
            case .secondary, .tertiary, .unresolved:
                font = OpenQuicklyResultText.font
                color = isSelected ? OpenQuicklyResultText.selectedUnmatchedColor : .secondaryLabelColor
            case .primary, .hitLine:
                font = OpenQuicklyResultText.font
                color = isSelected ? .alternateSelectedControlTextColor : .labelColor
            }
            return [
                .font: font,
                .foregroundColor: color,
                .tracking: OpenQuicklyResultText.tracking,
                .paragraphStyle: OpenQuicklyResultText.paragraphStyle,
            ]
        }
    }

    /// Find navigator and references result row style parameterized by `metrics`.
    public static func findResult(_ metrics: FindResultRowStyleMetrics = .default) -> RowTextStyle {
        RowTextStyle { role, _ in
            switch role {
            case .primary:
                [
                    .font: metrics.titleFont,
                    .foregroundColor: metrics.titleColor,
                    .paragraphStyle: metrics.titleParagraphStyle,
                ]
            case .secondary:
                [
                    .font: metrics.subtitleFont,
                    .foregroundColor: metrics.subtitleColor,
                    .paragraphStyle: metrics.titleParagraphStyle,
                ]
            case .tertiary:
                [
                    .font: metrics.subtitleFont,
                    .foregroundColor: NSColor.tertiaryLabelColor,
                    .paragraphStyle: metrics.titleParagraphStyle,
                ]
            case .unresolved:
                [
                    .font: metrics.titleFont,
                    .foregroundColor: metrics.unresolvedTitleColor,
                    .paragraphStyle: metrics.titleParagraphStyle,
                ]
            case .hitLine:
                [
                    .font: metrics.hitLineFont,
                    .foregroundColor: metrics.hitLineColor,
                ]
            case .emphasized:
                [
                    .font: metrics.emphasisFont,
                    .foregroundColor: metrics.emphasisColor,
                ]
            }
        }
    }

    private static let rowParagraphStyle: NSParagraphStyle = {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = .left
        paragraphStyle.lineBreakMode = .byTruncatingTail
        return paragraphStyle
    }()
}

@MainActor
private enum OpenQuicklyResultText {
    static let font = NSFont.monospacedDigitSystemFont(ofSize: 17, weight: .regular)
    static let matchFont = NSFont.monospacedDigitSystemFont(ofSize: 17, weight: .medium)
    static let selectedUnmatchedColor = NSColor.alternateSelectedControlTextColor.withAlphaComponent(0.75)
    static let tracking: CGFloat = -0.2
    static let paragraphStyle: NSParagraphStyle = {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byTruncatingMiddle
        return paragraphStyle
    }()
}

public extension RowText {
    @MainActor
    func attributedString(in style: RowTextStyle) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for run in runs {
            result.append(NSAttributedString(string: run.string, attributes: style.attributesProvider(run.role, fontSize)))
        }
        return result
    }
}
