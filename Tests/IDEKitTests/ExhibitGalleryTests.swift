import AppKit
@testable import IDEKit
import Testing
import TestingSupport

/// Stands in for the gallery's document: runs downward and counts the clicks that reach it.
private final class DocumentView: NSView {
    private(set) var mouseDownCount = 0

    override var isFlipped: Bool { true }

    override func mouseDown(with event: NSEvent) {
        mouseDownCount += 1
    }
}

/// An event to hand to a view's own methods, never posted.
private func mouseDownEvent() throws -> NSEvent {
    try #require(
        NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 0
        )
    )
}

/// A header control of a fixed size.
@MainActor
private func makeControl(width: CGFloat) -> NSView {
    let control = NSView()
    NSLayoutConstraint.activate([
        control.widthAnchor.constraint(equalToConstant: width),
        control.heightAnchor.constraint(equalToConstant: 20),
    ])
    return control
}

@MainActor
private func alignmentRect(of view: NSView) -> NSRect {
    view.alignmentRect(forFrame: view.frame)
}

private func resolvedColor(_ color: NSColor, in appearance: NSAppearance) -> CGColor {
    var resolvedColor = color.cgColor
    appearance.performAsCurrentDrawingAppearance {
        resolvedColor = color.cgColor
    }
    return resolvedColor
}

private let longText = String(repeating: "sub_100004A10 ", count: 40)

@Suite("Exhibit gallery")
@MainActor
struct ExhibitGalleryTests {
    // MARK: - Exhibit

    @Test("An exhibit needs an identifier, a title and content, and starts expanded")
    func exhibitDefaults() {
        let exhibit = Exhibit(id: 7, title: "main") { NSViewController() }

        #expect(exhibit.id == 7)
        #expect(exhibit.title == "main")
        #expect(exhibit.subtitle.isEmpty)
        #expect(exhibit.icon == nil)
        #expect(exhibit.toolTip == nil)
        #expect(exhibit.isInitiallyExpanded)
        #expect(exhibit.estimatedContentHeight == 400)
        #expect(exhibit.makeHeaderControls().isEmpty)
    }

    // MARK: - Header

    @Suite("Header")
    @MainActor
    struct Header {
        private let windowHost = TestWindowHost()
        private let documentView = DocumentView()
        private let headerView = ExhibitHeaderView()

        init() {
            windowHost.host(documentView)
            documentView.addSubview(headerView)
        }

        private func show(
            title: String = "main",
            subtitle: String = "",
            icon: NSImage? = NSImage(systemSymbolName: "function", accessibilityDescription: nil),
            toolTip: String? = nil,
            isExpanded: Bool = true,
            controls: [NSView] = [],
            width: CGFloat = 400
        ) {
            headerView.update(
                .init(
                    title: title,
                    subtitle: subtitle,
                    icon: icon,
                    toolTip: toolTip,
                    isExpanded: isExpanded,
                    controls: controls
                )
            )
            headerView.frame = NSRect(x: 0, y: 0, width: width, height: 36)
            windowHost.layout()
        }

        // MARK: Layout

        @Test("A title and a subtitle with line breaks stay on one line")
        func lineBreaks() {
            show(title: "main argc argv", subtitle: "3 references in 2 files")
            let titleRect = alignmentRect(of: headerView.titleLabel)
            let subtitleRect = alignmentRect(of: headerView.subtitleLabel)

            show(title: "main\nargc\r\nargv", subtitle: "3 references\nin 2 files")

            #expect(alignmentRect(of: headerView.titleLabel) == titleRect)
            #expect(alignmentRect(of: headerView.subtitleLabel) == subtitleRect)
        }

        @Test("The button, icon, title and subtitle follow each other from the leading edge")
        func leadingItems() {
            show(subtitle: "3 references")

            let buttonRect = alignmentRect(of: headerView.disclosureButton)
            let iconRect = alignmentRect(of: headerView.iconView)
            let titleRect = alignmentRect(of: headerView.titleLabel)
            let subtitleRect = alignmentRect(of: headerView.subtitleLabel)
            #expect(buttonRect.minX == 10)
            #expect(buttonRect.width > 0)
            #expect(iconRect.size == NSSize(width: 18, height: 18))
            #expect(iconRect.minX == buttonRect.maxX + 2)
            #expect(titleRect.minX == iconRect.maxX + 3)
            #expect(subtitleRect.minX == titleRect.maxX + 10)
            #expect(titleRect.width == headerView.titleLabel.intrinsicContentSize.width)
            #expect(subtitleRect.width == headerView.subtitleLabel.intrinsicContentSize.width)
        }

        @Test("Everything is centered vertically, to the nearest pixel")
        func verticalCentering() {
            show(subtitle: "3 references", controls: [makeControl(width: 40)])

            for view in [
                headerView.disclosureButton,
                headerView.iconView,
                headerView.titleLabel,
                headerView.subtitleLabel,
                headerView.controlsView,
            ] {
                #expect(abs(alignmentRect(of: view).midY - 18) <= 0.5)
            }
        }

        @Test("Without an icon the title moves up to the button")
        func missingIcon() {
            show()
            let titleMinXWithIcon = alignmentRect(of: headerView.titleLabel).minX
            show(icon: nil)

            let distanceToButton = alignmentRect(of: headerView.titleLabel).minX
                - alignmentRect(of: headerView.disclosureButton).maxX
            #expect(headerView.iconView.isHidden)
            #expect(alignmentRect(of: headerView.titleLabel).minX < titleMinXWithIcon)
            #expect((2 ... 6).contains(distanceToButton))
        }

        @Test("Controls end 10 points before the trailing edge, 4 points apart, as high as the header")
        func controls() {
            let controls = [makeControl(width: 40), makeControl(width: 30)]
            show(controls: controls)

            #expect(headerView.controlsView.frame == NSRect(x: 316, y: 0, width: 74, height: 36))
            #expect(controls.map(\.frame.minX) == [0, 44])
            #expect(controls.map(\.frame.width) == [40, 30])
        }

        @Test("The title moves aside when a control grows")
        func growingControl() {
            let control = NSButton(title: "1", target: nil, action: nil)
            show(title: longText, controls: [control])
            let titleWidthBefore = alignmentRect(of: headerView.titleLabel).width
            let controlWidthBefore = control.frame.width

            control.title = "A much longer title"
            windowHost.layout()

            #expect(control.frame.width > controlWidthBefore)
            #expect(headerView.controlsView.frame.maxX == 390)
            #expect(alignmentRect(of: headerView.titleLabel).width < titleWidthBefore)
        }

        // MARK: Truncation

        @Test("A long subtitle gives way first and fills what the title leaves")
        func longSubtitle() {
            show(subtitle: longText, controls: [makeControl(width: 100)])

            #expect(alignmentRect(of: headerView.titleLabel).width == headerView.titleLabel.intrinsicContentSize.width)
            #expect(alignmentRect(of: headerView.subtitleLabel).maxX == 280)
        }

        @Test("A long title leaves 20 points for the subtitle")
        func longTitleWithSubtitle() {
            show(title: longText, subtitle: longText, controls: [makeControl(width: 100)])

            #expect(alignmentRect(of: headerView.titleLabel).maxX == 250)
            #expect(alignmentRect(of: headerView.subtitleLabel).minX == 260)
            #expect(alignmentRect(of: headerView.subtitleLabel).maxX == 280)
        }

        @Test("A long title without a subtitle takes all the room", arguments: [(100, 280), (0, 390)] as [(CGFloat, CGFloat)])
        func longTitle(controlWidth: CGFloat, expectedMaxX: CGFloat) {
            show(title: longText, controls: controlWidth > 0 ? [makeControl(width: controlWidth)] : [])

            #expect(headerView.subtitleLabel.isHidden)
            #expect(alignmentRect(of: headerView.titleLabel).maxX == expectedMaxX)
        }

        @Test("The title keeps 40 points while the subtitle still gets its 20")
        func minimumWidths() {
            show(title: longText, subtitle: longText)
            // Room for exactly 40 + 10 + 20 points between the start of the title and the margin.
            let width = alignmentRect(of: headerView.titleLabel).minX + 70 + 10
            show(title: longText, subtitle: longText, width: width)

            #expect(alignmentRect(of: headerView.titleLabel).width == 40)
            #expect(!headerView.subtitleLabel.isHidden)
            #expect(alignmentRect(of: headerView.subtitleLabel).width == 20)

            show(title: longText, subtitle: longText, width: width - 1)

            #expect(headerView.subtitleLabel.isHidden)
            #expect(alignmentRect(of: headerView.titleLabel).width == 69)
        }

        @Test("However narrow the header, nothing covers the controls or gets a negative width")
        func veryNarrow() {
            for width in stride(from: CGFloat(200), through: 0, by: -1) {
                show(title: longText, subtitle: longText, controls: [makeControl(width: 60)], width: width)

                for label in [headerView.titleLabel, headerView.subtitleLabel] where !label.isHidden {
                    #expect(alignmentRect(of: label).width > 0, "at a width of \(width)")
                    #expect(
                        alignmentRect(of: label).maxX <= headerView.controlsView.frame.minX - 10,
                        "at a width of \(width)"
                    )
                }
            }
        }

        @Test("Only text that is cut off shows in full under the pointer")
        func expansionToolTips() throws {
            show(title: longText, subtitle: "short")
            #expect(headerView.titleLabel.allowsExpansionToolTips)
            #expect(headerView.subtitleLabel.allowsExpansionToolTips)
            let titleCell = try #require(headerView.titleLabel.cell)
            #expect(!titleCell.expansionFrame(withFrame: headerView.titleLabel.bounds, in: headerView.titleLabel).isEmpty)

            show(title: "short")
            #expect(titleCell.expansionFrame(withFrame: headerView.titleLabel.bounds, in: headerView.titleLabel).isEmpty)
        }

        // MARK: Updating

        @Test("Updating shows the new values")
        func update() {
            show(subtitle: "1 reference", toolTip: "main.c")
            let icon = NSImage(systemSymbolName: "hammer", accessibilityDescription: nil)
            show(title: "start", subtitle: "2 references", icon: icon, toolTip: "start.c", isExpanded: false)

            #expect(headerView.titleLabel.stringValue == "start")
            #expect(headerView.subtitleLabel.stringValue == "2 references")
            #expect(headerView.iconView.image === icon)
            #expect(headerView.toolTip == "start.c")
            #expect(headerView.disclosureButton.state == .off)
        }

        @Test("Updating with the same values does not lay out again")
        func unchangedUpdate() {
            show(subtitle: "3 references", controls: [makeControl(width: 40)])
            #expect(!headerView.needsLayout)

            headerView.update(headerView.configuration)
            #expect(!headerView.needsLayout)

            var configuration = headerView.configuration
            configuration.title = "start"
            headerView.update(configuration)
            #expect(headerView.needsLayout)
        }

        @Test("Replaced controls leave the header")
        func replacedControls() {
            let firstControl = makeControl(width: 40)
            let secondControl = makeControl(width: 30)
            show(controls: [firstControl])
            show(controls: [secondControl])
            #expect(firstControl.superview == nil)
            #expect(headerView.controlsView.frame == NSRect(x: 360, y: 0, width: 30, height: 36))

            show(title: longText)
            #expect(secondControl.superview == nil)
            #expect(alignmentRect(of: headerView.titleLabel).maxX == 390)
        }

        // MARK: Disclosure button

        @Test("A click on the button is reported and leaves its state to the owner", arguments: [true, false])
        func disclosureClick(isExpanded: Bool) {
            show(isExpanded: isExpanded)
            var commandStates: [Bool] = []
            headerView.onDisclosureClick = { commandStates.append($0) }

            // What a click does before it sends the action.
            let button = headerView.disclosureButton
            button.setNextState()
            let wasSent = button.sendAction(button.action, to: button.target)

            #expect(wasSent)
            #expect(commandStates == [false])
            #expect(button.state == (isExpanded ? .on : .off))
        }

        // MARK: Clicks

        @Test("Clicks on the text and on blank space are the title area's, those on the button and controls are not")
        func titleArea() throws {
            let control = NSButton(title: "Open", target: nil, action: nil)
            show(subtitle: "3 references", controls: [control, makeControl(width: 30)])

            func center(of view: NSView) -> NSPoint {
                view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: headerView)
            }
            func hitView(at point: NSPoint) -> NSView? {
                documentView.hitTest(headerView.convert(point, to: documentView.superview))
            }

            let gapBetweenControls = NSPoint(x: headerView.controlsView.frame.minX + control.frame.maxX + 2, y: 18)
            for point in [
                center(of: headerView.titleLabel),
                center(of: headerView.subtitleLabel),
                center(of: headerView.iconView),
                NSPoint(x: 250, y: 18),
                NSPoint(x: 1, y: 1),
                gapBetweenControls,
            ] {
                #expect(headerView.isTitleArea(at: point), "at \(point)")
                #expect(hitView(at: point) === headerView, "at \(point)")
            }

            #expect(!headerView.isTitleArea(at: center(of: headerView.disclosureButton)))
            #expect(hitView(at: center(of: headerView.disclosureButton)) === headerView.disclosureButton)
            #expect(!headerView.isTitleArea(at: center(of: control)))
            #expect(hitView(at: center(of: control)) === control)
            #expect(!headerView.isTitleArea(at: NSPoint(x: 100, y: 40)))
        }

        @Test("Clicks on the title area reach the document view")
        func clicksPassThrough() throws {
            show()
            headerView.mouseDown(with: try mouseDownEvent())
            #expect(documentView.mouseDownCount == 1)
        }

        // MARK: Floating

        @Test("Floating puts the page's color under the card's, over the whole header")
        func floatingBackground() throws {
            show()
            #expect(headerView.backgroundColor == nil)
            #expect(headerView.floatingFillView == nil)

            headerView.floatingBackground = .init(pageColor: .white, cardColor: .quaternarySystemFill)
            windowHost.layout()

            let fillView = try #require(headerView.floatingFillView)
            #expect(headerView.backgroundColor == .white)
            #expect(fillView.backgroundColor == .quaternarySystemFill)
            #expect(fillView.frame == headerView.bounds)
            #expect(headerView.subviews.first === fillView)
            #expect(headerView.cornerRadius == 0)
            #expect(headerView.isTitleArea(at: NSPoint(x: 300, y: 18)))

            headerView.floatingBackground = nil
            #expect(headerView.backgroundColor == nil)
            #expect(headerView.floatingFillView == nil)
            #expect(fillView.superview == nil)
        }

        // MARK: Accessibility

        /// What VoiceOver finds in the header.
        private var accessibilityElements: [any NSAccessibilityProtocol] {
            NSAccessibility.unignoredChildren(from: headerView.accessibilityChildren() ?? [])
                .compactMap { $0 as? any NSAccessibilityProtocol }
        }

        @Test("The button says what it does and to which card")
        func disclosureButtonLabel() throws {
            show(title: "main", isExpanded: true)
            #expect(try #require(accessibilityElements.first).accessibilityLabel() == "Collapse main")
            show(title: "start", isExpanded: false)
            #expect(try #require(accessibilityElements.first).accessibilityLabel() == "Expand start")
        }

        @Test("A floating header does not read the card's title once more")
        func floatingAccessibility() {
            show(subtitle: "3 references")
            #expect(accessibilityElements.map { $0.accessibilityValue() as? String } == [nil, "main", "3 references"])

            headerView.floatingBackground = .init(pageColor: .white, cardColor: .quaternarySystemFill)
            #expect(accessibilityElements.map { $0.accessibilityValue() as? String } == [nil, "3 references"])
        }
    }

    // MARK: - Card

    @Suite("Card")
    @MainActor
    struct Card {
        private let windowHost = TestWindowHost()
        private let documentView = DocumentView()
        private let cardView = ExhibitCardView()

        init() {
            windowHost.host(documentView)
            documentView.addSubview(cardView)
            cardView.frame = NSRect(x: 10, y: 10, width: 400, height: 145)
            cardView.update(.init(title: "main", isExpanded: true))
        }

        @Test("The platter fills the card and the header its top 36 points")
        func platterAndHeader() {
            windowHost.layout()

            #expect(cardView.platterView.frame == NSRect(x: 0, y: 0, width: 400, height: 145))
            #expect(cardView.platterView.cornerRadius == 18)
            #expect(cardView.platterView.cornerCurve == .continuous)
            #expect(cardView.platterView.backgroundColor == .quaternarySystemFill)
            #expect(cardView.headerView.frame == NSRect(x: 0, y: 0, width: 400, height: 36))
        }

        @Test("The content lies under the header, 9 points inside the card, clipped to round corners")
        func content() throws {
            let contentView = NSView()
            cardView.contentView = contentView
            windowHost.layout()

            let containerView = try #require(cardView.contentContainerView)
            #expect(containerView.frame == NSRect(x: 9, y: 36, width: 382, height: 100))
            #expect(containerView.cornerRadius == 13)
            #expect(containerView.cornerCurve == .continuous)
            #expect(containerView.clipsToBounds)
            #expect(contentView.superview === containerView)
            #expect(contentView.frame == containerView.bounds)
            #expect(cardView.subviews == [cardView.platterView, containerView, cardView.headerView])

            cardView.frame.size = NSSize(width: 500, height: 345)
            windowHost.layout()
            #expect(containerView.frame == NSRect(x: 9, y: 36, width: 482, height: 300))
            #expect(contentView.frame == containerView.bounds)
        }

        @Test("Content that makes itself lower than its room stays under the header")
        func contentThatSizesItself() {
            let contentView = NSView()
            cardView.contentView = contentView
            windowHost.layout()

            contentView.setFrameSize(NSSize(width: 382, height: 40))

            #expect(contentView.convert(contentView.bounds, to: cardView).minY == 36)
        }

        @Test("Replacing the content removes the old one and keeps the container")
        func replacedContent() {
            let firstView = NSView()
            let secondView = NSView()
            cardView.contentView = firstView
            let containerView = cardView.contentContainerView
            cardView.contentView = secondView
            windowHost.layout()

            #expect(firstView.superview == nil)
            #expect(cardView.contentContainerView === containerView)
            #expect(containerView?.subviews == [secondView])
            #expect(secondView.frame == containerView?.bounds)
        }

        @Test("A collapsed card has no content container")
        func collapsed() {
            let contentView = NSView()
            cardView.contentView = contentView
            cardView.update(.init(title: "main", isExpanded: false))
            cardView.frame.size.height = 36
            windowHost.layout()

            #expect(cardView.contentContainerView == nil)
            #expect(cardView.contentView == nil)
            #expect(contentView.superview == nil)
            #expect(cardView.subviews == [cardView.platterView, cardView.headerView])
            #expect(cardView.platterView.frame.height == 36)
        }

        @Test("The selection ring lies 2 points outside a card that does not clip it")
        func selectionRing() throws {
            #expect(cardView.selectionRingLayer.isHidden)
            cardView.selection = .emphasized
            windowHost.layout()

            let ringLayer = cardView.selectionRingLayer
            #expect(!ringLayer.isHidden)
            #expect(ringLayer.superlayer === cardView.layer)
            #expect(ringLayer.frame == CGRect(x: -2, y: -2, width: 404, height: 149))
            #expect(ringLayer.borderWidth == 2)
            #expect(ringLayer.cornerRadius == 20)
            #expect(ringLayer.cornerCurve == .continuous)
            #expect(!cardView.clipsToBounds)
            #expect(try !#require(cardView.layer).masksToBounds)
            #expect(cardView.cornerRadius == 0)

            cardView.frame.size.height = 36
            windowHost.layout()
            #expect(ringLayer.frame == CGRect(x: -2, y: -2, width: 404, height: 40))

            cardView.selection = .none
            #expect(ringLayer.isHidden)
        }

        @Test("The ring is lighter when the keyboard goes elsewhere, and follows the appearance")
        func selectionRingColor() throws {
            for appearanceName in [NSAppearance.Name.aqua, .darkAqua] {
                let appearance = try #require(NSAppearance(named: appearanceName))
                windowHost.window.appearance = appearance
                windowHost.window.displayIfNeeded()

                cardView.selection = .emphasized
                #expect(
                    cardView.selectionRingLayer.borderColor
                        == resolvedColor(.selectedContentBackgroundColor, in: appearance)
                )
                cardView.selection = .unemphasized
                #expect(cardView.selectionRingLayer.borderColor?.alpha == 0.34)
            }
        }

        @Test("A ring that is already there changes its color with the appearance")
        func appearanceChange() throws {
            let darkAppearance = try #require(NSAppearance(named: .darkAqua))
            let lightAppearance = try #require(NSAppearance(named: .aqua))
            let lightColor = resolvedColor(.selectedContentBackgroundColor, in: lightAppearance)
            let darkColor = resolvedColor(.selectedContentBackgroundColor, in: darkAppearance)
            try #require(lightColor != darkColor)
            cardView.selection = .emphasized
            #expect(cardView.selectionRingLayer.borderColor == lightColor)

            windowHost.window.appearance = darkAppearance
            cardView.displayIfNeeded()

            #expect(cardView.selectionRingLayer.borderColor == darkColor)
        }

        @Test("While its header floats, the card keeps the room for it")
        func floatingHeader() {
            cardView.contentView = NSView()
            cardView.isHeaderFloating = true
            windowHost.layout()

            #expect(cardView.headerView.isHidden)
            #expect(cardView.headerView.frame == NSRect(x: 0, y: 0, width: 400, height: 36))
            #expect(cardView.contentContainerView?.frame.minY == 36)
            #expect(!cardView.headerView.isTitleArea(at: NSPoint(x: 300, y: 18)))

            cardView.isHeaderFloating = false
            #expect(!cardView.headerView.isHidden)
        }

        @Test("VoiceOver reads the card as a group named after its title")
        func accessibility() {
            #expect(cardView.isAccessibilityElement())
            #expect(cardView.accessibilityRole() == .group)
            #expect(cardView.accessibilityLabel() == "main")
            let disclosureLabels = NSAccessibility.unignoredChildren(from: cardView.accessibilityChildren() ?? [])
                .compactMap { ($0 as? any NSAccessibilityProtocol)?.accessibilityLabel() }
            #expect(disclosureLabels.contains("Collapse main"))
            cardView.update(.init(title: "start", isExpanded: true))
            #expect(cardView.accessibilityLabel() == "start")
        }
    }
}

// MARK: - Page

/// Content that reports a height the test sets, and records what happens to it.
private class ContentViewController: NSViewController {
    private(set) var lifecycleEvents: [String] = []

    init(height: CGFloat = 0) {
        super.init(nibName: nil, bundle: nil)
        preferredContentSize.height = height
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        view = NSView()
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        lifecycleEvents.append("willAppear")
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        lifecycleEvents.append("didAppear")
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        lifecycleEvents.append("willDisappear")
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        lifecycleEvents.append("didDisappear")
    }
}

/// Content whose height follows from the size it was last laid out in, as that of wrapped text does.
private final class SizeDependentContentViewController: ContentViewController {
    private let heightForSize: (NSSize) -> CGFloat
    private(set) var layoutCount = 0

    init(heightForSize: @escaping (NSSize) -> CGFloat) {
        self.heightForSize = heightForSize
        super.init()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        layoutCount += 1
        // Ends a loop, so that it shows as a failure instead of a hang.
        guard layoutCount < 200 else { return }
        preferredContentSize.height = heightForSize(view.frame.size)
    }
}

/// Content that scrolls the page when it is first laid out, as a text view does to show its selection.
private final class ScrollingContentViewController: ContentViewController {
    private var targetPosition: CGFloat?

    init(targetPosition: CGFloat) {
        super.init()
        self.targetPosition = targetPosition
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        guard let targetPosition else { return }
        self.targetPosition = nil
        view.enclosingScrollView?.contentView.scroll(to: NSPoint(x: 0, y: targetPosition))
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Content that records which part of it the gallery says is on screen, and may answer with a height.
private final class VisibleRectObservingContentViewController: ContentViewController, ExhibitVisibleRectObserving {
    var visibleRects: [NSRect] = []
    private let isFlipped: Bool
    private let heightForVisibleRect: ((NSRect) -> CGFloat)?

    init(height: CGFloat = 0, isFlipped: Bool = true, heightForVisibleRect: ((NSRect) -> CGFloat)? = nil) {
        self.isFlipped = isFlipped
        self.heightForVisibleRect = heightForVisibleRect
        super.init(height: height)
    }

    override func loadView() {
        view = isFlipped ? FlippedView() : NSView()
    }

    func exhibitVisibleRectDidChange(_ visibleRect: NSRect) {
        visibleRects.append(visibleRect)
        // Ends a loop, so that it shows as a failure instead of a hang.
        guard let heightForVisibleRect, visibleRects.count < 200 else { return }
        preferredContentSize.height = heightForVisibleRect(visibleRect)
    }
}

/// Content that is a text view, as high as the card makes it and without a scroll view of its own.
private final class TextContentViewController: NSViewController {
    let textView = NSTextView(usingTextLayoutManager: true)

    init(text: String) {
        super.init(nibName: nil, bundle: nil)
        textView.isVerticallyResizable = false
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.string = text
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        view = textView
    }

    /// How many lines there are, and how many of them are laid out. Asking lays out none.
    func lineCounts() throws -> (total: Int, laidOut: Int) {
        let textLayoutManager = try #require(textView.textLayoutManager)
        var counts = (total: 0, laidOut: 0)
        textLayoutManager.enumerateTextLayoutFragments(from: nil, options: []) { textLayoutFragment in
            counts.total += 1
            if textLayoutFragment.state == .layoutAvailable {
                counts.laidOut += 1
            }
            return true
        }
        return counts
    }
}

private final class FocusableView: NSView {
    override var acceptsFirstResponder: Bool { true }
}

extension ExhibitGalleryTests {
    @Suite("Page")
    @MainActor
    struct Page {
        /// The exhibits a gallery asked for content and header controls, in order.
        private final class ContentLog {
            private(set) var identifiers: [Int] = []
            private(set) var headerControlIdentifiers: [Int] = []

            func recordContent(_ identifier: Int) { identifiers.append(identifier) }
            func recordHeaderControls(_ identifier: Int) { headerControlIdentifiers.append(identifier) }
        }

        private let windowHost = TestWindowHost()
        private let gallery = ExhibitGalleryViewController<Int>()
        private let contentLog = ContentLog()

        private var clipView: NSClipView { gallery.scrollView.contentView }
        private var documentView: ExhibitGalleryDocumentView { gallery.documentView }

        private func showGallery(width: CGFloat = 420, height: CGFloat = 500) {
            windowHost.window.contentViewController = gallery
            resize(width: width, height: height)
        }

        private func resize(width: CGFloat, height: CGFloat) {
            windowHost.window.setContentSize(NSSize(width: width, height: height))
            windowHost.layout()
        }

        /// Runs what waits for the next turn of the run loop: a layout after the last one, and the
        /// report of a height that changed outside of a layout.
        private func settle(turnCount: Int = 10) {
            for _ in 0 ..< turnCount {
                windowHost.drainMainRunLoop(cycles: 1)
                windowHost.layout()
            }
        }

        private func scroll(to y: CGFloat) {
            clipView.scroll(to: NSPoint(x: 0, y: y))
            gallery.scrollView.reflectScrolledClipView(clipView)
            windowHost.layout()
        }

        /// Its title is its identifier.
        private func exhibit(
            _ identifier: Int,
            isInitiallyExpanded: Bool = true,
            estimatedContentHeight: CGFloat = 400,
            makeContent: @escaping @MainActor () -> NSViewController = { ContentViewController() }
        ) -> Exhibit<Int> {
            Exhibit(
                id: identifier,
                title: "\(identifier)",
                isInitiallyExpanded: isInitiallyExpanded,
                estimatedContentHeight: estimatedContentHeight,
                makeHeaderControls: { [contentLog] in
                    contentLog.recordHeaderControls(identifier)
                    return []
                },
                makeContentViewController: { [contentLog] in
                    contentLog.recordContent(identifier)
                    return makeContent()
                }
            )
        }

        private func exhibits(_ identifiers: Range<Int>, estimatedContentHeight: CGFloat = 400) -> [Exhibit<Int>] {
            identifiers.map { exhibit($0, estimatedContentHeight: estimatedContentHeight) }
        }

        private var cardViews: [ExhibitCardView] {
            documentView.subviews.compactMap { $0 as? ExhibitCardView }.sorted { $0.frame.minY < $1.frame.minY }
        }

        private var cardTitles: [String] {
            cardViews.map(\.headerView.configuration.title)
        }

        private func cardView(_ identifier: Int) throws -> ExhibitCardView {
            try #require(cardViews.first { $0.headerView.configuration.title == "\(identifier)" })
        }

        private func clickDisclosureButton(ofCard identifier: Int) throws {
            let button = try cardView(identifier).headerView.disclosureButton
            #expect(button.sendAction(button.action, to: button.target))
            windowHost.layout()
        }

        // MARK: Placement

        @Test("Cards follow each other down the page, as wide as the page allows")
        func placement() throws {
            gallery.exhibits = [
                exhibit(0, isInitiallyExpanded: false),
                exhibit(1, estimatedContentHeight: 100),
                exhibit(2, estimatedContentHeight: 800),
            ]
            showGallery()

            let cardWidth = clipView.bounds.width - 20
            #expect(try cardView(0).frame == NSRect(x: 10, y: 10, width: cardWidth, height: 36))
            #expect(try cardView(1).frame == NSRect(x: 10, y: 60, width: cardWidth, height: 145))
            #expect(try cardView(2).frame == NSRect(x: 10, y: 219, width: cardWidth, height: 845))
            #expect(documentView.frame == NSRect(x: 0, y: 0, width: clipView.bounds.width, height: 1078))
            #expect(gallery.scrollView.hasVerticalScroller)
            #expect(!gallery.scrollView.hasHorizontalScroller)
        }

        @Test("A short page fills the viewport, before and after a resize")
        func shortPage() throws {
            gallery.exhibits = [exhibit(0, estimatedContentHeight: 100)]
            showGallery()
            #expect(documentView.frame.size == clipView.bounds.size)

            resize(width: 600, height: 700)
            #expect(clipView.bounds.height == 700)
            #expect(documentView.frame.size == clipView.bounds.size)
            #expect(try cardView(0).frame.width == clipView.bounds.width - 20)
            #expect(try cardView(0).contentView?.frame.width == clipView.bounds.width - 38)
        }

        @Test("Cards make room for a scroller that takes some of the width, as soon as it is there")
        func scrollerBesideThePage() throws {
            gallery.scrollView.scrollerStyle = .legacy
            gallery.exhibits = exhibits(0 ..< 3)
            gallery.setAllExpanded(false)
            showGallery()
            try #require(gallery.scrollView.scrollerStyle == .legacy)
            #expect(clipView.bounds.width == 420)
            #expect(try cardView(0).frame.width == 400)

            gallery.setAllExpanded(true)
            gallery.view.layoutSubtreeIfNeeded()
            #expect(clipView.bounds.width < 420)
            #expect(documentView.frame.width == clipView.bounds.width)
            #expect(try cardView(0).frame.width == clipView.bounds.width - 20)
        }

        @Test("A gallery squeezed to nothing keeps its cards and heights for when it has room again")
        func collapsedPane() throws {
            let content = SizeDependentContentViewController { $0.width < 100 ? 900 : 60 }
            gallery.exhibits = [exhibit(0) { content }]
            showGallery()
            #expect(try cardView(0).frame.height == 105)

            gallery.view.setFrameSize(.zero)
            settle(turnCount: 2)
            let layoutComputationCount = gallery.layoutComputationCount
            gallery.view.setFrameSize(NSSize(width: 420, height: 500))
            settle(turnCount: 2)

            #expect(gallery.contentViewController(for: 0) === content)
            #expect(try cardView(0).frame.height == 105)
            #expect(gallery.layoutComputationCount == layoutComputationCount)
        }

        @Test("Under a toolbar the page starts below it")
        func contentUnderToolbar() throws {
            windowHost.window.styleMask.insert(.fullSizeContentView)
            windowHost.window.toolbar = NSToolbar(identifier: "ExhibitGalleryTests")
            gallery.exhibits = [exhibit(0, estimatedContentHeight: 100)]
            showGallery()
            windowHost.layout()

            let topInset = gallery.scrollView.contentInsets.top
            try #require(topInset > 0)
            #expect(clipView.bounds.minY == -topInset)
            #expect(documentView.frame.height == clipView.bounds.height - topInset)

            // The room for the toolbar goes, and with it the inset.
            windowHost.window.toolbar = nil
            windowHost.window.styleMask.remove(.fullSizeContentView)
            resize(width: 420, height: 500)
            #expect(gallery.scrollView.contentInsets.top == 0)
            #expect(clipView.bounds.minY == 0)
            #expect(documentView.frame.height == clipView.bounds.height)
        }

        @Test("Collapsing cards at the bottom does not leave the viewport past the end of the page")
        func shrinkingPage() {
            gallery.exhibits = exhibits(0 ..< 10)
            showGallery()
            scroll(to: 4000)
            #expect(clipView.bounds.minY == 4000)

            gallery.setAllExpanded(false)
            windowHost.layout()

            // 10 cards of 36, 9 gaps of 14 and the margins make 510.
            #expect(documentView.frame.height == 510)
            #expect(clipView.bounds.minY == 10)
            #expect(cardTitles == (0 ..< 10).map(String.init))
        }

        @Test("Accessibility finds a list of the cards in page order")
        func accessibility() {
            gallery.exhibits = exhibits(0 ..< 20)
            showGallery()
            scroll(to: 4600)
            scroll(to: 4000)

            #expect(documentView.isAccessibilityElement())
            #expect(documentView.accessibilityRole() == .list)
            let labels = (documentView.accessibilityChildren() ?? [])
                .compactMap { ($0 as? any NSAccessibilityProtocol)?.accessibilityLabel() }
            #expect(labels == cardTitles)
            #expect(labels.count > 2)
        }

        @Test("The page and its cards take the colors they are given, cards made later too")
        func colors() throws {
            gallery.exhibits = exhibits(0 ..< 10)
            showGallery()
            #expect(gallery.scrollView.backgroundColor == .textBackgroundColor)
            #expect(try cardView(0).platterView.backgroundColor == .quaternarySystemFill)

            gallery.backgroundColor = .windowBackgroundColor
            gallery.cardBackgroundColor = .systemBrown
            scroll(to: 4000)

            #expect(gallery.scrollView.backgroundColor == .windowBackgroundColor)
            #expect(try cardView(0).platterView.backgroundColor == .systemBrown)
            #expect(try cardView(8).platterView.backgroundColor == .systemBrown)
        }

        // MARK: Which cards there are

        @Test("Only cards on screen get content, and collapsed ones none")
        func visibleContent() {
            gallery.exhibits = [exhibit(0), exhibit(1, isInitiallyExpanded: false)] + exhibits(2 ..< 100)
            showGallery()

            // The third card starts at 519, below the viewport.
            #expect(cardTitles == ["0", "1"])
            #expect(contentLog.identifiers == [0])
            #expect(gallery.contentViewController(for: 0) != nil)
            #expect(gallery.contentViewController(for: 1) == nil)
            #expect(gallery.contentViewController(for: 2) == nil)
            #expect(gallery.children.count == 1)
        }

        @Test("The 5 cards nearest to the viewport stay when they scroll out")
        func retainedCards() {
            gallery.exhibits = exhibits(0 ..< 100)
            showGallery()
            // Cards are 459 apart; the viewport shows two of them here, the next three show it whole.
            for index in 0 ... 20 {
                scroll(to: CGFloat(index) * 459)
            }
            #expect(cardTitles == ["15", "16", "17", "18", "19", "20", "21"])
            #expect(gallery.children.count == 7)

            // Far away, all of these are off screen; the nearest are the last ones.
            scroll(to: 60 * 459)
            #expect(cardTitles == ["17", "18", "19", "20", "21", "60", "61"])
            #expect(Set(gallery.children.map(ObjectIdentifier.init)).count == 7)
        }

        @Test("The card with the keyboard focus stays, and is not one of the 5", arguments: [true, false])
        func focusedCard(isFocusInContent: Bool) throws {
            let focusableView = FocusableView()
            var focusedExhibit = exhibit(0) {
                let content = ContentViewController()
                if isFocusInContent {
                    content.view.addSubview(focusableView)
                }
                return content
            }
            if !isFocusInContent {
                focusedExhibit.makeHeaderControls = { [focusableView] }
            }
            gallery.exhibits = [focusedExhibit] + exhibits(1 ..< 100)
            showGallery()
            let content = try #require(gallery.contentViewController(for: 0))
            #expect(windowHost.window.makeFirstResponder(focusableView))

            for index in 0 ... 20 {
                scroll(to: CGFloat(index) * 459)
            }
            #expect(cardTitles == ["0", "15", "16", "17", "18", "19", "20", "21"])
            #expect(gallery.contentViewController(for: 0) === content)
            #expect(windowHost.window.firstResponder === focusableView)

            #expect(windowHost.window.makeFirstResponder(nil))
            scroll(to: 21 * 459)
            #expect(!cardTitles.contains("0"))
            #expect(gallery.contentViewController(for: 0) == nil)
            #expect(content.parent == nil)
        }

        @Test("Scrolling a page of thousands of cards makes few cards and does not lay out all of them again")
        func scrollingLongPage() {
            gallery.exhibits = exhibits(0 ..< 5000)
            showGallery()
            let layoutComputationCount = gallery.layoutComputationCount
            #expect(contentLog.headerControlIdentifiers == [0, 1])

            scroll(to: 1000 * 459)
            scroll(to: 1000 * 459 + 1)
            scroll(to: 1000 * 459)

            #expect(contentLog.headerControlIdentifiers == [0, 1, 1000, 1001])
            #expect(contentLog.identifiers == [0, 1, 1000, 1001])
            #expect(gallery.layoutComputationCount == layoutComputationCount)
        }

        // MARK: New exhibits

        @Test("An exhibit that stays keeps its content and state, and its header follows the new values")
        func updatedExhibits() throws {
            gallery.exhibits = exhibits(0 ..< 3, estimatedContentHeight: 50)
            showGallery()
            gallery.setExpanded(false, for: 1)
            windowHost.layout()
            let content = try #require(gallery.contentViewController(for: 0))
            let card = try cardView(0)

            var updatedExhibit = exhibit(0)
            updatedExhibit.title = "main"
            updatedExhibit.subtitle = "3 references"
            updatedExhibit.toolTip = "0x100004A10"
            updatedExhibit.icon = NSImage(systemSymbolName: "function", accessibilityDescription: nil)
            gallery.exhibits = [exhibit(3), exhibit(1), updatedExhibit]
            windowHost.layout()

            #expect(cardTitles == ["3", "1", "main"])
            #expect(cardViews.last === card)
            #expect(card.headerView.subtitleLabel.stringValue == "3 references")
            #expect(card.headerView.toolTip == "0x100004A10")
            #expect(card.headerView.iconView.image === updatedExhibit.icon)
            #expect(gallery.contentViewController(for: 0) === content)
            #expect(!gallery.isExpanded(1))
            #expect(contentLog.identifiers == [0, 1, 2, 3])
            #expect(contentLog.headerControlIdentifiers == [0, 1, 2, 3])
        }

        @Test("A removed exhibit takes its card and its content with it")
        func removedExhibits() throws {
            weak var removedContent: NSViewController?
            weak var removedCard: ExhibitCardView?
            try autoreleasepool {
                gallery.exhibits = exhibits(0 ..< 2, estimatedContentHeight: 50)
                showGallery()
                removedContent = gallery.contentViewController(for: 0)
                removedCard = try cardView(0)
                #expect(removedContent?.parent === gallery)

                gallery.exhibits = [exhibit(1)]
                #expect(gallery.contentViewController(for: 0) == nil)
                #expect(gallery.children.count == 1)
                windowHost.layout()
            }
            #expect(cardTitles == ["1"])
            #expect(try cardView(1).frame.minY == 10)
            #expect(removedContent == nil)
            #expect(removedCard == nil)
        }

        @Test("Of exhibits with the same identifier the first counts")
        func duplicateIdentifiers() {
            var duplicate = exhibit(1)
            duplicate.title = "duplicate"
            let uniqueExhibits = ExhibitGalleryViewController.removingDuplicates(
                from: [exhibit(1), exhibit(2), duplicate, exhibit(3), exhibit(2)]
            )
            #expect(uniqueExhibits.map(\.title) == ["1", "2", "3"])
        }

        // MARK: Content

        @Test("Content becomes a child and hears when it appears and disappears")
        func contentLifecycle() throws {
            let content = ContentViewController(height: 50)
            gallery.exhibits = [exhibit(0) { content }]
            showGallery()
            windowHost.window.orderBack(nil)
            defer { windowHost.window.orderOut(nil) }
            windowHost.layout()

            #expect(content.parent === gallery)
            #expect(try cardView(0).contentView === content.view)
            #expect(content.lifecycleEvents == ["willAppear", "didAppear"])

            gallery.setExpanded(false, for: 0)
            #expect(content.parent == nil)
            #expect(content.view.superview == nil)
            #expect(try cardView(0).contentContainerView == nil)
            #expect(content.lifecycleEvents == ["willAppear", "didAppear", "willDisappear", "didDisappear"])
        }

        @Test("Expanded again, a card gets new content at the height of the old one")
        func expandingAgain() throws {
            var heights: [CGFloat] = [120, 0]
            gallery.exhibits = [exhibit(0) { ContentViewController(height: heights.removeFirst()) }]
            showGallery()
            let firstContent = try #require(gallery.contentViewController(for: 0))
            #expect(try cardView(0).frame.height == 165)

            gallery.setExpanded(false, for: 0)
            windowHost.layout()
            #expect(try cardView(0).frame.height == 36)
            #expect(contentLog.identifiers == [0])

            gallery.setExpanded(true, for: 0)
            windowHost.layout()
            let secondContent = try #require(gallery.contentViewController(for: 0))
            #expect(secondContent !== firstContent)
            #expect(try cardView(0).frame.height == 165)
        }

        @Test("Reloading makes new content at the height of the old one, once the card shows")
        func reloading() throws {
            var heights: [CGFloat] = [120, 0]
            gallery.exhibits = [exhibit(0) { ContentViewController(height: heights.removeFirst()) }]
                + exhibits(1 ..< 20)
            showGallery()
            let firstContent = try #require(gallery.contentViewController(for: 0))

            gallery.reloadContent(of: [0, 10, 99])
            #expect(gallery.contentViewController(for: 0) == nil)
            #expect(firstContent.parent == nil)
            windowHost.layout()

            #expect(gallery.contentViewController(for: 0) != nil)
            #expect(gallery.contentViewController(for: 0) !== firstContent)
            #expect(try cardView(0).frame.height == 165)
            #expect(contentLog.identifiers == [0, 1, 0])
        }

        @Test("An exhibit that goes and comes back has its last height")
        func returningExhibit() throws {
            var heights: [CGFloat] = [120, 0]
            let returningExhibit = exhibit(0) { ContentViewController(height: heights.removeFirst()) }
            gallery.exhibits = [returningExhibit]
            showGallery()
            gallery.exhibits = []
            windowHost.layout()
            #expect(cardViews.isEmpty)
            #expect(gallery.children.isEmpty)

            gallery.exhibits = [returningExhibit]
            windowHost.layout()
            #expect(try cardView(0).frame.height == 165)
        }

        // MARK: Height

        @Test("A height the content has from the start counts in the first layout")
        func initialHeight() throws {
            gallery.exhibits = [exhibit(0) { ContentViewController(height: 100) }, exhibit(1)]
            showGallery()

            #expect(try cardView(0).frame.height == 145)
            #expect(try cardView(0).contentView?.frame.height == 100)
            #expect(try cardView(1).frame.minY == 169)
        }

        @Test("A new height moves the cards below; none leaves the card as it is")
        func changedHeight() throws {
            gallery.exhibits = exhibits(0 ..< 2, estimatedContentHeight: 100)
            showGallery()
            let content = try #require(gallery.contentViewController(for: 0))

            content.preferredContentSize = NSSize(width: 0, height: 150)
            settle(turnCount: 2)
            #expect(try cardView(0).frame.height == 195)
            #expect(try cardView(1).frame.minY == 219)

            for height in [0, -20] as [CGFloat] {
                content.preferredContentSize = NSSize(width: 0, height: height)
                settle(turnCount: 2)
                #expect(try cardView(0).frame.height == 195)
            }

            // Going back to an earlier height is a change like any other once a layout is over.
            content.preferredContentSize = NSSize(width: 0, height: 100)
            settle(turnCount: 2)
            content.preferredContentSize = NSSize(width: 0, height: 150)
            settle(turnCount: 2)
            #expect(try cardView(0).frame.height == 195)
        }

        @Test("Content that needs its width to tell its height is in place after one layout")
        func widthDependentHeight() throws {
            gallery.exhibits = [
                exhibit(0) { SizeDependentContentViewController { $0.width > 450 ? 60 : 90 } },
                exhibit(1),
            ]
            showGallery()
            #expect(try cardView(0).frame.height == 135)

            windowHost.window.setContentSize(NSSize(width: 520, height: 500))
            gallery.view.layoutSubtreeIfNeeded()
            #expect(try cardView(0).frame.height == 105)
            #expect(try cardView(0).contentView?.frame.height == 60)
            #expect(try cardView(1).frame.minY == 129)
        }

        @Test("Cards that turn out lower than estimated make room for more until the viewport is full")
        func fillingTheViewport() {
            gallery.exhibits = (0 ..< 100).map { exhibit($0) { ContentViewController(height: 5) } }
            showGallery()
            settle()

            // Cards are 64 apart from 10 on.
            #expect(cardTitles == (0 ..< 8).map(String.init))
            #expect(cardViews.map(\.frame.minY) == (0 ..< 8).map { 10 + CGFloat($0) * 64 })
        }

        @Test("Content that goes back and forth between two heights is left at one of them")
        func alternatingHeight() throws {
            let content = SizeDependentContentViewController { $0.height == 100 ? 150 : 100 }
            gallery.exhibits = [exhibit(0) { content }, exhibit(1)]
            showGallery()
            settle(turnCount: 20)
            #expect(content.layoutCount < 10)
            #expect([145, 195].contains(try cardView(0).frame.height))

            // Scrolling does not set it off again, and laying out once more ends as well.
            let layoutCount = content.layoutCount
            scroll(to: 20)
            scroll(to: 0)
            documentView.needsLayout = true
            settle()
            #expect(content.layoutCount == layoutCount)
            resize(width: 500, height: 500)
            settle(turnCount: 20)
            #expect(content.layoutCount < layoutCount + 10)
        }

        @Test("Content that asks for more than it got every time does not grow without end")
        func growingHeight() throws {
            let content = SizeDependentContentViewController { $0.height + 1 }
            gallery.exhibits = [exhibit(0, estimatedContentHeight: 100) { content }]
            showGallery()
            settle(turnCount: 50)
            #expect(content.layoutCount < 50)
            #expect(try cardView(0).frame.height < 200)
        }

        // MARK: Visible part

        @Test("Content that asks for it hears which part of it is on screen, from the first layout on")
        func visibleRect() {
            let content = VisibleRectObservingContentViewController(height: 1000)
            gallery.exhibits = [exhibit(0) { content }, exhibit(1)]
            showGallery()
            // Below the page's inset and the header, 10 + 36; as wide as the page but for 10 + 9 on a side.
            #expect(content.visibleRects.last == NSRect(x: 0, y: 0, width: clipView.bounds.width - 38, height: 454))

            content.visibleRects = []
            scroll(to: 100)
            #expect(content.visibleRects.map(\.minY) == [54])
            #expect(content.visibleRects.map(\.maxY) == [554])

            // The last 146 points of it.
            scroll(to: 900)
            #expect(content.visibleRects.map(\.minY) == [54, 854])
            #expect(content.visibleRects.map(\.maxY) == [554, 1000])
        }

        @Test("The visible part is in the coordinates of the content's view, also when they run upward")
        func visibleRectOfUnflippedContent() {
            let content = VisibleRectObservingContentViewController(height: 1000, isFlipped: false)
            gallery.exhibits = [exhibit(0) { content }]
            showGallery()
            #expect(content.visibleRects.last?.minY == 546)
            #expect(content.visibleRects.last?.maxY == 1000)
        }

        @Test("Content that covers more than its room hears only of what the card shows")
        func visibleRectOfOversizedContent() {
            let content = VisibleRectObservingContentViewController(height: 100)
            gallery.exhibits = [exhibit(0) { content }]
            showGallery()

            // 50 points stick out above the room for the content, and 150 below.
            content.view.frame.size.height = 300
            content.view.frame.origin.y = -50
            documentView.needsLayout = true
            windowHost.layout()
            #expect(content.visibleRects.last?.minY == 50)
            #expect(content.visibleRects.last?.maxY == 150)
        }

        @Test("What shows through a toolbar counts as visible")
        func visibleRectUnderToolbar() throws {
            windowHost.window.styleMask.insert(.fullSizeContentView)
            windowHost.window.toolbar = NSToolbar(identifier: "ExhibitGalleryTests")
            let content = VisibleRectObservingContentViewController(height: 2000)
            gallery.exhibits = [exhibit(0) { content }]
            showGallery()
            windowHost.layout()
            try #require(gallery.scrollView.contentInsets.top > 0)

            scroll(to: 200)
            #expect(content.visibleRects.last?.minY == 154)
            #expect(content.visibleRects.last?.height == clipView.bounds.height)
        }

        @Test("Nothing is reported while the visible part stays the same")
        func unchangedVisibleRect() {
            let content = VisibleRectObservingContentViewController(height: 100)
            gallery.exhibits = [exhibit(0) { content }] + exhibits(1 ..< 4)
            showGallery()
            #expect(content.visibleRects.last?.height == 100)

            content.visibleRects = []
            documentView.needsLayout = true
            windowHost.layout()
            // The card moves, and all of its content still shows.
            scroll(to: 20)
            gallery.setExpanded(false, for: 3)
            windowHost.layout()
            #expect(content.visibleRects.isEmpty)
        }

        @Test("Content that scrolls out hears of an empty part once, also when it is dropped at once", arguments: [500, 3000] as [CGFloat])
        func visibleRectOffScreen(y: CGFloat) {
            // Card 0 stays near the viewport at 500, and is not among the 5 nearest at 3000.
            let content = VisibleRectObservingContentViewController(height: 100)
            gallery.exhibits = [exhibit(0) { content }] + exhibits(1 ..< 20)
            showGallery()
            for index in 0 ..< 5 {
                scroll(to: CGFloat(index) * 10)
            }

            content.visibleRects = []
            scroll(to: y)
            scroll(to: y + 20)
            #expect(content.visibleRects == [.zero])
        }

        @Test("A gallery squeezed to nothing shows no part of its content")
        func visibleRectInCollapsedPane() {
            let content = VisibleRectObservingContentViewController(height: 100)
            gallery.exhibits = [exhibit(0) { content }]
            showGallery()
            gallery.view.autoresizingMask = []
            content.visibleRects = []

            gallery.view.setFrameSize(NSSize(width: 0, height: 500))
            windowHost.layout()
            #expect(content.visibleRects == [.zero])
            gallery.view.setFrameSize(NSSize(width: 420, height: 500))
            windowHost.layout()
            #expect(content.visibleRects.last?.height == 100)
        }

        @Test("A height the content reports when it hears of its visible part counts in the same layout")
        func heightFromVisibleRect() throws {
            gallery.exhibits = [
                exhibit(0) { VisibleRectObservingContentViewController { _ in 100 } },
                exhibit(1),
            ]
            windowHost.window.contentViewController = gallery
            windowHost.window.setContentSize(NSSize(width: 420, height: 500))
            gallery.view.layoutSubtreeIfNeeded()
            #expect(try cardView(0).frame.height == 145)
            #expect(try cardView(1).frame.minY == 169)
        }

        @Test(
            "Content that answers every visible part with another height does not go on forever",
            arguments: [{ $0.height == 100 ? 150 : 100 }, { $0.height + 1 }] as [@Sendable (NSRect) -> CGFloat]
        )
        func endlessHeightsFromVisibleRect(heightForVisibleRect: @escaping @Sendable (NSRect) -> CGFloat) {
            let content = VisibleRectObservingContentViewController(height: 100, heightForVisibleRect: heightForVisibleRect)
            gallery.exhibits = [exhibit(0) { content }, exhibit(1)]
            showGallery()
            settle(turnCount: 50)
            #expect(content.visibleRects.count < 30)

            let count = content.visibleRects.count
            settle()
            #expect(content.visibleRects.count == count)
        }

        @Test("Exhibits may change while content hears of its visible part")
        func changingExhibitsFromVisibleRect() {
            var contents: [VisibleRectObservingContentViewController] = []
            gallery.exhibits = (0 ..< 3).map { identifier in
                exhibit(identifier) { [gallery] in
                    let content = VisibleRectObservingContentViewController { _ in
                        gallery.exhibits = []
                        return 50
                    }
                    contents.append(content)
                    return content
                }
            }
            showGallery()
            settle()
            #expect(cardViews.isEmpty)
            #expect(gallery.children.isEmpty)
            #expect(contents.map(\.visibleRects.count).reduce(0, +) == 1)
        }

        @Test("Of 5000 lines in a text view as high as all of them, only those on screen are laid out")
        func longText() throws {
            let text = (1 ... 5000).map { "let value\($0) = \($0)" }.joined(separator: "\n")
            gallery.exhibits = [exhibit(0, estimatedContentHeight: 75000) { TextContentViewController(text: text) }]
            showGallery()
            let content = try #require(gallery.contentViewController(for: 0) as? TextContentViewController)
            #expect(content.textView.frame.height == 75000)

            for y in [0, 37500, 60000] as [CGFloat] {
                scroll(to: y)
                let lineCounts = try content.lineCounts()
                #expect(lineCounts.total == 5000)
                #expect((20 ..< 200).contains(lineCounts.laidOut))
            }
        }

        // MARK: Expansion

        @Test("Expanding and collapsing from code changes the cards without calling back")
        func programmaticExpansion() throws {
            gallery.exhibits = exhibits(0 ..< 3, estimatedContentHeight: 50)
            showGallery()
            var changeCount = 0
            gallery.onExpansionChange = { _, _ in changeCount += 1 }

            gallery.setExpanded(false, for: 1)
            windowHost.layout()
            #expect(!gallery.isExpanded(1))
            #expect(gallery.isExpanded(2))
            #expect(!gallery.isExpanded(99))
            #expect(try cardView(1).frame.height == 36)
            #expect(try cardView(1).headerView.disclosureButton.state == .off)
            #expect(gallery.children.count == 2)

            gallery.setAllExpanded(false)
            windowHost.layout()
            #expect(cardViews.map(\.frame.height) == [36, 36, 36])
            #expect(gallery.children.isEmpty)

            gallery.setAllExpanded(true)
            windowHost.layout()
            #expect(cardViews.map(\.frame.height) == [95, 95, 95])
            #expect(gallery.children.count == 3)
            #expect(changeCount == 0)
        }

        @Test("A click on the disclosure button collapses or expands the card and calls back")
        func disclosureButton() throws {
            gallery.exhibits = exhibits(0 ..< 2, estimatedContentHeight: 50)
            showGallery()
            var changes: [String] = []
            gallery.onExpansionChange = { [gallery] identifiers, isExpanded in
                #expect(identifiers.allSatisfy { gallery.isExpanded($0) == isExpanded })
                changes.append("\(identifiers) \(isExpanded)")
            }

            try clickDisclosureButton(ofCard: 1)
            #expect(try cardView(1).frame.height == 36)
            #expect(gallery.contentViewController(for: 1) == nil)

            try clickDisclosureButton(ofCard: 1)
            #expect(try cardView(1).frame.height == 95)
            #expect(gallery.contentViewController(for: 1) != nil)
            #expect(changes == ["[1] false", "[1] true"])
        }

        @Test("A gallery can be set up before its view loads")
        func beforeLoading() throws {
            gallery.exhibits = exhibits(0 ..< 3, estimatedContentHeight: 50)
            gallery.setAllExpanded(false)
            gallery.setExpanded(true, for: 2)
            gallery.reloadContent(of: [2])
            gallery.backgroundColor = .windowBackgroundColor
            gallery.cardBackgroundColor = .systemBrown
            #expect(gallery.isExpanded(2))
            #expect(!gallery.isExpanded(0))
            #expect(gallery.contentViewController(for: 2) == nil)
            #expect(!gallery.isViewLoaded)
            #expect(contentLog.identifiers.isEmpty)

            showGallery()
            #expect(cardViews.map(\.frame.height) == [36, 36, 95])
            #expect(contentLog.identifiers == [2])
            #expect(try cardView(0).platterView.backgroundColor == .systemBrown)
        }

        // MARK: Floating header

        private var floatingHeaderView: ExhibitHeaderView { gallery.floatingHeaderView }

        /// Of the part of the page that nothing covers.
        private var viewportTop: CGFloat { clipView.bounds.minY + gallery.scrollView.contentInsets.top }

        private var viewportHeight: CGFloat {
            clipView.bounds.height - gallery.scrollView.contentInsets.top - gallery.scrollView.contentInsets.bottom
        }

        /// How far the card's top is below the viewport's.
        private func offset(ofCard identifier: Int) throws -> CGFloat {
            try cardView(identifier).frame.minY - viewportTop
        }

        /// How far the card's middle is from the viewport's.
        private func distanceFromMiddle(ofCard identifier: Int) throws -> CGFloat {
            try cardView(identifier).frame.midY - viewportTop - viewportHeight / 2
        }

        @Test("The header of a card scrolled halfway out floats at the top, in line with the card, and leaves with its end")
        func floatingHeader() throws {
            gallery.exhibits = exhibits(0 ..< 3, estimatedContentHeight: 1000)
            showGallery()
            #expect(floatingHeaderView.isHidden)

            // The first card is at 10–1055, the second starts at 1069.
            let cardWidth = clipView.bounds.width - 20
            for (y, headerY) in [(300, 300), (999, 999), (1019, 999)] as [(CGFloat, CGFloat)] {
                scroll(to: y)
                #expect(!floatingHeaderView.isHidden)
                #expect(floatingHeaderView.configuration.title == "0")
                #expect(
                    floatingHeaderView.convert(floatingHeaderView.bounds, to: documentView)
                        == NSRect(x: 10, y: headerY, width: cardWidth, height: 36)
                )
                #expect(floatingHeaderView.disclosureButton.frame == (try cardView(0).headerView.disclosureButton.frame))
                #expect(cardViews.filter(\.isHeaderFloating).map(\.headerView.configuration.title) == ["0"])
            }

            for y in [1060, 10] as [CGFloat] {
                scroll(to: y)
                #expect(floatingHeaderView.isHidden)
                #expect(cardViews.allSatisfy { !$0.isHeaderFloating })
            }

            scroll(to: 1100)
            #expect(floatingHeaderView.configuration.title == "1")
            #expect(try !cardView(0).isHeaderFloating)
            #expect(try cardView(1).isHeaderFloating)
        }

        @Test("The header of a collapsed card does not float")
        func collapsedCardWithoutFloatingHeader() throws {
            gallery.exhibits = [exhibit(0, isInitiallyExpanded: false)] + exhibits(1 ..< 5)
            showGallery()
            scroll(to: 20)
            #expect(floatingHeaderView.isHidden)
            #expect(try !cardView(0).isHeaderFloating)
        }

        @Test("Under a toolbar the header floats below it")
        func floatingHeaderUnderToolbar() throws {
            windowHost.window.styleMask.insert(.fullSizeContentView)
            windowHost.window.toolbar = NSToolbar(identifier: "ExhibitGalleryTests")
            gallery.exhibits = exhibits(0 ..< 3, estimatedContentHeight: 1000)
            showGallery()
            windowHost.layout()
            let topInset = gallery.scrollView.contentInsets.top
            try #require(topInset > 0)

            // The viewport's top is inside the card, but the clip view's is not yet.
            scroll(to: 9 - topInset + 2)
            #expect(viewportTop == 11)
            #expect(!floatingHeaderView.isHidden)
            scroll(to: 300)
            #expect(floatingHeaderView.convert(floatingHeaderView.bounds, to: gallery.scrollView).minY == topInset)
        }

        @Test("The floating header is opaque and follows the colors and values of its card")
        func floatingHeaderAppearance() throws {
            gallery.exhibits = exhibits(0 ..< 3)
            showGallery()
            scroll(to: 100)
            #expect(
                floatingHeaderView.floatingBackground
                    == .init(pageColor: .textBackgroundColor, cardColor: .quaternarySystemFill)
            )

            gallery.backgroundColor = .windowBackgroundColor
            gallery.cardBackgroundColor = .systemBrown
            #expect(
                floatingHeaderView.floatingBackground
                    == .init(pageColor: .windowBackgroundColor, cardColor: .systemBrown)
            )

            var updatedExhibit = exhibit(0)
            updatedExhibit.title = "main"
            updatedExhibit.subtitle = "3 references"
            updatedExhibit.toolTip = "0x100004A10"
            gallery.exhibits[0] = updatedExhibit
            windowHost.layout()
            #expect(floatingHeaderView.configuration.title == "main")
            #expect(floatingHeaderView.configuration.subtitle == "3 references")
            #expect(floatingHeaderView.toolTip == "0x100004A10")
        }

        @Test("Clicks on the floating header reach its button and controls, others the page")
        func clicksOnFloatingHeader() throws {
            var floatingExhibit = exhibit(0)
            floatingExhibit.makeHeaderControls = { [makeControl(width: 20)] }
            gallery.exhibits = [floatingExhibit] + exhibits(1 ..< 3)
            showGallery()
            scroll(to: 100)

            func hitView(at point: NSPoint) -> NSView? {
                windowHost.window.contentView?.superview.flatMap { frameView in
                    frameView.hitTest(floatingHeaderView.convert(point, to: frameView.superview))
                }
            }
            let button = floatingHeaderView.disclosureButton
            let control = try #require(floatingHeaderView.configuration.controls.first)
            #expect(hitView(at: NSPoint(x: button.frame.midX, y: button.frame.midY))?.isDescendant(of: button) == true)
            #expect(hitView(at: control.convert(NSPoint(x: 10, y: 10), to: floatingHeaderView)) === control)
            #expect(hitView(at: NSPoint(x: 200, y: 18)) === floatingHeaderView)
            #expect(floatingHeaderView.nextResponder === documentView)
        }

        @Test("A click on the button of the floating header collapses the card, whose top is then where the header was")
        func collapsingFromFloatingHeader() throws {
            gallery.exhibits = exhibits(0 ..< 4, estimatedContentHeight: 1000)
            showGallery()
            var changes: [String] = []
            gallery.onExpansionChange = { changes.append("\($0) \($1)") }
            scroll(to: 1500)
            #expect(floatingHeaderView.configuration.title == "1")

            let button = floatingHeaderView.disclosureButton
            #expect(button.sendAction(button.action, to: button.target))
            windowHost.layout()

            #expect(changes == ["[1] false"])
            #expect(try cardView(1).frame.height == 36)
            #expect(try offset(ofCard: 1) == 0)
            #expect(floatingHeaderView.isHidden)
            #expect(try !cardView(1).isHeaderFloating)

            try clickDisclosureButton(ofCard: 1)
            #expect(try offset(ofCard: 1) == 0)
        }

        @Test("The floating header has controls of its own, made when it moves to another card")
        func floatingHeaderControls() throws {
            var controlsByIdentifier: [Int: [NSView]] = [:]
            gallery.exhibits = (0 ..< 3).map { identifier in
                var exhibit = exhibit(identifier)
                exhibit.makeHeaderControls = {
                    let control = makeControl(width: 20)
                    controlsByIdentifier[identifier, default: []].append(control)
                    return [control]
                }
                return exhibit
            }
            showGallery()
            #expect(controlsByIdentifier[0]?.count == 1)

            // Out and back again, and over the gap between the cards.
            for y in [100, 101, 0, 100, 5, 456, 100] as [CGFloat] {
                scroll(to: y)
            }
            #expect(controlsByIdentifier[0]?.count == 2)
            #expect(try cardView(0).headerView.configuration.controls == controlsByIdentifier[0]?.prefix(1).map { $0 })
            #expect(floatingHeaderView.configuration.controls == controlsByIdentifier[0]?.suffix(1).map { $0 })

            scroll(to: 600)
            #expect(controlsByIdentifier[1]?.count == 2)
            #expect(floatingHeaderView.configuration.controls == controlsByIdentifier[1]?.suffix(1).map { $0 })
            #expect(controlsByIdentifier[0]?.last?.superview == nil)

            gallery.exhibits.removeAll { $0.id == 1 }
            #expect(floatingHeaderView.isHidden)
            #expect(controlsByIdentifier[1]?.last?.superview == nil)
        }

        @Test("VoiceOver finds the button of a floating header once, and the title only on the card")
        func accessibilityOfFloatingHeader() {
            gallery.exhibits = exhibits(0 ..< 3)
            showGallery()
            scroll(to: 100)

            var labels: [String] = []
            var texts: [String] = []
            func visit(_ element: Any) {
                guard let element = element as? any NSAccessibilityProtocol else { return }
                labels.append(element.accessibilityLabel() ?? "")
                if element.accessibilityRole() == .staticText {
                    texts.append(element.accessibilityValue() as? String ?? "")
                }
                NSAccessibility.unignoredChildren(from: element.accessibilityChildren() ?? []).forEach(visit)
            }
            visit(gallery.scrollView)
            #expect(labels.count { $0 == "0" } == 1)
            #expect(labels.count { $0 == "Collapse 0" } == 1)
            #expect(!texts.contains("0"))
            #expect(texts.contains("1"))
        }

        @Test("The page scrolls together with its layout, not ahead of it on another thread")
        func scrollingOnMainThread() {
            // The floating header would lag behind the page.
            #expect(!ExhibitGalleryDocumentView.isCompatibleWithResponsiveScrolling)
        }

        // MARK: Keeping the page in place

        @Test("A click leaves the header it was on in place, whatever else changes with it")
        func headerUnderTheCursor() throws {
            gallery.exhibits = exhibits(0 ..< 20, estimatedContentHeight: 100)
            showGallery()
            // Cards are 159 apart; card 6 is the first on screen.
            scroll(to: 1000)
            gallery.onExpansionChange = { [gallery] _, isExpanded in
                gallery.setExpanded(isExpanded, for: 6)
                gallery.setExpanded(isExpanded, for: 7)
            }
            for _ in 0 ..< 2 {
                let offset = try offset(ofCard: 8)
                #expect(offset > 200)
                try clickDisclosureButton(ofCard: 8)
                #expect(try self.offset(ofCard: 8) == offset)
            }
        }

        @Test("Where the page is too short to keep a card in place, it goes as far as it can")
        func keepingInPlaceOnShortPage() throws {
            gallery.exhibits = [exhibit(0, estimatedContentHeight: 1000), exhibit(1, estimatedContentHeight: 100)]
            showGallery()
            scroll(to: 300)
            let button = floatingHeaderView.disclosureButton
            #expect(button.sendAction(button.action, to: button.target))
            windowHost.layout()
            #expect(viewportTop == 0)
        }

        @Test("What is on screen stays when cards above it change, by code or because of their content")
        func changesAboveTheViewport() throws {
            gallery.exhibits = exhibits(0 ..< 50)
            showGallery()
            let content = try #require(gallery.contentViewController(for: 0))
            scroll(to: 500)
            #expect(try offset(ofCard: 1) == -31)

            content.preferredContentSize.height = 600
            settle(turnCount: 2)
            #expect(try cardView(1).frame.minY == 669)
            #expect(try offset(ofCard: 1) == -31)

            gallery.setExpanded(false, for: 0)
            windowHost.layout()
            #expect(try cardView(1).frame.minY == 60)
            #expect(try offset(ofCard: 1) == -31)

            // Of a card that is collapsed itself, the header stays.
            gallery.setAllExpanded(true)
            windowHost.layout()
            scroll(to: 10 * 459)
            let topIdentifier = try #require(Int(floatingHeaderView.configuration.title))
            gallery.setAllExpanded(false)
            windowHost.layout()
            #expect(try offset(ofCard: topIdentifier) == 0)
        }

        @Test("The card at the top of the viewport stays at its place when its own height changes", arguments: [200, 900] as [CGFloat])
        func changedHeightOfCardAtTheTop(height: CGFloat) throws {
            gallery.exhibits = exhibits(0 ..< 10)
            showGallery()
            scroll(to: 500)
            let content = try #require(gallery.contentViewController(for: 1))
            content.preferredContentSize.height = height
            settle(turnCount: 2)
            #expect(try cardView(1).frame.height == height + 45)
            #expect(try offset(ofCard: 1) == -31)
        }

        @Test("At the very top the page stays there, so that new cards are seen")
        func insertionAtTheTop() throws {
            gallery.exhibits = exhibits(0 ..< 10)
            showGallery()
            gallery.exhibits.insert(exhibit(10), at: 0)
            windowHost.layout()
            #expect(viewportTop == 0)
            #expect(cardTitles.first == "10")

            scroll(to: 500)
            #expect(try offset(ofCard: 0) == -31)
            gallery.exhibits.insert(exhibit(11), at: 0)
            windowHost.layout()
            #expect(try offset(ofCard: 0) == -31)
        }

        @Test("When the card at the top goes away, the next one stays where it is")
        func removalAtTheTop() throws {
            gallery.exhibits = exhibits(0 ..< 10)
            showGallery()
            scroll(to: 500)
            #expect(try offset(ofCard: 2) == 428)
            gallery.exhibits.removeAll { $0.id == 1 }
            windowHost.layout()
            #expect(try offset(ofCard: 2) == 428)
        }

        @Test("Scrolling up into cards lower than estimated moves what was on screen by no more than was scrolled")
        func scrollingUpIntoUnknownHeights() throws {
            gallery.exhibits = (0 ..< 40).map { exhibit($0) { ContentViewController(height: 40) } }
            showGallery()
            scroll(to: 20 * 459)
            for _ in 0 ..< 10 {
                let identifier = try #require(
                    cardViews.first { $0.frame.minY >= viewportTop }.flatMap { Int($0.headerView.configuration.title) }
                )
                let offset = try offset(ofCard: identifier)
                scroll(to: clipView.bounds.minY - 100)
                #expect(try self.offset(ofCard: identifier) == offset + 100)
            }
        }

        @Test("One layout fills the viewport, however much lower than estimated the cards are")
        func fillingTheViewportAtOnce() throws {
            showGallery(height: 900)
            gallery.exhibits = (0 ..< 60).map { exhibit($0) { ContentViewController(height: 40) } }
            gallery.view.layoutSubtreeIfNeeded()

            // Cards are 99 apart from 10 on.
            let visibleCardViews = cardViews.filter { $0.frame.minY < 900 }
            #expect(visibleCardViews.map(\.headerView.configuration.title) == (0 ..< 9).map(String.init))
            #expect(visibleCardViews.map(\.frame.minY) == (0 ..< 9).map { 10 + CGFloat($0) * 99 })
            #expect(visibleCardViews.allSatisfy { $0.contentView?.frame.height == 40 })
        }

        // MARK: Scrolling to a target

        @Test(
            "Scrolling to a card shows all of it, 20 points away from the edges unless the page ends there",
            arguments: [
                // Cards are 145 high and 159 apart; the viewport shows 500 points.
                (0, 10, .minimal, 1265),
                (3000, 10, .minimal, 1580),
                (0, 10, .centered, 1422.5),
                (0, 10, .centeredIfNeeded, 1422.5),
                (1400, 10, .centered, 1422.5),
                // On screen already.
                (1400, 10, .minimal, 1400),
                (1400, 10, .centeredIfNeeded, 1400),
                // At the ends of the page.
                (1400, 0, .minimal, 0),
                (0, 19, .centered, 2690),
            ] as [(CGFloat, Int, ExhibitScrollPlacement, CGFloat)]
        )
        func scrollingToExhibit(
            y: CGFloat,
            identifier: Int,
            placement: ExhibitScrollPlacement,
            expectedY: CGFloat
        ) {
            gallery.exhibits = exhibits(0 ..< 20, estimatedContentHeight: 100)
            showGallery()
            scroll(to: y)
            gallery.scrollToExhibit(identifier, placement: placement)
            windowHost.layout()
            #expect(abs(viewportTop - expectedY) <= 0.5)
        }

        @Test("A target stays put while the heights of the cards become known", arguments: [.centered, .centeredIfNeeded] as [ExhibitScrollPlacement])
        func targetWithChangingHeights(placement: ExhibitScrollPlacement) throws {
            gallery.exhibits = (0 ..< 30).map { exhibit($0) { ContentViewController(height: 40) } }
            showGallery()
            gallery.scrollToExhibit(15, placement: placement)
            windowHost.layout()
            #expect(abs(try distanceFromMiddle(ofCard: 15)) <= 0.5)

            for identifier in 13 ... 15 {
                let content = try #require(gallery.contentViewController(for: identifier))
                content.preferredContentSize.height = 90
                settle(turnCount: 2)
                #expect(abs(try distanceFromMiddle(ofCard: 15)) <= 0.5)
            }

            // A window that changes size is no scrolling by the user.
            resize(width: 600, height: 300)
            #expect(abs(try distanceFromMiddle(ofCard: 15)) <= 0.5)
            resize(width: 420, height: 700)
            #expect(abs(try distanceFromMiddle(ofCard: 15)) <= 0.5)
        }

        @Test("A target shown the shortest way stays on screen, and at its place while it is")
        func minimalTargetWithChangingHeights() throws {
            gallery.exhibits = (0 ..< 30).map { exhibit($0) { ContentViewController(height: 40) } }
            showGallery()
            gallery.scrollToExhibit(15)
            windowHost.layout()
            let offset = try offset(ofCard: 15)
            #expect((20 ... 395).contains(offset))

            try #require(gallery.contentViewController(for: 14)).preferredContentSize.height = 90
            settle(turnCount: 2)
            #expect(try self.offset(ofCard: 15) == offset)

            // Now it needs more room than there is below it.
            try #require(gallery.contentViewController(for: 15)).preferredContentSize.height = 400
            settle(turnCount: 2)
            #expect(try cardView(15).frame.maxY == viewportTop + 480)
        }

        @Test("Scrolling by the user ends the target")
        func targetAfterScrolling() throws {
            gallery.exhibits = exhibits(0 ..< 30, estimatedContentHeight: 100)
            showGallery()
            gallery.scrollToExhibit(15, placement: .centered)
            windowHost.layout()
            scroll(to: clipView.bounds.minY + 60)
            #expect(abs(try distanceFromMiddle(ofCard: 15) + 60) <= 0.5)

            resize(width: 500, height: 500)
            gallery.setExpanded(false, for: 0)
            windowHost.layout()
            #expect(abs(try distanceFromMiddle(ofCard: 15) + 60) <= 0.5)
        }

        @Test("A click on a disclosure button ends the target")
        func targetAfterClick() throws {
            gallery.exhibits = exhibits(0 ..< 30, estimatedContentHeight: 100)
            showGallery()
            gallery.scrollToExhibit(15, placement: .centered)
            windowHost.layout()
            let offset = try offset(ofCard: 14)
            try clickDisclosureButton(ofCard: 14)
            #expect(try self.offset(ofCard: 14) == offset)
        }

        @Test("A target survives the toolbar going away")
        func targetUnderToolbar() throws {
            windowHost.window.styleMask.insert(.fullSizeContentView)
            windowHost.window.toolbar = NSToolbar(identifier: "ExhibitGalleryTests")
            gallery.exhibits = exhibits(0 ..< 30, estimatedContentHeight: 100)
            gallery.scrollToExhibit(15, placement: .centered)
            showGallery()
            windowHost.layout()
            try #require(gallery.scrollView.contentInsets.top > 0)
            #expect(abs(try distanceFromMiddle(ofCard: 15)) <= 0.5)

            windowHost.window.toolbar = nil
            windowHost.window.styleMask.remove(.fullSizeContentView)
            resize(width: 420, height: 500)
            #expect(gallery.scrollView.contentInsets.top == 0)
            #expect(abs(try distanceFromMiddle(ofCard: 15)) <= 0.5)
        }

        @Test(
            "Scrolling to a part of the content keeps it clear of the floating header",
            arguments: [
                // The part is at 3105–3125 of the page.
                (0, .minimal, 2625),
                (3120, .minimal, 3069),
                // On screen, but below the header.
                (3080, .minimal, 3069),
                (3000, .minimal, 3000),
                (0, .centered, 2847),
            ] as [(CGFloat, ExhibitScrollPlacement, CGFloat)],
            [true, false]
        )
        func scrollingToContent(
            scrollCase: (y: CGFloat, placement: ExhibitScrollPlacement, expectedY: CGFloat),
            isFlipped: Bool
        ) {
            gallery.exhibits = (0 ..< 3).map { identifier in
                exhibit(identifier, estimatedContentHeight: 2000) {
                    VisibleRectObservingContentViewController(height: 2000, isFlipped: isFlipped)
                }
            }
            showGallery()
            scroll(to: scrollCase.y)
            gallery.scrollToVisible(
                NSRect(x: 0, y: isFlipped ? 1000 : 980, width: 10, height: 20),
                inExhibit: 1,
                placement: scrollCase.placement
            )
            windowHost.layout()
            #expect(abs(viewportTop - scrollCase.expectedY) <= 0.5)
        }

        @Test("A part of content that turns out higher than estimated is reached in one layout", arguments: [true, false])
        func scrollingToContentOfUnknownHeight(isFlipped: Bool) throws {
            gallery.exhibits = (0 ..< 10).map { identifier in
                exhibit(identifier, isInitiallyExpanded: false, estimatedContentHeight: 200) {
                    VisibleRectObservingContentViewController(height: 3000, isFlipped: isFlipped)
                }
            }
            showGallery()
            var changeCount = 0
            gallery.onExpansionChange = { _, _ in changeCount += 1 }

            gallery.scrollToVisible(NSRect(x: 0, y: isFlipped ? 2500 : 480, width: 10, height: 20), inExhibit: 5)
            gallery.view.layoutSubtreeIfNeeded()

            #expect(gallery.isExpanded(5))
            #expect(changeCount == 0)
            #expect(try cardView(5).frame.height == 3045)
            // The part starts 2536 below the top of the card, and ends at the bottom of the viewport.
            #expect(try offset(ofCard: 5) == 500 - 2556)
        }

        @Test("Whether a part of the content has to be centered is decided by where it really is")
        func centeredIfNeededInContentOfUnknownHeight() throws {
            gallery.exhibits = (0 ..< 5).map { identifier in
                exhibit(identifier, isInitiallyExpanded: false, estimatedContentHeight: 200) {
                    VisibleRectObservingContentViewController(height: 3000)
                }
            }
            showGallery()

            // As high as estimated, the whole card would be on screen.
            gallery.scrollToVisible(
                NSRect(x: 0, y: 2500, width: 10, height: 20),
                inExhibit: 2,
                placement: .centeredIfNeeded
            )
            windowHost.layout()
            // The middle of the part is 2546 below the top of the card, that of the room below its header at 268.
            #expect(try offset(ofCard: 2) == 268 - 2546)
        }

        @Test("End reaches the end of the page, although the last cards are higher than estimated")
        func scrollingToEndOfUnknownHeights() {
            gallery.exhibits = (0 ..< 20).map { identifier in
                exhibit(identifier) { ContentViewController(height: 1000) }
            }
            showGallery()
            documentView.scrollToEndOfDocument(nil)
            windowHost.layout()
            #expect(viewportTop + viewportHeight == documentView.frame.height)
            settle()
            #expect(viewportTop + viewportHeight == documentView.frame.height)

            // It does not follow the page as that grows.
            let previousViewportTop = viewportTop
            gallery.exhibits += exhibits(20 ..< 22)
            windowHost.layout()
            #expect(viewportTop == previousViewportTop)
        }

        @Test(
            "A part of the content that is nowhere is ignored",
            arguments: [
                CGRect(x: 0, y: CGFloat.nan, width: 1, height: 1),
                CGRect(x: 0, y: 0, width: 1, height: CGFloat.nan),
                CGRect.null,
            ]
        )
        func scrollingToRectThatIsNowhere(contentRect: CGRect) {
            gallery.exhibits = (0 ..< 20).map { exhibit($0, isInitiallyExpanded: false) }
            showGallery()
            gallery.scrollToVisible(contentRect, inExhibit: 15)
            windowHost.layout()
            #expect(viewportTop == 0)
            #expect(!gallery.isExpanded(15))
        }

        @Test("A part of the content may be given from its lower corner")
        func scrollingToRectOfNegativeSize() {
            gallery.exhibits = (0 ..< 3).map { identifier in
                exhibit(identifier) { VisibleRectObservingContentViewController(height: 2000) }
            }
            showGallery()
            gallery.scrollToVisible(NSRect(x: 10, y: 1020, width: -10, height: -20), inExhibit: 0)
            windowHost.layout()
            // The part is at 1046–1066 of the page.
            #expect(viewportTop == 566)
        }

        @Test("An unknown target is ignored, and one that is removed is given up")
        func missingTarget() {
            gallery.exhibits = exhibits(0 ..< 20, estimatedContentHeight: 100)
            showGallery()
            gallery.scrollToExhibit(99)
            gallery.scrollToVisible(NSRect(x: 0, y: 50, width: 1, height: 1), inExhibit: 99)
            windowHost.layout()
            #expect(viewportTop == 0)
            #expect(!gallery.isExpanded(99))

            let allExhibits = gallery.exhibits
            gallery.scrollToExhibit(10)
            gallery.exhibits.remove(at: 10)
            windowHost.layout()
            gallery.exhibits = allExhibits
            windowHost.layout()
            #expect(viewportTop == 0)
        }

        // MARK: Hosts that change the page while it is laid out

        @Test(
            "Where content scrolls to while the page is laid out there are cards, also when heights change with it",
            arguments: [100, 300] as [CGFloat]
        )
        func contentThatScrollsWhileLaidOut(height: CGFloat) throws {
            gallery.exhibits = (0 ..< 30).map { identifier in
                exhibit(identifier, estimatedContentHeight: 100) {
                    switch identifier {
                    case 1: ScrollingContentViewController(targetPosition: 2000)
                    case 2: ContentViewController(height: height)
                    default: ContentViewController()
                    }
                }
            }
            showGallery()
            // The card is at 1918 as long as card 2 is as high as estimated.
            #expect(try offset(ofCard: 12) == -82)
            for identifier in 12 ... 15 {
                #expect(gallery.contentViewController(for: identifier) != nil)
            }
        }

        @Test("A card that the host takes away while it makes the controls of its header does not stay on the page")
        func removalWhileMakingHeaderControls() {
            var exhibits = exhibits(0 ..< 3, estimatedContentHeight: 50)
            exhibits[1].makeHeaderControls = { [weak gallery] in
                gallery?.exhibits.removeAll { $0.id == 1 }
                return []
            }
            gallery.exhibits = exhibits
            showGallery()
            settle(turnCount: 2)
            #expect(cardTitles == ["0", "2"])
            #expect(gallery.contentViewController(for: 1) == nil)
        }

        @Test("Values that the host sets while it makes a card are the ones shown")
        func changedValuesWhileMakingCards() {
            let newContent = ContentViewController()
            var exhibits = exhibits(0 ..< 3, estimatedContentHeight: 50)
            exhibits[0].makeContentViewController = { [weak gallery] in
                gallery?.exhibits[1].title = "new 1"
                gallery?.exhibits[1].makeContentViewController = { newContent }
                return ContentViewController()
            }
            exhibits[2].makeHeaderControls = { [weak gallery] in
                gallery?.exhibits[2].title = "new 2"
                return []
            }
            gallery.exhibits = exhibits
            showGallery()
            settle(turnCount: 2)
            #expect(cardTitles == ["0", "new 1", "new 2"])
            #expect(gallery.contentViewController(for: 1) === newContent)
        }

        @Test("So are those it sets while it makes the controls of the floating header")
        func changedValuesWhileMakingFloatingHeader() {
            var exhibits = exhibits(0 ..< 3, estimatedContentHeight: 1000)
            var callCount = 0
            exhibits[0].makeHeaderControls = { [weak gallery] in
                callCount += 1
                if callCount == 2 {
                    gallery?.exhibits[0].title = "new 0"
                }
                return []
            }
            gallery.exhibits = exhibits
            showGallery()
            scroll(to: 300)
            #expect(callCount == 2)
            #expect(floatingHeaderView.configuration.title == "new 0")
        }

        @Test("A target set before there is a view counts in the first layout", arguments: [true, false])
        func targetBeforeLoading(isAnimated: Bool) throws {
            gallery.canAnimateScrolling = { true }
            gallery.exhibits = exhibits(0 ..< 20, estimatedContentHeight: 100)
            gallery.scrollToExhibit(10, placement: .centered, animated: isAnimated)
            #expect(!gallery.isViewLoaded)
            showGallery()
            #expect(abs(try distanceFromMiddle(ofCard: 10)) <= 0.5)
            #expect(!documentView.isReceivingFrames)
            // The first cards of the page never were on screen.
            #expect(!contentLog.identifiers.contains(0))
        }

        // MARK: Animated scrolling

        /// Stands in for the display: nothing is drawn in a window that is not on screen.
        private func showFrame(at time: TimeInterval) throws {
            let frameHandler = try #require(documentView.frameHandler)
            frameHandler(time)
            windowHost.layout()
        }

        @Test("An animated scroll goes there over several frames, layouts in between or not")
        func animatedScroll() throws {
            gallery.canAnimateScrolling = { true }
            gallery.exhibits = exhibits(0 ..< 20, estimatedContentHeight: 100)
            showGallery()
            gallery.scrollToExhibit(4, placement: .centered, animated: true)
            windowHost.layout()
            #expect(viewportTop == 0)
            #expect(documentView.isReceivingFrames)

            var positions: [CGFloat] = []
            for time in stride(from: 100, through: 100.4, by: 0.05) {
                try showFrame(at: time)
                positions.append(viewportTop)
                documentView.needsLayout = true
                windowHost.layout()
                #expect(viewportTop == positions.last)
            }
            #expect(positions == positions.sorted())
            #expect(Set(positions).count >= 5)
            #expect(positions.first == 0)
            #expect(abs(try distanceFromMiddle(ofCard: 4)) <= 0.5)
            #expect(!documentView.isReceivingFrames)
        }

        @Test("A scroll into content that turns out higher than estimated is animated, too")
        func animatedScrollIntoContentOfUnknownHeight() throws {
            gallery.canAnimateScrolling = { true }
            gallery.exhibits = (0 ..< 5).map { identifier in
                exhibit(identifier, isInitiallyExpanded: false, estimatedContentHeight: 200) {
                    VisibleRectObservingContentViewController(height: 600)
                }
            }
            showGallery()
            gallery.scrollToVisible(NSRect(x: 0, y: 550, width: 10, height: 20), inExhibit: 2, animated: true)
            windowHost.layout()
            #expect(viewportTop == 0)
            #expect(documentView.isReceivingFrames)

            try showFrame(at: 100)
            try showFrame(at: 100.3)
            #expect(try offset(ofCard: 2) == 500 - 606)
            #expect(!documentView.isReceivingFrames)
        }

        @Test("Heights that change during an animated scroll move nothing on screen, and the scroll still arrives")
        func changedHeightDuringAnimatedScroll() throws {
            gallery.canAnimateScrolling = { true }
            gallery.exhibits = exhibits(0 ..< 20, estimatedContentHeight: 100)
            showGallery()
            scroll(to: 200)
            gallery.scrollToExhibit(5, placement: .centered, animated: true)
            windowHost.layout()
            try showFrame(at: 100)
            try showFrame(at: 100.1)

            // Card 1 or 2 is at the top now, card 0 above it.
            let topIdentifier = try #require(Int(floatingHeaderView.configuration.title))
            let offset = try offset(ofCard: topIdentifier)
            for identifier in [0, topIdentifier + 1] {
                try #require(gallery.contentViewController(for: identifier)).preferredContentSize.height = 60
                settle(turnCount: 2)
                #expect(abs(try self.offset(ofCard: topIdentifier) - offset) <= 0.5)
            }

            try showFrame(at: 100.15)
            #expect(try self.offset(ofCard: topIdentifier) < offset)
            try showFrame(at: 101)
            #expect(abs(try distanceFromMiddle(ofCard: 5)) <= 0.5)
        }

        @Test("Scrolling by the user stops an animated scroll")
        func scrollingDuringAnimatedScroll() throws {
            gallery.canAnimateScrolling = { true }
            gallery.exhibits = exhibits(0 ..< 20, estimatedContentHeight: 100)
            showGallery()
            gallery.scrollToExhibit(4, placement: .centered, animated: true)
            windowHost.layout()
            try showFrame(at: 100)
            try showFrame(at: 100.1)
            scroll(to: 30)
            #expect(!documentView.isReceivingFrames)
            documentView.needsLayout = true
            windowHost.layout()
            #expect(viewportTop == 30)
        }

        @Test("A scroll further than the viewport is high, or without animations, goes there at once", arguments: [true, false])
        func jump(canAnimate: Bool) throws {
            gallery.canAnimateScrolling = { canAnimate }
            gallery.exhibits = exhibits(0 ..< 20, estimatedContentHeight: 100)
            showGallery()
            let identifier = canAnimate ? 15 : 4
            gallery.scrollToExhibit(identifier, placement: .centered, animated: true)
            windowHost.layout()
            #expect(abs(try distanceFromMiddle(ofCard: identifier)) <= 0.5)
            #expect(!documentView.isReceivingFrames)
        }

        @Test("An animated scroll arrives at once when the page leaves the screen")
        func disappearingDuringAnimatedScroll() throws {
            gallery.canAnimateScrolling = { true }
            gallery.exhibits = exhibits(0 ..< 20, estimatedContentHeight: 100)
            showGallery()
            gallery.scrollToExhibit(4, placement: .centered, animated: true)
            windowHost.layout()
            try showFrame(at: 100)
            try showFrame(at: 100.1)

            gallery.viewDidDisappear()
            windowHost.layout()
            #expect(!documentView.isReceivingFrames)
            #expect(abs(try distanceFromMiddle(ofCard: 4)) <= 0.5)
        }

        @Test("Scrolls are not animated in a window that is not on screen")
        func animationInHiddenWindow() {
            showGallery()
            #expect(!windowHost.window.isVisible)
            #expect(!gallery.canAnimateScrolling())
        }

        // MARK: Memory

        @Test("A gallery that goes away leaves nothing behind")
        func release() throws {
            weak var releasedGallery: ExhibitGalleryViewController<Int>?
            weak var releasedDocumentView: ExhibitGalleryDocumentView?
            weak var releasedContent: NSViewController?
            let releasedWindowHost = TestWindowHost()
            autoreleasepool {
                let gallery = ExhibitGalleryViewController<Int>()
                gallery.exhibits = [exhibit(0, estimatedContentHeight: 50)]
                releasedWindowHost.host(gallery)
                releasedWindowHost.window.setContentSize(NSSize(width: 420, height: 500))
                releasedWindowHost.layout()
                releasedGallery = gallery
                releasedDocumentView = gallery.documentView
                releasedContent = gallery.contentViewController(for: 0)
                #expect(releasedContent != nil)
                releasedWindowHost.tearDown()
            }
            #expect(releasedGallery == nil)
            #expect(releasedDocumentView == nil)
            #expect(releasedContent == nil)
        }
    }
}
