/// Which cards of an exhibit gallery are expanded.
///
/// What was done to a card on its own wins over its initial state. Expanding or collapsing all cards
/// overrides both, for cards added later too, until one card is given the other state.
package struct ExhibitGalleryExpansion<Identifier: Hashable> {
    package struct Item {
        package var identifier: Identifier
        package var isInitiallyExpanded: Bool

        package init(identifier: Identifier, isInitiallyExpanded: Bool) {
            self.identifier = identifier
            self.isInitiallyExpanded = isInitiallyExpanded
        }
    }

    private enum State {
        /// Cards that are not in the dictionary are in their initial state. Those that left the page
        /// stay in it: a list is often refreshed by emptying it and filling it again.
        case individual([Identifier: Bool])
        case all(isExpanded: Bool)
    }

    private var state: State = .individual([:])

    package init() {}

    package func isExpanded(_ item: Item) -> Bool {
        switch state {
        case .individual(let expansionByIdentifier):
            expansionByIdentifier[item.identifier] ?? item.isInitiallyExpanded
        case .all(let isExpanded):
            isExpanded
        }
    }

    /// Expands or collapses the cards with these identifiers. `items` are all cards of the page;
    /// identifiers that are not among them are ignored.
    ///
    /// - Returns: The cards that changed, in the order of `items`.
    @discardableResult
    package mutating func setExpanded(
        _ isExpanded: Bool,
        for identifiers: [Identifier],
        in items: [Item]
    ) -> [Identifier] {
        let requestedIdentifiers = Set(identifiers)
        let requestedItems = items.filter { requestedIdentifiers.contains($0.identifier) }
        let changedIdentifiers = requestedItems.filter { self.isExpanded($0) != isExpanded }.map(\.identifier)

        var expansionByIdentifier: [Identifier: Bool]
        switch state {
        case .individual(let currentExpansionByIdentifier):
            expansionByIdentifier = currentExpansionByIdentifier
        case .all(let isEveryCardExpanded):
            guard !changedIdentifiers.isEmpty else { return [] }
            // The cards on the page stay as they are; those added later follow their own initial state.
            expansionByIdentifier = [:]
            for item in items {
                expansionByIdentifier[item.identifier] = isEveryCardExpanded
            }
        }
        for item in requestedItems {
            expansionByIdentifier[item.identifier] = isExpanded
        }
        state = .individual(expansionByIdentifier)
        return changedIdentifiers
    }

    /// Expands or collapses every card, those added later included. `items` are all cards of the page.
    ///
    /// - Returns: The cards that changed, in the order of `items`.
    @discardableResult
    package mutating func setAllExpanded(_ isExpanded: Bool, in items: [Item]) -> [Identifier] {
        let changedIdentifiers = items.filter { self.isExpanded($0) != isExpanded }.map(\.identifier)
        state = .all(isExpanded: isExpanded)
        return changedIdentifiers
    }
}
