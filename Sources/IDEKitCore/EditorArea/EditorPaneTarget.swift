/// Where an entry can be opened in a laid-out editor area.
public enum EditorPaneTarget: Hashable, Sendable {
    /// A pane that is already there.
    case pane(EditorPaneIdentifier)

    /// A new pane beside an existing one, placed as `EditorLayout.insert(_:placed:relativeTo:)` places it.
    case newPane(EditorPanePlacement, relativeTo: EditorPaneIdentifier)
}

// A new pane placed along the root's direction from any pane of a child split goes after the whole
// split, so every pane of the split names the same place. The functions below always return the one
// that names the split's last pane, and accept the others as equal to it.
extension EditorLayout {
    /// Every target of the layout, in reading order, each pane followed by the edges a new pane can
    /// take. A child split's panes are followed by the edge of the whole split.
    public func paneTargets(includingNewPanes includesNewPanes: Bool = true) -> [EditorPaneTarget] {
        guard includesNewPanes else { return paneIdentifiers.map { .pane($0) } }
        return items.flatMap { item -> [EditorPaneTarget] in
            switch item {
            case .pane(let paneIdentifier):
                return [
                    .pane(paneIdentifier),
                    .newPane(.onRight, relativeTo: paneIdentifier),
                    .newPane(.below, relativeTo: paneIdentifier),
                ]
            case .split(let childIdentifiers):
                var splitTargets = childIdentifiers.flatMap { childIdentifier -> [EditorPaneTarget] in
                    [.pane(childIdentifier), edge(of: childIdentifier, along: orientation.opposite)]
                }
                if let splitEdge = trailingEdge(of: item) {
                    splitTargets.append(splitEdge)
                }
                return splitTargets
            }
        }
    }

    /// The panes whose combined area `target` belongs to: one pane, or every pane of a child split
    /// when the new pane goes after the whole split. Empty when the target's pane is not in the layout.
    public func paneIdentifiers(spannedBy target: EditorPaneTarget) -> [EditorPaneIdentifier] {
        switch target {
        case .pane(let paneIdentifier):
            return contains(paneIdentifier) ? [paneIdentifier] : []
        case .newPane(let placement, let paneIdentifier):
            switch location(of: paneIdentifier) {
            case .none:
                return []
            case .child(let itemIndex, _) where placement.orientation == orientation:
                return items[itemIndex].paneIdentifiers
            case .root, .child:
                return [paneIdentifier]
            }
        }
    }

    /// The target an arrow key moves to from `target`, or `nil` at the edge of the layout and when the
    /// target's pane is not in the layout.
    ///
    /// The move follows the structure of the layout, as Xcode 27.2's navigation overlay does, rather
    /// than the panes' frames.
    public func paneTarget(_ direction: MoveDirection, from target: EditorPaneTarget) -> EditorPaneTarget? {
        switch target {
        case .pane(let paneIdentifier):
            guard let location = location(of: paneIdentifier) else { return nil }
            return paneTarget(direction, fromPane: paneIdentifier, at: location)
        case .newPane(let placement, let paneIdentifier):
            switch location(of: paneIdentifier) {
            case .none:
                return nil
            case .child(let itemIndex, _) where placement.orientation == orientation:
                return paneTarget(direction, fromEdgeOfSplitAt: itemIndex)
            case .some(let location):
                return paneTarget(direction, fromEdgeOf: paneIdentifier, at: location, facing: placement.orientation)
            }
        }
    }

    // MARK: - Moving

    private func paneTarget(
        _ direction: MoveDirection,
        fromPane paneIdentifier: EditorPaneIdentifier,
        at location: Location
    ) -> EditorPaneTarget? {
        guard direction.isForward else { return edge(before: location, along: direction.orientation) }
        switch location {
        case .child(let itemIndex, _) where direction.orientation == orientation:
            return trailingEdge(of: items[itemIndex])
        case .root, .child:
            return edge(of: paneIdentifier, along: direction.orientation)
        }
    }

    /// Moves from an edge that belongs to one pane, not to a whole child split.
    private func paneTarget(
        _ direction: MoveDirection,
        fromEdgeOf paneIdentifier: EditorPaneIdentifier,
        at location: Location,
        facing edgeOrientation: EditorPaneOrientation
    ) -> EditorPaneTarget? {
        // Across the edge, a move goes where it would go from the pane itself.
        guard direction.orientation == edgeOrientation else {
            return paneTarget(direction, fromPane: paneIdentifier, at: location)
        }
        return direction.isForward ? pane(after: location, along: edgeOrientation) : .pane(paneIdentifier)
    }

    private func paneTarget(_ direction: MoveDirection, fromEdgeOfSplitAt itemIndex: Int) -> EditorPaneTarget? {
        let childIdentifiers = items[itemIndex].paneIdentifiers
        guard direction.isForward else { return childIdentifiers.first.map { .pane($0) } }
        guard direction.orientation == orientation else { return childIdentifiers.last.map { .pane($0) } }
        return pane(after: .root(itemIndex: itemIndex), along: orientation)
    }

    // MARK: - Neighbors

    /// The first pane of what follows `location` in the split running along `requestedOrientation`.
    private func pane(after location: Location, along requestedOrientation: EditorPaneOrientation) -> EditorPaneTarget? {
        if requestedOrientation == orientation {
            let nextItemIndex = location.itemIndex + 1
            guard nextItemIndex < items.count else { return nil }
            return items[nextItemIndex].paneIdentifiers.first.map { .pane($0) }
        }
        guard case .child(let itemIndex, let paneIndex) = location else { return nil }
        let siblings = items[itemIndex].paneIdentifiers
        return paneIndex + 1 < siblings.count ? .pane(siblings[paneIndex + 1]) : nil
    }

    /// The edge of what precedes `location` in the split running along `requestedOrientation`.
    private func edge(before location: Location, along requestedOrientation: EditorPaneOrientation) -> EditorPaneTarget? {
        if requestedOrientation == orientation {
            return location.itemIndex > 0 ? trailingEdge(of: items[location.itemIndex - 1]) : nil
        }
        guard case .child(let itemIndex, let paneIndex) = location, paneIndex > 0 else { return nil }
        return edge(of: items[itemIndex].paneIdentifiers[paneIndex - 1], along: requestedOrientation)
    }

    private func edge(of paneIdentifier: EditorPaneIdentifier, along edgeOrientation: EditorPaneOrientation) -> EditorPaneTarget {
        switch edgeOrientation {
        case .sideBySide: .newPane(.onRight, relativeTo: paneIdentifier)
        case .stacked: .newPane(.below, relativeTo: paneIdentifier)
        }
    }

    /// The edge where a new pane goes after the whole of `item` in the root split.
    private func trailingEdge(of item: Item) -> EditorPaneTarget? {
        item.paneIdentifiers.last.map { edge(of: $0, along: orientation) }
    }
}

extension EditorLayout.Location {
    fileprivate var itemIndex: Int {
        switch self {
        case .root(let itemIndex), .child(let itemIndex, _): itemIndex
        }
    }
}

extension MoveDirection {
    /// The orientation of a split whose panes this direction moves between.
    fileprivate var orientation: EditorPaneOrientation {
        switch self {
        case .left, .right: .sideBySide
        case .up, .down: .stacked
        }
    }

    fileprivate var isForward: Bool {
        switch self {
        case .right, .down: true
        case .left, .up: false
        }
    }
}
