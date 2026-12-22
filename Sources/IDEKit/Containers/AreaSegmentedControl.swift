import AppKit
import UIFoundation

/// Common control interface shared by `NSSegmentedControl` (macOS 26+) and `AreaSegmentedControl`
/// (pre-macOS 26 fallback).
@MainActor
public protocol SegmentedControl: NSControl {
    var segmentCount: Int { get set }
    var selectedSegment: Int { get set }
    var trackingMode: NSSegmentedControl.SwitchTracking { get set }
    var indexOfSelectedItem: Int { get }

    func setLabel(_ label: String, forSegment segment: Int)
    func label(forSegment segment: Int) -> String?

    func setImage(_ image: NSImage?, forSegment segment: Int)
    func image(forSegment segment: Int) -> NSImage?

    func setAlternateImage(_ image: NSImage?, forSegment segment: Int)
    func alternateImage(forSegment segment: Int) -> NSImage?

    func setWidth(_ width: CGFloat, forSegment segment: Int)
    func width(forSegment segment: Int) -> CGFloat

    func setEnabled(_ enabled: Bool, forSegment segment: Int)
    func isEnabled(forSegment segment: Int) -> Bool

    func setSelected(_ selected: Bool, forSegment segment: Int)
    func isSelected(forSegment segment: Int) -> Bool

    func setToolTip(_ toolTip: String?, forSegment segment: Int)
    func toolTip(forSegment segment: Int) -> String?

    func setTag(_ tag: Int, forSegment segment: Int)
    func tag(forSegment segment: Int) -> Int

    func selectSegment(withTag tag: Int) -> Bool
}

extension NSSegmentedControl: SegmentedControl {
    public func setAlternateImage(_ image: NSImage?, forSegment segment: Int) {}

    public func alternateImage(forSegment segment: Int) -> NSImage? { nil }

    public func selectSegment(withTag tag: Int) -> Bool {
        for segmentIndex in 0..<segmentCount {
            if self.tag(forSegment: segmentIndex) == tag {
                self.selectedSegment = segmentIndex
                return true
            }
        }
        return false
    }
}

/// Pre-macOS 26 horizontal icon-bar segmented control bordered by top and bottom 1 pt `Divider`s.
@MainActor
open class AreaSegmentedControl: Control, SegmentedControl {
    private struct SegmentItem {
        var image: NSImage?
        var alternateImage: NSImage?
        var label: String = ""
        var width: CGFloat = 0
        var tag: Int = 0
        var toolTip: String?
        var isSelected: Bool = false
        var isEnabled: Bool = true
    }

    private var segments: [SegmentItem] = []
    private var segmentButtons: [AreaSegmentButton] = []

    private let topDivider = Divider()
    private let bottomDivider = Divider()

    open var trackingMode: NSSegmentedControl.SwitchTracking = .selectOne

    open var segmentCount: Int {
        get { segments.count }
        set { resizeSegments(to: newValue) }
    }

    @objc open var indexOfSelectedItem: Int { selectedSegment }

    open var selectedSegment: Int {
        get { segments.firstIndex(where: \.isSelected) ?? -1 }
        set {
            guard isValidIndex(newValue) else { return }
            if trackingMode == .selectOne {
                for segmentIndex in 0..<segmentCount {
                    setSelected(segmentIndex == newValue, forSegment: segmentIndex)
                }
            } else {
                setSelected(true, forSegment: newValue)
            }
        }
    }

    open override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 27)
    }

    open override func setup() {
        super.setup()
        addSubview(topDivider)
        addSubview(bottomDivider)
    }

    open override func layout() {
        super.layout()

        for segmentButton in segmentButtons where segmentButton.superview == nil {
            addSubview(segmentButton)
        }

        let controlHeight = bounds.height
        let controlWidth = bounds.width
        let buttonSpacing: CGFloat = 20
        let defaultButtonWidth = controlHeight

        topDivider.frame = NSRect(x: 0, y: 0, width: controlWidth, height: 1)

        let totalButtonWidth: CGFloat = segmentButtons.indices.reduce(0) { partialWidth, segmentIndex in
            let configuredWidth = width(forSegment: segmentIndex)
            let actualWidth = configuredWidth > 0 ? configuredWidth : defaultButtonWidth
            let spacing = segmentIndex == segmentButtons.count - 1 ? 0 : buttonSpacing
            return partialWidth + actualWidth + spacing
        }

        var currentX = (controlWidth - totalButtonWidth) / 2
        for (segmentIndex, segmentButton) in segmentButtons.enumerated() {
            let configuredWidth = width(forSegment: segmentIndex)
            let actualWidth = configuredWidth > 0 ? configuredWidth : defaultButtonWidth
            segmentButton.frame = NSRect(x: currentX, y: 1, width: actualWidth, height: max(0, controlHeight - 2))
            currentX += actualWidth + buttonSpacing
        }

        bottomDivider.frame = NSRect(x: 0, y: max(0, controlHeight - 1), width: controlWidth, height: 1)
    }

    open func setLabel(_ label: String, forSegment segment: Int) {
        guard isValidIndex(segment) else { return }
        segments[segment].label = label
        segmentButtons[segment].title = label
    }

    open func label(forSegment segment: Int) -> String? {
        guard isValidIndex(segment) else { return nil }
        return segments[segment].label
    }

    open func setImage(_ image: NSImage?, forSegment segment: Int) {
        guard isValidIndex(segment) else { return }
        segments[segment].image = image
        segmentButtons[segment].normalImage = image
    }

    open func image(forSegment segment: Int) -> NSImage? {
        guard isValidIndex(segment) else { return nil }
        return segments[segment].image
    }

    open func setAlternateImage(_ image: NSImage?, forSegment segment: Int) {
        guard isValidIndex(segment) else { return }
        segments[segment].alternateImage = image
        segmentButtons[segment].selectedImage = image
    }

    open func alternateImage(forSegment segment: Int) -> NSImage? {
        guard isValidIndex(segment) else { return nil }
        return segments[segment].alternateImage
    }

    open func setWidth(_ width: CGFloat, forSegment segment: Int) {
        guard isValidIndex(segment) else { return }
        segments[segment].width = width
        needsLayout = true
    }

    open func width(forSegment segment: Int) -> CGFloat {
        guard isValidIndex(segment) else { return 0 }
        return segments[segment].width
    }

    open func setEnabled(_ enabled: Bool, forSegment segment: Int) {
        guard isValidIndex(segment) else { return }
        segments[segment].isEnabled = enabled
        segmentButtons[segment].isEnabled = enabled
    }

    open func isEnabled(forSegment segment: Int) -> Bool {
        guard isValidIndex(segment) else { return false }
        return segments[segment].isEnabled
    }

    open func setSelected(_ selected: Bool, forSegment segment: Int) {
        guard isValidIndex(segment) else { return }
        segments[segment].isSelected = selected
        segmentButtons[segment].state = selected ? .on : .off

        if trackingMode == .selectOne, selected {
            for otherIndex in 0..<segmentCount where otherIndex != segment {
                segments[otherIndex].isSelected = false
                segmentButtons[otherIndex].state = .off
            }
        }
    }

    open func isSelected(forSegment segment: Int) -> Bool {
        guard isValidIndex(segment) else { return false }
        return segments[segment].isSelected
    }

    open func setTag(_ tag: Int, forSegment segment: Int) {
        guard isValidIndex(segment) else { return }
        segments[segment].tag = tag
    }

    open func tag(forSegment segment: Int) -> Int {
        guard isValidIndex(segment) else { return 0 }
        return segments[segment].tag
    }

    open func setToolTip(_ toolTip: String?, forSegment segment: Int) {
        guard isValidIndex(segment) else { return }
        segments[segment].toolTip = toolTip
        segmentButtons[segment].toolTip = toolTip
    }

    open func toolTip(forSegment segment: Int) -> String? {
        guard isValidIndex(segment) else { return nil }
        return segments[segment].toolTip
    }

    open func selectSegment(withTag tag: Int) -> Bool {
        if let index = segments.firstIndex(where: { $0.tag == tag }) {
            selectedSegment = index
            return true
        }
        return false
    }

    package func displayedImage(forSegment segment: Int) -> NSImage? {
        guard isValidIndex(segment) else { return nil }
        return segmentButtons[segment].image
    }

    package func buttonState(forSegment segment: Int) -> NSControl.StateValue? {
        guard isValidIndex(segment) else { return nil }
        return segmentButtons[segment].state
    }

    /// What a click does to a segment's button, for tests: turns its state over, then sends its action.
    ///
    /// Not `performClick(_:)`, which makes the test process handle events; macOS 27.2 ends it for that.
    package func simulateClick(forSegment segment: Int) {
        guard isValidIndex(segment) else { return }
        let button = segmentButtons[segment]
        button.setNextState()
        button.sendAction(button.action, to: button.target)
    }

    private func isValidIndex(_ index: Int) -> Bool {
        index >= 0 && index < segments.count
    }

    private func resizeSegments(to newCount: Int) {
        let clampedCount = max(0, newCount)
        let currentCount = segments.count
        if clampedCount > currentCount {
            for _ in currentCount..<clampedCount {
                segments.append(SegmentItem())
                let segmentButton = AreaSegmentButton()
                segmentButton.target = self
                segmentButton.action = #selector(handleButtonClick(_:))
                segmentButtons.append(segmentButton)
                addSubview(segmentButton)
            }
        } else if clampedCount < currentCount {
            for _ in clampedCount..<currentCount {
                segments.removeLast()
                let removedButton = segmentButtons.removeLast()
                removedButton.removeFromSuperview()
            }
        }
        needsLayout = true
    }

    @objc private func handleButtonClick(_ sender: AreaSegmentButton) {
        guard let index = segmentButtons.firstIndex(of: sender) else { return }
        let wasSelected = isSelected(forSegment: index)

        switch trackingMode {
        case .selectOne:
            if !wasSelected {
                selectedSegment = index
                sendAction(action, to: target)
            } else {
                sender.state = .on
            }
        case .selectAny:
            setSelected(!wasSelected, forSegment: index)
            sendAction(action, to: target)
        case .momentary, .momentaryAccelerator:
            sender.state = .off
            sendAction(action, to: target)
        @unknown default:
            break
        }
    }
}

@MainActor
private final class AreaSegmentButton: Button {
    var normalImage: NSImage? {
        didSet { updateVisuals() }
    }

    var selectedImage: NSImage? {
        didSet { updateVisuals() }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        updateVisuals()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var state: NSControl.StateValue {
        didSet { updateVisuals() }
    }

    private func updateVisuals() {
        image = state == .on ? (selectedImage ?? normalImage) : normalImage
        contentTintColor = state == .on ? .controlAccentColor : .secondaryLabelColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateVisuals()
    }
}
