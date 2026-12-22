import AppKit
import IDEKit

/// A page of code snippets, as the places a symbol is used would be listed: one card each, the page
/// doing all of the scrolling.
final class ExhibitGalleryDemoViewController: NSViewController {
    /// What `-IDEKitExampleState` can ask for.
    enum InitialState: String {
        /// The card with a file of 5000 lines first, scrolled to its middle. How many of the lines are
        /// laid out goes to the standard output.
        case longContent

        /// The page in its usual order, scrolled to the middle of the same card: its header floats.
        case floatingHeader

        /// An expanded card and a collapsed one selected.
        case selection
    }

    /// Used up when the page first appears.
    private var pendingInitialState: InitialState?

    private let gallery = ExhibitGalleryViewController<String>()

    /// Says what the last thing was that the gallery told of.
    private let statusLabel = NSTextField(labelWithString: "")

    init(initialState: InitialState?) {
        pendingInitialState = initialState
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let buttonRow = NSStackView(views: [
            NSButton(title: "Collapse All", target: self, action: #selector(collapseAll(_:))),
            NSButton(title: "Expand All", target: self, action: #selector(expandAll(_:))),
            statusLabel,
        ])
        // Leaves the rest of the height to the gallery.
        buttonRow.setHuggingPriority(.required, for: .vertical)

        view = NSView()
        addChild(gallery)
        for subview in [buttonRow, gallery.view] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            buttonRow.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            buttonRow.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            buttonRow.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -12),
            gallery.view.topAnchor.constraint(equalTo: buttonRow.bottomAnchor, constant: 8),
            gallery.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            gallery.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            gallery.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        var snippets = Snippet.all
        // Only cards on screen have content, so the long one is where the page starts.
        let longSnippetIndex = pendingInitialState == .longContent ? 0 : 3
        snippets.insert(.long, at: longSnippetIndex)
        gallery.exhibits = snippets.map(makeExhibit(for:))
        gallery.onSelectionChange = { [weak self] titles in
            self?.statusLabel.stringValue = titles.isEmpty ? "" : "Selected \(titles.joined(separator: ", "))"
        }
        gallery.onActivateExhibit = { [weak self] title in
            self?.statusLabel.stringValue = "Opened \(title)"
        }
    }

    @objc private func collapseAll(_ sender: Any?) {
        gallery.setAllExpanded(false)
    }

    @objc private func expandAll(_ sender: Any?) {
        gallery.setAllExpanded(true)
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        guard let initialState = pendingInitialState else { return }
        pendingInitialState = nil
        switch initialState {
        case .longContent:
            showMiddleOfLongSnippet()
            reportLaidOutLines()
        case .floatingHeader:
            showMiddleOfLongSnippet()
        case .selection:
            gallery.selectedExhibitIdentifiers = ["Point", "Shape"]
        }
    }

    private func makeExhibit(for snippet: Snippet) -> Exhibit<String> {
        Exhibit(
            id: snippet.title,
            title: snippet.title,
            subtitle: snippet.fileName,
            icon: NSImage(systemSymbolName: snippet.symbolName, accessibilityDescription: nil),
            toolTip: "\(snippet.title) in \(snippet.fileName)",
            isInitiallyExpanded: snippet.isInitiallyExpanded,
            estimatedContentHeight: 200,
            makeHeaderControls: { [weak self] in
                guard snippet.hasCopyButton, let self else { return [] }
                return [makeCopyButton(for: snippet)]
            },
            makeContentViewController: { SnippetViewController(text: snippet.text) }
        )
    }

    // MARK: - Copying

    private func makeCopyButton(for snippet: Snippet) -> NSButton {
        let image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: "Copy Snippet") ?? NSImage()
        let button = NSButton(image: image, target: self, action: #selector(copySnippet(_:)))
        button.isBordered = false
        button.toolTip = "Copy Snippet"
        button.identifier = NSUserInterfaceItemIdentifier(snippet.title)
        return button
    }

    @objc private func copySnippet(_ sender: NSButton) {
        let snippets = Snippet.all + [.long]
        guard let snippet = snippets.first(where: { $0.title == sender.identifier?.rawValue }) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(snippet.text, forType: .string)
    }

    // MARK: - Long content

    /// The card may never have been on screen, so where its middle is has to be known from elsewhere:
    /// the gallery takes a position in content that it has not made yet.
    private func showMiddleOfLongSnippet() {
        gallery.scrollToVisible(
            NSRect(x: 0, y: 40000, width: 1, height: 1),
            inExhibit: Snippet.long.title,
            placement: .centered
        )
    }

    private func reportLaidOutLines() {
        view.window?.layoutIfNeeded()
        guard let content = gallery.contentViewController(for: Snippet.long.title) as? SnippetViewController else { return }

        // After the page has been drawn, when a text view has laid out all it is going to.
        DispatchQueue.main.async {
            let report = "exhibitGallery longContent: \(content.laidOutLineCount) of \(content.lineCount) lines laid out\n"
            FileHandle.standardOutput.write(Data(report.utf8))
        }
    }
}

// MARK: - Snippets

private struct Snippet {
    /// Identifies the snippet as well.
    let title: String
    let fileName: String
    let symbolName: String
    var isInitiallyExpanded = true
    var hasCopyButton = false
    let text: String

    static let long = Snippet(
        title: "Generated Constants",
        fileName: "Constants.swift",
        symbolName: "doc.text",
        hasCopyButton: true,
        text: (1 ... 5000).map { lineNumber in
            // Every tenth line is long enough to wrap.
            let comment = lineNumber.isMultiple(of: 10)
                ? "  // " + String(repeating: "follows from the constant before it, ", count: 5) + "and so on"
                : ""
            return "static let constant\(lineNumber) = \(lineNumber * 7)\(comment)"
        }.joined(separator: "\n")
    )

    static let all = [
        Snippet(
            title: "clamped(to:)",
            fileName: "Comparable+Clamping.swift",
            symbolName: "function",
            hasCopyButton: true,
            text: """
            extension Comparable {
                func clamped(to limits: ClosedRange<Self>) -> Self {
                    min(max(self, limits.lowerBound), limits.upperBound)
                }
            }
            """
        ),
        Snippet(
            title: "Point",
            fileName: "Geometry.swift",
            symbolName: "curlybraces",
            text: """
            struct Point: Hashable {
                var x: Double
                var y: Double

                func distance(to other: Point) -> Double {
                    ((x - other.x) * (x - other.x) + (y - other.y) * (y - other.y)).squareRoot()
                }
            }
            """
        ),
        Snippet(
            title: "Shape",
            fileName: "Geometry.swift",
            symbolName: "curlybraces",
            isInitiallyExpanded: false,
            text: """
            protocol Shape {
                var area: Double { get }
            }
            """
        ),
        Snippet(
            title: "area",
            fileName: "Circle.swift",
            symbolName: "function",
            text: """
            var area: Double {
                .pi * radius * radius
            }
            """
        ),
        Snippet(
            title: "contains(_:)",
            fileName: "Circle.swift",
            symbolName: "function",
            hasCopyButton: true,
            text: """
            func contains(_ point: Point) -> Bool {
                center.distance(to: point) <= radius
            }
            """
        ),
        Snippet(
            title: "lineCount",
            fileName: "TextFile.swift",
            symbolName: "function",
            text: """
            var lineCount: Int {
                text.reduce(1) { count, character in
                    character.isNewline ? count + 1 : count
                }
            }
            """
        ),
        Snippet(
            title: "readHeader(from:)",
            fileName: "ImageFile.swift",
            symbolName: "function",
            text: """
            func readHeader(from data: Data) throws -> Header {
                guard data.count >= Header.byteCount else {
                    throw ImageFileError.truncated(expected: Header.byteCount, actual: data.count)
                }
                guard data.prefix(4) == Header.signature else {
                    throw ImageFileError.unknownSignature
                }
                return Header(
                    width: data.readInteger(at: 4),
                    height: data.readInteger(at: 8),
                    colorSpace: ColorSpace(rawValue: data[12]) ?? .unspecified
                )
            }
            """
        ),
        Snippet(
            title: "ImageFileError",
            fileName: "ImageFile.swift",
            symbolName: "curlybraces",
            isInitiallyExpanded: false,
            text: """
            enum ImageFileError: Error {
                case truncated(expected: Int, actual: Int)
                case unknownSignature
            }
            """
        ),
        Snippet(
            title: "Cache",
            fileName: "Cache.swift",
            symbolName: "curlybraces",
            text: """
            final class Cache<Key: Hashable, Value> {
                private var values: [Key: Value] = [:]
                private var keysByAge: [Key] = []
                private let capacity: Int

                init(capacity: Int) {
                    self.capacity = capacity
                }

                func insert(_ value: Value, for key: Key) {
                    if values.updateValue(value, forKey: key) == nil {
                        keysByAge.append(key)
                    }
                    while keysByAge.count > capacity {
                        values[keysByAge.removeFirst()] = nil
                    }
                }
            }
            """
        ),
        Snippet(
            title: "formattedDuration(_:)",
            fileName: "Formatting.swift",
            symbolName: "function",
            text: """
            func formattedDuration(_ duration: Duration) -> String {
                duration.formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated))
            }
            """
        ),
        Snippet(
            title: "Queue",
            fileName: "Queue.swift",
            symbolName: "curlybraces",
            text: """
            struct Queue<Element> {
                private var incoming: [Element] = []
                private var outgoing: [Element] = []

                mutating func enqueue(_ element: Element) {
                    incoming.append(element)
                }

                mutating func dequeue() -> Element? {
                    if outgoing.isEmpty {
                        outgoing = incoming.reversed()
                        incoming.removeAll()
                    }
                    return outgoing.popLast()
                }
            }
            """
        ),
        // Lines with tabs and with characters from another font, some of which wrap.
        Snippet(
            title: "greetings",
            fileName: "Greetings.swift",
            symbolName: "text.bubble",
            text: [
                "let greetings = [",
                "\t\"en\":\t\t\"Hello, world!\",",
                "\t\"ja\":\t\t\"\u{3053}\u{3093}\u{306B}\u{3061}\u{306F}\u{4E16}\u{754C}\",\t\t// "
                    + String(repeating: "\u{4E16}\u{754C}", count: 40),
                "\t\"zh\":\t\t\"\u{4F60}\u{597D}\u{FF0C}\u{4E16}\u{754C}\",",
                "]",
            ].joined(separator: "\n")
        ),
        Snippet(
            title: "main",
            fileName: "Tool.swift",
            symbolName: "terminal",
            text: """
            @main
            struct Tool {
                static func main() {
                    print("Hello, world!")
                }
            }
            """
        ),
    ]
}
