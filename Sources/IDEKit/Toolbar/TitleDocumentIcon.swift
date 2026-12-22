import AppKit

/// Renders a flat-colored document icon aligned to Xcode 27's 18-point window title slot, growing
/// symmetrically on whole points so symbols wider than 18 pt overhang instead of clipping.
@MainActor
public enum TitleDocumentIcon {
    /// `NSImage.SymbolConfiguration(pointSize: 13, weight: .medium, scale: .large)`.
    public static let symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium, scale: .large)

    /// Base slot size centered on the glyph's alignment rectangle.
    public static let slotSize = NSSize(
        width: TitleActivityIndicatorView.slotSize,
        height: TitleActivityIndicatorView.slotSize
    )

    /// Returns a dynamically rendered image of `symbol` filled with `color` and pixel-centered on
    /// its alignment rectangle.
    public static func image(symbol: NSImage, color: NSColor) -> NSImage {
        let configuredSymbol = symbol.withSymbolConfiguration(symbolConfiguration) ?? symbol
        let fillColor = color
        let alignmentRect = configuredSymbol.alignmentRect
        let symbolSize = configuredSymbol.size
        let offset = CGPoint(
            x: -alignmentRect.width / 2 - alignmentRect.minX,
            y: -alignmentRect.height / 2 - alignmentRect.minY
        )
        let halfWidth = max(slotSize.width / 2, -offset.x, offset.x + symbolSize.width).rounded(.up)
        let halfHeight = max(slotSize.height / 2, -offset.y, offset.y + symbolSize.height).rounded(.up)
        let renderedImage = NSImage(size: NSSize(width: halfWidth * 2, height: halfHeight * 2), flipped: false) { rect in
            guard let context = NSGraphicsContext.current else { return false }
            let backingScale = context.cgContext.userSpaceToDeviceSpaceTransform.a
            let pixelScale = backingScale > 0 ? backingScale : 1
            func pixelAligned(_ value: CGFloat) -> CGFloat {
                (value * pixelScale).rounded() / pixelScale
            }
            let origin = CGPoint(
                x: pixelAligned(rect.midX + offset.x),
                y: pixelAligned(rect.midY + offset.y)
            )
            context.saveGraphicsState()
            context.cgContext.beginTransparencyLayer(in: rect, auxiliaryInfo: nil)
            configuredSymbol.draw(
                in: CGRect(origin: origin, size: symbolSize),
                from: .zero,
                operation: .sourceOver,
                fraction: 1
            )
            fillColor.setFill()
            rect.fill(using: .sourceIn)
            context.cgContext.endTransparencyLayer()
            context.restoreGraphicsState()
            return true
        }
        renderedImage.isTemplate = false
        return renderedImage
    }
}
