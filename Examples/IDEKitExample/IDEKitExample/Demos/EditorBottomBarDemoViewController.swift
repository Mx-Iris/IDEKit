import AppKit
import AppKitPlus
import IDEKit

/// Two text editors side by side over one bottom bar. The buttons at its ends are the page's own; the
/// file name and the position of the caret belong to the editor with the focus.
final class EditorBottomBarDemoViewController: NSViewController {
    /// What `-IDEKitExampleState` can ask for.
    enum InitialState: String {
        /// The focus in the editor on the right.
        case trailingPane
        /// An editor area too narrow for the position of the caret.
        case narrow
        /// Both editors at the end of their text.
        case scrolledToEnd
    }

    private static let narrowWidth: CGFloat = 240
    private static let textSizes: ClosedRange<CGFloat> = 9...24

    /// Used up when the page first appears.
    private var pendingInitialState: InitialState?

    private let paneViewControllers = [
        TextPaneViewController(fileName: "Parser.swift", functionName: "parseDeclaration"),
        TextPaneViewController(fileName: "Lexer.swift", functionName: "nextToken"),
    ]

    private let splitView = EditorSplitView()
    private lazy var containerView = EditorBottomBarContainerView(contentView: splitView)

    /// How much of the page the editor area takes, to see the bar run out of room.
    private let widthSlider = NSSlider(value: 1, minValue: 0, maxValue: 1, target: nil, action: nil)
    private lazy var containerWidthConstraint = containerView.widthAnchor.constraint(equalToConstant: 0)

    private var textSize: CGFloat = 12 {
        didSet {
            for paneViewController in paneViewControllers {
                paneViewController.textSize = textSize
            }
        }
    }

    init(initialState: InitialState?) {
        pendingInitialState = initialState
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - View

    override func loadView() {
        let barCheckbox = NSButton(checkboxWithTitle: "Bottom Bar", target: self, action: #selector(toggleBottomBar(_:)))
        barCheckbox.state = .on
        widthSlider.target = self
        widthSlider.action = #selector(widthDidChange(_:))
        widthSlider.widthAnchor.constraint(equalToConstant: 160).isActive = true
        let controlRow = NSStackView(views: [barCheckbox, NSTextField(labelWithString: "Width:"), widthSlider])
        controlRow.setHuggingPriority(.required, for: .vertical)

        view = NSView()
        for subview in [controlRow, containerView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            controlRow.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            controlRow.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            containerView.topAnchor.constraint(equalTo: controlRow.bottomAnchor, constant: 8),
            containerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            containerView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            containerWidthConstraint,
        ])
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        splitView.isVertical = true
        for paneViewController in paneViewControllers {
            addChild(paneViewController)
            // Equal widths to begin with: a split view keeps the proportions its views come with.
            paneViewController.view.frame = NSRect(x: 0, y: 0, width: 100, height: 100)
            splitView.addArrangedSubview(paneViewController.view)
            paneViewController.onFocus = { [weak self, unowned paneViewController] in
                self?.containerView.bottomBar.editorContent = paneViewController.bottomBarContent
            }
        }

        let bottomBar = containerView.bottomBar
        bottomBar.areaContent.leadingItemGroups = [[
            makeButtonItem(symbolName: "textformat.size.smaller", title: "Smaller Text", action: #selector(makeTextSmaller(_:))),
            makeButtonItem(symbolName: "textformat.size.larger", title: "Larger Text", action: #selector(makeTextLarger(_:))),
        ]]
        bottomBar.areaContent.trailingItemGroups = [[
            makeButtonItem(symbolName: "arrow.left.arrow.right", title: "Swap Editors", action: #selector(swapEditors(_:))),
        ]]
        bottomBar.editorContent = paneViewControllers[0].bottomBarContent
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        updateContainerWidth()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        guard let initialState = pendingInitialState else { return }
        pendingInitialState = nil
        switch initialState {
        case .trailingPane:
            paneViewControllers[1].placeCaret(line: 14, column: 5)
        case .narrow:
            widthSlider.doubleValue = 0
            updateContainerWidth()
        case .scrolledToEnd:
            view.layoutSubtreeIfNeeded()
            for paneViewController in paneViewControllers {
                paneViewController.scrollToEnd()
            }
        }
    }

    private func updateContainerWidth() {
        let addedWidth = max(0, view.bounds.width - Self.narrowWidth) * widthSlider.doubleValue
        containerWidthConstraint.constant = (Self.narrowWidth + addedWidth).rounded()
    }

    /// A button as Xcode's bars have them. The bar keeps the size it comes with.
    private func makeButtonItem(symbolName: String, title: String, action: Selector) -> NSControlBarItem {
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: title) ?? NSImage()
        let button = NSButton(image: image, target: self, action: action)
        button.isBordered = false
        button.toolTip = title
        button.setFrameSize(NSSize(width: 30, height: 24))
        return NSControlBarItem(view: button)
    }

    // MARK: - Actions

    @objc private func toggleBottomBar(_ sender: NSButton) {
        containerView.isBottomBarHidden = sender.state == .off
    }

    @objc private func widthDidChange(_ sender: Any?) {
        updateContainerWidth()
    }

    @objc private func makeTextSmaller(_ sender: Any?) {
        textSize = max(textSize - 1, Self.textSizes.lowerBound)
    }

    @objc private func makeTextLarger(_ sender: Any?) {
        textSize = min(textSize + 1, Self.textSizes.upperBound)
    }

    @objc private func swapEditors(_ sender: Any?) {
        splitView.insertArrangedSubview(splitView.arrangedSubviews[0], at: 1)
    }
}

// MARK: - Editor

/// A text view with what it shows in the bottom bar while it has the focus.
private final class TextPaneViewController: NSViewController, NSTextViewDelegate {
    /// Called when the text view gets the focus.
    var onFocus: (() -> Void)?

    private let positionItem = EditorStatusTextItem()

    /// The bar takes it whenever this editor gets the focus, and follows it from then on.
    let bottomBarContent: EditorBottomBarContent

    var textSize: CGFloat = 12 {
        didSet {
            textView.font = .monospacedSystemFont(ofSize: textSize, weight: .regular)
        }
    }

    private let textView = FocusReportingTextView(usingTextLayoutManager: true)

    init(fileName: String, functionName: String) {
        let fileNameLabel = NSTextField(labelWithString: fileName)
        fileNameLabel.font = .systemFont(ofSize: 11)
        fileNameLabel.sizeToFit()
        let fileNameItem = NSControlBarItem(view: fileNameLabel)
        fileNameItem.leadingMargin = 6
        fileNameItem.trailingMargin = 6
        bottomBarContent = EditorBottomBarContent(
            leadingItemGroups: [[fileNameItem]],
            trailingItemGroups: [[positionItem]]
        )
        super.init(nibName: nil, bundle: nil)
        textView.string = Self.makeText(functionName: functionName)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        textView.isRichText = false
        textView.allowsUndo = true
        textView.textContainerInset = NSSize(width: 4, height: 6)
        textView.isVerticallyResizable = true
        textView.autoresizingMask = .width
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textView.delegate = self
        textView.onFocus = { [weak self] in self?.onFocus?() }

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.documentView = textView
        view = scrollView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        textView.font = .monospacedSystemFont(ofSize: textSize, weight: .regular)
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        updatePosition()
    }

    func placeCaret(line: Int, column: Int) {
        let text = textView.string as NSString
        var lineStart = 0
        for _ in 1..<line {
            lineStart = NSMaxRange(text.lineRange(for: NSRange(location: lineStart, length: 0)))
        }
        textView.setSelectedRange(NSRange(location: lineStart + column - 1, length: 0))
        view.window?.makeFirstResponder(textView)
    }

    func scrollToEnd() {
        textView.scrollToEndOfDocument(nil)
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        updatePosition()
    }

    /// Says where the caret is, or how much is selected, in Xcode's words.
    private func updatePosition() {
        let text = textView.string as NSString
        let selectedRange = textView.selectedRange()
        var selectedText = text.substring(with: selectedRange)
        // A line selected along with its line break is still one line.
        if selectedText.hasSuffix("\n") {
            selectedText.removeLast()
        }
        let selectedLineCount = selectedText.components(separatedBy: "\n").count
        if textView.selectedRanges.count > 1 {
            positionItem.text = "\(textView.selectedRanges.count) selected ranges"
        } else if selectedLineCount > 1 {
            positionItem.text = "\(selectedLineCount) lines"
        } else if selectedRange.length > 0 {
            positionItem.text = selectedRange.length == 1 ? "1 character" : "\(selectedRange.length) characters"
        } else {
            let line = text.substring(to: selectedRange.location).components(separatedBy: "\n").count
            let column = selectedRange.location - text.lineRange(for: selectedRange).location + 1
            positionItem.text = "Line: \(line)  Col: \(column)"
        }
    }

    private static func makeText(functionName: String) -> String {
        var lines = ["import Foundation", ""]
        for number in 1...30 {
            lines += [
                "func \(functionName)\(number)(from input: Substring) throws -> Substring {",
                "    guard let first = input.first else { throw ParserError.endOfInput }",
                "    return input.drop { $0 == first }",
                "}",
                "",
            ]
        }
        return (lines + ["// The last line of the file."]).joined(separator: "\n")
    }
}

private final class FocusReportingTextView: NSTextView {
    var onFocus: (() -> Void)?

    override func becomeFirstResponder() -> Bool {
        let hasBecomeFirstResponder = super.becomeFirstResponder()
        if hasBecomeFirstResponder {
            onFocus?()
        }
        return hasBecomeFirstResponder
    }
}
