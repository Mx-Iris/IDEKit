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
