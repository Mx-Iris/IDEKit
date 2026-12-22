import AppKit
import UIFoundation

/// Manual pixel-aligned frame layout for high-throughput table/outline rows displaying leading
/// icons, a centered title (+ optional subtitle), and trailing tags without Auto Layout overhead.
///
/// Coordinates are unflipped (matching `NSTableCellView`), and every origin and text width rounds
/// to whole points.
public enum IconTitleTagRowLayout {
    public struct Input: Equatable {
        public var contentInsets: NSEdgeInsets
        public var minimumHeight: CGFloat?
        public var iconSizes: [NSSize]
        public var tagSizes: [NSSize]
        public var titleLineHeight: CGFloat
        public var subtitleLineHeight: CGFloat?

        public init(
            contentInsets: NSEdgeInsets = NSEdgeInsets(),
            minimumHeight: CGFloat? = nil,
            iconSizes: [NSSize],
            tagSizes: [NSSize] = [],
            titleLineHeight: CGFloat,
            subtitleLineHeight: CGFloat? = nil
        ) {
            self.contentInsets = contentInsets
            self.minimumHeight = minimumHeight
            self.iconSizes = iconSizes
            self.tagSizes = tagSizes
            self.titleLineHeight = titleLineHeight
            self.subtitleLineHeight = subtitleLineHeight
        }

        public static func == (left: Input, right: Input) -> Bool {
            NSEdgeInsetsEqual(left.contentInsets, right.contentInsets)
                && left.minimumHeight == right.minimumHeight
                && left.iconSizes == right.iconSizes
                && left.tagSizes == right.tagSizes
                && left.titleLineHeight == right.titleLineHeight
                && left.subtitleLineHeight == right.subtitleLineHeight
        }
    }

    public struct Frames: Equatable {
        public var iconFrames: [NSRect]
        public var titleFrame: NSRect
        public var subtitleFrame: NSRect?
        public var tagFrames: [NSRect]
    }

    public static let itemSpacing: CGFloat = 6
    public static let tagSpacing: CGFloat = 4
    public static let lineSpacing: CGFloat = 2

    public static func frames(in bounds: NSRect, for input: Input) -> Frames {
        let contentRect = NSRect(
            x: bounds.minX + input.contentInsets.left,
            y: bounds.minY + input.contentInsets.bottom,
            width: max(0, bounds.width - input.contentInsets.left - input.contentInsets.right),
            height: max(0, bounds.height - input.contentInsets.top - input.contentInsets.bottom)
        )

        var leadingX = contentRect.minX
        var iconFrames: [NSRect] = []
        for iconSize in input.iconSizes {
            iconFrames.append(
                centeredVertically(width: iconSize.width, height: iconSize.height, originX: leadingX.rounded(), in: contentRect)
            )
            leadingX += iconSize.width + itemSpacing
        }
        leadingX = leadingX.rounded()

        var tagFrames: [NSRect] = []
        var textTrailingX = contentRect.maxX
        if !input.tagSizes.isEmpty {
            let tagsWidth = input.tagSizes.reduce(0) { $0 + $1.width } + tagSpacing * CGFloat(input.tagSizes.count - 1)
            let tagsStartX = (contentRect.maxX - tagsWidth).rounded(.down)
            var currentTagX = tagsStartX
            for tagSize in input.tagSizes {
                tagFrames.append(
                    centeredVertically(width: tagSize.width, height: tagSize.height, originX: currentTagX.rounded(), in: contentRect)
                )
                currentTagX += tagSize.width + tagSpacing
            }
            textTrailingX = tagsStartX - itemSpacing
        }

        let textWidth = max(0, (textTrailingX - leadingX).rounded(.down))
        let textTopY = (contentRect.midY + textBlockHeight(for: input) / 2).rounded()
        let titleFrame = NSRect(x: leadingX, y: textTopY - input.titleLineHeight, width: textWidth, height: input.titleLineHeight)
        let subtitleFrame = input.subtitleLineHeight.map { subtitleLineHeight in
            NSRect(x: leadingX, y: titleFrame.minY - lineSpacing - subtitleLineHeight, width: textWidth, height: subtitleLineHeight)
        }

        return Frames(iconFrames: iconFrames, titleFrame: titleFrame, subtitleFrame: subtitleFrame, tagFrames: tagFrames)
    }

    public static func height(for input: Input) -> CGFloat {
        let tallestPart = max(
            textBlockHeight(for: input),
            input.iconSizes.map(\.height).max() ?? 0,
            input.tagSizes.map(\.height).max() ?? 0
        )
        return input.contentInsets.top + max(input.minimumHeight ?? 0, tallestPart) + input.contentInsets.bottom
    }

    /// Measures and caches the exact single-line intrinsic height a real `Label` assigns to `font`
    /// (avoiding metric formula drift such as 10 pt system text measuring 13 pt rather than 12 pt).
    @MainActor
    public static func lineHeight(of font: NSFont) -> CGFloat {
        if let cachedHeight = lineHeightsByFont[font] {
            return cachedHeight
        }
        measuringLabel.attributedStringValue = NSAttributedString(string: "Xy", attributes: [.font: font])
        let measuredHeight = measuringLabel.intrinsicContentSize.height
        lineHeightsByFont[font] = measuredHeight
        return measuredHeight
    }

    @MainActor
    private static var lineHeightsByFont: [NSFont: CGFloat] = [:]

    @MainActor
    private static let measuringLabel: Label = {
        let label = Label()
        label.maximumNumberOfLines = 1
        return label
    }()

    private static func textBlockHeight(for input: Input) -> CGFloat {
        input.titleLineHeight + (input.subtitleLineHeight.map { lineSpacing + $0 } ?? 0)
    }

    private static func centeredVertically(width: CGFloat, height: CGFloat, originX: CGFloat, in contentRect: NSRect) -> NSRect {
        NSRect(x: originX, y: (contentRect.midY - height / 2).rounded(), width: width, height: height)
    }
}
