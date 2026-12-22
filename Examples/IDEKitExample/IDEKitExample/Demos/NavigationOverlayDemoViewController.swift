import AppKit
import IDEKit

/// An editor area of three panes, one on the left and two stacked on the right, with a navigation
/// overlay for choosing where an entry opens, or which pane has the focus.
final class NavigationOverlayDemoViewController: NSViewController {
    /// What `-IDEKitExampleState` can ask for: the overlay, up from the start, with the left pane
    /// highlighted or the place for a new one on its right.
    enum InitialState: String {
        case region
        case edge
    }

    /// Used up when the page first appears.
    private var pendingInitialState: InitialState?

    /// Every change to the area is shown at once, whatever made it.
    private var editorArea = NavigationOverlayDemoViewController.makeInitialEditorArea() {
        didSet {
            rebuildPanes()
        }
    }

    /// Numbers panes in the order they first appear, so that a pane keeps its name when another one
    /// is inserted before it.
    private var paneNumbers: [EditorPaneIdentifier: Int] = [:]

    private var paneViews: [EditorPaneIdentifier: NSView] = [:]

    private let editorAreaView = NSView()

    /// What `openEntry(_:)` opens, in turn.
    private static let entryNames = ["NSResponder", "NSControl", "NSTableView", "NSOutlineView", "NSScrollView", "NSTextView"]

    private var openedEntryCount = 0

    init(initialState: InitialState?) {
        pendingInitialState = initialState
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let buttonRow = NSStackView(views: [
            NSButton(title: "Open Entry…", target: self, action: #selector(openEntry(_:))),
            NSButton(title: "Move Focus…", target: self, action: #selector(moveFocus(_:))),
        ])
        // Leaves the rest of the height to the editor area.
        buttonRow.setHuggingPriority(.required, for: .vertical)

        view = NSView()
        for subview in [buttonRow, editorAreaView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            buttonRow.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            buttonRow.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            editorAreaView.topAnchor.constraint(equalTo: buttonRow.bottomAnchor, constant: 8),
            editorAreaView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            editorAreaView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            editorAreaView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        rebuildPanes()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        if let initialState = pendingInitialState {
            pendingInitialState = nil
            show(initialState)
        }
    }

    private static func makeInitialEditorArea() -> EditorArea<SymbolEntry> {
        var editorArea = EditorArea<SymbolEntry>()
        let leftPaneIdentifier = editorArea.open(SymbolEntry(name: "NSView"), in: .focusedTab)
        editorArea.open(SymbolEntry(name: "NSWindow"), at: .newPane(.onRight, relativeTo: leftPaneIdentifier))
        editorArea.open(SymbolEntry(name: "NSSplitView"), at: .newPane(.below, relativeTo: editorArea.focusedPaneIdentifier))
        editorArea.focus(leftPaneIdentifier)
        return editorArea
    }

    // MARK: - Choosing a pane

    /// Opens the next entry in the pane the user picks, or in a new pane at the place they pick.
    @objc func openEntry(_ sender: Any?) {
        guard let window = view.window else { return }
        let entry = SymbolEntry(name: Self.entryNames[openedEntryCount % Self.entryNames.count])
        Task {
            guard let target = await NavigationOverlay.selectEditorPaneTarget(
                in: window,
                layout: editorArea.layout,
                initialPaneIdentifier: editorArea.focusedPaneIdentifier,
                accessibilityTitle: "Choose where to open \(entry.name)",
                paneTitle: { paneTitle(for: $0) },
                paneView: { paneViews[$0] }
            ) else { return }
            openedEntryCount += 1
            editorArea.open(entry, at: target)
        }
    }

    /// Moves the focus to the pane the user picks.
    @objc func moveFocus(_ sender: Any?) {
        guard let window = view.window else { return }
        Task {
            guard case .pane(let paneIdentifier)? = await NavigationOverlay.selectEditorPaneTarget(
                in: window,
                layout: editorArea.layout,
                initialPaneIdentifier: editorArea.focusedPaneIdentifier,
                includesNewPanes: false,
                paneLabel: "",
                accessibilityTitle: "Choose the editor to focus",
                paneTitle: { paneTitle(for: $0) },
                paneView: { paneViews[$0] }
            ) else { return }
            editorArea.focus(paneIdentifier)
        }
    }

    private func show(_ initialState: InitialState) {
        openEntry(nil)
        guard initialState == .edge else { return }
        // The overlay always comes up on a pane, and its edge is one press of the right arrow key away.
        // This task gets its turn after the one that puts up the overlay.
        Task {
            let rightArrow = String(NSEvent.SpecialKey.rightArrow.unicodeScalar)
            guard let overlayWindow = view.window?.childWindows?.last,
                  let event = NSEvent.keyEvent(
                      with: .keyDown,
                      location: .zero,
                      modifierFlags: [],
                      timestamp: 0,
                      windowNumber: overlayWindow.windowNumber,
                      context: nil,
                      characters: rightArrow,
                      charactersIgnoringModifiers: rightArrow,
                      isARepeat: false,
                      keyCode: 0
                  )
            else { return }
            overlayWindow.keyDown(with: event)
        }
    }

    // MARK: - Showing the editor area

    /// Replaces everything on screen with what `editorArea` holds now. A real editor would keep the
    /// views of the panes that stay; these hold nothing worth keeping.
    private func rebuildPanes() {
        for subview in editorAreaView.subviews {
            subview.removeFromSuperview()
        }
        paneViews.removeAll()

        let layout = editorArea.layout
        let rootSplitView = makeSplitView(orientation: layout.orientation)
        for item in layout.items {
            switch item {
            case .pane(let paneIdentifier):
                add(makePaneView(for: paneIdentifier), to: rootSplitView)
            case .split(let paneIdentifiers):
                let childSplitView = makeSplitView(orientation: layout.orientation.opposite)
                for paneIdentifier in paneIdentifiers {
                    add(makePaneView(for: paneIdentifier), to: childSplitView)
                }
                add(childSplitView, to: rootSplitView)
            }
        }

        rootSplitView.translatesAutoresizingMaskIntoConstraints = false
        editorAreaView.addSubview(rootSplitView)
        NSLayoutConstraint.activate([
            rootSplitView.topAnchor.constraint(equalTo: editorAreaView.topAnchor),
            rootSplitView.leadingAnchor.constraint(equalTo: editorAreaView.leadingAnchor),
            rootSplitView.trailingAnchor.constraint(equalTo: editorAreaView.trailingAnchor),
            rootSplitView.bottomAnchor.constraint(equalTo: editorAreaView.bottomAnchor),
        ])
    }

    private func makeSplitView(orientation: EditorPaneOrientation) -> EditorSplitView {
        let splitView = EditorSplitView()
        splitView.isVertical = orientation == .sideBySide
        return splitView
    }

    /// Adds `arrangedView` with the same size as every other one. A split view divides its extent in
    /// proportion to the sizes its views come with, so equal ones share it equally, and one that comes
    /// with no size stays collapsed.
    private func add(_ arrangedView: NSView, to splitView: EditorSplitView) {
        arrangedView.frame = NSRect(x: 0, y: 0, width: 100, height: 100)
        splitView.addArrangedSubview(arrangedView)
    }

    private func makePaneView(for paneIdentifier: EditorPaneIdentifier) -> EditorPaneDemoView {
        if paneNumbers[paneIdentifier] == nil {
            paneNumbers[paneIdentifier] = paneNumbers.count + 1
        }
        let paneView = EditorPaneDemoView(
            name: paneTitle(for: paneIdentifier),
            entryTitle: editorArea[paneIdentifier]?.activeTab.currentEntry?.name ?? "No Entry",
            isFocused: paneIdentifier == editorArea.focusedPaneIdentifier
        )
        paneViews[paneIdentifier] = paneView
        return paneView
    }

    private func paneTitle(for paneIdentifier: EditorPaneIdentifier) -> String {
        paneNumbers[paneIdentifier].map { "Pane \($0)" } ?? "Pane"
    }
}

private struct SymbolEntry: EditorNavigationEntry {
    let name: String
}

/// Stands in for an editor: the pane's name, its current entry and whether it has the focus.
private final class EditorPaneDemoView: NSView {
    init(name: String, entryTitle: String, isFocused: Bool) {
        super.init(frame: .zero)

        let nameLabel = NSTextField(labelWithString: name)
        nameLabel.font = .preferredFont(forTextStyle: .headline)

        let entryTitleLabel = NSTextField(labelWithString: entryTitle)
        entryTitleLabel.font = .preferredFont(forTextStyle: .title2)

        let focusLabel = NSTextField(labelWithString: isFocused ? "Focused" : "Not Focused")
        focusLabel.textColor = isFocused ? .controlAccentColor : .secondaryLabelColor

        let stackView = NSStackView(views: [nameLabel, entryTitleLabel, focusLabel])
        stackView.orientation = .vertical
        stackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stackView)
        NSLayoutConstraint.activate([
            stackView.centerXAnchor.constraint(equalTo: centerXAnchor),
            stackView.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
