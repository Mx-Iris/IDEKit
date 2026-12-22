import AppKit
import AppKitPlus
import IDEKitCore
import UIFoundation

/// A scrolling page of collapsible cards.
///
/// Set `exhibits`; the gallery makes a card's content when the card comes on screen and keeps the
/// content of a few cards nearby. A content controller becomes a child of the gallery and tells its
/// height through `preferredContentSize`.
@MainActor
public final class ExhibitGalleryViewController<ExhibitIdentifier: Hashable>: NSLayerBackedViewController {
    /// A card that has a view.
    @MainActor
    private final class Card {
        let identifier: ExhibitIdentifier
        let view = ExhibitCardView()
        let headerControls: [NSView]
        var content: Content?

        init(identifier: ExhibitIdentifier, headerControls: [NSView]) {
            self.identifier = identifier
            self.headerControls = headerControls
        }
    }

    @MainActor
    private final class Content {
        let viewController: NSViewController

        /// The height it last reported, whether or not the card took it.
        var reportedHeight: CGFloat = 0

        /// The heights the card took since something other than the page's own layout last changed.
        var heightsTaken: Set<CGFloat> = []

        /// What it was last told is on screen; `nil` before it was told anything.
        var visibleRect: NSRect?

        init(viewController: NSViewController) {
            self.viewController = viewController
        }
    }

    // MARK: - Exhibits

    /// The cards from top to bottom, with unique identifiers. Cards whose identifier stays keep
    /// their content and expansion; their headers follow the new values.
    ///
    /// Unless the page is at its very top, what is on screen stays where it is.
    public var exhibits: [Exhibit<ExhibitIdentifier>] = [] {
        didSet {
            let uniqueExhibits = Self.removingDuplicates(from: exhibits)
            if uniqueExhibits.count != exhibits.count {
                assertionFailure("The exhibits of a gallery need unique identifiers.")
                exhibits = uniqueExhibits
            }
            indexByIdentifier = Dictionary(
                uniqueKeysWithValues: exhibits.enumerated().map { ($0.element.id, $0.offset) }
            )
            for card in cardByIdentifier.values where indexByIdentifier[card.identifier] == nil {
                removeCard(card)
            }
            if let floatingHeaderIdentifier, indexByIdentifier[floatingHeaderIdentifier] == nil {
                removeFloatingHeader()
            }
            if let scrollTarget, indexByIdentifier[scrollTarget.identifier] == nil {
                removeScrollTarget()
            }
            updateCards()
            invalidatePageLayout()
        }
    }

    private var indexByIdentifier: [ExhibitIdentifier: Int] = [:]

    /// The cards on screen, a few near them and the one with the keyboard focus.
    private var cardByIdentifier: [ExhibitIdentifier: Card] = [:]

    static func removingDuplicates(from exhibits: [Exhibit<ExhibitIdentifier>]) -> [Exhibit<ExhibitIdentifier>] {
        var identifiers: Set<ExhibitIdentifier> = []
        return exhibits.filter { identifiers.insert($0.id).inserted }
    }

    private func exhibit(for identifier: ExhibitIdentifier) -> Exhibit<ExhibitIdentifier>? {
        indexByIdentifier[identifier].map { exhibits[$0] }
    }

    // MARK: - Content

    /// Drops the content of these cards and makes it again when it is next shown.
    public func reloadContent(of identifiers: [ExhibitIdentifier]) {
        for identifier in identifiers {
            guard let card = cardByIdentifier[identifier] else { continue }
            removeContent(of: card)
        }
        documentView.setNeedsPageLayout()
    }

    /// The content of this card, or `nil` while it has none: when it is collapsed, was not on screen
    /// yet, or was dropped after it scrolled out.
    public func contentViewController(for identifier: ExhibitIdentifier) -> NSViewController? {
        cardByIdentifier[identifier]?.content?.viewController
    }

    // MARK: - Expansion

    /// Called after the user expanded or collapsed cards, not for changes made by code.
    public var onExpansionChange: ((_ identifiers: [ExhibitIdentifier], _ isExpanded: Bool) -> Void)?

    private var expansion = ExhibitGalleryExpansion<ExhibitIdentifier>()

    private var expansionItems: [ExhibitGalleryExpansion<ExhibitIdentifier>.Item] {
        exhibits.map(expansionItem(for:))
    }

    private func expansionItem(
        for exhibit: Exhibit<ExhibitIdentifier>
    ) -> ExhibitGalleryExpansion<ExhibitIdentifier>.Item {
        .init(identifier: exhibit.id, isInitiallyExpanded: exhibit.isInitiallyExpanded)
    }

    /// Whether the card is expanded; `false` when there is none with this identifier.
    public func isExpanded(_ identifier: ExhibitIdentifier) -> Bool {
        guard let exhibit = exhibit(for: identifier) else { return false }
        return expansion.isExpanded(expansionItem(for: exhibit))
    }

    public func setExpanded(_ isExpanded: Bool, for identifier: ExhibitIdentifier) {
        expansion.setExpanded(isExpanded, for: [identifier], in: expansionItems)
        updateCards()
        invalidatePageLayout()
    }

    /// Applies to every card, those added later included, until one is changed on its own.
    public func setAllExpanded(_ isExpanded: Bool) {
        expansion.setAllExpanded(isExpanded, in: expansionItems)
        updateCards()
        invalidatePageLayout()
    }

    private func disclosureButtonWasClicked(for identifier: ExhibitIdentifier) {
        // From here on it is the header under the pointer that has to stay in place.
        removeScrollTarget()
        clickedIdentifier = identifier
        let isExpanded = !isExpanded(identifier)
        setExpanded(isExpanded, for: identifier)
        onExpansionChange?([identifier], isExpanded)
    }

    // MARK: - Appearance

    /// The color behind the cards.
    public var backgroundColor: NSColor = .textBackgroundColor {
        didSet {
            scrollView.backgroundColor = backgroundColor
            updateFloatingBackground()
        }
    }

    /// The color of the cards, on top of the background; it may be translucent.
    public var cardBackgroundColor: NSColor = .quaternarySystemFill {
        didSet {
            for card in cardByIdentifier.values {
                card.view.platterView.backgroundColor = cardBackgroundColor
            }
            updateFloatingBackground()
        }
    }

    // MARK: - View

    let scrollView = NSScrollView()
    let documentView = ExhibitGalleryDocumentView()

    public init() {
        super.init(nibName: nil, bundle: nil)

        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = backgroundColor
        scrollView.documentView = documentView
        documentView.layoutHandler = { [weak self] in
            self?.layoutPage()
        }
        documentView.clipViewChangeHandler = { [weak self] in
            self?.clipViewDidChange()
        }
        documentView.frameHandler = { [weak self] time in
            self?.advanceScrollAnimation(to: time)
        }

        scrollView.addFloatingSubview(floatingHeaderView, for: .vertical)
        floatingHeaderView.isHidden = true
        // It lies beside the page, not in it. Clicks on its title are for the page, as those on a card are.
        floatingHeaderView.nextResponder = documentView
        floatingHeaderView.onDisclosureClick = { [weak self] _ in
            guard let self, let floatingHeaderIdentifier else { return }
            disclosureButtonWasClicked(for: floatingHeaderIdentifier)
        }
        updateFloatingBackground()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        scrollView.frame = view.bounds
        scrollView.autoresizingMask = [.width, .height]
        view.addSubview(scrollView)
    }

    public override func viewDidDisappear() {
        super.viewDidDisappear()
        finishScrollAnimation()
    }

    // MARK: - Cards

    private func makeCard(for exhibit: Exhibit<ExhibitIdentifier>) -> Card {
        let identifier = exhibit.id
        let card = Card(identifier: identifier, headerControls: exhibit.makeHeaderControls())
        card.view.platterView.backgroundColor = cardBackgroundColor
        card.view.headerView.onDisclosureClick = { [weak self] _ in
            self?.disclosureButtonWasClicked(for: identifier)
        }
        updateCard(card, with: exhibit)
        return card
    }

    private func updateCards() {
        for card in cardByIdentifier.values {
            guard let exhibit = exhibit(for: card.identifier) else { continue }
            updateCard(card, with: exhibit)
        }
    }

    /// Brings the header in line with the exhibit, and lets go of the content of a collapsed card.
    private func updateCard(_ card: Card, with exhibit: Exhibit<ExhibitIdentifier>) {
        let isExpanded = expansion.isExpanded(expansionItem(for: exhibit))
        if !isExpanded {
            removeContent(of: card)
        }
        card.view.update(headerConfiguration(for: exhibit, controls: card.headerControls))
    }

    private func headerConfiguration(
        for exhibit: Exhibit<ExhibitIdentifier>,
        controls: [NSView]
    ) -> ExhibitHeaderView.Configuration {
        .init(
            title: exhibit.title,
            subtitle: exhibit.subtitle,
            icon: exhibit.icon,
            toolTip: exhibit.toolTip,
            isExpanded: expansion.isExpanded(expansionItem(for: exhibit)),
            controls: controls
        )
    }

    private func removeCard(_ card: Card) {
        removeContent(of: card)
        card.view.removeFromSuperview()
        cardByIdentifier[card.identifier] = nil
    }

    private func addContent(to card: Card, from exhibit: Exhibit<ExhibitIdentifier>) {
        let viewController = exhibit.makeContentViewController()
        // The host may have changed the gallery while it made the content.
        guard card.content == nil, cardByIdentifier[card.identifier] === card, isExpanded(card.identifier) else {
            return
        }
        let content = Content(viewController: viewController)
        card.content = content
        addChild(viewController)
        let contentView = viewController.view
        // So may the content, while it loaded its view.
        guard card.content === content else { return }
        card.view.contentView = contentView
    }

    private func removeContent(of card: Card) {
        guard let content = card.content else { return }
        card.content = nil
        card.view.contentView = nil
        content.viewController.removeFromParent()
    }

    // MARK: - Heights

    /// How many heights of one card a layout and those that follow from it take. Content that asks
    /// for more than it got every time would go on forever.
    private static var maximumHeightsTakenCount: Int { 8 }

    /// The last height of every content there was. It outlasts the content, and the exhibit as well:
    /// a list is often refreshed by emptying it and filling it again.
    private var contentHeightByIdentifier: [ExhibitIdentifier: CGFloat] = [:]

    private func contentHeight(of exhibit: Exhibit<ExhibitIdentifier>) -> CGFloat {
        contentHeightByIdentifier[exhibit.id] ?? exhibit.estimatedContentHeight
    }

    /// AppKit calls this in the next turn of the run loop, and for the children's children as well.
    /// What content reported during a layout has been taken care of by then.
    public override func preferredContentSizeDidChange(for viewController: NSViewController) {
        super.preferredContentSizeDidChange(for: viewController)
        guard let card = cardByIdentifier.values.first(where: { $0.content?.viewController === viewController }),
              let content = card.content,
              viewController.preferredContentSize.height != content.reportedHeight
        else { return }
        content.heightsTaken = []
        takeReportedHeight(of: card)
    }

    /// Takes over the height the content reports, if that is a new one.
    ///
    /// Content may answer every size it gets with another height, going back and forth. A height it
    /// already had since the last change from outside is therefore ignored, and the card stays at the
    /// one before.
    private func takeReportedHeight(of card: Card) {
        guard let content = card.content, let exhibit = exhibit(for: card.identifier) else { return }
        let height = content.viewController.preferredContentSize.height
        guard height != content.reportedHeight else { return }
        content.reportedHeight = height
        guard height > 0, height.isFinite,
              content.heightsTaken.count < Self.maximumHeightsTakenCount,
              content.heightsTaken.insert(height).inserted
        else { return }

        let previousHeight = contentHeight(of: exhibit)
        // Whole points keep the cards below on whole pixels.
        contentHeightByIdentifier[card.identifier] = height.rounded(.up)
        if contentHeight(of: exhibit) != previousHeight {
            invalidatePageLayout()
        }
    }

    // MARK: - Layout

    /// Where the cards are. `nil` after a change of the exhibits, their expansion or a height;
    /// scrolling leaves it alone, so that it takes no time that grows with the number of cards.
    private var pageLayout: ExhibitGalleryLayout?
    private var pageLayoutWidth: CGFloat = 0

    /// How many times `pageLayout` was computed, for tests.
    private(set) var layoutComputationCount = 0

    /// Whether the next layout only finishes the last one.
    private var isContinuingLayout = false

    private func invalidatePageLayout() {
        pageLayout = nil
        documentView.setNeedsPageLayout()
    }

    private func pageLayout(forWidth pageWidth: CGFloat) -> ExhibitGalleryLayout {
        if let pageLayout, pageLayoutWidth == pageWidth {
            return pageLayout
        }
        let layout = ExhibitGalleryLayout(
            items: exhibits.map { exhibit in
                .init(
                    isExpanded: expansion.isExpanded(expansionItem(for: exhibit)),
                    contentHeight: contentHeight(of: exhibit)
                )
            },
            pageWidth: pageWidth
        )
        pageLayout = layout
        pageLayoutWidth = pageWidth
        layoutComputationCount += 1
        return layout
    }

    /// Where the page's last layout put the cards, and for which exhibits.
    private struct PlacedPage {
        var layout: ExhibitGalleryLayout
        var exhibits: [Exhibit<ExhibitIdentifier>]
        var visibleIndices: Range<Int>
        var layoutComputationCount: Int
    }

    private var placedPage: PlacedPage?

    /// How often one layout goes over the page at most. Heights settle long before; this ends what the
    /// limit in `takeReportedHeight(of:)` lets through when many cards take turns.
    private static var maximumPassCount: Int { 20 }

    /// Lays out the page.
    ///
    /// Text only knows its height once it has its width, and cards lower than estimated make room for
    /// others, so the page is laid out again at once until no content reports a new height: in between,
    /// the user would see cards jump. Should that not come to an end, the rest waits for the next layout,
    /// which still counts as the same one for `takeReportedHeight(of:)`: this is what ends the
    /// layouts that content keeps causing. Content that hears which part of it is on screen may answer
    /// with a height as well, so that belongs to the pass.
    private func layoutPage() {
        // A pane that is collapsed has no size. Heights for no width would only have to be undone.
        guard !scrollView.contentView.bounds.isEmpty else {
            reportVisibleRects()
            return
        }

        if !isContinuingLayout {
            for card in cardByIdentifier.values {
                card.content?.heightsTaken = []
            }
        }
        isContinuingLayout = false

        let scrollStart = takeScrollStart()
        for passIndex in 0 ..< Self.maximumPassCount {
            // Content is host code, which may set other exhibits than the ones laid out here.
            let exhibits = exhibits
            let layout = updateDocumentSize()
            scroll(from: scrollStart, in: layout)
            showCards(with: layout)
            layOutContent()

            // Where the cards are is out of date when another pass follows. A target inside content
            // that was only made now can turn out to be elsewhere.
            var isInPlace = pageLayout != nil && isScrolled(from: scrollStart, in: layout)
            if isInPlace || passIndex == Self.maximumPassCount - 1 {
                reportVisibleRects()
                isInPlace = isInPlace && pageLayout != nil
            }
            placedPage = PlacedPage(
                layout: layout,
                exhibits: exhibits,
                visibleIndices: layout.indices(intersecting: viewport),
                layoutComputationCount: layoutComputationCount
            )
            if isInPlace { break }
        }

        if pageLayout == nil {
            isContinuingLayout = true
            documentView.setNeedsPageLayout()
        }
        removeFarCards()
        updateFloatingHeader()
        scrollAnimationDidReachLayout()
        laidOutClipBounds = scrollView.contentView.bounds
        laidOutContentInsets = scrollView.contentInsets
        hasViewportChangedSize = false
    }

    /// Makes the document as high as its cards, or as the viewport if that is higher. AppKit scrolls
    /// back from what is then past the end of it.
    private func updateDocumentSize() -> ExhibitGalleryLayout {
        let clipView = scrollView.contentView
        var layout = pageLayout(forWidth: clipView.bounds.width)
        // The new height can bring in a scroller that takes away from the width, or the reverse.
        for _ in 0 ..< 2 {
            let contentInsets = scrollView.contentInsets
            let viewportHeight = clipView.bounds.height - contentInsets.top - contentInsets.bottom
            documentView.frame = NSRect(
                x: 0,
                y: 0,
                width: pageLayoutWidth,
                height: max(layout.documentHeight, viewportHeight)
            )
            if clipView.bounds.width == pageLayoutWidth { break }
            layout = pageLayout(forWidth: clipView.bounds.width)
        }
        return layout
    }

    /// Makes the cards on screen that are not there yet, and puts all there are in their places.
    private func showCards(with layout: ExhibitGalleryLayout) {
        // Everything the clip view shows, under a toolbar as well.
        let visibleRect = scrollView.contentView.bounds
        // Making a card runs the host's code, which may set other exhibits.
        let exhibits = exhibits
        for index in layout.indices(intersecting: visibleRect.minY ..< visibleRect.maxY) {
            showCard(for: exhibits[index], frame: layout.cardFrames[index])
        }
        for card in cardByIdentifier.values {
            guard let index = indexByIdentifier[card.identifier], layout.cardFrames.indices.contains(index) else {
                continue
            }
            card.view.frame = layout.cardFrames[index]
        }
    }

    private func showCard(for exhibit: Exhibit<ExhibitIdentifier>, frame: NSRect) {
        guard indexByIdentifier[exhibit.id] != nil else { return }
        let card: Card
        if let existingCard = cardByIdentifier[exhibit.id] {
            card = existingCard
        } else {
            card = makeCard(for: exhibit)
            card.view.frame = frame
            cardByIdentifier[exhibit.id] = card
            documentView.addSubview(card.view)
        }
        if card.content == nil, isExpanded(exhibit.id) {
            addContent(to: card, from: exhibit)
        }
    }

    private func layOutContent() {
        let cards = cardByIdentifier.values
        for card in cards {
            card.view.layoutSubtreeIfNeeded()
        }
        for card in cards {
            takeReportedHeight(of: card)
        }
    }

    /// Tells the content that asks for it which part of it is on screen, if that is another one than
    /// before. Content that is about to be dropped for being far away hears that none is.
    private func reportVisibleRects() {
        for card in cardByIdentifier.values {
            // Content that heard before this one may have changed the exhibits.
            guard let content = card.content,
                  let observer = content.viewController as? any ExhibitVisibleRectObserving
            else { continue }
            let visibleRect = visibleRect(ofContentIn: card.view)
            guard visibleRect != content.visibleRect else { continue }
            content.visibleRect = visibleRect
            observer.exhibitVisibleRectDidChange(visibleRect)

            // Taken now, a new height still belongs to this layout. AppKit tells of it only later, when
            // it would count as a change from outside, and content that answers with another height
            // every time would never come to rest.
            card.view.layoutSubtreeIfNeeded()
            takeReportedHeight(of: card)
        }
    }

    /// In the coordinates of the content's view. A toolbar over the page lets the page show through, so
    /// what lies under it counts; what the round corners cut off does, too.
    private func visibleRect(ofContentIn cardView: ExhibitCardView) -> NSRect {
        guard let contentView = cardView.contentView, let containerView = cardView.contentContainerView else {
            return .zero
        }
        let pageRect = documentView.convert(scrollView.contentView.bounds, from: scrollView.contentView)
        let shownRect = containerView.convert(pageRect, from: documentView).intersection(containerView.bounds)
        let visibleRect = contentView.convert(shownRect, from: containerView).intersection(contentView.bounds)
        return visibleRect.isEmpty ? .zero : visibleRect
    }

    // MARK: - Floating header

    /// Stands in for the header of the card that the top of the viewport is in.
    ///
    /// The scroll view keeps it in a container that begins below the content insets and does not scroll
    /// vertically, so its y is the distance from the top of the viewport, whatever covers the page above
    /// that.
    let floatingHeaderView = ExhibitHeaderView()

    /// The card whose header floats or, while none does, the last one whose header did. Its controls are
    /// kept until another card needs the floating header.
    private var floatingHeaderIdentifier: ExhibitIdentifier?

    private var floatingHeaderControls: [NSView] = []

    private func updateFloatingBackground() {
        floatingHeaderView.floatingBackground = .init(pageColor: backgroundColor, cardColor: cardBackgroundColor)
    }

    private func updateFloatingHeader() {
        let isFloating = showFloatingHeader()
        floatingHeaderView.isHidden = !isFloating
        for card in cardByIdentifier.values {
            card.view.isHeaderFloating = isFloating && card.identifier == floatingHeaderIdentifier
        }
    }

    /// Returns `false` when no header should float.
    private func showFloatingHeader() -> Bool {
        guard let placedPage, let floatingHeader = placedPage.layout.floatingHeader(viewportTop: viewport.lowerBound)
        else { return false }
        let identifier = placedPage.exhibits[floatingHeader.index].id
        guard let exhibit = exhibit(for: identifier) else { return false }

        if floatingHeaderIdentifier != identifier {
            floatingHeaderIdentifier = identifier
            let controls = exhibit.makeHeaderControls()
            // The host may have taken the card away while it made the controls.
            guard floatingHeaderIdentifier == identifier else { return false }
            floatingHeaderControls = controls
        }
        let cardFrame = placedPage.layout.cardFrames[floatingHeader.index]
        floatingHeaderView.update(headerConfiguration(for: exhibit, controls: floatingHeaderControls))
        floatingHeaderView.frame = NSRect(
            x: cardFrame.minX,
            y: floatingHeader.offset,
            width: cardFrame.width,
            height: Self.metrics.headerHeight
        )
        // It is outside of the views being laid out.
        floatingHeaderView.layoutSubtreeIfNeeded()
        return true
    }

    private func removeFloatingHeader() {
        floatingHeaderIdentifier = nil
        floatingHeaderControls = []
        floatingHeaderView.isHidden = true
        floatingHeaderView.update(.init())
    }

    // MARK: - Scrolling

    private static var metrics: ExhibitGalleryMetrics { .init() }

    /// How much of the page has to show above and below a card for it to count as on screen.
    private static var exhibitScrollMargin: CGFloat { 20 }

    /// What the viewport was sent to. It stays in force, and every layout meets it again, until the user
    /// scrolls: most cards on the way there, and often the target itself, only have an estimated height
    /// when it is set.
    private struct ScrollTarget {
        let identifier: ExhibitIdentifier

        /// In the coordinates of the content's view; `nil` for the whole card.
        let contentRect: NSRect?

        var placement: ExhibitScrollPlacement
        let isAnimated: Bool

        /// From the top of the card to that of the viewport, once a layout has met the target. While
        /// that still shows the target, the card stays there.
        var viewportOffset: CGFloat?
    }

    private var scrollTarget: ScrollTarget?

    /// Scrolls to a card.
    ///
    /// The card stays there while the heights of the cards become known and the page changes size, until
    /// the user scrolls. An animated scroll is one only over less than the height of the page, and when
    /// the user has not asked for reduced motion. An unknown identifier is ignored.
    public func scrollToExhibit(
        _ identifier: ExhibitIdentifier,
        placement: ExhibitScrollPlacement = .minimal,
        animated: Bool = false
    ) {
        setScrollTarget(
            .init(identifier: identifier, contentRect: nil, placement: placement, isAnimated: animated)
        )
    }

    /// Scrolls to a part of a card's content, and expands the card first if it is collapsed.
    ///
    /// `contentRect` is in the coordinates of the content's view. Otherwise the same as
    /// `scrollToExhibit(_:placement:animated:)`.
    public func scrollToVisible(
        _ contentRect: NSRect,
        inExhibit identifier: ExhibitIdentifier,
        placement: ExhibitScrollPlacement = .minimal,
        animated: Bool = false
    ) {
        guard indexByIdentifier[identifier] != nil else { return }
        if !isExpanded(identifier) {
            setExpanded(true, for: identifier)
        }
        setScrollTarget(
            .init(
                identifier: identifier,
                contentRect: contentRect.standardized,
                placement: placement,
                isAnimated: animated
            )
        )
    }

    private func setScrollTarget(_ target: ScrollTarget) {
        guard indexByIdentifier[target.identifier] != nil else { return }
        removeScrollTarget()
        scrollTarget = target
        documentView.setNeedsPageLayout()
    }

    private func removeScrollTarget() {
        scrollTarget = nil
        removeScrollAnimation()
    }

    /// The part of the page that shows and that nothing covers.
    private var viewport: Range<CGFloat> {
        let clipBounds = scrollView.contentView.bounds
        let contentInsets = scrollView.contentInsets
        let top = clipBounds.minY + contentInsets.top
        return top ..< max(clipBounds.maxY - contentInsets.bottom, top)
    }

    /// The part of the page a target has to be in, for a viewport of this height with its top at 0.
    private func targetRoom(for target: ScrollTarget, viewportHeight: CGFloat) -> Range<CGFloat> {
        // Also right while no header floats: content lies below the card's own, which is as high.
        let topMargin = target.contentRect == nil ? Self.exhibitScrollMargin : Self.metrics.headerHeight
        let bottomMargin = target.contentRect == nil ? Self.exhibitScrollMargin : 0
        return min(topMargin, viewportHeight / 2) ..< viewportHeight - min(bottomMargin, viewportHeight / 2)
    }

    private func pageRange(of target: ScrollTarget, cardFrame: CGRect) -> Range<CGFloat> {
        guard let contentRect = target.contentRect, isExpanded(target.identifier) else {
            return cardFrame.minY ..< cardFrame.maxY
        }
        let contentTop = cardFrame.minY + Self.metrics.headerHeight
        let contentHeight = cardFrame.height - Self.metrics.headerHeight - Self.metrics.contentInset

        // The card may not be laid out yet, so its views cannot convert this.
        let contentView = cardByIdentifier[target.identifier]?.view.contentView
        let contentOrigin = contentView?.bounds.minY ?? 0
        let top = contentView?.isFlipped ?? true
            ? contentRect.minY - contentOrigin
            : contentHeight - (contentRect.maxY - contentOrigin)
        // Past the height known so far, the end of the card has to do: it brings the content on screen,
        // which then reports its height.
        func position(at y: CGFloat) -> CGFloat {
            contentTop + min(max(y, 0), contentHeight)
        }
        return position(at: top) ..< position(at: top + contentRect.height)
    }

    // MARK: Keeping the page in place

    /// What the viewport shows before a layout moves the cards.
    private struct ScrollStart {
        var viewportTop: CGFloat
        /// The card to keep in place.
        var anchor: (identifier: ExhibitIdentifier, position: ExhibitGalleryLayout.CardAnchor)?
        /// `layoutComputationCount` for where the cards are so far; `nil` when there are none yet.
        var layoutComputationCount: Int?
    }

    /// The card whose disclosure button was clicked since the last layout.
    private var clickedIdentifier: ExhibitIdentifier?

    private func takeScrollStart() -> ScrollStart {
        defer { clickedIdentifier = nil }
        let viewport = viewport
        var start = ScrollStart(
            viewportTop: viewport.lowerBound,
            layoutComputationCount: placedPage?.layoutComputationCount
        )
        if let placedPage, let anchorIndex = anchorIndex(in: placedPage) {
            start.anchor = (
                placedPage.exhibits[anchorIndex].id,
                placedPage.layout.anchor(toCardAt: anchorIndex, viewportTop: viewport.lowerBound)
            )
        }
        return start
    }

    /// The card that stays in place when the page changes: the one that was clicked or else the first
    /// one on screen, or the next one after it that is still there.
    private func anchorIndex(in placedPage: PlacedPage) -> Int? {
        let index: Int
        if let clickedIndex = clickedIdentifier.flatMap({ identifier in
            placedPage.exhibits.firstIndex { $0.id == identifier }
        }) {
            index = clickedIndex
        } else {
            let viewport = viewport
            // At its very top the page stays there, so that new cards above the others are seen.
            guard viewport.lowerBound > 0 else { return nil }
            let visibleIndices = placedPage.layout.indices(intersecting: viewport)
            // A card that has just come in from above has only an estimated height, or content that is made
            // anew. What the user already sees below it must not move when that changes.
            let indicesOnScreenBefore = visibleIndices.clamped(to: placedPage.visibleIndices)
            index = indicesOnScreenBefore.first ?? visibleIndices.lowerBound
        }
        return placedPage.exhibits.indices[index...].first { indexByIdentifier[placedPage.exhibits[$0].id] != nil }
    }

    /// Moves the viewport to the target or, when the cards have moved, along with the one to keep in place.
    private func scroll(from start: ScrollStart, in layout: ExhibitGalleryLayout) {
        guard let position = scrollPosition(from: start, in: layout), position != viewport.lowerBound else { return }
        let clipView = scrollView.contentView
        clipView.scroll(to: NSPoint(x: clipView.bounds.minX, y: position - scrollView.contentInsets.top))
        scrollView.reflectScrolledClipView(clipView)
    }

    private func isScrolled(from start: ScrollStart, in layout: ExhibitGalleryLayout) -> Bool {
        guard let position = scrollPosition(from: start, in: layout) else { return true }
        return abs(position - viewport.lowerBound) < 0.5
    }

    /// Where the top of the viewport belongs, or `nil` when it can stay where it is.
    ///
    /// While no card has moved, nothing is asked for: a page the user has pulled past its end would
    /// snap back. Moving the viewport during a scroll is safe otherwise. AppKit goes on from where it finds
    /// the page, as long as the scroll runs on the main thread (see `ExhibitGalleryDocumentView`).
    private func scrollPosition(from start: ScrollStart, in layout: ExhibitGalleryLayout) -> CGFloat? {
        var anchoredPosition: CGFloat?
        if start.layoutComputationCount != layoutComputationCount,
           let anchor = start.anchor, let index = indexByIdentifier[anchor.identifier] {
            anchoredPosition = scrollablePosition(
                layout.viewportTop(keeping: anchor.position, ofCardAt: index),
                in: layout
            )
        }
        guard let scrollTarget, let index = indexByIdentifier[scrollTarget.identifier] else {
            return anchoredPosition
        }
        return meetScrollTarget(
            scrollTarget,
            cardFrame: layout.cardFrames[index],
            from: anchoredPosition ?? start.viewportTop,
            in: layout
        )
    }

    /// The nearest position the page can scroll to, on whole pixels.
    private func scrollablePosition(_ position: CGFloat, in layout: ExhibitGalleryLayout) -> CGFloat {
        let viewport = viewport
        let range = layout.scrollableRange(viewportHeight: viewport.upperBound - viewport.lowerBound)
        return roundedToPixels(min(max(position, range.lowerBound), range.upperBound))
    }

    private func roundedToPixels(_ position: CGFloat) -> CGFloat {
        let scale = documentView.window?.backingScaleFactor ?? 2
        return (position * scale).rounded() / scale
    }

    /// The position that meets the target or, while the scroll there is animated, the next one on the way.
    /// `currentPosition` is the one that leaves what is on screen where it is.
    private func meetScrollTarget(
        _ target: ScrollTarget,
        cardFrame: CGRect,
        from currentPosition: CGFloat,
        in layout: ExhibitGalleryLayout
    ) -> CGFloat {
        let viewport = viewport
        let viewportHeight = viewport.upperBound - viewport.lowerBound
        let room = targetRoom(for: target, viewportHeight: viewportHeight)
        let previousDestination = target.viewportOffset.map { cardFrame.minY + $0 } ?? currentPosition
        let distance = ExhibitGalleryLayout.scrollDistance(
            toShow: pageRange(of: target, cardFrame: cardFrame),
            in: previousDestination + room.lowerBound ..< previousDestination + room.upperBound,
            placement: target.placement
        )
        let destination = scrollablePosition(previousDestination + distance, in: layout)

        if target.viewportOffset == nil {
            if target.placement == .centeredIfNeeded {
                // Decided once: what had to be centered stays so, what was on screen only stays there.
                scrollTarget?.placement = distance == 0 ? .minimal : .centered
            }
            let animatedDistance = abs(destination - currentPosition)
            if target.isAnimated, placedPage != nil, animatedDistance >= 0.5, animatedDistance < viewportHeight,
               canAnimateScrolling() {
                scrollAnimation = ScrollAnimation()
                documentView.startReceivingFrames()
            }
        }
        scrollTarget?.viewportOffset = destination - cardFrame.minY

        guard let scrollAnimation else { return destination }
        return roundedToPixels(destination + (currentPosition - destination) * scrollAnimation.remainingFraction)
    }

    // MARK: Scrolling by the user

    /// The clip view as the last layout left it.
    private var laidOutClipBounds = NSRect.zero
    private var laidOutContentInsets = NSEdgeInsets()

    /// Whether the clip view or its insets changed size since the last layout. AppKit then moves the page to
    /// fit, which is no scrolling by the user.
    private var hasViewportChangedSize = false

    /// Not called for what the layout itself does to the clip view.
    private func clipViewDidChange() {
        let clipBounds = scrollView.contentView.bounds
        if clipBounds.size != laidOutClipBounds.size
            || !NSEdgeInsetsEqual(scrollView.contentInsets, laidOutContentInsets) {
            hasViewportChangedSize = true
        }
        if !hasViewportChangedSize, clipBounds.origin != laidOutClipBounds.origin {
            removeScrollTarget()
        }
    }

    // MARK: Animation

    /// The way to `scrollTarget`, taken in steps: every frame covers part of what is left of it. So
    /// it does not matter when the target or the cards on screen move in between.
    private struct ScrollAnimation {
        static var duration: TimeInterval { 0.25 }

        /// The time of the first frame.
        var startTime: TimeInterval?

        /// How much of the way the latest frame has covered, from 0 to 1.
        var progress: CGFloat = 0

        /// The same for the last layout.
        var laidOutProgress: CGFloat = 0

        /// How much is left of what was left in the last layout.
        var remainingFraction: CGFloat {
            laidOutProgress < 1 ? (1 - progress) / (1 - laidOutProgress) : 0
        }
    }

    private var scrollAnimation: ScrollAnimation?

    /// Whether an animation would be seen, and is welcome. Tests replace it.
    lazy var canAnimateScrolling: () -> Bool = { [weak self] in
        guard let window = self?.documentView.window else { return false }
        return window.isVisible
            && window.occlusionState.contains(.visible)
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func advanceScrollAnimation(to time: TimeInterval) {
        guard var animation = scrollAnimation else { return }
        let startTime = animation.startTime ?? time
        let elapsedFraction = min(max((time - startTime) / ScrollAnimation.duration, 0), 1)
        animation.startTime = startTime
        // Starts and ends slowly.
        animation.progress = elapsedFraction * elapsedFraction * (3 - 2 * elapsedFraction)
        scrollAnimation = animation
        documentView.setNeedsPageLayout()
    }

    private func scrollAnimationDidReachLayout() {
        guard let progress = scrollAnimation?.progress else { return }
        if progress >= 1 {
            removeScrollAnimation()
        } else {
            scrollAnimation?.laidOutProgress = progress
        }
    }

    /// Goes the rest of the way in the next layout. There are no frames for a view off screen.
    private func finishScrollAnimation() {
        guard scrollAnimation != nil else { return }
        removeScrollAnimation()
        documentView.setNeedsPageLayout()
    }

    private func removeScrollAnimation() {
        scrollAnimation = nil
        documentView.stopReceivingFrames()
    }

    // MARK: - Cards off screen

    private static var maximumCardCountOffScreen: Int { 5 }

    /// Lets go of cards off screen but for the nearest ones, and never of the one with the keyboard
    /// focus: the user would lose their place in it.
    private func removeFarCards() {
        let visibleRect = scrollView.contentView.bounds
        let cardViewWithFocus = cardViewWithFocus
        let cardsOffScreen = cardByIdentifier.values
            .filter { $0.view !== cardViewWithFocus }
            .map { card in
                (
                    card: card,
                    distance: max(visibleRect.minY - card.view.frame.maxY, card.view.frame.minY - visibleRect.maxY)
                )
            }
            .filter { $0.distance >= 0 }
        guard cardsOffScreen.count > Self.maximumCardCountOffScreen else { return }

        let farCards = cardsOffScreen
            .sorted { ($0.distance, $0.card.view.frame.minY) < ($1.distance, $1.card.view.frame.minY) }
            .dropFirst(Self.maximumCardCountOffScreen)
        for (card, _) in farCards {
            removeCard(card)
        }
    }

    /// The card whose content or header has the first responder.
    private var cardViewWithFocus: ExhibitCardView? {
        var responder = documentView.window?.firstResponder
        while let currentResponder = responder {
            if let cardView = currentResponder as? ExhibitCardView, cardView.superview === documentView {
                return cardView
            }
            // The responder chain can be rerouted, the view hierarchy cannot.
            responder = (currentResponder as? NSView)?.superview ?? currentResponder.nextResponder
        }
        return nil
    }
}
