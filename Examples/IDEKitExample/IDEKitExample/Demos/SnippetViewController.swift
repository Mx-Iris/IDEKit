import AppKit
import IDEKit

/// Read-only code for a card of the exhibit gallery: a text view as high as all of its lines, with no
/// scroll view of its own.
///
/// The text view sees by itself which lines are on screen and lays out only those. What it cannot tell
/// is how high all of them are and where a line far down belongs. It estimates both from the lines
/// it has laid out so far: in a file of thousands of lines it is hundreds of lines off, changes its
/// mind while the page scrolls, and may not reach the last lines at all. So the height is measured here,
/// and the text view is shifted to put the lines on screen where they belong.
final class SnippetViewController: NSViewController, ExhibitVisibleRectObserving {
    private static let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private static let textInset: CGFloat = 8

    private let textView = NSTextView(usingTextLayoutManager: true)

    /// The lines, without the line breaks between them.
    private let lineRanges: [NSRange]

    /// Where each line starts below the top of the text, and at last where the text ends, at
    /// `measuredWidth`.
    private var linePositions: [CGFloat] = [0]
    private var measuredWidth: CGFloat = 0

    private var visibleRect = NSRect.zero

    init(text: String) {
        lineRanges = Self.lineRanges(of: text as NSString)
        super.init(nibName: nil, bundle: nil)
        textView.textStorage?.setAttributedString(
            NSAttributedString(string: text, attributes: [.font: Self.font, .foregroundColor: NSColor.textColor])
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        textView.isEditable = false
        textView.isVerticallyResizable = false
        textView.textContainerInset = NSSize(width: 4, height: Self.textInset)

        view = FlippedView()
        view.clipsToBounds = true
        view.addSubview(textView)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        textView.setFrameSize(NSSize(width: view.bounds.width, height: view.bounds.height - textView.frame.minY))
        if view.bounds.width != measuredWidth {
            measuredWidth = view.bounds.width
            measureLines()
            preferredContentSize.height = linePositions[lineRanges.count] + Self.textInset * 2
        }
        placeText()
    }

    func exhibitVisibleRectDidChange(_ visibleRect: NSRect) {
        self.visibleRect = visibleRect
        placeText()
    }

    // MARK: - Lines

    /// All but those that the monospaced font has a glyph of the usual width for: printable ASCII.
    private static let unevenCharacters = CharacterSet(charactersIn: " " ... "~").inverted

    private static func lineRanges(of text: NSString) -> [NSRange] {
        var lineRanges: [NSRange] = []
        var start = 0
        while true {
            let lineBreak = text.range(of: "\n", range: NSRange(location: start, length: text.length - start))
            guard lineBreak.location != NSNotFound else { break }
            lineRanges.append(NSRange(location: start, length: lineBreak.location - start))
            start = NSMaxRange(lineBreak)
        }
        lineRanges.append(NSRange(location: start, length: text.length - start))
        return lineRanges
    }

    /// Takes a few milliseconds for 5000 lines: most characters in code are equally wide, so only lines that
    /// wrap have to be laid out to know their height, and those with a tab or a character from another font.
    private func measureLines() {
        guard let textStorage = textView.textStorage, let textContainer = textView.textContainer else { return }
        let lineWidth = textContainer.size.width - textContainer.lineFragmentPadding * 2
        let characterSize = NSAttributedString(string: "0", attributes: [.font: Self.font]).size()

        var position: CGFloat = 0
        linePositions = [position]
        let text = textStorage.mutableString
        for lineRange in lineRanges {
            if CGFloat(lineRange.length) * characterSize.width <= lineWidth,
               text.rangeOfCharacter(from: Self.unevenCharacters, range: lineRange).location == NSNotFound {
                position += characterSize.height
            } else {
                position += textStorage.attributedSubstring(from: lineRange).boundingRect(
                    with: NSSize(width: lineWidth, height: 0),
                    options: .usesLineFragmentOrigin
                ).height
            }
            linePositions.append(position)
        }
    }

    /// The last line that starts at or above `position`, or the first one.
    private func lineIndex(at position: CGFloat) -> Int {
        var candidates = 0 ..< lineRanges.count
        while candidates.count > 1 {
            let middle = candidates.lowerBound + candidates.count / 2
            candidates = linePositions[middle] <= position ? middle ..< candidates.upperBound : candidates.lowerBound ..< middle
        }
        return candidates.lowerBound
    }

    // MARK: - Placing the text

    /// Shifts the text view so that the first line on screen is where it belongs; the ones after it
    /// follow, as they are laid out as well.
    private func placeText() {
        guard !visibleRect.isEmpty,
              let textLayoutManager = textView.textLayoutManager,
              let textContentManager = textLayoutManager.textContentManager
        else { return }
        let lineIndex = lineIndex(at: visibleRect.minY - Self.textInset)
        guard let location = textContentManager.location(
            textLayoutManager.documentRange.location,
            offsetBy: lineRanges[lineIndex].location
        ) else { return }

        // The text view may move the line when it lays it out at the place it estimated, but settles
        // after a few rounds.
        for _ in 0 ..< 8 {
            let linePosition: CGFloat
            if let textLayoutFragment = textLayoutManager.textLayoutFragment(for: location),
               textLayoutFragment.state == .layoutAvailable {
                linePosition = textLayoutFragment.layoutFragmentFrame.minY
                // Views lie on whole pixels, so there can be a fraction of a point left.
                if abs(textView.frame.minY + linePosition - linePositions[lineIndex]) < 0.5 { return }
            } else {
                linePosition = textLayoutManager.textViewportLayoutController.relocateViewport(to: location)
            }
            let shift = linePositions[lineIndex] - linePosition
            textView.frame = NSRect(x: 0, y: shift, width: view.bounds.width, height: view.bounds.height - shift)
            textView.needsLayout = true
            textView.layoutSubtreeIfNeeded()
        }
    }

    // MARK: - What is laid out

    var lineCount: Int { lineRanges.count }

    /// How many lines are laid out. Asking lays out none.
    var laidOutLineCount: Int {
        var count = 0
        textView.textLayoutManager?.enumerateTextLayoutFragments(from: nil, options: []) { textLayoutFragment in
            if textLayoutFragment.state == .layoutAvailable {
                count += 1
            }
            return true
        }
        return count
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
