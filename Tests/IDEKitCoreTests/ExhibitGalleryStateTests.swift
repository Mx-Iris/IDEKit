import IDEKitCore
import Testing

@Suite("Exhibit gallery expansion")
struct ExhibitGalleryExpansionTests {
    private typealias Expansion = ExhibitGalleryExpansion<String>

    /// "a" and "c" start expanded, "b" collapsed.
    private let items: [Expansion.Item] = [
        .init(identifier: "a", isInitiallyExpanded: true),
        .init(identifier: "b", isInitiallyExpanded: false),
        .init(identifier: "c", isInitiallyExpanded: true),
    ]
    private let addedExpandedItem = Expansion.Item(identifier: "d", isInitiallyExpanded: true)
    private let addedCollapsedItem = Expansion.Item(identifier: "e", isInitiallyExpanded: false)

    private func expandedIdentifiers(_ expansion: Expansion, in items: [Expansion.Item]) -> [String] {
        items.filter { expansion.isExpanded($0) }.map(\.identifier)
    }

    @Test("Cards start the way they ask to")
    func initialState() {
        #expect(expandedIdentifiers(Expansion(), in: items) == ["a", "c"])
    }

    @Test("Changing one card leaves the others, and wins over its initial state from then on")
    func changingOneCard() {
        var expansion = Expansion()
        #expect(expansion.setExpanded(false, for: ["a"], in: items) == ["a"])
        #expect(expandedIdentifiers(expansion, in: items) == ["c"])

        // Asking for the state a card is in changes nothing now, but still holds when the default flips.
        #expect(expansion.setExpanded(true, for: ["c"], in: items) == [])
        #expect(expansion.isExpanded(.init(identifier: "c", isInitiallyExpanded: false)))
    }

    @Test("Changing several cards reports those that changed, in page order")
    func changingSeveralCards() {
        var expansion = Expansion()
        #expect(expansion.setExpanded(false, for: ["c", "b", "a", "unknown"], in: items) == ["a", "c"])
        #expect(expandedIdentifiers(expansion, in: items) == [])
    }

    @Test("Collapsing or expanding all covers every card, those added later included")
    func changingAllCards() {
        var expansion = Expansion()
        expansion.setExpanded(true, for: ["b"], in: items)

        #expect(expansion.setAllExpanded(false, in: items) == ["a", "b", "c"])
        #expect(expandedIdentifiers(expansion, in: items + [addedExpandedItem]) == [])
        #expect(expansion.setAllExpanded(false, in: items) == [])

        #expect(expansion.setAllExpanded(true, in: items) == ["a", "b", "c"])
        #expect(expandedIdentifiers(expansion, in: items + [addedCollapsedItem]) == ["a", "b", "c", "e"])
    }

    @Test("Expanding one card after collapsing all leaves the others collapsed, and later cards to themselves")
    func changingOneCardAfterAll() {
        var expansion = Expansion()
        expansion.setAllExpanded(false, in: items)

        #expect(expansion.setExpanded(true, for: ["b"], in: items) == ["b"])
        #expect(expandedIdentifiers(expansion, in: items) == ["b"])
        #expect(expandedIdentifiers(expansion, in: items + [addedExpandedItem, addedCollapsedItem]) == ["b", "d"])
    }

    @Test("Asking one card for the state all of them have keeps that state for later cards", arguments: ["a", "unknown"])
    func repeatingTheStateOfAll(identifier: String) {
        var expansion = Expansion()
        expansion.setAllExpanded(false, in: items)

        #expect(expansion.setExpanded(identifier != "a", for: [identifier], in: items) == [])
        #expect(expandedIdentifiers(expansion, in: items + [addedExpandedItem]) == [])
    }

    @Test("A card that goes away and comes back is the way it was left")
    func cardComingBack() {
        var expansion = Expansion()
        expansion.setExpanded(false, for: ["a"], in: items)

        // The page is emptied, then filled again one card after another.
        #expect(expansion.setExpanded(false, for: ["a"], in: []) == [])
        #expect(expansion.setExpanded(false, for: ["c"], in: [items[2]]) == ["c"])
        #expect(expandedIdentifiers(expansion, in: items) == [])
    }
}

// `#expect` cannot take a bare call of a mutating method, so the results are compared with `true` and `false`.
@Suite("Exhibit gallery selection")
struct ExhibitGallerySelectionTests {
    private typealias Selection = ExhibitGallerySelection<String>

    private let page = ["a", "b", "c", "d", "e"]

    // MARK: Clicks

    @Test("A click selects one card alone")
    func click() {
        var selection = Selection()
        #expect(selection.select("b") == true)
        #expect(selection.select("d") == true)
        #expect(selection.selectedIdentifiers(in: page) == ["d"])
        #expect(selection.select("d") == false)
    }

    @Test("A command-click adds and removes one card")
    func commandClick() {
        var selection = Selection()
        #expect(selection.toggle("d") == true)
        #expect(selection.toggle("b") == true)
        #expect(selection.selectedIdentifiers(in: page) == ["b", "d"])
        #expect(selection.toggle("d") == true)
        #expect(selection.selectedIdentifiers(in: page) == ["b"])
    }

    @Test("A shift-click selects from the start of the range, which stays, in either direction")
    func shiftClick() {
        var selection = Selection()
        selection.select("c")
        #expect(selection.extend(to: "e", in: page) == true)
        #expect(selection.selectedIdentifiers(in: page) == ["c", "d", "e"])
        #expect(selection.extend(to: "b", in: page) == true)
        #expect(selection.selectedIdentifiers(in: page) == ["b", "c"])
        #expect(selection.extend(to: "b", in: page) == false)
    }

    @Test("A command-click starts the next range")
    func shiftClickAfterCommandClick() {
        var selection = Selection()
        selection.select("a")
        selection.toggle("c")
        selection.extend(to: "d", in: page)
        #expect(selection.selectedIdentifiers(in: page) == ["c", "d"])
    }

    @Test("A shift-click without a start is a click, and starts the next range")
    func shiftClickWithoutStart() {
        var selection = Selection()
        #expect(selection.extend(to: "c", in: page) == true)
        #expect(selection.selectedIdentifiers(in: page) == ["c"])
        selection.extend(to: "d", in: page)
        #expect(selection.selectedIdentifiers(in: page) == ["c", "d"])
    }

    @Test("A shift-click on a card that is not on the page changes nothing")
    func shiftClickOnUnknownCard() {
        var selection = Selection()
        #expect(selection.extend(to: "unknown", in: page) == false)
        selection.select("c")
        #expect(selection.extend(to: "unknown", in: page) == false)
        #expect(selection.selectedIdentifiers(in: page) == ["c"])
    }

    @Test("Clearing deselects everything and forgets the start of the range")
    func clear() {
        var selection = Selection()
        #expect(selection.clear() == false)
        selection.select("b")
        #expect(selection.clear() == true)
        #expect(selection.selectedIdentifiers(in: page) == [])
        selection.extend(to: "d", in: page)
        #expect(selection.selectedIdentifiers(in: page) == ["d"])
    }

    // MARK: Arrow keys

    @Test(
        "With nothing selected, a key selects the card at the end it comes from",
        arguments: [(.next, "a"), (.previous, "e"), (.first, "a"), (.last, "e")]
            as [(ExhibitGallerySelection<String>.Movement, String)],
        [false, true]
    )
    func moveWithoutSelection(
        movementAndTarget: (movement: ExhibitGallerySelection<String>.Movement, target: String),
        isExtending: Bool
    ) {
        var selection = Selection()
        #expect(selection.move(movementAndTarget.movement, isExtending: isExtending, in: page) == true)
        #expect(selection.selectedIdentifiers(in: page) == [movementAndTarget.target])
    }

    @Test("The arrow keys select the adjacent card and stop at the ends")
    func moveToAdjacentCard() {
        var selection = Selection()
        selection.select("d")
        #expect(selection.move(.next, in: page) == true)
        #expect(selection.selectedIdentifiers(in: page) == ["e"])
        #expect(selection.move(.next, in: page) == false)
        #expect(selection.selectedIdentifiers(in: page) == ["e"])

        selection.select("b")
        #expect(selection.move(.previous, in: page) == true)
        #expect(selection.selectedIdentifiers(in: page) == ["a"])
        #expect(selection.move(.previous, in: page) == false)
        #expect(selection.selectedIdentifiers(in: page) == ["a"])
    }

    @Test("With several cards selected, down goes on from the last and up from the first")
    func moveFromSeveralCards() {
        var selection = Selection()
        selection.set(["b", "d"], in: page)
        var selectionMovedUp = selection
        selection.move(.next, in: page)
        #expect(selection.selectedIdentifiers(in: page) == ["e"])
        selectionMovedUp.move(.previous, in: page)
        #expect(selectionMovedUp.selectedIdentifiers(in: page) == ["a"])
    }

    @Test("With everything selected, an arrow key leaves the card at the end it goes to")
    func moveFromAllCards() {
        var selection = Selection()
        selection.selectAll(in: page)
        #expect(selection.move(.next, in: page) == true)
        #expect(selection.selectedIdentifiers(in: page) == ["e"])
    }

    @Test("The first and last cards are one key away")
    func moveToEnds() {
        var selection = Selection()
        selection.select("c")
        #expect(selection.move(.last, in: page) == true)
        #expect(selection.selectedIdentifiers(in: page) == ["e"])
        #expect(selection.move(.first, in: page) == true)
        #expect(selection.selectedIdentifiers(in: page) == ["a"])
    }

    @Test("With shift, the arrow keys move the end of the range: away from its start, back, and past it")
    func extendWithArrowKeys() {
        var selection = Selection()
        selection.select("c")
        #expect(selection.move(.next, isExtending: true, in: page) == true)
        #expect(selection.move(.next, isExtending: true, in: page) == true)
        #expect(selection.selectedIdentifiers(in: page) == ["c", "d", "e"])
        #expect(selection.rangeEnd == "e")
        #expect(selection.move(.next, isExtending: true, in: page) == false)

        #expect(selection.move(.previous, isExtending: true, in: page) == true)
        #expect(selection.selectedIdentifiers(in: page) == ["c", "d"])
        selection.move(.previous, isExtending: true, in: page)
        selection.move(.previous, isExtending: true, in: page)
        #expect(selection.selectedIdentifiers(in: page) == ["b", "c"])

        #expect(selection.move(.last, isExtending: true, in: page) == true)
        #expect(selection.selectedIdentifiers(in: page) == ["c", "d", "e"])
        #expect(selection.move(.first, isExtending: true, in: page) == true)
        #expect(selection.selectedIdentifiers(in: page) == ["a", "b", "c"])
    }

    @Test("With shift, a key that cannot move the end of the range keeps cards picked elsewhere")
    func extendAtTheEndAfterCommandClick() {
        var selection = Selection()
        selection.select("a")
        selection.toggle("e")
        #expect(selection.move(.next, isExtending: true, in: page) == false)
        #expect(selection.selectedIdentifiers(in: page) == ["a", "e"])
    }

    @Test("On an empty page no key does anything")
    func moveOnEmptyPage() {
        var selection = Selection()
        #expect(selection.move(.next, in: []) == false)
        #expect(selection.move(.last, isExtending: true, in: []) == false)
        #expect(selection.selectAll(in: []) == false)
    }

    // MARK: Setting the selection

    @Test("Selecting all selects every card, and a range then starts at the first")
    func selectAll() {
        var selection = Selection()
        selection.select("c")
        #expect(selection.selectAll(in: page) == true)
        #expect(selection.selectedIdentifiers(in: page) == page)
        #expect(selection.selectAll(in: page) == false)
        selection.move(.previous, isExtending: true, in: page)
        #expect(selection.selectedIdentifiers(in: page) == ["a", "b", "c", "d"])
    }

    @Test("Setting the selection ignores unknown cards and reads back in page order")
    func setSelection() {
        var selection = Selection()
        #expect(selection.set(["d", "unknown", "b"], in: page) == true)
        #expect(selection.selectedIdentifiers(in: page) == ["b", "d"])
        #expect(selection.set(["b", "d"], in: page) == false)
        #expect(selection.set(["unknown"], in: page) == true)
        #expect(selection.selectedIdentifiers(in: page) == [])
    }

    @Test("A range goes on from a card selected from outside")
    func extendAfterSettingSelection() {
        var selection = Selection()
        selection.set(["b"], in: page)
        selection.extend(to: "d", in: page)
        #expect(selection.selectedIdentifiers(in: page) == ["b", "c", "d"])
    }

    @Test("Setting the selection to what it is keeps the range")
    func settingSameSelectionKeepsRange() {
        var selection = Selection()
        selection.select("d")
        selection.extend(to: "b", in: page)
        selection.set(["b", "c", "d"], in: page)
        selection.move(.previous, isExtending: true, in: page)
        #expect(selection.selectedIdentifiers(in: page) == ["a", "b", "c", "d"])
    }

    // MARK: Cards that change

    @Test("Cards that go away leave the selection; moved and added ones do not change it")
    func cardsGoingAway() {
        var selection = Selection()
        selection.set(["b", "d"], in: page)
        #expect(selection.keepOnly(["d", "c", "b", "f"]) == false)
        #expect(selection.selectedIdentifiers(in: ["d", "c", "b", "f"]) == ["d", "b"])
        #expect(selection.keepOnly(["c", "d"]) == true)
        #expect(selection.selectedIdentifiers(in: page) == ["d"])
    }

    @Test("When the start of the range goes away, the next shift-click is a click")
    func rangeStartGoingAway() {
        var selection = Selection()
        selection.select("b")
        selection.extend(to: "d", in: page)
        #expect(selection.keepOnly(["a", "c", "d", "e"]) == true)
        #expect(selection.selectedIdentifiers(in: page) == ["c", "d"])

        var selectionExtendedWithKey = selection
        selection.extend(to: "e", in: ["a", "c", "d", "e"])
        #expect(selection.selectedIdentifiers(in: page) == ["e"])

        // A key has no card of its own to start from, so it extends what is still selected.
        selectionExtendedWithKey.move(.next, isExtending: true, in: ["a", "c", "d", "e"])
        #expect(selectionExtendedWithKey.selectedIdentifiers(in: page) == ["c", "d", "e"])
    }

    @Test(
        "When the end of the range goes away, the keys go on from what is left of it",
        arguments: [
            ("a", "c", .next, ["a", "b", "d"]),
            ("e", "c", .previous, ["b", "d", "e"]),
        ] as [(String, String, ExhibitGallerySelection<String>.Movement, [String])]
    )
    func rangeEndGoingAway(
        rangeStart: String,
        rangeEnd: String,
        movement: ExhibitGallerySelection<String>.Movement,
        expectedIdentifiers: [String]
    ) {
        var selection = Selection()
        selection.select(rangeStart)
        selection.extend(to: rangeEnd, in: page)
        let remainingPage = ["a", "b", "d", "e"]
        selection.keepOnly(remainingPage)
        selection.move(movement, isExtending: true, in: remainingPage)
        #expect(selection.selectedIdentifiers(in: remainingPage) == expectedIdentifiers)
    }
}
