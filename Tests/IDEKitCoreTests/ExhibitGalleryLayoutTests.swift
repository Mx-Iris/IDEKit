import Foundation
import IDEKitCore
import Testing

@Suite("Exhibit gallery layout")
struct ExhibitGalleryLayoutTests {
    /// Three cards on a 600-point page, at 10–155, 169–205 (collapsed) and 219–664.
    private let layout = ExhibitGalleryLayout(
        items: [
            .init(isExpanded: true, contentHeight: 100),
            .init(isExpanded: false, contentHeight: 250),
            .init(isExpanded: true, contentHeight: 400),
        ],
        pageWidth: 600
    )

    // MARK: Card frames

    @Test("Cards stack from the top inset, collapsed ones as high as their header")
    func cardFrames() {
        #expect(layout.cardFrames == [
            CGRect(x: 10, y: 10, width: 580, height: 145),
            CGRect(x: 10, y: 169, width: 580, height: 36),
            CGRect(x: 10, y: 219, width: 580, height: 445),
        ])
        #expect(layout.documentHeight == 678)
    }

    @Test("A page without cards is as high as its insets")
    func emptyPage() {
        let emptyLayout = ExhibitGalleryLayout(items: [], pageWidth: 600)
        #expect(emptyLayout.cardFrames.isEmpty)
        #expect(emptyLayout.documentHeight == 24)
        #expect(emptyLayout.indices(intersecting: 0 ..< 500) == 0 ..< 0)
        #expect(emptyLayout.floatingHeader(viewportTop: 5) == nil)
    }

    @Test(
        "Cards follow the page's width down to a page of 60 points",
        arguments: [(600, 580), (60, 40), (30, 40), (0, 40)] as [(CGFloat, CGFloat)]
    )
    func cardWidth(pageWidth: CGFloat, expectedCardWidth: CGFloat) {
        let layout = ExhibitGalleryLayout(items: [.init(isExpanded: false, contentHeight: 0)], pageWidth: pageWidth)
        #expect(layout.cardFrames.map(\.width) == [expectedCardWidth])
    }

    @Test("Cards never become narrower than the minimum, however wide the insets")
    func minimumCardWidth() {
        var metrics = ExhibitGalleryMetrics()
        metrics.pageInsets.leading = 50
        let layout = ExhibitGalleryLayout(
            items: [.init(isExpanded: false, contentHeight: 0)],
            pageWidth: 60,
            metrics: metrics
        )
        #expect(layout.cardFrames == [CGRect(x: 50, y: 10, width: 20, height: 36)])
    }

    @Test(
        "A content height that is negative or not finite counts as none",
        arguments: [-20, .nan, .infinity, -.infinity] as [CGFloat]
    )
    func unusableContentHeight(contentHeight: CGFloat) {
        let layout = ExhibitGalleryLayout(
            items: [.init(isExpanded: true, contentHeight: contentHeight)],
            pageWidth: 600
        )
        #expect(layout.cardFrames.map(\.height) == [45])
        #expect(layout.documentHeight == 69)
    }

    // MARK: Visible range

    @Test(
        "The visible range holds the cards that show, and only those",
        arguments: [
            // The whole page, and beyond both ends.
            (0 ..< 678, 0 ..< 3),
            (-500 ..< 2000, 0 ..< 3),
            // Parts of cards.
            (100 ..< 180, 0 ..< 2),
            (170 ..< 200, 1 ..< 2),
            (300 ..< 400, 2 ..< 3),
            // Touching an edge shows nothing of a card.
            (155 ..< 169, 1 ..< 1),
            (155 ..< 170, 1 ..< 2),
            (154 ..< 169, 0 ..< 1),
            // Above the first card, in a gap, below the last card.
            (0 ..< 10, 0 ..< 0),
            (158 ..< 160, 1 ..< 1),
            (207 ..< 215, 2 ..< 2),
            (664 ..< 678, 3 ..< 3),
            // Nothing is visible through an empty viewport.
            (50 ..< 50, 0 ..< 0),
        ] as [(Range<CGFloat>, Range<Int>)]
    )
    func visibleRange(visibleRange: Range<CGFloat>, expectedIndices: Range<Int>) {
        #expect(layout.indices(intersecting: visibleRange) == expectedIndices)
    }

    @Test("Among thousands of cards the visible range is the same as looking at each of them")
    func visibleRangeAmongThousandsOfCards() {
        let layout = ExhibitGalleryLayout(
            items: (0 ..< 5000).map { index in
                .init(isExpanded: index % 3 != 0, contentHeight: CGFloat(index % 7) * 40)
            },
            pageWidth: 600
        )
        for viewportTop in stride(from: 0, to: layout.documentHeight, by: 7919) {
            let viewport = viewportTop ..< viewportTop + 800
            let visibleIndices = layout.cardFrames.indices.filter { index in
                layout.cardFrames[index].maxY > viewport.lowerBound && layout.cardFrames[index].minY < viewport.upperBound
            }
            #expect(Array(layout.indices(intersecting: viewport)) == visibleIndices)
        }
    }

    // MARK: Floating header

    @Test(
        "The header of the card under the viewport's top floats, and leaves with the card's bottom edge",
        arguments: [
            // Pinned until the card's bottom edge is 56 points away.
            (11, 0, 0),
            (99, 0, 0),
            // Then it follows that edge.
            (100, 0, -1),
            (154, 0, -55),
            // The last card.
            (220, 2, 0),
            (608, 2, 0),
            (638, 2, -30),
        ] as [(CGFloat, Int, CGFloat)]
    )
    func floatingHeader(viewportTop: CGFloat, expectedIndex: Int, expectedOffset: CGFloat) throws {
        let floatingHeader = try #require(layout.floatingHeader(viewportTop: viewportTop))
        #expect(floatingHeader.index == expectedIndex)
        #expect(floatingHeader.offset == expectedOffset)
    }

    @Test(
        "No header floats while the card's own is in place, in a gap, or over a collapsed card",
        arguments: [
            -40, 0, 10, // above the first card, and exactly at its top
            155, 160, 169, // the first card's bottom edge, the gap, the second card's top
            180, // inside the collapsed card
            219, // the third card's top
            664, 670, 900, // below the last card
        ] as [CGFloat]
    )
    func noFloatingHeader(viewportTop: CGFloat) {
        #expect(layout.floatingHeader(viewportTop: viewportTop) == nil)
    }

    @Test("The header of a card too low to pin it scrolls away with the card")
    func floatingHeaderOfLowCard() throws {
        let layout = ExhibitGalleryLayout(items: [.init(isExpanded: true, contentHeight: 0)], pageWidth: 600)
        let floatingHeader = try #require(layout.floatingHeader(viewportTop: 22))
        #expect(floatingHeader.offset == -12)
    }

    // MARK: Keeping a card in place

    @Test(
        "A card that changes stays where its top is, or its header where the card has become too low",
        arguments: [
            // The card below the viewport's top, and the top inside it: its own top stays.
            (.init(isExpanded: true, contentHeight: 900), 100, -119, -119),
            (.init(isExpanded: true, contentHeight: 900), 500, 281, 281),
            (.init(isExpanded: true, contentHeight: 300), 300, 81, 81),
            // Collapsed: its header stays where it was, below the top, floating at it or half gone.
            (.init(isExpanded: false, contentHeight: 300), 150, -69, -69),
            (.init(isExpanded: false, contentHeight: 300), 400, 181, 0),
            (.init(isExpanded: false, contentHeight: 300), 618, 399, 10),
            // Too low for the top to be inside it: the header floats at the last place it can.
            (.init(isExpanded: true, contentHeight: 20), 400, 181, 9),
        ] as [(ExhibitGalleryLayout.Item, CGFloat, CGFloat, CGFloat)]
    )
    func anchor(
        changedItem: ExhibitGalleryLayout.Item,
        viewportTop: CGFloat,
        offsetBefore: CGFloat,
        expectedOffset: CGFloat
    ) {
        #expect(viewportTop - layout.cardFrames[2].minY == offsetBefore)
        // The first card is lower than before, which moves the third one.
        let changedLayout = ExhibitGalleryLayout(
            items: [.init(isExpanded: true, contentHeight: 60), .init(isExpanded: false, contentHeight: 0), changedItem],
            pageWidth: 500
        )
        let anchor = layout.anchor(toCardAt: 2, viewportTop: viewportTop)
        let changedViewportTop = changedLayout.viewportTop(keeping: anchor, ofCardAt: 2)
        #expect(changedViewportTop - changedLayout.cardFrames[2].minY == expectedOffset)
    }

    @Test("A card that does not change stays where it is, wherever that is")
    func anchorToUnchangedCard() {
        for index in layout.cardFrames.indices {
            for viewportTop in stride(from: -50, through: 750, by: 3) as StrideThrough<CGFloat> {
                let anchor = layout.anchor(toCardAt: index, viewportTop: viewportTop)
                #expect(layout.viewportTop(keeping: anchor, ofCardAt: index) == viewportTop)
            }
        }
    }

    // MARK: Scrolling

    struct ScrollCase: Sendable, CustomTestStringConvertible {
        var testDescription: String
        var target: Range<CGFloat>
        var minimal: CGFloat
        var centeredIfNeeded: CGFloat
        var centered: CGFloat
    }

    @Test(
        "Each placement moves a viewport at 100–300 as far as it has to",
        arguments: [
            ScrollCase(testDescription: "visible", target: 110 ..< 160, minimal: 0, centeredIfNeeded: 0, centered: -65),
            ScrollCase(testDescription: "fills it exactly", target: 100 ..< 300, minimal: 0, centeredIfNeeded: 0, centered: 0),
            ScrollCase(testDescription: "below", target: 350 ..< 400, minimal: 100, centeredIfNeeded: 175, centered: 175),
            ScrollCase(testDescription: "partly below", target: 280 ..< 320, minimal: 20, centeredIfNeeded: 100, centered: 100),
            ScrollCase(testDescription: "above", target: 20 ..< 60, minimal: -80, centeredIfNeeded: -160, centered: -160),
            ScrollCase(testDescription: "partly above", target: 90 ..< 130, minimal: -10, centeredIfNeeded: -90, centered: -90),
            // Higher than the viewport: `minimal` stops at the end it reaches first, the others show the top.
            ScrollCase(testDescription: "higher, below", target: 350 ..< 650, minimal: 250, centeredIfNeeded: 250, centered: 250),
            ScrollCase(testDescription: "higher, partly below", target: 200 ..< 500, minimal: 100, centeredIfNeeded: 100, centered: 100),
            ScrollCase(testDescription: "higher, above", target: -250 ..< 50, minimal: -250, centeredIfNeeded: -350, centered: -350),
            ScrollCase(testDescription: "covers the viewport", target: 50 ..< 400, minimal: 0, centeredIfNeeded: 0, centered: -50),
        ]
    )
    func scrollDistance(scrollCase: ScrollCase) {
        func distance(_ placement: ExhibitScrollPlacement) -> CGFloat {
            ExhibitGalleryLayout.scrollDistance(toShow: scrollCase.target, in: 100 ..< 300, placement: placement)
        }
        #expect(distance(.minimal) == scrollCase.minimal)
        #expect(distance(.centeredIfNeeded) == scrollCase.centeredIfNeeded)
        #expect(distance(.centered) == scrollCase.centered)
    }

    @Test(
        "The page scrolls until its bottom edge meets the viewport's, and not at all when it fits",
        arguments: [(500, 178), (678, 0), (800, 0)] as [(CGFloat, CGFloat)]
    )
    func scrollableRange(viewportHeight: CGFloat, expectedMaximum: CGFloat) {
        #expect(layout.scrollableRange(viewportHeight: viewportHeight) == 0 ... expectedMaximum)
    }
}
