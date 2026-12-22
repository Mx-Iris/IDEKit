import AppKit

/// Shared toolbar design-version helper decoupled from any single view class.
package enum ToolbarMetrics {
    package static var usesGlassToolbarMetrics: Bool {
        if #available(macOS 26.0, *) { true } else { false }
    }
}

/// Single-component Xcode-style scheme/scope picker drawn with trailing 10-point fade-out, hover
/// highlight, optional hover chevron, and mouse-down action firing for popover tracking.
@MainActor
public final class ToolbarPopoverPicker: NSControl {
    public enum Style: Hashable, Sendable {
        /// Placed at the leading edge of a `ToolbarActivityView` capsule (Xcode 26 style).
        case activityView
        /// Placed centered inside a toolbar item (Xcode 27 style).
        case toolbar
    }

    public enum Icon: Equatable {
        /// Raster or template picture drawn inside the style's square icon box.
        case image(NSImage)
        /// SF Symbol drawn at its merged symbol configuration size in `.toolbar` style.
        case symbol(NSImage)

        public static func == (leftIcon: Icon, rightIcon: Icon) -> Bool {
            switch (leftIcon, rightIcon) {
            case let (.image(leftImage), .image(rightImage)),
                 let (.symbol(leftImage), .symbol(rightImage)):
                leftImage === rightImage
            default:
                false
            }
        }
    }

    enum Change {
        case hover
        case popover
        case wantedWidth
    }

    struct Metrics: Equatable {
        var font: NSFont
        var height: CGFloat
        var leadingInset: CGFloat
        var trailingInset: CGFloat
        var iconSize: CGFloat
        var symbolConfiguration: NSImage.SymbolConfiguration?
        var highlightHeight: CGFloat
        var highlightLeadingInset: CGFloat
        var highlightVerticalInset: CGFloat
        var drawsCapsuleHighlight: Bool
        var showsHoverChevron: Bool

        static func activityView(usesGlassMetrics: Bool) -> Metrics {
            let font = NSFont.systemFont(ofSize: NSFont.systemFontSize(for: .small))
            if usesGlassMetrics {
                return Metrics(
                    font: font,
                    height: 24,
                    leadingInset: 6,
                    trailingInset: 15,
                    iconSize: 16,
                    symbolConfiguration: nil,
                    highlightHeight: 24,
                    highlightLeadingInset: 0,
                    highlightVerticalInset: 0,
                    drawsCapsuleHighlight: true,
                    showsHoverChevron: true
                )
            }
            return Metrics(
                font: font,
                height: 22,
                leadingInset: 7,
                trailingInset: 14,
                iconSize: 16,
                symbolConfiguration: nil,
                highlightHeight: 21,
                highlightLeadingInset: 5,
                highlightVerticalInset: 1,
                drawsCapsuleHighlight: false,
                showsHoverChevron: true
            )
        }

        @MainActor
        static let toolbar: Metrics = {
            let font = NSFont.systemFont(ofSize: NSFont.systemFontSize(for: .large))
            return Metrics(
                font: font,
                height: 28,
                leadingInset: 6,
                trailingInset: 6,
                iconSize: 18,
                symbolConfiguration: NSImage.SymbolConfiguration(pointSize: font.pointSize, weight: .medium, scale: .large),
                highlightHeight: 28,
                highlightLeadingInset: 0,
                highlightVerticalInset: 0,
                drawsCapsuleHighlight: true,
                showsHoverChevron: false
            )
        }()
    }

    static let iconTitleSpacing: CGFloat = 4
    static let wantedWidthAllowance: CGFloat = 2
    static let titleFadeWidth: CGFloat = 10
    static let titleFadeThreshold: CGFloat = 0.9
    static let minimumTitleRoom: CGFloat = 3
    static let chevronTrailingMargin: CGFloat = 3

    static let highlightColor = NSColor(name: "ToolbarPopoverPicker.highlight") { appearance in
        isDark(appearance) ? NSColor.white.withAlphaComponent(0.05) : NSColor.black.withAlphaComponent(0.05)
    }

    public let style: Style

    /// Accessible label exposed to VoiceOver for this pop-up selector.
    public var pickerAccessibilityLabel: String

    let metrics: Metrics

    public var title: String = "" {
        didSet {
            guard title != oldValue else { return }
            wantedWidthDidChange()
        }
    }

    public var icon: Icon? {
        didSet {
            guard icon != oldValue else { return }
            drawnIcon = icon.map { Self.makeDrawnIcon(for: $0, metrics: metrics) }
            wantedWidthDidChange()
        }
    }

    private(set) var drawnIcon: DrawnIcon?

    struct DrawnIcon {
        var image: NSImage
        var size: NSSize
        var isSymbol: Bool
    }

    private static func makeDrawnIcon(for icon: Icon, metrics: Metrics) -> DrawnIcon {
        let box = NSSize(width: metrics.iconSize, height: metrics.iconSize)
        switch icon {
        case .image(let image):
            return DrawnIcon(image: image, size: box, isSymbol: false)
        case .symbol(let symbol):
            guard let configuration = metrics.symbolConfiguration,
                  let configuredSymbol = symbol.withSymbolConfiguration(symbol.symbolConfiguration.applying(configuration))
            else {
                return DrawnIcon(image: symbol, size: box, isSymbol: true)
            }
            return DrawnIcon(image: configuredSymbol, size: configuredSymbol.size, isSymbol: true)
        }
    }

    /// Keeps the hovered highlight active while an attached popover is shown.
    public var isShowingPopover = false {
        didSet {
            guard isShowingPopover != oldValue else { return }
            needsDisplay = true
            changeHandler?(.popover)
        }
    }

    public private(set) var isHovered = false {
        didSet {
            guard isHovered != oldValue else { return }
            needsDisplay = true
            changeHandler?(.hover)
        }
    }

    var changeHandler: ((Change) -> Void)?

    private var hoverTrackingArea: NSTrackingArea?
    nonisolated(unsafe) private var windowObservers: [NSObjectProtocol] = []

    public init(style: Style, accessibilityLabel: String = "Selector") {
        self.style = style
        self.pickerAccessibilityLabel = accessibilityLabel
        switch style {
        case .activityView:
            self.metrics = .activityView(usesGlassMetrics: ToolbarMetrics.usesGlassToolbarMetrics)
        case .toolbar:
            self.metrics = .toolbar
        }
        super.init(frame: NSRect(x: 0, y: 0, width: 0, height: metrics.height))
        focusRingType = .none
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        for observer in windowObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    public override var isFlipped: Bool { true }
    public override var acceptsFirstResponder: Bool { false }

    public override var isEnabled: Bool {
        didSet { needsDisplay = true }
    }

    // MARK: - Sizing

    public var componentWidth: CGFloat {
        let iconWidth: CGFloat = drawnIcon?.size.width ?? 0
        let titleWidth = title.isEmpty ? 0 : titleSize.width + (drawnIcon == nil ? 0 : Self.iconTitleSpacing)
        return metrics.leadingInset + iconWidth + titleWidth + metrics.trailingInset
    }

    private var iconSlotSize: NSSize {
        drawnIcon?.size ?? NSSize(width: metrics.iconSize, height: metrics.iconSize)
    }

    public var wantedWidth: CGFloat {
        componentWidth + Self.wantedWidthAllowance
    }

    package var showsWholeComponent: Bool {
        bounds.width >= componentWidth.rounded(.up)
    }

    public override var intrinsicContentSize: NSSize {
        NSSize(width: wantedWidth.rounded(.up), height: metrics.height)
    }

    private var titleSize: NSSize {
        attributedTitle(color: .labelColor).size()
    }

    private func wantedWidthDidChange() {
        invalidateIntrinsicContentSize()
        needsDisplay = true
        changeHandler?(.wantedWidth)
    }

    // MARK: - Content Geometry

    package func titleLayout(forWidth width: CGFloat) -> (rect: NSRect, fades: Bool)? {
        guard !title.isEmpty else { return nil }
        let textOffset = metrics.leadingInset + (drawnIcon.map { $0.size.width + Self.iconTitleSpacing } ?? 0)
        guard width - (textOffset + metrics.trailingInset) > Self.minimumTitleRoom else { return nil }
        let measuredSize = titleSize
        let availableWidth = width - (textOffset + metrics.trailingInset - Self.wantedWidthAllowance)
        let scale = backingScaleFactor
        let originY = ((bounds.midY - measuredSize.height / 2) * scale).rounded(.down) / scale
        let fades = measuredSize.width - availableWidth > Self.titleFadeThreshold
        return (NSRect(x: textOffset, y: originY, width: min(measuredSize.width, availableWidth), height: measuredSize.height), fades)
    }

    var iconRect: NSRect {
        let size = iconSlotSize
        let scale = backingScaleFactor
        let originY = ((bounds.height - size.height) / 2 * scale).rounded(.down) / scale
        return NSRect(x: metrics.leadingInset, y: originY, width: size.width, height: size.height)
    }

    var highlightRect: NSRect {
        let scale = backingScaleFactor
        var rect = NSRect(x: 0, y: 0, width: bounds.width, height: min(bounds.height, metrics.highlightHeight))
        if bounds.height > rect.height {
            rect.origin.y = ((bounds.midY - rect.height / 2) * scale).rounded(.down) / scale
        }
        rect.origin.x += metrics.highlightLeadingInset
        rect.size.width -= metrics.highlightLeadingInset
        return rect.insetBy(dx: 0, dy: metrics.highlightVerticalInset)
    }

    var drawsHighlight: Bool {
        isHovered || isShowingPopover
    }

    private var backingScaleFactor: CGFloat {
        window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    // MARK: - Drawing

    public override func draw(_ dirtyRect: NSRect) {
        let isActive = drawsActive
        if drawsHighlight {
            if metrics.showsHoverChevron {
                drawChevron(isActive: isActive)
            }
            let currentHighlightRect = highlightRect
            let radius = metrics.drawsCapsuleHighlight ? currentHighlightRect.height / 2 : 4
            Self.highlightColor.setFill()
            NSBezierPath(roundedRect: currentHighlightRect, xRadius: radius, yRadius: radius).fill()
        }
        if let drawnIcon {
            drawIcon(drawnIcon, isActive: isActive)
        }
        drawTitle()
    }

    private var drawsActive: Bool {
        isEnabled && (window?.isKeyWindow ?? true)
    }

    private var titleColor: NSColor {
        if window?.isKeyWindow ?? true {
            return isEnabled ? .labelColor : .secondaryLabelColor
        }
        return Self.isDark(effectiveAppearance) && isEnabled ? .secondaryLabelColor : .tertiaryLabelColor
    }

    private func attributedTitle(color: NSColor) -> NSAttributedString {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byClipping
        return NSAttributedString(string: title, attributes: [
            .font: metrics.font,
            .foregroundColor: color,
            .paragraphStyle: paragraphStyle,
        ])
    }

    private func drawTitle() {
        guard let layout = titleLayout(forWidth: bounds.width), let context = NSGraphicsContext.current else { return }
        let titleString = attributedTitle(color: titleColor)
        guard layout.fades else {
            titleString.draw(at: layout.rect.origin)
            return
        }
        context.saveGraphicsState()
        context.cgContext.beginTransparencyLayer(in: layout.rect, auxiliaryInfo: nil)
        NSBezierPath(rect: layout.rect).addClip()
        titleString.draw(at: layout.rect.origin)
        let fadeRect = NSRect(
            x: layout.rect.maxX - Self.titleFadeWidth,
            y: layout.rect.minY,
            width: Self.titleFadeWidth,
            height: layout.rect.height
        )
        context.cgContext.setBlendMode(.destinationIn)
        NSGradient(starting: .black, ending: .clear)?.draw(in: fadeRect, angle: 0)
        context.cgContext.endTransparencyLayer()
        context.restoreGraphicsState()
    }

    private func drawIcon(_ drawnIcon: DrawnIcon, isActive: Bool) {
        let image = drawnIcon.image
        let box = iconRect
        let imageSize = image.size
        guard imageSize.width > 0, imageSize.height > 0 else { return }
        let scale = min(box.width / imageSize.width, box.height / imageSize.height)
        let drawnSize = NSSize(width: imageSize.width * scale, height: imageSize.height * scale)
        let drawnRect = NSRect(
            x: box.midX - drawnSize.width / 2,
            y: box.midY - drawnSize.height / 2,
            width: drawnSize.width,
            height: drawnSize.height
        )
        let fraction: CGFloat = isActive ? 1 : 0.5
        let renderedImage = image.isTemplate && !drawnIcon.isSymbol ? Self.tinted(image, with: titleColor) : image
        renderedImage.draw(
            in: drawnRect,
            from: .zero,
            operation: .sourceOver,
            fraction: fraction,
            respectFlipped: true,
            hints: nil
        )
    }

    private func drawChevron(isActive: Bool) {
        let configuration = NSImage.SymbolConfiguration(pointSize: 8, weight: isActive ? .medium : .bold)
        guard let chevron = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        else { return }
        let areaWidth = metrics.trailingInset - (metrics.drawsCapsuleHighlight ? Self.chevronTrailingMargin : 0)
        let area = NSRect(x: bounds.maxX - metrics.trailingInset, y: 0, width: areaWidth, height: bounds.height)
        let chevronRect = NSRect(
            x: area.midX - chevron.size.width / 2,
            y: area.midY - chevron.size.height / 2,
            width: chevron.size.width,
            height: chevron.size.height
        )
        guard chevronRect.minX > bounds.minX + metrics.leadingInset + iconSlotSize.width else { return }
        let tint: NSColor = if Self.isDark(effectiveAppearance) {
            isActive ? .labelColor : .secondaryLabelColor
        } else {
            isActive ? .labelColor : .tertiaryLabelColor
        }
        Self.tinted(chevron, with: tint).draw(
            in: chevronRect,
            from: .zero,
            operation: .sourceOver,
            fraction: 1,
            respectFlipped: true,
            hints: nil
        )
    }

    private static func tinted(_ image: NSImage, with color: NSColor) -> NSImage {
        NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
    }

    nonisolated static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    // MARK: - Pointer

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        var options: NSTrackingArea.Options = [
            .mouseEnteredAndExited,
            .activeAlways,
            .enabledDuringMouseDrag,
            .inVisibleRect,
        ]
        let pointerLocation = window.map { convert($0.mouseLocationOutsideOfEventStream, from: nil) }
        if let pointerLocation, bounds.contains(pointerLocation) {
            options.insert(.assumeInside)
        }
        let trackingArea = NSTrackingArea(rect: .zero, options: options, owner: self, userInfo: nil)
        addTrackingArea(trackingArea)
        hoverTrackingArea = trackingArea
    }

    public override func mouseEntered(with event: NSEvent) {
        isHovered = true
    }

    public override func mouseExited(with event: NSEvent) {
        isHovered = false
    }

    package func setHoveredForTesting(_ hovered: Bool) {
        isHovered = hovered
    }

    public override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        sendAction(action, to: target)
    }

    public override func rightMouseDown(with event: NSEvent) {
        mouseDown(with: event)
    }

    // MARK: - Window

    public override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        for observer in windowObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        windowObservers = []
        guard let newWindow else { return }
        for notificationName in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            let observer = NotificationCenter.default.addObserver(
                forName: notificationName,
                object: newWindow,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.needsDisplay = true
                }
            }
            windowObservers.append(observer)
        }
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    // MARK: - Accessibility

    public override func isAccessibilityElement() -> Bool { true }
    public override func accessibilityRole() -> NSAccessibility.Role? { .popUpButton }
    public override func accessibilityLabel() -> String? { pickerAccessibilityLabel }
    public override func accessibilityValue() -> Any? { title }

    public override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        return sendAction(action, to: target)
    }

    public override func accessibilityPerformShowMenu() -> Bool {
        accessibilityPerformPress()
    }
}
