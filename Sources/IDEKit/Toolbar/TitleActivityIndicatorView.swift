import AppKit
import QuartzCore
import UIFoundation
import UIFoundationToolbox

/// Xcode 27-style window-title activity indicator drawn in the document icon slot: swaps between
/// the document icon and an animated progress ring + count badge in Core Animation.
@MainActor
public final class TitleActivityIndicatorView: NSControl {
    /// Slot side matching the document icon's base frame.
    public static let slotSize: CGFloat = 18

    /// Outer ring side overhanging the slot by 1 pt per side (line height of 16 pt system font).
    package static let ringSize: CGFloat = {
        let font = NSFont.systemFont(ofSize: 16)
        return ceil(font.ascender + abs(font.descender) + font.leading)
    }()

    package static var thickness: CGFloat { ringSize / 7 }
    package static let visualMinimum: CGFloat = 0.05
    package static let visualMaximumBeforeCompletion: CGFloat = 0.82
    package static let indeterminateVisual: CGFloat = 0.33
    package static let roundedSquareRadiusPercent: CGFloat = 0.26

    static let valueSpring = Spring(response: 0.5, dampingFraction: 0.85)
    static let settleSpring = Spring(response: 0.5, dampingFraction: 1)
    static let retractSpring = Spring(response: 0.25, dampingFraction: 0.85)
    static let rollbackSpring = Spring(response: 1, dampingFraction: 1)

    static let collapseDelay: CFTimeInterval = 0.35
    static let completionContentDelay: CFTimeInterval = 0.45
    static let retractDelay: CFTimeInterval = 0.15
    static let rollbackDuration: TimeInterval = 1
    static let indeterminateStep: CGFloat = 0.25
    static let indeterminateStepDuration: TimeInterval = 0.25

    /// Maximum displayed activity count (capped at 99).
    public static let maximumShownCount = 99

    /// Document icon displayed when idle and revealed when a run completes.
    public var icon: NSImage? {
        didSet { needsDisplay = true }
    }

    /// Whether the enclosing window is key; non-key windows render at 0.5 opacity.
    public private(set) var isInKeyWindow = true

    // MARK: - Layers (package-readable for regression tests)

    package let ringContainerLayer = CALayer()
    package let trackLayer = CAShapeLayer()
    private let shapeLayer = CollapsibleProgressLayer()
    package var progressLayer: CALayer { shapeLayer }
    package let iconLayer = CALayer()
    package let countLabel = Label()

    // MARK: - Animation State

    private var fractionCompleted: Double? = 1
    private var hasAppeared = false
    private var shouldRotateLinearly = false
    private var shouldRotateWithSpring = false
    private var rotations: CGFloat = 0
    private var isRollingBack = false
    package var isRollingBackForTesting: Bool { isRollingBack }
    package var rollbackResetDuration: TimeInterval = TitleActivityIndicatorView.rollbackDuration
    private var collapseCenter = false
    private var centerWasCollapsed = false
    private var showingCompletionContent = false
    private var activityCount = 0
    private var sequenceGeneration = 0
    private var rotationGeneration = 0
    private var rollbackGeneration = 0
    package private(set) var indeterminateStepCount = 0

    package var isRotatingIndeterminately: Bool {
        shouldRotateLinearly
    }

    nonisolated(unsafe) private var windowObservations: [NSObjectProtocol] = []

    public init() {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.slotSize, height: Self.slotSize))
        setup()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        for observer in windowObservations {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    public override var intrinsicContentSize: NSSize {
        NSSize(width: Self.slotSize, height: Self.slotSize)
    }

    public override var wantsUpdateLayer: Bool { true }

    private func setup() {
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .vertical)
        setContentCompressionResistancePriority(.required, for: .horizontal)

        let ringBounds = CGRect(x: 0, y: 0, width: Self.ringSize, height: Self.ringSize)
        ringContainerLayer.bounds = ringBounds
        ringContainerLayer.masksToBounds = false
        // Fade layer-by-layer when non-key so the blended track stays translucent against the toolbar
        // instead of blending against an empty group backdrop and turning black.
        layer?.allowsGroupOpacity = false
        ringContainerLayer.allowsGroupOpacity = false

        trackLayer.bounds = ringBounds
        trackLayer.path = CGPath(ellipseIn: ringBounds.insetBy(dx: Self.thickness / 2, dy: Self.thickness / 2), transform: nil)
        trackLayer.fillColor = nil
        trackLayer.lineWidth = Self.thickness

        shapeLayer.frame = ringBounds
        shapeLayer.thickness = Self.thickness
        shapeLayer.squareCornerRadiusPercent = Self.roundedSquareRadiusPercent

        let iconInset = (Self.ringSize - Self.slotSize) / 2
        iconLayer.frame = ringBounds.insetBy(dx: iconInset, dy: iconInset)
        iconLayer.contentsGravity = .center

        // Keep `trackLayer` directly on the view's backing layer (not inside `ringContainerLayer`)
        // so it blends with the toolbar behind the view instead of an isolated group backdrop.
        layer?.addSublayer(trackLayer)
        ringContainerLayer.addSublayer(shapeLayer)
        ringContainerLayer.addSublayer(iconLayer)
        layer?.addSublayer(ringContainerLayer)

        countLabel.translatesAutoresizingMaskIntoConstraints = false
        countLabel.syncStringValueToolTip = false
        countLabel.alignment = .center
        countLabel.lineBreakMode = .byClipping
        countLabel.font = Self.countFont
        countLabel.isHidden = true
        countLabel.alphaValue = 0
        addSubview(countLabel)
        NSLayoutConstraint.activate([
            countLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            countLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            countLabel.widthAnchor.constraint(lessThanOrEqualToConstant: Self.ringSize - 2 * Self.thickness),
        ])

        jumpToEndOfRun()
    }

    static let countFont: NSFont = {
        let baseFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        guard let roundedDescriptor = baseFont.fontDescriptor.withDesign(.rounded) else { return baseFont }
        return NSFont(descriptor: roundedDescriptor, size: 11) ?? baseFont
    }()

    // MARK: - Layout & Appearance

    public override func layout() {
        super.layout()
        withoutImplicitAnimations {
            let centerPoint = CGPoint(x: bounds.midX, y: bounds.midY)
            trackLayer.position = centerPoint
            ringContainerLayer.position = centerPoint
        }
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = window?.backingScaleFactor ?? 2
        shapeLayer.contentsScale = scale
        iconLayer.contentsScale = scale
        trackLayer.contentsScale = scale
        shapeLayer.setNeedsDisplay()
        needsDisplay = true
    }

    public override func updateLayer() {
        super.updateLayer()
        let scale = window?.backingScaleFactor ?? 2
        trackLayer.strokeColor = Self.trackColor(in: effectiveAppearance)
        trackLayer.compositingFilter = Self.trackCompositingFilter(in: effectiveAppearance)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            shapeLayer.shapeFillColor = NSColor.controlAccentColor.cgColor
            iconLayer.contents = icon?.layerContents(forContentsScale: scale)
        }
        countLabel.textColor = isInKeyWindow ? .secondaryLabelColor : .tertiaryLabelColor
    }

    private static func trackColor(in appearance: NSAppearance) -> CGColor {
        var resolvedColor = NSColor.secondarySystemFill.cgColor
        appearance.box.vibrantVariant.performAsCurrentDrawingAppearance {
            resolvedColor = NSColor.secondarySystemFill.cgColor
        }
        return resolvedColor
    }

    private static func trackCompositingFilter(in appearance: NSAppearance) -> String? {
        #if AppleInternal
        return appearance.box.vibrancyCompositingFilter
        #else
        return nil
        #endif
    }

    public override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        for observer in windowObservations {
            NotificationCenter.default.removeObserver(observer)
        }
        windowObservations = []
        guard let newWindow else { return }
        for notificationName in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            let observer = NotificationCenter.default.addObserver(
                forName: notificationName,
                object: newWindow,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updateKeyWindowAppearance()
                }
            }
            windowObservations.append(observer)
        }
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateKeyWindowAppearance()
    }

    private func updateKeyWindowAppearance() {
        isInKeyWindow = window?.isKeyWindow ?? true
        alphaValue = isInKeyWindow ? 1 : 0.5
        needsDisplay = true
    }

    // MARK: - State

    public func apply(_ state: ToolbarActivityState, animated: Bool) {
        setFractionCompleted(Self.fractionCompleted(for: state), animated: animated)
        setActivityCount(state.activityCount, animated: animated)
    }

    package static func fractionCompleted(for state: ToolbarActivityState) -> Double? {
        switch state.progress {
        case .determinate(let percent) where state.isRunning && percent > 0:
            min(Double(percent), 100) / 100
        case .indeterminate where state.isRunning:
            nil
        default:
            1
        }
    }

    package static func visualProgress(for fractionCompleted: Double?) -> CGFloat {
        guard let fractionCompleted else { return indeterminateVisual }
        guard !fractionCompleted.isNaN else { return visualMinimum }
        let clampedFraction = min(max(fractionCompleted, 0), 1)
        guard clampedFraction < 1 else { return 1 }
        return visualMinimum + CGFloat(clampedFraction) * (visualMaximumBeforeCompletion - visualMinimum)
    }

    private var visual: CGFloat {
        Self.visualProgress(for: fractionCompleted)
    }

    func setFractionCompleted(_ newFraction: Double?, animated: Bool) {
        let oldFraction = fractionCompleted
        fractionCompleted = newFraction
        guard animated, hasAppeared else {
            hasAppeared = true
            newFraction == 1 ? jumpToEndOfRun() : jumpToRun(fractionCompleted: newFraction)
            return
        }
        let wasIndeterminate = oldFraction == nil
        let isIndeterminate = newFraction == nil
        let wasComplete = oldFraction == 1
        let isComplete = newFraction == 1

        animateShapeProgress(to: centerWasCollapsed && !isComplete ? 1 : visual, spring: Self.valueSpring)
        animate(trackLayer, keyPath: "opacity", to: isComplete ? 0 : 1, spring: Self.valueSpring)

        if let oldFraction, let newFraction, newFraction < oldFraction, !isComplete, !wasComplete {
            rollBack()
        }
        if isIndeterminate != wasIndeterminate {
            rotationGeneration += 1
            if isIndeterminate {
                shouldRotateLinearly = true
                shouldRotateWithSpring = false
            } else {
                shouldRotateLinearly = false
                shouldRotateWithSpring = true
            }
            rotateIndeterminateSpinner(generation: rotationGeneration)
        }
        if isComplete != wasComplete {
            isComplete ? playCompletion() : playRetraction()
        }
    }

    private func jumpToEndOfRun() {
        sequenceGeneration += 1
        rotationGeneration += 1
        rollbackGeneration += 1
        shouldRotateLinearly = false
        shouldRotateWithSpring = false
        isRollingBack = false
        centerWasCollapsed = true
        collapseCenter = true
        showingCompletionContent = true
        withoutImplicitAnimations {
            removeAllAnimations()
            shapeLayer.progress = 1
            shapeLayer.centerCollapseProgress = 1
            shapeLayer.squareRevealProgress = 1
            shapeLayer.opacity = 0
            trackLayer.opacity = 0
            iconLayer.opacity = 1
        }
    }

    private func jumpToRun(fractionCompleted: Double?) {
        sequenceGeneration += 1
        rotationGeneration += 1
        rollbackGeneration += 1
        shouldRotateWithSpring = false
        isRollingBack = false
        centerWasCollapsed = false
        collapseCenter = false
        showingCompletionContent = false
        withoutImplicitAnimations {
            removeAllAnimations()
            shapeLayer.progress = visual
            shapeLayer.centerCollapseProgress = 0
            shapeLayer.squareRevealProgress = 0
            shapeLayer.opacity = 1
            trackLayer.opacity = 1
            iconLayer.opacity = 0
        }
        if fractionCompleted == nil {
            shouldRotateLinearly = true
            rotateIndeterminateSpinner(generation: rotationGeneration)
        } else {
            shouldRotateLinearly = false
        }
    }

    private func removeAllAnimations() {
        shapeLayer.removeAllAnimations()
        trackLayer.removeAllAnimations()
        iconLayer.removeAllAnimations()
        ringContainerLayer.removeAllAnimations()
        rotations = 0
        ringContainerLayer.setValue(0, forKeyPath: "transform.rotation.z")
    }

    private func playCompletion() {
        sequenceGeneration += 1
        centerWasCollapsed = true
        collapseCenter = true
        animate(shapeLayer, keyPath: "centerCollapseProgress", to: 1, spring: Self.valueSpring, delay: Self.collapseDelay)
        animate(shapeLayer, keyPath: "squareRevealProgress", to: 1, spring: Self.valueSpring, delay: Self.collapseDelay)
        showingCompletionContent = true
        animate(shapeLayer, keyPath: "opacity", to: 0, spring: Self.settleSpring, delay: Self.completionContentDelay)
        animate(iconLayer, keyPath: "opacity", to: 1, spring: Self.settleSpring, delay: Self.completionContentDelay)
    }

    private func playRetraction() {
        sequenceGeneration += 1
        let generation = sequenceGeneration
        guard showingCompletionContent || collapseCenter else { return }
        showingCompletionContent = false
        collapseCenter = false
        animate(shapeLayer, keyPath: "opacity", to: 1, spring: Self.retractSpring)
        animate(iconLayer, keyPath: "opacity", to: 0, spring: Self.retractSpring)
        animate(shapeLayer, keyPath: "centerCollapseProgress", to: 0, spring: Self.retractSpring)
        animate(shapeLayer, keyPath: "squareRevealProgress", to: 0, spring: Self.retractSpring)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.retractDelay) { [weak self] in
            guard let self, self.sequenceGeneration == generation else { return }
            self.centerWasCollapsed = false
            self.animateShapeProgress(to: self.visual, spring: Self.valueSpring)
            if let currentFraction = self.fractionCompleted, currentFraction < 1, !self.isRollingBack {
                self.rollBack()
            }
        }
    }

    private func rollBack() {
        guard !isRollingBack else { return }
        isRollingBack = true
        rollbackGeneration += 1
        let generation = rollbackGeneration
        animateRotation(to: rotations + 1, spring: Self.rollbackSpring)
        DispatchQueue.main.asyncAfter(deadline: .now() + rollbackResetDuration) { [weak self] in
            guard let self, self.rollbackGeneration == generation else { return }
            self.isRollingBack = false
        }
    }

    private func rotateIndeterminateSpinner(generation: Int) {
        guard generation == rotationGeneration else { return }
        if shouldRotateLinearly {
            indeterminateStepCount += 1
            animateRotation(to: rotations + Self.indeterminateStep, linearDuration: Self.indeterminateStepDuration)
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.indeterminateStepDuration) { [weak self] in
                guard let self, self.shouldRotateLinearly, self.rotationGeneration == generation else { return }
                self.rotateIndeterminateSpinner(generation: generation)
            }
        } else if shouldRotateWithSpring {
            shouldRotateWithSpring = false
            animateRotation(to: rotations.rounded(.up), spring: Self.valueSpring)
        }
    }

    private func setActivityCount(_ newCount: Int, animated: Bool) {
        activityCount = newCount
        countLabel.stringValue = "\(min(newCount, Self.maximumShownCount))"
        // Per Xcode 27 IDEActivityWindowTitleView (`countBadge`), shown only when multiple
        // activities are running and progress is determinate and below completion (hidden while
        // indeterminate or finished).
        let showsCount = newCount >= 2 && (fractionCompleted.map { $0 < 1 } ?? false)
        let isShown = !countLabel.isHidden && countLabel.alphaValue > 0
        guard animated, showsCount != isShown else {
            countLabel.isHidden = !showsCount
            countLabel.alphaValue = showsCount ? 1 : 0
            return
        }
        countLabel.isHidden = false
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.settleSpring.response
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            countLabel.animator().alphaValue = showsCount ? 1 : 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.countLabel.alphaValue == 0 else { return }
                self.countLabel.isHidden = true
            }
        }
    }

    // MARK: - Animations

    private func animateShapeProgress(to newValue: CGFloat, spring: Spring) {
        animate(shapeLayer, keyPath: "progress", to: newValue, spring: spring)
    }

    private func animateRotation(to newRotations: CGFloat, spring: Spring? = nil, linearDuration: CFTimeInterval? = nil) {
        let oldAngle = -rotations * 2 * .pi
        let newAngle = -newRotations * 2 * .pi
        rotations = newRotations
        let animation: CABasicAnimation
        if let spring {
            animation = spring.animation(keyPath: "transform.rotation.z")
        } else {
            animation = CABasicAnimation(keyPath: "transform.rotation.z")
            animation.duration = linearDuration ?? 0
            animation.timingFunction = CAMediaTimingFunction(name: .linear)
        }
        animation.isAdditive = true
        animation.fromValue = oldAngle - newAngle
        animation.toValue = 0
        withoutImplicitAnimations {
            ringContainerLayer.setValue(newAngle, forKeyPath: "transform.rotation.z")
        }
        ringContainerLayer.add(animation, forKey: nil)
    }

    private func animate(
        _ targetLayer: CALayer,
        keyPath: String,
        to newValue: CGFloat,
        spring: Spring,
        delay: CFTimeInterval = 0
    ) {
        let oldValue = (targetLayer.value(forKeyPath: keyPath) as? NSNumber).map { CGFloat($0.doubleValue) } ?? newValue
        guard oldValue != newValue else { return }
        withoutImplicitAnimations {
            targetLayer.setValue(newValue, forKeyPath: keyPath)
        }
        let animation = spring.animation(keyPath: keyPath)
        animation.isAdditive = true
        animation.fromValue = oldValue - newValue
        animation.toValue = 0
        if delay > 0 {
            animation.beginTime = targetLayer.convertTime(CACurrentMediaTime(), from: nil) + delay
            animation.fillMode = .backwards
        }
        targetLayer.add(animation, forKey: nil)
    }

    // MARK: - Clicks

    public override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    public override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        guard let mouseUpEvent = window?.nextEvent(
            matching: [.leftMouseUp],
            until: .distantFuture,
            inMode: .eventTracking,
            dequeue: true
        ) else { return }
        let location = convert(mouseUpEvent.locationInWindow, from: nil)
        guard bounds.contains(location) else { return }
        sendAction(action, to: target)
    }
}

extension TitleActivityIndicatorView {
    struct Spring {
        var response: CFTimeInterval
        var dampingFraction: CGFloat

        func animation(keyPath: String) -> CASpringAnimation {
            let animation = CASpringAnimation(perceptualDuration: response, bounce: 1 - dampingFraction)
            animation.keyPath = keyPath
            animation.duration = animation.settlingDuration
            return animation
        }
    }
}
