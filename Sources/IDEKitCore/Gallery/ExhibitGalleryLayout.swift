import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// The measurements of an exhibit gallery's page, matching Xcode 27.2's.
package struct ExhibitGalleryMetrics: Hashable, Sendable {
    package struct PageInsets: Hashable, Sendable {
        package var top: CGFloat
        package var leading: CGFloat
        package var bottom: CGFloat
        package var trailing: CGFloat

        package init(top: CGFloat, leading: CGFloat, bottom: CGFloat, trailing: CGFloat) {
            self.top = top
            self.leading = leading
            self.bottom = bottom
            self.trailing = trailing
        }
    }

    /// The room between the page's edges and its cards.
    package var pageInsets = PageInsets(top: 10, leading: 10, bottom: 14, trailing: 10)

    /// The gap between two cards.
    package var cardSpacing: CGFloat = 14

    /// The height of a card's header, which is all there is of a collapsed card.
    package var headerHeight: CGFloat = 36

    /// The room around a card's content, except above it, where it meets the header.
    package var contentInset: CGFloat = 9

    /// How much of a card still shows under its floating header when the header starts to leave.
    package var floatingHeaderTail: CGFloat = 20

    /// A narrower page is laid out as if it were this wide, and cut off on the right.
    package var minimumPageWidth: CGFloat = 60

    package var minimumCardWidth: CGFloat = 20

    package init() {}
}

/// Where the cards of an exhibit gallery are, in the coordinates of its document: the origin at the
/// top left, y growing downwards.
///
/// The viewport is the part of the document on screen that nothing covers: its top is the clip
/// view's top plus the scroll view's top content inset.
package struct ExhibitGalleryLayout: Sendable {
    package struct Item: Hashable, Sendable {
        package var isExpanded: Bool

        /// Negative values and values that are not finite count as 0.
        package var contentHeight: CGFloat

        package init(isExpanded: Bool, contentHeight: CGFloat) {
            self.isExpanded = isExpanded
            self.contentHeight = contentHeight
        }
    }

    /// One frame per item, from top to bottom.
    package let cardFrames: [CGRect]

    package let documentHeight: CGFloat

    private let items: [Item]
    private let metrics: ExhibitGalleryMetrics

    package init(items: [Item], pageWidth: CGFloat, metrics: ExhibitGalleryMetrics = .init()) {
        let cardWidth = max(
            max(pageWidth, metrics.minimumPageWidth) - metrics.pageInsets.leading - metrics.pageInsets.trailing,
            metrics.minimumCardWidth
        )
        var cardFrames: [CGRect] = []
        cardFrames.reserveCapacity(items.count)
        var nextCardTop = metrics.pageInsets.top
        for item in items {
            var cardHeight = metrics.headerHeight
            if item.isExpanded {
                let contentHeight = item.contentHeight.isFinite ? max(item.contentHeight, 0) : 0
                cardHeight += contentHeight + metrics.contentInset
            }
            cardFrames.append(
                CGRect(x: metrics.pageInsets.leading, y: nextCardTop, width: cardWidth, height: cardHeight)
            )
            nextCardTop += cardHeight + metrics.cardSpacing
        }

        self.items = items
        self.metrics = metrics
        self.cardFrames = cardFrames
        self.documentHeight = (cardFrames.last?.maxY ?? metrics.pageInsets.top) + metrics.pageInsets.bottom
    }

    /// The cards that show in `visibleRange`; one that only touches its edge does not.
    ///
    /// When none shows, the empty range is at the first card below the top of `visibleRange`.
    /// Takes two binary searches, so it can run on every scroll of a page of thousands of cards.
    package func indices(intersecting visibleRange: Range<CGFloat>) -> Range<Int> {
        let firstIndex = firstCardIndex { $0.maxY > visibleRange.lowerBound }
        guard !visibleRange.isEmpty else { return firstIndex ..< firstIndex }
        let endIndex = firstCardIndex { $0.minY >= visibleRange.upperBound }
        return firstIndex ..< max(firstIndex, endIndex)
    }

    /// The expanded card whose own header has begun to scroll out at the top of the viewport, and
    /// where its floating header goes, relative to that top: 0 while it is pinned there, negative
    /// once it follows the card's bottom edge out.
    package func floatingHeader(viewportTop: CGFloat) -> (index: Int, offset: CGFloat)? {
        let index = firstCardIndex { $0.maxY > viewportTop }
        guard index < cardFrames.endIndex, items[index].isExpanded, cardFrames[index].minY < viewportTop else {
            return nil
        }
        let lowestHeaderTop = cardFrames[index].minY + headerTravel(ofCardAt: index)
        return (index, min(lowestHeaderTop - viewportTop, 0))
    }

    /// How far a card can scroll out before its header, which floats from then on, begins to leave.
    private func headerTravel(ofCardAt index: Int) -> CGFloat {
        guard items[index].isExpanded else { return 0 }
        return max(cardFrames[index].height - metrics.headerHeight - metrics.floatingHeaderTail, 0)
    }

    // MARK: - Keeping a card in place

    /// Where the top of the viewport is on a card, in a form that outlasts a change of the card's height.
    package struct CardAnchor: Hashable, Sendable {
        /// How far the card's top is above the viewport's; negative when it is below.
        fileprivate var cardOffset: CGFloat

        /// How much of the card's header has scrolled out, whether it is the card's own or a floating one.
        fileprivate var hiddenHeaderHeight: CGFloat
    }

    package func anchor(toCardAt index: Int, viewportTop: CGFloat) -> CardAnchor {
        let cardOffset = viewportTop - cardFrames[index].minY
        return CardAnchor(
            cardOffset: cardOffset,
            hiddenHeaderHeight: max(cardOffset - headerTravel(ofCardAt: index), 0)
        )
    }

    /// The top of the viewport that leaves the card where `anchor`, taken from another layout, had it: its
    /// top or, in a card that has become too low for that, its header. So a card collapsed while its
    /// header floats ends up with its top where that header was.
    package func viewportTop(keeping anchor: CardAnchor, ofCardAt index: Int) -> CGFloat {
        let headerTravel = headerTravel(ofCardAt: index)
        let cardOffset = anchor.cardOffset > headerTravel
            ? headerTravel + anchor.hiddenHeaderHeight
            : anchor.cardOffset
        return cardFrames[index].minY + cardOffset
    }

    /// The positions the top of a viewport of this height can scroll to.
    package func scrollableRange(viewportHeight: CGFloat) -> ClosedRange<CGFloat> {
        0 ... max(documentHeight - viewportHeight, 0)
    }

    /// How far the viewport moves to show `target`, downwards when positive; 0 when `placement` asks
    /// for nothing. The result may lead out of `scrollableRange(viewportHeight:)`.
    package static func scrollDistance(
        toShow target: Range<CGFloat>,
        in viewport: Range<CGFloat>,
        placement: ExhibitScrollPlacement
    ) -> CGFloat {
        let distanceToTop = target.lowerBound - viewport.lowerBound
        let distanceToBottom = target.upperBound - viewport.upperBound
        let isVisible = distanceToTop >= 0 && distanceToBottom <= 0
        let coversViewport = distanceToTop <= 0 && distanceToBottom >= 0
        if placement != .centered, isVisible || coversViewport {
            return 0
        }

        switch placement {
        case .minimal:
            // The nearer end of a target higher than the viewport is the one that comes to show.
            return distanceToBottom > 0 ? min(distanceToTop, distanceToBottom) : max(distanceToTop, distanceToBottom)
        case .centeredIfNeeded, .centered:
            // The middle of a target higher than the viewport would hide where it starts.
            let isHigherThanViewport = distanceToBottom > distanceToTop
            return isHigherThanViewport ? distanceToTop : (distanceToTop + distanceToBottom) / 2
        }
    }

    /// The first card for which `predicate` holds, or the end. It must hold for every card after one
    /// it holds for.
    private func firstCardIndex(where predicate: (CGRect) -> Bool) -> Int {
        var lowerIndex = cardFrames.startIndex
        var upperIndex = cardFrames.endIndex
        while lowerIndex < upperIndex {
            let middleIndex = lowerIndex + (upperIndex - lowerIndex) / 2
            if predicate(cardFrames[middleIndex]) {
                upperIndex = middleIndex
            } else {
                lowerIndex = middleIndex + 1
            }
        }
        return lowerIndex
    }
}
