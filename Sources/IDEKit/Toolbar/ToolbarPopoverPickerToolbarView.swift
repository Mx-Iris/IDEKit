import AppKit

/// Centered Xcode 27 toolbar item view hosting a `.toolbar`-styled `ToolbarPopoverPicker` with
/// 28 pt height, 87 pt minimum width, 4 pt horizontal insets, and priority-999 sizing constraints.
@MainActor
public final class ToolbarPopoverPickerToolbarView: NSView {
    public static let height: CGFloat = 28
    public static let minimumWidth: CGFloat = 87
    public static let horizontalInset: CGFloat = 4
    package static let sizePriority = NSLayoutConstraint.Priority(999)

    public let picker: ToolbarPopoverPicker

    private lazy var maximumWidthConstraint = widthAnchor.constraint(lessThanOrEqualToConstant: Self.minimumWidth)

    public init(pickerAccessibilityLabel: String = "Selector") {
        self.picker = ToolbarPopoverPicker(style: .toolbar, accessibilityLabel: pickerAccessibilityLabel)
        super.init(frame: NSRect(x: 0, y: 0, width: Self.minimumWidth, height: Self.height))
        translatesAutoresizingMaskIntoConstraints = false
        addSubview(picker)
        let heightConstraint = heightAnchor.constraint(equalToConstant: Self.height)
        let minimumWidthConstraint = widthAnchor.constraint(greaterThanOrEqualToConstant: Self.minimumWidth)
        for constraint in [heightConstraint, minimumWidthConstraint, maximumWidthConstraint] {
            constraint.priority = Self.sizePriority
            constraint.isActive = true
        }
        updateMaximumWidth()
        picker.changeHandler = { [weak self] change in
            guard let self, change == .wantedWidth else { return }
            self.updateMaximumWidth()
        }
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public var maximumWidth: CGFloat {
        max(picker.wantedWidth + 2 * Self.horizontalInset, Self.minimumWidth)
    }

    private func updateMaximumWidth() {
        let targetWidth = maximumWidth
        guard maximumWidthConstraint.constant != targetWidth else { return }
        maximumWidthConstraint.constant = targetWidth
    }

    public override func layout() {
        super.layout()
        picker.frame = NSRect(
            x: Self.horizontalInset,
            y: 0,
            width: max(bounds.width - 2 * Self.horizontalInset, 0),
            height: Self.height
        )
    }
}
