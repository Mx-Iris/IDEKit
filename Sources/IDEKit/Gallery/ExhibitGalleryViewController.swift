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
        let isExpanded = !isExpanded(identifier)
        setExpanded(isExpanded, for: identifier)
        onExpansionChange?([identifier], isExpanded)
    }

    // MARK: - Appearance

    /// The color behind the cards.
    public var backgroundColor: NSColor = .textBackgroundColor {
        didSet { scrollView.backgroundColor = backgroundColor }
    }

    /// The color of the cards, on top of the background; it may be translucent.
    public var cardBackgroundColor: NSColor = .quaternarySystemFill {
        didSet {
            for card in cardByIdentifier.values {
                card.view.platterView.backgroundColor = cardBackgroundColor
            }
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
        card.view.update(
            .init(
                title: exhibit.title,
                subtitle: exhibit.subtitle,
                icon: exhibit.icon,
                toolTip: exhibit.toolTip,
                isExpanded: isExpanded,
                controls: card.headerControls
            )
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

    /// Lays out the page.
    ///
    /// Text only knows its height once it has its width, so when the content reports new heights the
    /// page is laid out a second time at once. What changes after that waits for the next layout,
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

        for isLastPass in [false, true] {
            let layout = updateDocumentSize()
            showCards(with: layout)
            layOutContent()
            // Where the cards are is out of date when another pass follows.
            if pageLayout != nil || isLastPass {
                reportVisibleRects()
            }
            if pageLayout != nil { break }
        }

        if pageLayout == nil {
            isContinuingLayout = true
            documentView.setNeedsPageLayout()
        }
        removeFarCards()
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
