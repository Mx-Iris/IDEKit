import AppKit
import ObjectiveC

public extension NSView {
    /// Visual styling and shimmer animation parameters for `showSkeleton(using:)`.
    struct SkeletonConfiguration: Sendable {
        public enum Direction: Hashable, Sendable {
            case leftToRight
            case rightToLeft
        }

        public enum Style: Hashable, Sendable {
            case full
            case code
        }

        public var style: Style
        public var baseColor: NSColor
        public var highlightColor: NSColor
        public var lineHeight: CGFloat
        public var lineSpacing: CGFloat
        public var cornerRadius: CGFloat
        public var direction: Direction
        public var animationDuration: TimeInterval
        public var angle: CGFloat
        public var contentInsets: NSSize

        public static let `default` = SkeletonConfiguration(
            style: .full,
            baseColor: NSColor.textColor.withAlphaComponent(0.08),
            highlightColor: NSColor.white.withAlphaComponent(0.3),
            lineHeight: 14.0,
            lineSpacing: 8.0,
            cornerRadius: 4.0,
            direction: .leftToRight,
            animationDuration: 1.8,
            angle: 20.0
        )

        public static let codeEditor = SkeletonConfiguration(
            style: .code,
            baseColor: NSColor.textColor.withAlphaComponent(0.08),
            highlightColor: NSColor.white.withAlphaComponent(0.25),
            lineHeight: 15.0,
            lineSpacing: 6.0,
            cornerRadius: 2.0,
            direction: .leftToRight,
            animationDuration: 1.8,
            angle: 20.0
        )

        public init(
            style: Style = .full,
            baseColor: NSColor? = nil,
            highlightColor: NSColor? = nil,
            lineHeight: CGFloat = 14.0,
            lineSpacing: CGFloat = 8.0,
            cornerRadius: CGFloat = 4.0,
            direction: Direction = .leftToRight,
            animationDuration: TimeInterval = 1.5,
            angle: CGFloat = 20.0,
            contentInsets: NSSize = NSSize(width: 5, height: 5)
        ) {
            self.style = style
            self.baseColor = baseColor ?? NSColor.textColor.withAlphaComponent(0.08)
            self.highlightColor = highlightColor ?? NSColor.textColor.withAlphaComponent(0.3)
            self.lineHeight = lineHeight
            self.lineSpacing = lineSpacing
            self.cornerRadius = cornerRadius
            self.direction = direction
            self.animationDuration = animationDuration
            self.angle = angle
            self.contentInsets = contentInsets
        }
    }

    /// Presents an animated shimmer overlay covering the view, temporarily suspending editing and
    /// hiding text color when invoked on an `NSTextView`.
    @MainActor
    func showSkeleton(using configuration: SkeletonConfiguration = .default) {
        if skeletonState.overlayView != nil { return }

        // Discard any still-fading overlays from a prior hide so overlays never visually stack.
        for fadingOverlay in skeletonState.fadingOverlayViews {
            fadingOverlay.stopAnimating()
            fadingOverlay.removeFromSuperview()
        }
        skeletonState.fadingOverlayViews.removeAll()

        if let textView = self as? NSTextView {
            // Preserve the true original attributes if a previous hide animation had not restored
            // them yet; never snapshot the temporary hidden values.
            if skeletonState.savedTextViewState == nil {
                skeletonState.savedTextViewState = SkeletonState.SavedTextViewState(
                    isEditable: textView.isEditable,
                    isSelectable: textView.isSelectable,
                    textColor: textView.textColor
                )
            }

            textView.isSelectable = false
            textView.isEditable = false
            textView.textColor = .clear
        }

        let overlayView = SkeletonOverlayView(frame: bounds, configuration: configuration)
        overlayView.translatesAutoresizingMaskIntoConstraints = false
        overlayView.alphaValue = 0
        addSubview(overlayView)

        NSLayoutConstraint.activate([
            overlayView.topAnchor.constraint(equalTo: topAnchor),
            overlayView.bottomAnchor.constraint(equalTo: bottomAnchor),
            overlayView.leadingAnchor.constraint(equalTo: leadingAnchor),
            overlayView.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])

        overlayView.startAnimating()
        skeletonState.overlayView = overlayView

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.35
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            overlayView.animator().alphaValue = 1.0
        }
    }

    /// Fades out and removes the active shimmer overlay, restoring saved `NSTextView` state.
    @MainActor
    func hideSkeleton(animated: Bool = true) {
        let activeOverlayView = skeletonState.overlayView
        skeletonState.overlayView = nil

        if !animated {
            if let activeOverlayView {
                activeOverlayView.stopAnimating()
                activeOverlayView.removeFromSuperview()
            }
            for fadingOverlay in skeletonState.fadingOverlayViews {
                fadingOverlay.stopAnimating()
                fadingOverlay.removeFromSuperview()
            }
            skeletonState.fadingOverlayViews.removeAll()
            restoreSavedTextViewStateIfIdle()
            return
        }

        guard let overlayView = activeOverlayView else { return }
        skeletonState.fadingOverlayViews.append(overlayView)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            overlayView.animator().alphaValue = 0.0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                overlayView.stopAnimating()
                overlayView.removeFromSuperview()
                guard let self else { return }
                self.skeletonState.fadingOverlayViews.removeAll { $0 === overlayView }
                self.restoreSavedTextViewStateIfIdle()
            }
        }
    }

    @MainActor
    private func restoreSavedTextViewStateIfIdle() {
        guard skeletonState.overlayView == nil,
              skeletonState.fadingOverlayViews.isEmpty,
              let savedTextViewState = skeletonState.savedTextViewState
        else { return }
        skeletonState.savedTextViewState = nil
        if let textView = self as? NSTextView {
            textView.isEditable = savedTextViewState.isEditable
            textView.isSelectable = savedTextViewState.isSelectable
            textView.textColor = savedTextViewState.textColor ?? .labelColor
        }
    }

    @MainActor
    package var isShowingSkeletonOverlay: Bool {
        skeletonState.overlayView != nil
    }

    @MainActor
    package var skeletonMaskPathBoundingBox: CGRect? {
        skeletonState.overlayView?.maskPathBoundingBox
    }
}

// MARK: - Associated State & Overlay View

@MainActor
private final class SkeletonState {
    struct SavedTextViewState {
        var isEditable: Bool
        var isSelectable: Bool
        var textColor: NSColor?
    }

    weak var overlayView: SkeletonOverlayView?
    var fadingOverlayViews: [SkeletonOverlayView] = []
    var savedTextViewState: SavedTextViewState?
}

@MainActor
private var skeletonStateAssociationKey: UInt8 = 0

private extension NSView {
    @MainActor
    var skeletonState: SkeletonState {
        if let existingState = objc_getAssociatedObject(self, &skeletonStateAssociationKey) as? SkeletonState {
            return existingState
        }
        let createdState = SkeletonState()
        objc_setAssociatedObject(self, &skeletonStateAssociationKey, createdState, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return createdState
    }
}

@MainActor
private final class SkeletonOverlayView: NSView {
    var configuration: NSView.SkeletonConfiguration

    private let containerLayer = CALayer()
    private let shapeMaskLayer = CAShapeLayer()
    private let backgroundLayer = CALayer()
    private let shineLayer = CAGradientLayer()

    init(frame: NSRect, configuration: NSView.SkeletonConfiguration) {
        self.configuration = configuration
        super.init(frame: frame)
        setupLayers()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    var maskPathBoundingBox: CGRect? {
        shapeMaskLayer.path?.boundingBoxOfPath
    }

    private func setupLayers() {
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        guard let rootLayer = layer else { return }

        containerLayer.backgroundColor = NSColor.clear.cgColor
        containerLayer.mask = shapeMaskLayer
        rootLayer.addSublayer(containerLayer)

        backgroundLayer.backgroundColor = configuration.baseColor.cgColor
        containerLayer.addSublayer(backgroundLayer)

        shineLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
        shineLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
        shineLayer.locations = [0.0, 0.3, 0.5, 0.7, 1.0]
        containerLayer.addSublayer(shineLayer)
    }

    override func updateLayer() {
        super.updateLayer()

        backgroundLayer.backgroundColor = configuration.baseColor.cgColor
        let highlight = configuration.highlightColor.cgColor
        let faint = configuration.highlightColor
            .withAlphaComponent(configuration.highlightColor.alphaComponent * 0.2)
            .cgColor
        let clear = NSColor.clear.cgColor

        shineLayer.colors = [clear, faint, highlight, faint, clear]
    }

    override func layout() {
        super.layout()

        withoutImplicitAnimations {
            let currentBounds = self.bounds
            containerLayer.frame = currentBounds
            backgroundLayer.frame = currentBounds
            setupMaskShape(bounds: currentBounds)

            let angleRadians = (configuration.angle.isFinite ? configuration.angle : 0) * .pi / 180.0
            let tangent = tan(angleRadians)
            let extraWidth = tangent.isFinite ? currentBounds.height * abs(tangent) : 0
            let totalWidth = currentBounds.width + extraWidth + (currentBounds.width * 1.5)
            let totalHeight = currentBounds.height * 2.0

            shineLayer.frame = CGRect(
                x: (currentBounds.width - totalWidth) / 2,
                y: (currentBounds.height - totalHeight) / 2,
                width: totalWidth,
                height: totalHeight
            )
            shineLayer.transform = CATransform3DMakeRotation(-angleRadians, 0, 0, 1)
        }

        startAnimating()
    }

    private func setupMaskShape(bounds: CGRect) {
        guard bounds.width.isFinite, bounds.height.isFinite,
              bounds.width > 0, bounds.height > 0,
              configuration.contentInsets.width.isFinite, configuration.contentInsets.height.isFinite,
              configuration.lineHeight.isFinite, configuration.lineHeight > 0,
              configuration.lineSpacing.isFinite
        else {
            shapeMaskLayer.path = nil
            return
        }

        let startX = configuration.contentInsets.width
        let maximumAvailableWidth = bounds.width - (configuration.contentInsets.width * 2)
        guard maximumAvailableWidth > 0 else {
            shapeMaskLayer.path = nil
            return
        }

        let effectiveRowHeight = configuration.lineHeight + configuration.lineSpacing
        guard effectiveRowHeight > 0 else {
            shapeMaskLayer.path = nil
            return
        }

        let path = CGMutablePath()
        let rawCornerRadius = configuration.cornerRadius.isFinite ? max(0, configuration.cornerRadius) : 0
        var currentY = configuration.contentInsets.height
        var rowIndex = 0

        while currentY < bounds.height {
            var lineWidth = maximumAvailableWidth
            if configuration.style == .code {
                let deterministicSeed = sin(Double(rowIndex) * 13.0)
                let widthRatio = CGFloat((deterministicSeed + 1.0) / 2.0 * 0.6 + 0.4)
                lineWidth = maximumAvailableWidth * widthRatio
            }
            let barRect = CGRect(x: startX, y: currentY, width: lineWidth, height: configuration.lineHeight)
            let clampedCornerRadius = min(rawCornerRadius, barRect.width / 2, barRect.height / 2)
            let roundedRect = CGPath(
                roundedRect: barRect,
                cornerWidth: clampedCornerRadius,
                cornerHeight: clampedCornerRadius,
                transform: nil
            )
            path.addPath(roundedRect)
            currentY += effectiveRowHeight
            rowIndex += 1
        }

        shapeMaskLayer.path = path.isEmpty ? nil : path
    }

    func startAnimating() {
        shineLayer.removeAnimation(forKey: "slide")
        let boundsWidth = bounds.width
        let startX = -boundsWidth * 1.5
        let endX = boundsWidth * 1.5

        let animation = CABasicAnimation(keyPath: "transform.translation.x")
        if configuration.direction == .leftToRight {
            animation.fromValue = startX
            animation.toValue = endX
        } else {
            animation.fromValue = endX
            animation.toValue = startX
        }
        animation.duration = configuration.animationDuration
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        animation.timingFunction = CAMediaTimingFunction(name: .linear)
        shineLayer.add(animation, forKey: "slide")
    }

    func stopAnimating() {
        shineLayer.removeAllAnimations()
    }
}
