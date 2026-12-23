import AppKit
import AppKitPlus
import UIFoundation

/// A bar along the bottom of an editor area, with items of the host at both ends and those of the
/// focused pane between them.
///
/// There is one for the whole area, not one for each pane. Each pane has an `EditorBottomBarContent`,
/// and the host hands over the one of the pane that gets the focus:
///
/// ```swift
/// bottomBar.areaContent.leadingItemGroups = [[debugAreaItem]]
/// bottomBar.editorContent = focusedPaneController.bottomBarContent
/// ```
///
/// When the bar is too narrow, items that fit their content or fill the bar get narrower first. Then the
/// pane's trailing items are hidden, and the host's after them. Leading items of a fixed width stay.
///
/// The bar draws only the line along its top. `EditorBottomBarContainerView` puts a background under it
/// and lets the content of the panes pass below. Its height is its own; give it a width.
@MainActor
public final class EditorBottomBar: LayerBackedView {
    static let borderThickness: CGFloat = 1

    /// The host's items. They stay while the focus moves, outside of the pane's.
    public let areaContent = EditorBottomBarContent()

    /// The items of the pane with the focus.
    ///
    /// Content shows in one bar at a time: handed to another bar, it leaves this one, and this is `nil`.
    public var editorContent: EditorBottomBarContent? {
        didSet {
            guard editorContent !== oldValue else { return }
            precondition(
                editorContent == nil || editorContent?.bottomBar?.areaContent !== editorContent,
                "The area content of a bar can't be the editor content of one."
            )
            // The items have to be off the other bar before they go on this one.
            if let previousBottomBar = editorContent?.bottomBar, previousBottomBar !== self {
                previousBottomBar.editorContent = nil
            }
            oldValue?.bottomBar = nil
            editorContent?.bottomBar = self
            updateItemGroups()
        }
    }

    let controlBar = NSControlBar()
    let borderView = LayerBackedView()

    // MARK: - View

    public override var intrinsicContentSize: NSSize {
        NSSize(
            width: NSView.noIntrinsicMetric,
            height: controlBar.intrinsicContentSize.height + Self.borderThickness
        )
    }

    public override func setup() {
        super.setup()

        areaContent.bottomBar = self

        // As Xcode's. Near a rounded corner of the window the control bar leaves more by itself.
        controlBar.contentInsets = NSDirectionalEdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8)
        controlBar.setAccessibilityLabel("Editor Bottom Bar")
        borderView.backgroundColor = .separatorColor

        for subview in [controlBar, borderView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            addSubview(subview)
        }
        NSLayoutConstraint.activate([
            borderView.topAnchor.constraint(equalTo: topAnchor),
            borderView.leadingAnchor.constraint(equalTo: leadingAnchor),
            borderView.trailingAnchor.constraint(equalTo: trailingAnchor),
            borderView.heightAnchor.constraint(equalToConstant: Self.borderThickness),

            controlBar.topAnchor.constraint(equalTo: borderView.bottomAnchor),
            controlBar.bottomAnchor.constraint(equalTo: bottomAnchor),
            // The line runs under a sidebar that covers a part of the bar; the items start beside it.
            controlBar.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
            controlBar.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor),
        ])
    }

    // MARK: - Items

    /// Puts the items of both contents on the control bar, which waits for its next layout itself and
    /// leaves the views of those that stay where they are.
    func updateItemGroups() {
        controlBar.leadingItemGroups = areaContent.leadingItemGroups + (editorContent?.leadingItemGroups ?? [])
        controlBar.trailingItemGroups = (editorContent?.trailingItemGroups ?? []) + areaContent.trailingItemGroups
    }
}
