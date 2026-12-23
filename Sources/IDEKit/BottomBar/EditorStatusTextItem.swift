import AppKit
import AppKitPlus

/// A line of text in a bar, such as the position of the caret.
///
/// It is hidden while it is empty. Among the bar's trailing items it is hidden as well when there is no
/// room for all of it: a number that is cut off would be read as another one. A bar never hides its
/// leading items of a fixed width, so put the text at the trailing end.
@MainActor
public final class EditorStatusTextItem: NSControlBarItem {
    private static let horizontalMargin: CGFloat = 6

    /// The text. The bar makes room for a new one by itself; its groups stay as they are.
    public var text: String {
        didSet {
            guard text != oldValue else { return }
            updateLabel()
        }
    }

    /// Whether the text is left out of the bar: because it is empty, or because this was set.
    ///
    /// What is set here holds for every later text. As an empty text reads as hidden too, keep the user's
    /// choice somewhere else and set it here, rather than turning around what this returns.
    public override var isHidden: Bool {
        get {
            super.isHidden
        }
        set {
            isHiddenByHost = newValue
            updateVisibility()
        }
    }

    private var isHiddenByHost = false
    private let label = NSTextField(labelWithString: "")

    public init(text: String = "") {
        self.text = text
        super.init(view: label)

        // Digits of one width, so that the text doesn't shake while the caret moves.
        label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        label.textColor = .secondaryLabelColor
        leadingMargin = Self.horizontalMargin
        trailingMargin = Self.horizontalMargin
        updateLabel()
    }

    private func updateLabel() {
        label.stringValue = text.onOneLine
        // The item keeps the width of its view: one that fits its content would be cut off in a narrow bar.
        label.sizeToFit()
        updateVisibility()
    }

    private func updateVisibility() {
        super.isHidden = isHiddenByHost || label.stringValue.isEmpty
    }
}
