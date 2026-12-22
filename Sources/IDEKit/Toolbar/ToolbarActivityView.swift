import AppKit
import UIFoundation
import UIFoundationToolbox

/// Xcode 26-style toolbar activity capsule showing priority-dropped activity segments, a trailing
/// progress ring or multi-activity count disc, and an optional leading `ToolbarPopoverPicker`.
@MainActor
public final class ToolbarActivityView: NSControl {
    struct Metrics {
        var height: CGFloat
        var trailingPadding: CGFloat
        var leadingPickerLeadingInset: CGFloat
        var leadingPickerExtraReserve: CGFloat

        static let glass = Metrics(
            height: 24,
            trailingPadding: 12,
            leadingPickerLeadingInset: 6,
            leadingPickerExtraReserve: 6
        )
        static let legacy = Metrics(
            height: 22,
            trailingPadding: 6,
            leadingPickerLeadingInset: 0,
            leadingPickerExtraReserve: 0
        )
    }

    package enum LeadingPickerHoverState: Equatable {
        case notHovered
        case hoveredWithoutResize
        case hovered(targetWidth: CGFloat)
    }

    package static let leadingPickerMinimumReserve: CGFloat = 56
    package static let leadingPickerProportionalReserve: CGFloat = 0.2
    package static let leadingPickerResizeDuration: TimeInterval = 0.2
    package static let leadingPickerHoverEndDelay: TimeInterval = 0.5
    package static let minimumWidth: CGFloat = 160
    package static let maximumWidth: CGFloat = 2000
    package static let maximumWidthPriority = NSLayoutConstraint.Priority(450)
    /// Must stay below NSToolbar's priority-200 measurement pull so the legacy button never locks
    /// the capsule at 160 pt.
    package static let legacyBackgroundHuggingPriority = NSLayoutConstraint.Priority(1)
    package static let textInset: CGFloat = 6
    package static let indicatorSize: CGFloat = 16
    package static let textHeight: CGFloat = 14
    package static let indicatorFadeDuration: TimeInterval = 0.5
    package static let activityChangeTransitionDuration: CFTimeInterval = 0.25

    public private(set) var state: ToolbarActivityState?

    /// Optional picker mounted at the leading edge of the capsule.
    public let leadingPicker: ToolbarPopoverPicker?

    package var displayedText: String { statusLabel.stringValue }
    package var displayedToolTip: String? { statusLabel.toolTip }
    package var statusTextFrame: NSRect { textContainerView.frame }
    package var isShowingIndicator: Bool { isIndicatorShown }
    package var shownRingValue: ActivityProgressRing.Value? {
        indicatorView.progressRing.isHidden ? nil : indicatorView.progressRing.value
    }
    package var progressRingForTesting: ActivityProgressRing {
        indicatorView.progressRing
    }
    package var hoverEndDelay: TimeInterval = ToolbarActivityView.leadingPickerHoverEndDelay

    private let metrics: Metrics
    package private(set) var leadingPickerHoverState: LeadingPickerHoverState = .notHovered
    package private(set) var clampedLeadingPickerWidth: CGFloat?
    private var leadingPickerHoverEndTask: DispatchWorkItem?
    private var animatesLeadingPickerOnNextLayout = false
    private var animatesTextOnNextLayout = false
    private var leadingPickerResizeAnimation: LeadingPickerResizeAnimation?
    private var hasCompletedInitialLayout = false

    package let legacyBackgroundButton: NSButton?
    private let textContainerView = LayerBackedView()
    private let statusLabel = Label()
    private let indicatorView = Indicator()
    private let measuringCell = NSTextFieldCell(textCell: "")

    private var textTrailingWithoutIndicatorConstraint: NSLayoutConstraint?
    private var textTrailingWithIndicatorConstraint: NSLayoutConstraint?
    private var isIndicatorShown = false
    private var textChoiceWidth: CGFloat = -1

    public convenience init(
        showsLeadingPicker: Bool = false,
        pickerAccessibilityLabel: String = "Selector"
    ) {
        self.init(
            showsLeadingPicker: showsLeadingPicker,
            pickerAccessibilityLabel: pickerAccessibilityLabel,
            usesGlassDesign: ToolbarMetrics.usesGlassToolbarMetrics
        )
    }

    package init(
        showsLeadingPicker: Bool,
        pickerAccessibilityLabel: String = "Selector",
        usesGlassDesign: Bool
    ) {
        self.leadingPicker = showsLeadingPicker
            ? ToolbarPopoverPicker(style: .activityView, accessibilityLabel: pickerAccessibilityLabel)
            : nil
        self.metrics = usesGlassDesign ? .glass : .legacy
        if usesGlassDesign {
            self.legacyBackgroundButton = nil
        } else {
            let button = NSButton()
            button.translatesAutoresizingMaskIntoConstraints = false
            button.bezelStyle = .toolbar
            button.setButtonType(.pushOnPushOff)
            button.title = ""
            button.isEnabled = false
            button.refusesFirstResponder = true
            button.setContentHuggingPriority(Self.legacyBackgroundHuggingPriority, for: .horizontal)
            self.legacyBackgroundButton = button
        }
        super.init(frame: NSRect(x: 0, y: 0, width: Self.minimumWidth, height: metrics.height))
        setup()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    private func setup() {
        translatesAutoresizingMaskIntoConstraints = false

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.syncStringValueToolTip = false
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.alignment = .left
        statusLabel.allowsExpansionToolTips = true
        statusLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.textColor = .labelColor
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        measuringCell.font = statusLabel.font
        measuringCell.lineBreakMode = .byTruncatingTail

        indicatorView.translatesAutoresizingMaskIntoConstraints = false
        indicatorView.alphaValue = 0
        indicatorView.isHidden = true

        if let legacyBackgroundButton {
            addSubview(legacyBackgroundButton)
        }
        if let leadingPicker {
            addSubview(leadingPicker)
        }
        textContainerView.addSubview(statusLabel)
        addSubview(textContainerView)
        addSubview(indicatorView)

        let maximumWidthConstraint = widthAnchor.constraint(lessThanOrEqualToConstant: Self.maximumWidth)
        maximumWidthConstraint.priority = Self.maximumWidthPriority
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: metrics.height),
            widthAnchor.constraint(greaterThanOrEqualToConstant: Self.minimumWidth),
            maximumWidthConstraint,

            indicatorView.widthAnchor.constraint(equalToConstant: Self.indicatorSize),
            indicatorView.heightAnchor.constraint(equalToConstant: Self.indicatorSize),
            indicatorView.centerYAnchor.constraint(equalTo: centerYAnchor),
            indicatorView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -metrics.trailingPadding),

            statusLabel.leadingAnchor.constraint(equalTo: textContainerView.leadingAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: textContainerView.trailingAnchor),
            statusLabel.topAnchor.constraint(equalTo: textContainerView.topAnchor),
            statusLabel.bottomAnchor.constraint(equalTo: textContainerView.bottomAnchor),
        ])

        if let legacyBackgroundButton {
            NSLayoutConstraint.activate([
                legacyBackgroundButton.leadingAnchor.constraint(equalTo: leadingAnchor),
                legacyBackgroundButton.trailingAnchor.constraint(equalTo: trailingAnchor),
                legacyBackgroundButton.topAnchor.constraint(equalTo: topAnchor),
                legacyBackgroundButton.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
        }

        if let leadingPicker {
            textContainerView.translatesAutoresizingMaskIntoConstraints = true
            leadingPicker.translatesAutoresizingMaskIntoConstraints = true
            leadingPicker.changeHandler = { [weak self] change in
                self?.leadingPickerDidChange(change)
            }
        } else {
            textContainerView.translatesAutoresizingMaskIntoConstraints = false
            let trailingWithoutIndicator = textContainerView.trailingAnchor.constraint(
                lessThanOrEqualTo: trailingAnchor,
                constant: -(metrics.trailingPadding + Self.textInset)
            )
            let trailingWithIndicator = textContainerView.trailingAnchor.constraint(
                lessThanOrEqualTo: indicatorView.leadingAnchor,
                constant: -(2 * Self.textInset)
            )
            textTrailingWithoutIndicatorConstraint = trailingWithoutIndicator
            textTrailingWithIndicatorConstraint = trailingWithIndicator
            NSLayoutConstraint.activate([
                textContainerView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.textInset),
                textContainerView.centerYAnchor.constraint(equalTo: centerYAnchor),
                textContainerView.heightAnchor.constraint(equalToConstant: Self.textHeight),
                trailingWithoutIndicator,
            ])
        }

        updateLegacyBackgroundState()
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(accessibilityDisplayOptionsDidChange),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil
        )
    }

    // MARK: - State

    public func apply(_ newState: ToolbarActivityState, animated: Bool) {
        let oldState = state
        state = newState
        let isActivityChange = oldState != nil && oldState?.reportIdentifier != newState.reportIdentifier
        let canAnimate = animated && oldState != nil && window != nil

        if isActivityChange, canAnimate {
            textContainerView.layer?.add(Self.activityChangeTransition(), forKey: "activityChange")
        }
        if oldState?.reportIdentifier != newState.reportIdentifier {
            clampedLeadingPickerWidth = nil
        }
        textChoiceWidth = -1
        needsLayout = true

        let shouldShowIndicator = Self.showsIndicator(for: newState)
        if shouldShowIndicator {
            indicatorView.update(for: newState, animated: canAnimate && !isActivityChange)
        }
        guard shouldShowIndicator != isIndicatorShown else { return }
        isIndicatorShown = shouldShowIndicator
        animatesTextOnNextLayout = canAnimate && !isActivityChange && hasCompletedInitialLayout
        textTrailingWithIndicatorConstraint?.isActive = shouldShowIndicator
        textTrailingWithoutIndicatorConstraint?.isActive = !shouldShowIndicator
        indicatorView.isHidden = false
        if !canAnimate {
            indicatorView.alphaValue = shouldShowIndicator ? 1 : 0
            indicatorView.isHidden = !shouldShowIndicator
        } else if isActivityChange {
            indicatorView.layer?.add(Self.activityChangeTransition(), forKey: "activityChange")
            indicatorView.alphaValue = shouldShowIndicator ? 1 : 0
            indicatorView.isHidden = !shouldShowIndicator
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.indicatorFadeDuration
                indicatorView.animator().alphaValue = shouldShowIndicator ? 1 : 0
            } completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.isIndicatorShown == shouldShowIndicator else { return }
                    self.indicatorView.isHidden = !shouldShowIndicator
                }
            }
        }
    }

    package static func showsIndicator(for state: ToolbarActivityState) -> Bool {
        if state.activityCount >= 2 {
            return true
        }
        guard state.isRunning, let progress = state.progress else { return false }
        switch progress {
        case .determinate(let percent):
            return percent > 0
        case .indeterminate:
            return true
        }
    }

    private static func activityChangeTransition() -> CATransition {
        let transition = CATransition()
        transition.type = .push
        transition.subtype = .fromTop
        transition.duration = activityChangeTransitionDuration
        transition.startProgress = 0.5
        return transition
    }

    // MARK: - Layout

    public override func layout() {
        super.layout()
        if let leadingPicker {
            layoutText(andLeadingPicker: leadingPicker)
            return
        }
        let availableWidth = bounds.width - Self.textInset - metrics.trailingPadding - Self.textInset
            - (isIndicatorShown ? Self.indicatorSize + 2 * Self.textInset : 0)
        guard availableWidth != textChoiceWidth else { return }
        textChoiceWidth = availableWidth
        chooseText(forAvailableWidth: availableWidth)
    }

    public override func setFrameSize(_ newSize: NSSize) {
        if newSize.width != frame.width {
            clampedLeadingPickerWidth = nil
        }
        super.setFrameSize(newSize)
    }

    package func leadingPickerReserve(capsuleWidth: CGFloat, picker: ToolbarPopoverPicker) -> CGFloat {
        if picker.isShowingPopover {
            return picker.frame.width
        }
        switch leadingPickerHoverState {
        case .hovered(let targetWidth):
            return targetWidth
        case .hoveredWithoutResize:
            return picker.frame.width
        case .notHovered:
            let proportionalReserve = Self.leadingPickerProportionalReserve * capsuleWidth
            return max(Self.leadingPickerMinimumReserve, min(picker.wantedWidth, proportionalReserve))
        }
    }

    private func layoutText(andLeadingPicker leadingPicker: ToolbarPopoverPicker) {
        let capsuleWidth = bounds.width
        let indicatorReserve = isIndicatorShown ? Self.indicatorSize + Self.textInset : 0
        let pickerReserve = leadingPickerReserve(capsuleWidth: capsuleWidth, picker: leadingPicker)
        let availableWidth = max(
            0,
            capsuleWidth - (pickerReserve + metrics.leadingPickerExtraReserve + Self.textInset)
                - metrics.trailingPadding - indicatorReserve
        )
        if availableWidth != textChoiceWidth {
            textChoiceWidth = availableWidth
            chooseText(forAvailableWidth: availableWidth)
        }
        let scale = window?.backingScaleFactor ?? 2
        let textWidth = min(statusLabel.intrinsicContentSize.width, availableWidth)
        let textFrame = NSRect(
            x: capsuleWidth - metrics.trailingPadding - indicatorReserve - textWidth,
            y: ((bounds.height - Self.textHeight) / 2 * scale).rounded(.down) / scale,
            width: textWidth,
            height: Self.textHeight
        )
        let animatesPicker = animatesLeadingPickerOnNextLayout && hasCompletedInitialLayout && window != nil
        let animatesText = (animatesPicker || animatesTextOnNextLayout) && window != nil
        animatesLeadingPickerOnNextLayout = false
        animatesTextOnNextLayout = false
        if animatesText, textContainerView.frame != textFrame {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.indicatorFadeDuration
                textContainerView.animator().frame = textFrame
            }
        } else {
            textContainerView.frame = textFrame
        }
        hasCompletedInitialLayout = true

        guard !leadingPicker.isShowingPopover else { return }
        let room = max(0, textFrame.minX - Self.textInset - metrics.leadingPickerLeadingInset)
        let wantedWidth = leadingPicker.wantedWidth
        if room < wantedWidth {
            clampedLeadingPickerWidth = min(room, clampedLeadingPickerWidth ?? .greatestFiniteMagnitude)
        }
        let pickerWidth: CGFloat = switch leadingPickerHoverState {
        case .hovered(let targetWidth):
            min(targetWidth, room)
        case .hoveredWithoutResize:
            min(leadingPicker.frame.width, room)
        case .notHovered:
            clampedLeadingPickerWidth ?? min(wantedWidth, room)
        }
        let pickerHeight = leadingPicker.metrics.height
        let pickerOrigin = NSPoint(
            x: metrics.leadingPickerLeadingInset,
            y: ((bounds.height - pickerHeight) / 2 * scale).rounded(.down) / scale
        )
        resizeLeadingPicker(leadingPicker, to: max(0, pickerWidth), origin: pickerOrigin, animated: animatesPicker)
    }

    private func resizeLeadingPicker(
        _ leadingPicker: ToolbarPopoverPicker,
        to width: CGFloat,
        origin: NSPoint,
        animated: Bool
    ) {
        let height = leadingPicker.metrics.height
        leadingPicker.setFrameOrigin(origin)
        if let leadingPickerResizeAnimation, leadingPickerResizeAnimation.isAnimating {
            guard leadingPickerResizeAnimation.targetWidth != width else { return }
            leadingPickerResizeAnimation.stop()
        }
        leadingPickerResizeAnimation = nil
        guard animated, leadingPicker.frame.width != width else {
            leadingPicker.setFrameSize(NSSize(width: width, height: height))
            return
        }
        let animation = LeadingPickerResizeAnimation(
            startWidth: leadingPicker.frame.width,
            targetWidth: width,
            duration: Self.leadingPickerResizeDuration
        ) { [weak leadingPicker] currentWidth in
            leadingPicker?.setFrameSize(NSSize(width: currentWidth, height: height))
        }
        leadingPickerResizeAnimation = animation
        animation.start()
    }

    // MARK: - Picker Hover State

    private func leadingPickerDidChange(_ change: ToolbarPopoverPicker.Change) {
        guard let leadingPicker else { return }
        switch change {
        case .hover:
            if leadingPicker.isHovered {
                leadingPickerHoverEndTask?.cancel()
                leadingPickerHoverEndTask = nil
                if !leadingPicker.showsWholeComponent {
                    setLeadingPickerHoverState(.hovered(targetWidth: leadingPicker.wantedWidth))
                } else if case .hovered = leadingPickerHoverState {
                    break
                } else {
                    setLeadingPickerHoverState(.hoveredWithoutResize)
                }
            } else if !leadingPicker.isShowingPopover {
                scheduleLeadingPickerHoverEnd()
            }
        case .popover:
            if !leadingPicker.isShowingPopover, !leadingPicker.isHovered {
                leadingPickerHoverEndTask?.cancel()
                leadingPickerHoverEndTask = nil
                setLeadingPickerHoverState(.notHovered)
            }
            needsLayout = true
        case .wantedWidth:
            clampedLeadingPickerWidth = nil
            textChoiceWidth = -1
            needsLayout = true
        }
    }

    private func scheduleLeadingPickerHoverEnd() {
        leadingPickerHoverEndTask?.cancel()
        let task = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.leadingPickerHoverEndTask = nil
                self.setLeadingPickerHoverState(.notHovered)
            }
        }
        leadingPickerHoverEndTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + hoverEndDelay, execute: task)
    }

    package func setLeadingPickerHoverState(_ newState: LeadingPickerHoverState) {
        let oldState = leadingPickerHoverState
        guard newState != oldState else { return }
        leadingPickerHoverState = newState
        if case .hovered = newState {
            animatesLeadingPickerOnNextLayout = true
        } else if case .hovered = oldState {
            animatesLeadingPickerOnNextLayout = true
        }
        textChoiceWidth = -1
        needsLayout = true
    }

    private func chooseText(forAvailableWidth availableWidth: CGFloat) {
        let versions = (state?.segments ?? []).versionsDroppingSegmentsByPriority().map(Self.attributedText(for:))
        let chosenIndex = versions.firstIndex { version in
            measuringCell.attributedStringValue = version
            return measuringCell.cellSize.width < availableWidth
        } ?? versions.count - 1
        let chosenText = versions[chosenIndex]
        if statusLabel.attributedStringValue != chosenText {
            statusLabel.attributedStringValue = chosenText
        }
        let isShortened = chosenIndex > 0 || measuringCell.cellSize.width >= availableWidth
        statusLabel.toolTip = isShortened ? versions.first?.string : nil
    }

    static func attributedText(for segments: [ActivityTextSegment]) -> NSAttributedString {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byTruncatingTail
        let regularAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraphStyle,
        ]
        var emphasizedAttributes = regularAttributes
        emphasizedAttributes[.font] = NSFont.boldSystemFont(ofSize: NSFont.smallSystemFontSize)

        let attributedString = NSMutableAttributedString()
        for (index, segment) in segments.enumerated() {
            attributedString.append(
                NSAttributedString(
                    string: segment.text,
                    attributes: segment.isEmphasized ? emphasizedAttributes : regularAttributes
                )
            )
            guard index < segments.count - 1, let separator = segment.separator else { continue }
            let separatorText = switch separator {
            case .primary: " \u{2502} "
            case .space: " "
            }
            attributedString.append(NSAttributedString(string: separatorText, attributes: regularAttributes))
        }
        return attributedString
    }

    // MARK: - Clicks & Appearance

    public override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hitView = super.hitTest(point) else { return nil }
        if let leadingPicker, hitView === leadingPicker {
            return leadingPicker
        }
        return self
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

    @objc private func accessibilityDisplayOptionsDidChange() {
        updateLegacyBackgroundState()
        indicatorView.needsDisplay = true
        indicatorView.progressRing.needsDisplay = true
    }

    private func updateLegacyBackgroundState() {
        legacyBackgroundButton?.state = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? .off : .on
    }
}

// MARK: - Indicator & Resize Animation

extension ToolbarActivityView {
    @MainActor
    final class Indicator: LayerBackedView {
        private let disc = Disc()
        private let countLabel = Label()
        let progressRing = ActivityProgressRing(ringSize: ToolbarActivityView.indicatorSize)

        static let maximumShownCount = 9

        override func setup() {
            super.setup()
            disc.translatesAutoresizingMaskIntoConstraints = false
            progressRing.translatesAutoresizingMaskIntoConstraints = false
            countLabel.translatesAutoresizingMaskIntoConstraints = false
            countLabel.syncStringValueToolTip = false
            countLabel.font = .systemFont(ofSize: 10)
            countLabel.alignment = .center
            countLabel.textColor = .labelColor
            progressRing.isHidden = true
            countLabel.isHidden = true

            addSubview(disc)
            addSubview(progressRing)
            addSubview(countLabel)

            NSLayoutConstraint.activate([
                disc.leadingAnchor.constraint(equalTo: leadingAnchor),
                disc.trailingAnchor.constraint(equalTo: trailingAnchor),
                disc.topAnchor.constraint(equalTo: topAnchor),
                disc.bottomAnchor.constraint(equalTo: bottomAnchor),

                progressRing.leadingAnchor.constraint(equalTo: leadingAnchor),
                progressRing.trailingAnchor.constraint(equalTo: trailingAnchor),
                progressRing.topAnchor.constraint(equalTo: topAnchor),
                progressRing.bottomAnchor.constraint(equalTo: bottomAnchor),

                countLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
                countLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            ])
        }

        func update(for state: ToolbarActivityState, animated: Bool) {
            let ringValue: ActivityProgressRing.Value? = state.isRunning ? state.progress.map {
                switch $0 {
                case .determinate(let percent):
                    .determinate(Double(percent))
                case .indeterminate:
                    .indeterminate
                }
            } : nil
            if let ringValue {
                progressRing.setValue(ringValue, animated: animated)
            }
            progressRing.isHidden = ringValue == nil
            disc.isHidden = ringValue != nil
            let shownCount = min(state.activityCount, Self.maximumShownCount)
            countLabel.isHidden = shownCount < 2
            countLabel.stringValue = "\(shownCount)"
        }
    }

    @MainActor
    final class Disc: LayerBackedView {
        override func setup() {
            super.setup()
            cornerRadius = ToolbarActivityView.indicatorSize / 2
        }

        override func updateLayer() {
            super.updateLayer()
            effectiveAppearance.box.nonVibrantVariant.performAsCurrentDrawingAppearance {
                layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor
            }
        }
    }

    final class LeadingPickerResizeAnimation: NSAnimation, @unchecked Sendable {
        let startWidth: CGFloat
        let targetWidth: CGFloat
        private let widthHandler: @MainActor @Sendable (CGFloat) -> Void

        init(
            startWidth: CGFloat,
            targetWidth: CGFloat,
            duration: TimeInterval,
            widthHandler: @escaping @MainActor @Sendable (CGFloat) -> Void
        ) {
            self.startWidth = startWidth
            self.targetWidth = targetWidth
            self.widthHandler = widthHandler
            super.init(duration: duration, animationCurve: .easeInOut)
            animationBlockingMode = .nonblocking
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override var currentProgress: NSAnimation.Progress {
            didSet {
                let interpolatedWidth = startWidth + (targetWidth - startWidth) * CGFloat(currentProgress)
                let handler = widthHandler
                MainActor.assumeIsolated {
                    handler(interpolatedWidth)
                }
            }
        }
    }
}
