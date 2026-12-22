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
    /// their content, expansion and selection; their headers follow the new values.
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
            documentView.hasCards = !exhibits.isEmpty
            let hasSelectionChanged = selection.keepOnly(pageOrder)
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
            if hasSelectionChanged {
                showSelection()
            }
        }
    }

    private var pageOrder: [ExhibitIdentifier] { exhibits.map(\.id) }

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

    private func disclosureButtonWasClicked(for identifier: ExhibitIdentifier, isCommandPressed: Bool) {
        // It is the header under the pointer that has to stay in place.
        expandForUser(
            !isExpanded(identifier),
            identifiers: isCommandPressed ? nil : [identifier],
            keepingInPlace: identifier
        )
    }

    /// Does what the user asked for with a click, a key or an assistive app; `identifiers` is `nil` for all
    /// cards.
    private func expandForUser(
        _ isExpanded: Bool,
        identifiers: [ExhibitIdentifier]?,
        keepingInPlace identifierInPlace: ExhibitIdentifier?
    ) {
        let changedIdentifiers = if let identifiers {
            expansion.setExpanded(isExpanded, for: identifiers, in: expansionItems)
        } else {
            expansion.setAllExpanded(isExpanded, in: expansionItems)
        }
        guard !changedIdentifiers.isEmpty else { return }
        removeScrollTarget()
        self.identifierInPlace = identifierInPlace
        updateCards()
        invalidatePageLayout()
        onExpansionChange?(changedIdentifiers, isExpanded)
    }

    // MARK: - Selection

    /// The selected cards in page order. Setting it scrolls nowhere, and identifiers that are not on the
    /// page are ignored.
    public var selectedExhibitIdentifiers: [ExhibitIdentifier] {
        get { selection.selectedIdentifiers(in: pageOrder) }
        set {
            if selection.set(newValue, in: pageOrder) {
                showSelection()
            }
        }
    }

    /// Called after the user selected or deselected cards, also by putting the keyboard focus into the
    /// content of one; not for changes made by code, nor for selected cards that `exhibits` no longer has.
    public var onSelectionChange: (([ExhibitIdentifier]) -> Void)?

    /// Called for a double-click on a card's header, and for Return with one card selected.
    public var onActivateExhibit: ((ExhibitIdentifier) -> Void)?

    private var selection = ExhibitGallerySelection<ExhibitIdentifier>()

    private func showSelection() {
        updateSelectionRings()
        NSAccessibility.post(element: documentView, notification: .selectedChildrenChanged)
    }

    private func updateSelectionRings() {
        for card in cardByIdentifier.values {
            updateSelectionRing(of: card)
        }
    }

    private func updateSelectionRing(of card: Card) {
        card.view.selection = if !selection.identifiers.contains(card.identifier) {
            .none
        } else if documentView.hasKeyboardFocus {
            .emphasized
        } else {
            .unemphasized
        }
    }

    /// Changes the selection for the user.
    private func select(_ change: (inout ExhibitGallerySelection<ExhibitIdentifier>) -> Bool) {
        guard change(&selection) else { return }
        showSelection()
        onSelectionChange?(selectedExhibitIdentifiers)
    }

    // MARK: Clicks

    /// Returns `false` for a click that is not for the page: one on a control, or in the content of a card.
    private func pageWasClicked(with event: NSEvent) -> Bool {
        let clickedIdentifier: ExhibitIdentifier?
        let pointInFloatingHeader = floatingHeaderView.convert(event.locationInWindow, from: nil)
        let point = documentView.convert(event.locationInWindow, from: nil)
        if !floatingHeaderView.isHidden, floatingHeaderView.bounds.contains(pointInFloatingHeader) {
            guard floatingHeaderView.isTitleArea(at: pointInFloatingHeader) else { return false }
            clickedIdentifier = floatingHeaderIdentifier
        } else if let card = cardByIdentifier.values.first(where: { $0.view.frame.contains(point) }) {
            guard card.view.isTitleArea(at: card.view.convert(point, from: documentView)) else { return false }
            clickedIdentifier = card.identifier
        } else {
            clickedIdentifier = nil
        }

        // A text field with a value that is not valid keeps the focus. The user has to see to that first.
        guard documentView.window?.makeFirstResponder(documentView) != false else { return true }
        let isExtending = event.modifierFlags.contains(.shift)
        let isToggling = event.modifierFlags.contains(.command)
        guard let clickedIdentifier else {
            // A click that was to add to the selection and missed does not lose it.
            if !isExtending, !isToggling {
                select { $0.clear() }
            }
            return true
        }
        // A text field that lost the focus just now told the host, which may have taken the card away.
        guard indexByIdentifier[clickedIdentifier] != nil else { return true }

        if isExtending {
            select { $0.extend(to: clickedIdentifier, in: pageOrder) }
        } else if isToggling {
            select { $0.toggle(clickedIdentifier) }
        } else {
            select { $0.select(clickedIdentifier) }
            if event.clickCount == 2 {
                onActivateExhibit?(clickedIdentifier)
            }
        }
        return true
    }

    // MARK: Keys

    /// Returns whether there is something to carry out the command on. An arrow key that changes nothing,
    /// at the end of the page for one, counts as carried out: passed on, it would beep.
    private func carryOut(_ command: ExhibitGalleryDocumentView.Command) -> Bool {
        guard !exhibits.isEmpty else { return false }
        switch command {
        case .move(let movement, let isExtending):
            select { $0.move(movement, isExtending: isExtending, in: pageOrder) }
            if let rangeEnd = selection.rangeEnd {
                scrollToExhibit(rangeEnd)
            }
        case .setSelectedExpanded(let isExpanded):
            expandForUser(isExpanded, identifiers: selectedExhibitIdentifiers, keepingInPlace: visibleRangeEnd)
        case .setAllExpanded(let isExpanded):
            expandForUser(isExpanded, identifiers: nil, keepingInPlace: visibleRangeEnd)
        case .open:
            let selectedIdentifiers = selectedExhibitIdentifiers
            guard let onActivateExhibit, selectedIdentifiers.count == 1 else { return false }
            onActivateExhibit(selectedIdentifiers[0])
        case .selectAll:
            select { $0.selectAll(in: pageOrder) }
        case .scrollToEnd:
            setScrollTarget(
                .init(identifier: exhibits[exhibits.count - 1].id, part: .pageEnd, placement: .minimal, isAnimated: false)
            )
        }
        return true
    }

    /// The card the arrow keys are at, if it is on screen.
    private var visibleRangeEnd: ExhibitIdentifier? {
        guard let placedPage, let rangeEnd = selection.rangeEnd else { return nil }
        let visibleIndices = placedPage.layout.indices(intersecting: viewport)
        return placedPage.exhibits[visibleIndices].contains { $0.id == rangeEnd } ? rangeEnd : nil
    }

    // MARK: Focus

    /// The card whose content has the keyboard focus.
    private var focusedContentIdentifier: ExhibitIdentifier?

    private func focusDidChange() {
        guard documentView.window != nil else {
            focusedContentIdentifier = nil
            updateSelectionRings()
            return
        }
        let identifier = cardByIdentifier.values.first { card in
            card.view.contentContainerView.map(documentView.isFocus(in:)) == true
        }?.identifier
        // Moving about in the same content changes nothing. On the way out of a text field, the window has the
        // focus for a moment.
        if identifier != focusedContentIdentifier, documentView.focusedView != nil {
            focusedContentIdentifier = identifier
            if let identifier {
                select { $0.select(identifier) }
            }
        }
        updateSelectionRings()
    }

    // MARK: Accessibility

    private func makeAccessibilityActions(for identifier: ExhibitIdentifier) -> [NSAccessibilityCustomAction] {
        let isExpanded = isExpanded(identifier)
        var actions = [
            NSAccessibilityCustomAction(name: isExpanded ? "Collapse" : "Expand") { [weak self] in
                self?.expandForUser(!isExpanded, identifiers: [identifier], keepingInPlace: identifier)
                return self != nil
            },
        ]
        if onActivateExhibit != nil {
            actions.append(
                NSAccessibilityCustomAction(name: "Open") { [weak self] in
                    self?.onActivateExhibit?(identifier)
                    return self != nil
                }
            )
        }
        return actions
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
        // What stays on screen when paging. The floating header covers part of the next page, or did of the last.
        scrollView.verticalPageScroll += Self.metrics.headerHeight
        scrollView.documentView = documentView
        documentView.layoutHandler = { [weak self] in
            self?.layoutPage()
        }
        documentView.clipViewChangeHandler = { [weak self] in
            self?.clipViewDidChange()
        }
        documentView.clickHandler = { [weak self] event in
            self?.pageWasClicked(with: event) ?? false
        }
        documentView.commandHandler = { [weak self] command in
            self?.carryOut(command) ?? false
        }
        documentView.focusChangeHandler = { [weak self] in
            self?.focusDidChange()
        }
        documentView.frameHandler = { [weak self] time in
            self?.advanceScrollAnimation(to: time)
        }

        scrollView.addFloatingSubview(floatingHeaderView, for: .vertical)
        floatingHeaderView.isHidden = true
        // It lies beside the page, not in it. Clicks on its title are for the page, as those on a card are.
        floatingHeaderView.nextResponder = documentView
        floatingHeaderView.onDisclosureClick = { [weak self] isCommandPressed in
            guard let self, let floatingHeaderIdentifier else { return }
            disclosureButtonWasClicked(for: floatingHeaderIdentifier, isCommandPressed: isCommandPressed)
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

    /// The page. Give it the keyboard focus for the arrow keys to work before the user has clicked a card.
    public override var preferredFirstResponder: NSResponder? { documentView }

    // MARK: - Cards

    // The host's code runs while a card is made, updated or removed: it makes the controls and the content,
    // and hears of a text field that loses the focus. It may set other exhibits each time, so the exhibit of a
    // card is looked up again after that instead of being handed on.

    private func makeCard(for identifier: ExhibitIdentifier) -> Card? {
        guard let headerControls = exhibit(for: identifier)?.makeHeaderControls(),
              indexByIdentifier[identifier] != nil
        else { return nil }
        let card = Card(identifier: identifier, headerControls: headerControls)
        card.view.platterView.backgroundColor = cardBackgroundColor
        card.view.headerView.onDisclosureClick = { [weak self] isCommandPressed in
            self?.disclosureButtonWasClicked(for: identifier, isCommandPressed: isCommandPressed)
        }
        card.view.onAccessibilitySelection = { [weak self] in
            self?.select { $0.select(identifier) }
        }
        card.view.makeAccessibilityActions = { [weak self] in
            self?.makeAccessibilityActions(for: identifier) ?? []
        }
        updateCard(card)
        updateSelectionRing(of: card)
        return card
    }

    private func updateCards() {
        for card in cardByIdentifier.values {
            updateCard(card)
        }
    }

    /// Brings the header in line with the exhibit, and lets go of the content of a collapsed card.
    private func updateCard(_ card: Card) {
        if !isExpanded(card.identifier) {
            removeContent(of: card)
        }
        guard let exhibit = exhibit(for: card.identifier) else { return }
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
        documentView.takeFocus(from: card.view)
        removeContent(of: card)
        card.view.removeFromSuperview()
        cardByIdentifier[card.identifier] = nil
    }

    private func addContent(to card: Card) {
        guard let viewController = exhibit(for: card.identifier)?.makeContentViewController() else { return }
        guard card.content == nil, cardByIdentifier[card.identifier] === card, isExpanded(card.identifier) else {
            return
        }
        let content = Content(viewController: viewController)
        card.content = content
        addChild(viewController)
        let contentView = viewController.view
        // Loading its view may run the host's code as well.
        guard card.content === content else { return }
        card.view.contentView = contentView
    }

    private func removeContent(of card: Card) {
        if let contentContainerView = card.view.contentContainerView {
            documentView.takeFocus(from: contentContainerView)
        }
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

        var scrollStart = takeScrollStart()
        for passIndex in 0 ..< Self.maximumPassCount {
            // Content is host code, which may set other exhibits than the ones laid out here.
            let exhibits = exhibits
            let layout = updateDocumentSize()
            scroll(from: scrollStart, in: layout)
            let viewportTop = viewport.lowerBound
            showCards(with: layout)
            layOutContent()

            // Where the cards are is out of date when another pass follows. A target inside content
            // that was only made now can turn out to be elsewhere.
            var isInPlace = pageLayout != nil && isScrolled(from: scrollStart, in: layout)
            if isInPlace || passIndex == Self.maximumPassCount - 1 {
                reportVisibleRects()
                isInPlace = isInPlace && pageLayout != nil && isScrolled(from: scrollStart, in: layout)
            }
            placedPage = PlacedPage(
                layout: layout,
                exhibits: exhibits,
                visibleIndices: layout.indices(intersecting: viewport),
                layoutComputationCount: layoutComputationCount
            )
            // Content can scroll the page as well, a text view to its selection for one. It then goes on from
            // there, unless there is a target, which comes first.
            if scrollTarget == nil, viewport.lowerBound != viewportTop {
                scrollStart = takeScrollStart()
                isInPlace = false
            }
            if isInPlace { break }
        }

        if pageLayout == nil {
            isContinuingLayout = true
            documentView.setNeedsPageLayout()
        }
        removeFarCards()
        updateFloatingHeader()
        scrollTargetDidReachLayout()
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
        // `layout` is for the exhibits there are now; making a card may change them.
        let exhibits = exhibits
        for index in layout.indices(intersecting: visibleRect.minY ..< visibleRect.maxY) {
            showCard(for: exhibits[index].id, frame: layout.cardFrames[index])
        }
        for card in cardByIdentifier.values {
            guard let index = indexByIdentifier[card.identifier], layout.cardFrames.indices.contains(index) else {
                continue
            }
            card.view.frame = layout.cardFrames[index]
        }
    }

    private func showCard(for identifier: ExhibitIdentifier, frame: NSRect) {
        let card: Card
        if let existingCard = cardByIdentifier[identifier] {
            card = existingCard
        } else {
            guard let newCard = makeCard(for: identifier) else { return }
            card = newCard
            card.view.frame = frame
            cardByIdentifier[identifier] = card
            documentView.addSubview(card.view)
        }
        if card.content == nil, isExpanded(identifier) {
            addContent(to: card)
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
    let floatingHeaderView: ExhibitHeaderView = FloatingExhibitHeaderView()

    /// The card whose header floats or, while none does, the last one whose header did. Its controls are
    /// kept until another card needs the floating header.
    private var floatingHeaderIdentifier: ExhibitIdentifier?

    private var floatingHeaderControls: [NSView] = []

    private func updateFloatingBackground() {
        floatingHeaderView.floatingBackground = .init(pageColor: backgroundColor, cardColor: cardBackgroundColor)
    }

    /// The controls in the card's header and in the floating one are not the same views, so the keyboard
    /// focus cannot go along from one to the other. It goes to the page.
    private func updateFloatingHeader() {
        let isFloating = showFloatingHeader()
        if !isFloating {
            documentView.takeFocus(from: floatingHeaderView)
        }
        floatingHeaderView.isHidden = !isFloating
        for card in cardByIdentifier.values {
            let isHeaderFloating = isFloating && card.identifier == floatingHeaderIdentifier
            if isHeaderFloating {
                documentView.takeFocus(from: card.view.headerView)
            }
            card.view.isHeaderFloating = isHeaderFloating
        }
    }

    /// Returns `false` when no header should float.
    private func showFloatingHeader() -> Bool {
        guard let placedPage, let floatingHeader = placedPage.layout.floatingHeader(viewportTop: viewport.lowerBound)
        else { return false }
        let identifier = placedPage.exhibits[floatingHeader.index].id
        if floatingHeaderIdentifier != identifier {
            documentView.takeFocus(from: floatingHeaderView)
            guard let exhibit = exhibit(for: identifier) else { return false }
            floatingHeaderIdentifier = identifier
            let controls = exhibit.makeHeaderControls()
            // When the host takes the card away meanwhile, `removeFloatingHeader()` has been called.
            guard floatingHeaderIdentifier == identifier else { return false }
            floatingHeaderControls = controls
        }
        guard let exhibit = exhibit(for: identifier) else { return false }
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
        documentView.takeFocus(from: floatingHeaderView)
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
        enum Part {
            case card
            /// In the coordinates of the content's view.
            case content(NSRect)
            /// Where the page ends below the card, the last one when the target is set.
            case pageEnd
        }

        /// What one pass of a layout comes to.
        struct Outcome {
            /// From the top of the card to that of the viewport.
            var viewportOffset: CGFloat
            var wasOnScreen: Bool
        }

        let identifier: ExhibitIdentifier
        let part: Part
        var placement: ExhibitScrollPlacement
        let isAnimated: Bool

        /// From the top of the card to that of the viewport, once a layout has met the target. While
        /// that still shows the target, the card stays there.
        var viewportOffset: CGFloat?

        /// Of the latest pass. The next one starts over, as it can know better where the target is: nothing is
        /// decided before the layout is over.
        var outcome: Outcome?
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
            .init(identifier: identifier, part: .card, placement: placement, isAnimated: animated)
        )
    }

    /// Scrolls to a part of a card's content, and expands the card first if it is collapsed.
    ///
    /// `contentRect` is in the coordinates of the content's view; one that is nowhere, as `NSRect.null` is,
    /// is ignored. Otherwise the same as `scrollToExhibit(_:placement:animated:)`.
    public func scrollToVisible(
        _ contentRect: NSRect,
        inExhibit identifier: ExhibitIdentifier,
        placement: ExhibitScrollPlacement = .minimal,
        animated: Bool = false
    ) {
        let contentRect = contentRect.standardized
        guard contentRect.minY.isFinite, contentRect.height.isFinite, indexByIdentifier[identifier] != nil else {
            return
        }
        if !isExpanded(identifier) {
            setExpanded(true, for: identifier)
        }
        setScrollTarget(
            .init(identifier: identifier, part: .content(contentRect), placement: placement, isAnimated: animated)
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
        let (topMargin, bottomMargin): (CGFloat, CGFloat) = switch target.part {
        case .card: (Self.exhibitScrollMargin, Self.exhibitScrollMargin)
        // Also right while no header floats: content lies below the card's own, which is as high.
        case .content: (Self.metrics.headerHeight, 0)
        case .pageEnd: (0, 0)
        }
        return min(topMargin, viewportHeight / 2) ..< viewportHeight - min(bottomMargin, viewportHeight / 2)
    }

    private func pageRange(of target: ScrollTarget, cardFrame: CGRect) -> Range<CGFloat> {
        if case .pageEnd = target.part {
            let pageEnd = cardFrame.maxY + Self.metrics.pageInsets.bottom
            return pageEnd ..< pageEnd
        }
        guard case .content(let contentRect) = target.part, isExpanded(target.identifier) else {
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

    /// The card the user expanded or collapsed since the last layout, or the one they are at.
    private var identifierInPlace: ExhibitIdentifier?

    private func takeScrollStart() -> ScrollStart {
        defer { identifierInPlace = nil }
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

    /// The card that stays in place when the page changes: `identifierInPlace` or else the first
    /// one on screen, or the next one after it that is still there.
    private func anchorIndex(in placedPage: PlacedPage) -> Int? {
        let index: Int
        if let indexInPlace = identifierInPlace.flatMap({ identifier in
            placedPage.exhibits.firstIndex { $0.id == identifier }
        }) {
            index = indexInPlace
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
            // The first layout there is just begins at the target.
            canAnimate: start.layoutComputationCount != nil,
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
        canAnimate: Bool,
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

        scrollTarget?.outcome = .init(viewportOffset: destination - cardFrame.minY, wasOnScreen: distance == 0)

        if target.viewportOffset == nil {
            let animatedDistance = abs(destination - currentPosition)
            if !target.isAnimated || !canAnimate || animatedDistance < 0.5 || animatedDistance >= viewportHeight
                || !canAnimateScrolling() {
                removeScrollAnimation()
            } else if scrollAnimation == nil {
                scrollAnimation = ScrollAnimation()
                documentView.startReceivingFrames()
            }
        }
        guard let scrollAnimation else { return destination }
        return roundedToPixels(destination + (currentPosition - destination) * scrollAnimation.remainingFraction)
    }

    /// Holds on to what the last pass of a layout came to.
    private func scrollTargetDidReachLayout() {
        guard var target = scrollTarget, let outcome = target.outcome else { return }
        if target.viewportOffset == nil, target.placement == .centeredIfNeeded {
            // Decided once: what had to be centered stays so, what was on screen only stays there.
            target.placement = outcome.wasOnScreen ? .minimal : .centered
        }
        target.viewportOffset = outcome.viewportOffset
        target.outcome = nil
        scrollTarget = target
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
        let cardsOffScreen = cardByIdentifier.values
            .filter { !documentView.isFocus(in: $0.view) }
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
}
