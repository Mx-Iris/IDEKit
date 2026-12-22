/// Where an arrow key goes from the selected cards of an exhibit gallery.
package enum ExhibitGalleryMovement: Hashable, Sendable, CaseIterable {
    case previous
    case next
    case first
    case last
}

/// Which cards of an exhibit gallery are selected, and how clicks and keys change that.
///
/// Besides the selected cards it remembers the range a shift-click or a shift-arrow key extends: its
/// start, set by the last click or plain key, and its end, the card the keys move on from.
///
/// Methods that depend on the order of the cards take `pageOrder`, the identifiers of all cards from
/// top to bottom. Those that change the selection return whether the selected cards are different.
package struct ExhibitGallerySelection<Identifier: Hashable> {
    package typealias Movement = ExhibitGalleryMovement

    private struct SelectionRange {
        var start: Identifier
        var end: Identifier
    }

    package private(set) var identifiers: Set<Identifier> = []

    private var range: SelectionRange?

    package init() {}

    /// The card the last click or key went to, the one to scroll to after a key.
    package var rangeEnd: Identifier? {
        range?.end
    }

    package func selectedIdentifiers(in pageOrder: [Identifier]) -> [Identifier] {
        pageOrder.filter(identifiers.contains)
    }

    // MARK: Clicks

    /// A click: selects this card alone.
    @discardableResult
    package mutating func select(_ identifier: Identifier) -> Bool {
        range = SelectionRange(start: identifier, end: identifier)
        return replaceIdentifiers(with: [identifier])
    }

    /// A command-click: selects this card too, or no longer.
    @discardableResult
    package mutating func toggle(_ identifier: Identifier) -> Bool {
        range = SelectionRange(start: identifier, end: identifier)
        return replaceIdentifiers(with: identifiers.symmetricDifference([identifier]))
    }

    /// A shift-click: selects the cards from the start of the range to this one, and no others.
    /// Without a start it is a click.
    @discardableResult
    package mutating func extend(to identifier: Identifier, in pageOrder: [Identifier]) -> Bool {
        guard let endIndex = pageOrder.firstIndex(of: identifier) else { return false }
        guard let start = range?.start, let startIndex = pageOrder.firstIndex(of: start) else {
            return select(identifier)
        }
        range = SelectionRange(start: start, end: identifier)
        return replaceIdentifiers(with: Set(pageOrder[min(startIndex, endIndex) ... max(startIndex, endIndex)]))
    }

    /// A click beside the cards.
    @discardableResult
    package mutating func clear() -> Bool {
        range = nil
        return replaceIdentifiers(with: [])
    }

    // MARK: Keys

    /// An arrow key: selects one card alone or, when `isExtending`, moves the end of the range.
    ///
    /// With several cards selected, `.next` goes on from the last and `.previous` from the first.
    @discardableResult
    package mutating func move(
        _ movement: Movement,
        isExtending: Bool = false,
        in pageOrder: [Identifier]
    ) -> Bool {
        guard let firstCard = pageOrder.first, let lastCard = pageOrder.last else { return false }
        guard let firstSelectedIndex = pageOrder.firstIndex(where: identifiers.contains),
              let lastSelectedIndex = pageOrder.lastIndex(where: identifiers.contains)
        else {
            switch movement {
            case .next, .first: return select(firstCard)
            case .previous, .last: return select(lastCard)
            }
        }

        var previousOrigin = firstSelectedIndex
        var nextOrigin = lastSelectedIndex
        if isExtending {
            if range == nil {
                range = SelectionRange(start: pageOrder[firstSelectedIndex], end: pageOrder[lastSelectedIndex])
            }
            if let end = range?.end, let endIndex = pageOrder.firstIndex(of: end) {
                previousOrigin = endIndex
                nextOrigin = endIndex
            }
        }

        let target = switch movement {
        case .previous: pageOrder[max(previousOrigin - 1, pageOrder.startIndex)]
        case .next: pageOrder[min(nextOrigin + 1, pageOrder.endIndex - 1)]
        case .first: firstCard
        case .last: lastCard
        }
        guard isExtending else { return select(target) }
        // At the end of the page there is nothing to extend, and cards picked elsewhere stay.
        guard target != range?.end else { return false }
        return extend(to: target, in: pageOrder)
    }

    // MARK: Setting the selection

    @discardableResult
    package mutating func selectAll(in pageOrder: [Identifier]) -> Bool {
        set(pageOrder, in: pageOrder)
    }

    /// Selects these cards and no others, ignoring identifiers that are not on the page. The range
    /// then spans the selection; it stays as it is when the selection already was this.
    @discardableResult
    package mutating func set(_ newIdentifiers: [Identifier], in pageOrder: [Identifier]) -> Bool {
        guard replaceIdentifiers(with: Set(newIdentifiers).intersection(pageOrder)) else { return false }
        let selectedIdentifiers = selectedIdentifiers(in: pageOrder)
        if let first = selectedIdentifiers.first, let last = selectedIdentifiers.last {
            range = SelectionRange(start: first, end: last)
        } else {
            range = nil
        }
        return true
    }

    /// Deselects the cards that are no longer on the page; call it whenever the cards change.
    @discardableResult
    package mutating func keepOnly(_ pageOrder: [Identifier]) -> Bool {
        let remainingIdentifiers = Set(pageOrder)
        let hasChanged = replaceIdentifiers(with: identifiers.intersection(remainingIdentifiers))
        guard let currentRange = range else { return hasChanged }
        if !remainingIdentifiers.contains(currentRange.start) {
            range = nil
        } else if !remainingIdentifiers.contains(currentRange.end) {
            // What is left of the range ends at the selected card farther from its start.
            let selectedIdentifiers = selectedIdentifiers(in: pageOrder)
            let farthestIdentifier = selectedIdentifiers.first == currentRange.start
                ? selectedIdentifiers.last
                : selectedIdentifiers.first
            range?.end = farthestIdentifier ?? currentRange.start
        }
        return hasChanged
    }

    private mutating func replaceIdentifiers(with newIdentifiers: Set<Identifier>) -> Bool {
        guard newIdentifiers != identifiers else { return false }
        identifiers = newIdentifiers
        return true
    }
}
