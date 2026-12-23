import AppKit
import AppKitPlus

/// What one source shows in an `EditorBottomBar`: the host itself, or the editor of a pane.
///
/// A pane keeps its own, and may change it at any time: a bar that shows it follows, and while no bar
/// does, the changes wait for the next one. Only a change of which items there are goes through here;
/// an item that is already in the bar is changed itself.
///
/// The items follow the rules of `NSControlBarItem`: make one for a view and keep it.
@MainActor
public final class EditorBottomBarContent {
    /// Groups in visual order, from the leading edge.
    public var leadingItemGroups: [[NSControlBarItem]] {
        didSet {
            bottomBar?.updateItemGroups()
        }
    }

    /// Groups in visual order, up to the trailing edge.
    public var trailingItemGroups: [[NSControlBarItem]] {
        didSet {
            bottomBar?.updateItemGroups()
        }
    }

    /// The bar that shows this content.
    weak var bottomBar: EditorBottomBar?

    public init(leadingItemGroups: [[NSControlBarItem]] = [], trailingItemGroups: [[NSControlBarItem]] = []) {
        self.leadingItemGroups = leadingItemGroups
        self.trailingItemGroups = trailingItemGroups
    }
}
