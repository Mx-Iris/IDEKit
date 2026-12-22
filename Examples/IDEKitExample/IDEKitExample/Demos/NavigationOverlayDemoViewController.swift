import AppKit
import IDEKit

/// An editor area of three panes, one on the left and two stacked on the right, for choosing the pane
/// an entry opens in.
final class NavigationOverlayDemoViewController: NSViewController {
    /// Every change to the area is shown at once, whatever made it.
    private var editorArea = NavigationOverlayDemoViewController.makeInitialEditorArea() {
        didSet {
            rebuildPanes()
        }
    }

    /// Numbers panes in the order they first appear, so that a pane keeps its name when another one
    /// is inserted before it.
    private var paneNumbers: [EditorPaneIdentifier: Int] = [:]

    override func loadView() {
        view = NSView()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        rebuildPanes()
    }

    private static func makeInitialEditorArea() -> EditorArea<SymbolEntry> {
        var editorArea = EditorArea<SymbolEntry>()
        let leftPaneIdentifier = editorArea.open(SymbolEntry(name: "NSView"), in: .focusedTab)
        editorArea.open(SymbolEntry(name: "NSWindow"), at: .newPane(.onRight, relativeTo: leftPaneIdentifier))
        editorArea.open(SymbolEntry(name: "NSSplitView"), at: .newPane(.below, relativeTo: editorArea.focusedPaneIdentifier))
        editorArea.focus(leftPaneIdentifier)
        return editorArea
    }

    // MARK: - Showing the editor area

    /// Replaces everything on screen with what `editorArea` holds now. A real editor would keep the
    /// views of the panes that stay; these hold nothing worth keeping.
    private func rebuildPanes() {
        for subview in view.subviews {
            subview.removeFromSuperview()
        }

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
        view.addSubview(rootSplitView)
        NSLayoutConstraint.activate([
            rootSplitView.topAnchor.constraint(equalTo: view.topAnchor),
            rootSplitView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            rootSplitView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            rootSplitView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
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
        let paneNumber = paneNumbers[paneIdentifier] ?? paneNumbers.count + 1
        paneNumbers[paneIdentifier] = paneNumber

        return EditorPaneDemoView(
            name: "Pane \(paneNumber)",
            entryTitle: editorArea[paneIdentifier]?.activeTab.currentEntry?.name ?? "No Entry",
            isFocused: paneIdentifier == editorArea.focusedPaneIdentifier
        )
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
