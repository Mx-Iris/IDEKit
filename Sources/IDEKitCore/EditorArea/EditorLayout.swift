import Foundation

/// How an editor area arranges its panes following Xcode 27.2's two-level split rules: a root split
/// whose items are single panes or child splits running in the perpendicular orientation. A child
/// split always holds at least two panes and collapses back into the root when reduced to one.
public struct EditorLayout: Hashable, Sendable {
    public enum Item: Hashable, Sendable {
        case pane(EditorPaneIdentifier)

        /// Panes arranged in `orientation.opposite`; always holds at least two pane identifiers.
        case split([EditorPaneIdentifier])

        public var paneIdentifiers: [EditorPaneIdentifier] {
            switch self {
            case .pane(let paneIdentifier):
                [paneIdentifier]
            case .split(let paneIdentifiers):
                paneIdentifiers
            }
        }
    }

    /// Which splits should have their pane sizes equalized after a layout change.
    public enum EqualizedSplits: Hashable, Sendable {
        case none
        /// The root split and every child split.
        case all
        /// Only the child splits at the given indices in `items`.
        case children(IndexSet)
    }

    public private(set) var orientation: EditorPaneOrientation

    public private(set) var items: [Item]

    /// Starts with a single pane in side-by-side orientation.
    public init(pane paneIdentifier: EditorPaneIdentifier) {
        self.orientation = .sideBySide
        self.items = [.pane(paneIdentifier)]
    }

    /// Every pane identifier in depth-first reading order (left to right, top to bottom).
    public var paneIdentifiers: [EditorPaneIdentifier] {
        items.flatMap(\.paneIdentifiers)
    }

    public func contains(_ paneIdentifier: EditorPaneIdentifier) -> Bool {
        location(of: paneIdentifier) != nil
    }

    /// The pane after `paneIdentifier` in `paneIdentifiers`, wrapping around to the first.
    public func paneIdentifier(after paneIdentifier: EditorPaneIdentifier) -> EditorPaneIdentifier {
        let orderedIdentifiers = paneIdentifiers
        guard let index = orderedIdentifiers.firstIndex(of: paneIdentifier) else { return paneIdentifier }
        return orderedIdentifiers[(index + 1) % orderedIdentifiers.count]
    }

    /// The pane before `paneIdentifier` in `paneIdentifiers`, wrapping around to the last.
    public func paneIdentifier(before paneIdentifier: EditorPaneIdentifier) -> EditorPaneIdentifier {
        let orderedIdentifiers = paneIdentifiers
        guard let index = orderedIdentifiers.firstIndex(of: paneIdentifier) else { return paneIdentifier }
        return orderedIdentifiers[(index + orderedIdentifiers.count - 1) % orderedIdentifiers.count]
    }

    /// The pane that inherits focus when `paneIdentifier` is closed: its next sibling in the same
    /// split, otherwise the preceding sibling (descending into a sibling child split's first pane).
    /// Returns `nil` when `paneIdentifier` is the only pane or not in the layout.
    public func paneIdentifier(succeeding paneIdentifier: EditorPaneIdentifier) -> EditorPaneIdentifier? {
        switch location(of: paneIdentifier) {
        case .none:
            return nil
        case .root(let itemIndex):
            if itemIndex + 1 < items.count {
                return items[itemIndex + 1].paneIdentifiers.first
            }
            if itemIndex > 0 {
                return items[itemIndex - 1].paneIdentifiers.first
            }
            return nil
        case .child(let itemIndex, let paneIndex):
            let siblings = items[itemIndex].paneIdentifiers
            return paneIndex + 1 < siblings.count ? siblings[paneIndex + 1] : siblings[paneIndex - 1]
        }
    }

    /// Inserts `newPaneIdentifier` placed relative to `sourcePaneIdentifier` according to Xcode's
    /// four-case two-level split insertion rules.
    public mutating func insert(
        _ newPaneIdentifier: EditorPaneIdentifier,
        placed placement: EditorPanePlacement,
        relativeTo sourcePaneIdentifier: EditorPaneIdentifier
    ) {
        let requestedOrientation = placement.orientation
        switch location(of: sourcePaneIdentifier) {
        case .none:
            return
        case .root(let itemIndex):
            if requestedOrientation == orientation {
                items.insert(.pane(newPaneIdentifier), at: itemIndex + 1)
            } else if items.count == 1 {
                orientation = orientation.opposite
                items.insert(.pane(newPaneIdentifier), at: itemIndex + 1)
            } else {
                items[itemIndex] = .split([sourcePaneIdentifier, newPaneIdentifier])
            }
        case .child(let itemIndex, let paneIndex):
            if requestedOrientation == orientation.opposite {
                var childIdentifiers = items[itemIndex].paneIdentifiers
                childIdentifiers.insert(newPaneIdentifier, at: paneIndex + 1)
                items[itemIndex] = .split(childIdentifiers)
            } else {
                items.insert(.pane(newPaneIdentifier), at: itemIndex + 1)
            }
        }
    }

    /// Removes `paneIdentifier`. A child split left with one pane collapses into a root pane item.
    /// The only remaining pane is never removed.
    public mutating func remove(_ paneIdentifier: EditorPaneIdentifier) {
        switch location(of: paneIdentifier) {
        case .none:
            return
        case .root(let itemIndex):
            guard paneIdentifiers.count > 1 else { return }
            items.remove(at: itemIndex)
        case .child(let itemIndex, let paneIndex):
            var childIdentifiers = items[itemIndex].paneIdentifiers
            childIdentifiers.remove(at: paneIndex)
            items[itemIndex] = childIdentifiers.count == 1 ? .pane(childIdentifiers[0]) : .split(childIdentifiers)
        }
    }

    /// Transposes the root split and all child splits without altering their nested structure.
    public mutating func changeOrientation() {
        orientation = orientation.opposite
    }

    /// Returns which splits should be equalized when transitioning from `previousLayout` to `self`.
    /// Turning the orientation alone returns `.none`.
    public func splitsToEqualize(comparedWith previousLayout: EditorLayout) -> EqualizedSplits {
        guard rootSlots != previousLayout.rootSlots else {
            var changedChildren = IndexSet()
            for (itemIndex, item) in items.enumerated() where item != previousLayout.items[itemIndex] {
                changedChildren.insert(itemIndex)
            }
            return changedChildren.isEmpty ? .none : .children(changedChildren)
        }
        return .all
    }

    // MARK: - Locating

    private enum Location: Equatable {
        case root(itemIndex: Int)
        case child(itemIndex: Int, paneIndex: Int)
    }

    private func location(of paneIdentifier: EditorPaneIdentifier) -> Location? {
        for (itemIndex, item) in items.enumerated() {
            switch item {
            case .pane(let rootPaneIdentifier) where rootPaneIdentifier == paneIdentifier:
                return .root(itemIndex: itemIndex)
            case .split(let childIdentifiers):
                if let paneIndex = childIdentifiers.firstIndex(of: paneIdentifier) {
                    return .child(itemIndex: itemIndex, paneIndex: paneIndex)
                }
            default:
                continue
            }
        }
        return nil
    }

    private enum RootSlot: Hashable {
        case pane(EditorPaneIdentifier)
        case split
    }

    private var rootSlots: [RootSlot] {
        items.map { item in
            switch item {
            case .pane(let paneIdentifier): .pane(paneIdentifier)
            case .split: .split
            }
        }
    }
}
