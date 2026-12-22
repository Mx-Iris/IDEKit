import AppKit
@testable import IDEKit
import Testing
import TestingSupport

/// A window that is key when the test says so. The app of a test is never active, so its windows never are.
private final class KeyStatusWindow: NSWindow {
    var isKey = true {
        didSet {
            NotificationCenter.default.post(
                name: isKey ? NSWindow.didBecomeKeyNotification : NSWindow.didResignKeyNotification,
                object: self
            )
        }
    }

    override var isKeyWindow: Bool { isKey }
}

private final class FocusableView: NSView {
    override var acceptsFirstResponder: Bool { true }
}

/// Content with a view that takes the keyboard focus, and one that does not.
private final class FocusableContentViewController: NSViewController {
    let focusableView = FocusableView(frame: NSRect(x: 0, y: 0, width: 50, height: 20))
    let textField = NSTextField(frame: NSRect(x: 100, y: 0, width: 50, height: 20))

    override func loadView() {
        view = NSView()
        view.addSubview(focusableView)
        view.addSubview(textField)
    }
}

/// Stands in for what is above the gallery in the responder chain.
private final class EventRecordingView: NSView {
    private(set) var keyDownCharacters: [String] = []
    private(set) var mouseDownCount = 0
    private(set) var commands: [Selector] = []

    override func doCommand(by selector: Selector) {
        commands.append(selector)
    }

    override func keyDown(with event: NSEvent) {
        keyDownCharacters.append(event.charactersIgnoringModifiers ?? "")
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownCount += 1
    }
}

private final class EndEditingDelegate: NSObject, NSTextFieldDelegate {
    private let handler: () -> Void

    init(handler: @escaping () -> Void) {
        self.handler = handler
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        handler()
    }
}

/// Keeps a text field from giving up the focus, as one with a value that is not valid does.
private final class RefusingDelegate: NSObject, NSTextFieldDelegate {
    func control(_ control: NSControl, textShouldEndEditing fieldEditor: NSText) -> Bool { false }
}

private final class NotificationCounter: NSObject {
    private(set) var count = 0

    @objc func receive(_ notification: Notification) {
        count += 1
    }
}

private extension NSEvent.ModifierFlags {
    /// What an arrow key always comes with.
    static let arrowKey: NSEvent.ModifierFlags = [.numericPad, .function]
}

extension ExhibitGalleryTests {
    @Suite("Interaction")
    @MainActor
    struct Interaction {
        private let window = KeyStatusWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 500),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        private let gallery = ExhibitGalleryViewController<Int>()
        private let log = CallLog()

        /// What the gallery told the host.
        private final class CallLog {
            var selections: [[Int]] = []
            var expansions: [String] = []
            var openedIdentifiers: [Int] = []
        }

        private var documentView: ExhibitGalleryDocumentView { gallery.documentView }
        private var floatingHeaderView: ExhibitHeaderView { gallery.floatingHeaderView }

        init() {
            window.isReleasedWhenClosed = false
            gallery.onSelectionChange = { [log] in log.selections.append($0) }
            gallery.onExpansionChange = { [log] in log.expansions.append("\($0) \($1)") }
            gallery.onActivateExhibit = { [log] in log.openedIdentifiers.append($0) }
        }

        /// Cards with content 100 points high: they are 145 high and 159 apart, the first at 10.
        private func showGallery(cardCount: Int = 4, contentHeight: CGFloat = 100) {
            gallery.exhibits = (0 ..< cardCount).map { exhibit($0, contentHeight: contentHeight) }
            window.contentViewController = gallery
            window.setContentSize(NSSize(width: 420, height: 500))
            layout()
        }

        private func layout() {
            window.layoutIfNeeded()
            window.contentView?.layoutSubtreeIfNeeded()
        }

        /// Its title is its identifier, and its header has a text field.
        private func exhibit(_ identifier: Int, contentHeight: CGFloat = 100) -> Exhibit<Int> {
            Exhibit(
                id: identifier,
                title: "\(identifier)",
                estimatedContentHeight: contentHeight,
                makeHeaderControls: {
                    let textField = NSTextField()
                    textField.widthAnchor.constraint(equalToConstant: 60).isActive = true
                    return [textField]
                },
                makeContentViewController: { FocusableContentViewController() }
            )
        }

        private func cardView(_ identifier: Int) throws -> ExhibitCardView {
            try #require(
                documentView.subviews.compactMap { $0 as? ExhibitCardView }
                    .first { $0.headerView.configuration.title == "\(identifier)" }
            )
        }

        private func content(of identifier: Int) throws -> FocusableContentViewController {
            try #require(gallery.contentViewController(for: identifier) as? FocusableContentViewController)
        }

        private func headerTextField(in headerView: ExhibitHeaderView) throws -> NSTextField {
            try #require(headerView.configuration.controls.first as? NSTextField)
        }

        /// Whether the text field is being edited: its field editor is the first responder then.
        private func isEditing(_ textField: NSTextField) -> Bool {
            (window.firstResponder as? NSView)?.isDescendant(of: textField) == true
        }

        private func scroll(to y: CGFloat) {
            gallery.scrollView.contentView.scroll(to: NSPoint(x: 0, y: y))
            gallery.scrollView.reflectScrolledClipView(gallery.scrollView.contentView)
            layout()
        }

        // MARK: Events

        private func mouseDownEvent(
            at point: NSPoint,
            in view: NSView,
            modifierFlags: NSEvent.ModifierFlags = [],
            clickCount: Int = 1
        ) throws -> NSEvent {
            try #require(
                NSEvent.mouseEvent(
                    with: .leftMouseDown,
                    location: view.convert(point, to: nil),
                    modifierFlags: modifierFlags,
                    timestamp: 0,
                    windowNumber: window.windowNumber,
                    context: nil,
                    eventNumber: 0,
                    clickCount: clickCount,
                    pressure: 1
                )
            )
        }

        /// Hands the event to the view AppKit would hand it to.
        private func click(
            at point: NSPoint,
            in view: NSView,
            modifierFlags: NSEvent.ModifierFlags = [],
            clickCount: Int = 1
        ) throws {
            let event = try mouseDownEvent(at: point, in: view, modifierFlags: modifierFlags, clickCount: clickCount)
            let frameView = try #require(window.contentView?.superview)
            let hitView = try #require(frameView.hitTest(frameView.convert(event.locationInWindow, from: nil)))
            // It would track the mouse and wait for events.
            try #require(!(hitView is NSControl))
            hitView.mouseDown(with: event)
            layout()
        }

        /// Between the title and the text field.
        private func clickHeader(
            ofCard identifier: Int,
            modifierFlags: NSEvent.ModifierFlags = [],
            clickCount: Int = 1
        ) throws {
            try click(
                at: NSPoint(x: 200, y: 18),
                in: cardView(identifier).headerView,
                modifierFlags: modifierFlags,
                clickCount: clickCount
            )
        }

        private func press(_ keyStroke: KeyStroke, modifierFlags: NSEvent.ModifierFlags = []) throws {
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown,
                    location: .zero,
                    modifierFlags: modifierFlags,
                    timestamp: 0,
                    windowNumber: window.windowNumber,
                    context: nil,
                    characters: keyStroke.characters,
                    charactersIgnoringModifiers: keyStroke.characters,
                    isARepeat: false,
                    keyCode: 0
                )
            )
            window.firstResponder?.keyDown(with: event)
            layout()
        }

        private func focusPage() {
            #expect(window.makeFirstResponder(documentView))
        }

        // MARK: Selecting by code

        @Test("Selecting by code follows the page's order, ignores unknown cards and does not call back")
        func programmaticSelection() throws {
            showGallery()
            #expect(gallery.selectedExhibitIdentifiers.isEmpty)

            gallery.selectedExhibitIdentifiers = [3, 7, 1]

            #expect(gallery.selectedExhibitIdentifiers == [1, 3])
            #expect(try cardView(1).selection != .none)
            #expect(try cardView(0).selection == .none)
            #expect(log.selections.isEmpty)

            gallery.exhibits.reverse()
            #expect(gallery.selectedExhibitIdentifiers == [3, 1])

            gallery.selectedExhibitIdentifiers = []
            #expect(try cardView(1).selection == .none)
        }

        @Test("A card that goes away is no longer selected; one that comes on screen shows that it is")
        func selectionAndExhibits() throws {
            showGallery(cardCount: 30)
            gallery.selectedExhibitIdentifiers = [0, 1, 20]

            gallery.exhibits.removeAll { $0.id == 1 }
            layout()
            #expect(gallery.selectedExhibitIdentifiers == [0, 20])
            #expect(try cardView(0).selection != .none)

            gallery.scrollToExhibit(20)
            layout()
            #expect(try cardView(20).selection != .none)
            #expect(try cardView(19).selection == .none)
            #expect(log.selections.isEmpty)
        }

        // MARK: Clicks

        @Test("Clicks on headers select one card, add and remove cards, and select a range")
        func clicksOnHeaders() throws {
            showGallery()
            try clickHeader(ofCard: 1)
            #expect(gallery.selectedExhibitIdentifiers == [1])
            #expect(window.firstResponder === documentView)

            try clickHeader(ofCard: 2, modifierFlags: .command)
            try clickHeader(ofCard: 0, modifierFlags: .shift)
            try clickHeader(ofCard: 1, modifierFlags: .command)
            try clickHeader(ofCard: 2)
            try clickHeader(ofCard: 2)
            #expect(log.selections == [[1], [1, 2], [0, 1, 2], [0, 2], [2]])
            #expect(log.openedIdentifiers.isEmpty)
        }

        @Test("A click beside the cards deselects them, but not one that was to add to them")
        func clicksBesideCards() throws {
            showGallery()
            try clickHeader(ofCard: 1)

            // Between the first two cards.
            try click(at: NSPoint(x: 200, y: 162), in: documentView, modifierFlags: .command)
            try click(at: NSPoint(x: 200, y: 162), in: documentView, modifierFlags: .shift)
            #expect(gallery.selectedExhibitIdentifiers == [1])

            window.makeFirstResponder(nil)
            try click(at: NSPoint(x: 200, y: 162), in: documentView)
            #expect(log.selections == [[1], []])
            #expect(window.firstResponder === documentView)
        }

        @Test("The rim around the content belongs to the header, the content does not")
        func clicksInsideCard() throws {
            showGallery()
            let recordingView = EventRecordingView()
            gallery.view.nextResponder = recordingView
            let cardView = try cardView(1)

            try click(at: NSPoint(x: 200, y: 90), in: cardView)
            #expect(gallery.selectedExhibitIdentifiers.isEmpty)
            #expect(window.firstResponder !== documentView)
            #expect(recordingView.mouseDownCount == 1)

            try click(at: NSPoint(x: 4, y: 90), in: cardView)
            #expect(gallery.selectedExhibitIdentifiers == [1])
            #expect(recordingView.mouseDownCount == 1)
        }

        @Test("Clicks on the disclosure button and the controls, which AppKit passes on, change no selection", arguments: [false, true])
        func clicksOnControls(isFloating: Bool) throws {
            showGallery(contentHeight: 1000)
            gallery.selectedExhibitIdentifiers = [1]
            if isFloating {
                scroll(to: 300)
            }
            let headerView = isFloating ? floatingHeaderView : try cardView(0).headerView
            try #require(!headerView.isHidden)

            for control in try [headerView.disclosureButton, headerTextField(in: headerView)] {
                documentView.mouseDown(
                    with: try mouseDownEvent(at: NSPoint(x: control.bounds.midX, y: control.bounds.midY), in: control)
                )
            }
            #expect(gallery.selectedExhibitIdentifiers == [1])
            #expect(window.firstResponder !== documentView)
        }

        @Test("Clicks on the floating header select its card")
        func clicksOnFloatingHeader() throws {
            showGallery(contentHeight: 1000)
            scroll(to: 1500)
            #expect(floatingHeaderView.configuration.title == "1")

            try click(at: NSPoint(x: 200, y: 18), in: floatingHeaderView)
            #expect(log.selections == [[1]])
            #expect(window.firstResponder === documentView)
            try click(at: NSPoint(x: 200, y: 18), in: floatingHeaderView, clickCount: 2)
            #expect(log.openedIdentifiers == [1])
        }

        @Test("A click on a card that the host takes away because a text field lost the focus does nothing")
        func clickOnCardThatGoesAway() throws {
            showGallery()
            let textField = try content(of: 1).textField
            let delegate = EndEditingDelegate { [gallery] in
                gallery.exhibits.removeAll { $0.id == 2 }
            }
            textField.delegate = delegate
            #expect(window.makeFirstResponder(textField))
            textField.currentEditor()?.insertText("text")

            try clickHeader(ofCard: 2)
            #expect(gallery.exhibits.map(\.id) == [0, 1, 3])
            #expect(gallery.selectedExhibitIdentifiers == [1])
            #expect(log.openedIdentifiers.isEmpty)
        }

        @Test("A click selects and opens nothing while a text field refuses to give up the focus")
        func clickWhileTextFieldRefuses() throws {
            showGallery()
            let textField = try content(of: 1).textField
            let delegate = RefusingDelegate()
            textField.delegate = delegate
            #expect(window.makeFirstResponder(textField))
            textField.currentEditor()?.insertText("text")

            try clickHeader(ofCard: 2)
            try clickHeader(ofCard: 2, clickCount: 2)
            #expect(isEditing(textField))
            #expect(gallery.selectedExhibitIdentifiers == [1])
            #expect(log.openedIdentifiers.isEmpty)
        }

        @Test("A double-click on a header selects the card and opens it")
        func doubleClick() throws {
            showGallery()
            for clickCount in 1 ... 3 {
                try clickHeader(ofCard: 2, clickCount: clickCount)
            }
            #expect(log.selections == [[2]])
            #expect(log.openedIdentifiers == [2])

            // Two command-clicks, and clicks beside the cards.
            try clickHeader(ofCard: 1, modifierFlags: .command, clickCount: 2)
            try click(at: NSPoint(x: 200, y: 162), in: documentView, clickCount: 2)
            #expect(log.openedIdentifiers == [2])
        }

        // MARK: Keys

        struct ArrowKey: Sendable, CustomTestStringConvertible {
            let testDescription: String
            let keyStroke: KeyStroke
            var modifierFlags: NSEvent.ModifierFlags = []
            let selection: [Int]
        }

        /// Of five cards 1 and 2 are selected.
        @Test(
            "Arrow keys move the selection",
            arguments: [
                ArrowKey(testDescription: "Up", keyStroke: .upArrow, selection: [0]),
                ArrowKey(testDescription: "Down", keyStroke: .downArrow, selection: [3]),
                ArrowKey(testDescription: "Option-Up", keyStroke: .upArrow, modifierFlags: .option, selection: [0]),
                ArrowKey(testDescription: "Option-Down", keyStroke: .downArrow, modifierFlags: .option, selection: [4]),
                ArrowKey(testDescription: "Shift-Up", keyStroke: .upArrow, modifierFlags: .shift, selection: [1]),
                ArrowKey(testDescription: "Shift-Down", keyStroke: .downArrow, modifierFlags: .shift, selection: [1, 2, 3]),
                ArrowKey(
                    testDescription: "Option-Shift-Up", keyStroke: .upArrow, modifierFlags: [.option, .shift],
                    selection: [0, 1]
                ),
                ArrowKey(
                    testDescription: "Option-Shift-Down", keyStroke: .downArrow, modifierFlags: [.option, .shift],
                    selection: [1, 2, 3, 4]
                ),
            ]
        )
        func arrowKeys(arrowKey: ArrowKey) throws {
            showGallery(cardCount: 5)
            gallery.selectedExhibitIdentifiers = [1, 2]
            focusPage()

            try press(arrowKey.keyStroke, modifierFlags: arrowKey.modifierFlags.union(.arrowKey))

            #expect(gallery.selectedExhibitIdentifiers == arrowKey.selection)
            #expect(log.selections == [arrowKey.selection])
        }

        @Test("Left and Right collapse and expand the selected cards")
        func expandingSelectedCards() throws {
            showGallery()
            gallery.setExpanded(false, for: 1)
            gallery.selectedExhibitIdentifiers = [0, 1, 2]
            focusPage()

            try press(.leftArrow, modifierFlags: .arrowKey)
            #expect((0 ..< 4).map(gallery.isExpanded) == [false, false, false, true])
            try press(.leftArrow, modifierFlags: .arrowKey)
            try press(.rightArrow, modifierFlags: .arrowKey)
            #expect((0 ..< 4).allSatisfy(gallery.isExpanded))
            #expect(log.expansions == ["[0, 2] false", "[0, 1, 2] true"])
        }

        @Test("Command-Left and Command-Right collapse and expand all cards")
        func expandingAllCards() throws {
            showGallery()
            gallery.setExpanded(false, for: 1)
            focusPage()

            try press(.leftArrow, modifierFlags: [.arrowKey, .command])
            #expect(!(0 ..< 4).contains(where: gallery.isExpanded))
            try press(.rightArrow, modifierFlags: [.arrowKey, .command])
            #expect((0 ..< 4).allSatisfy(gallery.isExpanded))
            #expect(log.expansions == ["[0, 2, 3] false", "[0, 1, 2, 3] true"])
        }

        @Test("Return opens the selected card, if it is one", arguments: [KeyStroke.returnKey, .enter])
        func returnKey(keyStroke: KeyStroke) throws {
            showGallery()
            let recordingView = EventRecordingView()
            gallery.view.nextResponder = recordingView
            focusPage()

            try press(keyStroke)
            gallery.selectedExhibitIdentifiers = [1, 2]
            try press(keyStroke)
            #expect(log.openedIdentifiers.isEmpty)
            #expect(recordingView.keyDownCharacters.count == 2)

            gallery.selectedExhibitIdentifiers = [2]
            try press(keyStroke)
            #expect(log.openedIdentifiers == [2])
            #expect(recordingView.keyDownCharacters.count == 2)

            gallery.onActivateExhibit = nil
            try press(keyStroke)
            #expect(recordingView.keyDownCharacters.count == 3)
        }

        @Test("Select All selects all cards, and is disabled without any")
        func selectAll() {
            let menuItem = NSMenuItem(title: "Select All", action: #selector(NSResponder.selectAll(_:)), keyEquivalent: "a")
            #expect(!documentView.validateUserInterfaceItem(menuItem))

            showGallery()
            focusPage()
            #expect(documentView.validateUserInterfaceItem(menuItem))
            #expect(window.firstResponder?.tryToPerform(#selector(NSResponder.selectAll(_:)), with: menuItem) == true)
            #expect(log.selections == [[0, 1, 2, 3]])
        }

        @Test("Keys that mean nothing to the page are passed on, those that change nothing are not")
        func otherKeys() throws {
            showGallery()
            let recordingView = EventRecordingView()
            gallery.view.nextResponder = recordingView
            focusPage()

            let functionKey = KeyStroke("\u{F708}")
            for keyStroke in [KeyStroke("x"), KeyStroke(" "), .escape, KeyStroke("\t"), functionKey] {
                try press(keyStroke)
            }
            #expect(recordingView.keyDownCharacters == ["x", " ", "\u{1B}", "\t", "\u{F708}"])

            try press(.rightArrow, modifierFlags: .arrowKey)
            try press(.rightArrow, modifierFlags: [.arrowKey, .command])
            try press(.downArrow, modifierFlags: [.arrowKey, .option])
            try press(.downArrow, modifierFlags: .arrowKey)
            #expect(recordingView.keyDownCharacters.count == 5)
            #expect(log.selections == [[3]])
            #expect(log.expansions.isEmpty)

            gallery.exhibits = []
            try press(.downArrow, modifierFlags: .arrowKey)
            #expect(recordingView.keyDownCharacters.count == 6)
        }

        @Test("Page Up, Page Down, Home and End scroll the page and leave the selection alone")
        func scrollingKeys() throws {
            showGallery(cardCount: 30)
            let recordingView = EventRecordingView()
            gallery.view.nextResponder = recordingView
            focusPage()
            let clipView = gallery.scrollView.contentView
            let end = documentView.frame.height - clipView.bounds.height

            try press(KeyStroke("\u{F72B}"), modifierFlags: .function)
            #expect(clipView.bounds.minY == end)
            try press(KeyStroke("\u{F729}"), modifierFlags: .function)
            #expect(clipView.bounds.minY == 0)

            // The scroll view goes there over several frames.
            let scrollCounter = NotificationCounter()
            NotificationCenter.default.addObserver(
                scrollCounter,
                selector: #selector(NotificationCounter.receive(_:)),
                name: NSScrollView.willStartLiveScrollNotification,
                object: gallery.scrollView
            )
            try press(KeyStroke("\u{F72D}"), modifierFlags: .function)
            #expect(scrollCounter.count == 1)
            try press(KeyStroke("\u{F72C}"), modifierFlags: .function)
            #expect(scrollCounter.count == 2)

            #expect(recordingView.keyDownCharacters.isEmpty)
            #expect(log.selections.isEmpty)
        }

        @Test("Keys that content has no use for do not act on the page")
        func keysInContent() throws {
            showGallery()
            let focusableView = try content(of: 1).focusableView
            #expect(window.makeFirstResponder(focusableView))
            #expect(log.selections == [[1]])

            try press(.downArrow, modifierFlags: .arrowKey)
            try press(.returnKey)
            #expect(gallery.selectedExhibitIdentifiers == [1])
            #expect(log.openedIdentifiers.isEmpty)
        }

        @Test("Commands that content passes on do not act on the page either")
        func commandsFromContent() throws {
            showGallery()
            let recordingView = EventRecordingView()
            gallery.view.nextResponder = recordingView
            let focusableView = try content(of: 1).focusableView
            #expect(window.makeFirstResponder(focusableView))

            let commands = [
                #selector(NSResponder.moveDown(_:)),
                #selector(NSResponder.moveToEndOfParagraph(_:)),
                #selector(NSResponder.insertNewline(_:)),
            ]
            for command in commands {
                focusableView.doCommand(by: command)
            }
            #expect(recordingView.commands == commands)

            let menuItem = NSMenuItem(title: "Select All", action: #selector(NSResponder.selectAll(_:)), keyEquivalent: "a")
            #expect(!documentView.validateUserInterfaceItem(menuItem))
            focusableView.tryToPerform(#selector(NSResponder.selectAll(_:)), with: menuItem)

            #expect(log.selections == [[1]])
            #expect(log.expansions.isEmpty)
            #expect(log.openedIdentifiers.isEmpty)
        }

        @Test("A page further down begins with lines that were on the one before, below the floating header")
        func pageOverlap() {
            showGallery()
            // AppKit pages by the height of the viewport less this: the header, and what it leaves by itself.
            #expect(gallery.scrollView.verticalPageScroll == 46)
        }

        @Test("The card the arrow keys go to scrolls into view, also at the end of the page")
        func scrollingToSelection() throws {
            showGallery(cardCount: 20)
            focusPage()
            func isInView(_ identifier: Int) throws -> Bool {
                gallery.scrollView.contentView.bounds.contains(try cardView(identifier).frame)
            }

            for _ in 0 ..< 5 {
                try press(.downArrow, modifierFlags: .arrowKey)
            }
            #expect(gallery.selectedExhibitIdentifiers == [4])
            #expect(try isInView(4))

            try press(.upArrow, modifierFlags: [.arrowKey, .option, .shift])
            #expect(gallery.selectedExhibitIdentifiers == [0, 1, 2, 3, 4])
            #expect(try isInView(0))

            try press(.downArrow, modifierFlags: [.arrowKey, .option])
            #expect(try isInView(19))
            scroll(to: 0)
            try press(.downArrow, modifierFlags: .arrowKey)
            #expect(try isInView(19))
        }

        @Test("A card that a key expands or collapses keeps its header in place")
        func headerInPlace() throws {
            showGallery(cardCount: 20)
            scroll(to: 1000)
            // The first on screen is card 6.
            try clickHeader(ofCard: 8)
            func offset() throws -> CGFloat {
                try cardView(8).frame.minY - gallery.scrollView.contentView.bounds.minY
            }
            let offsetBefore = try offset()

            for (keyStroke, modifierFlags) in [
                (.leftArrow, .arrowKey), (.rightArrow, .arrowKey),
                (.leftArrow, [.arrowKey, .command]), (.rightArrow, [.arrowKey, .command]),
            ] as [(KeyStroke, NSEvent.ModifierFlags)] {
                try press(keyStroke, modifierFlags: modifierFlags)
                #expect(try offset() == offsetBefore)
            }
            #expect(log.expansions.count == 4)
        }

        // MARK: Disclosure button

        @Test("A command-click on a disclosure button collapses or expands all cards", arguments: [false, true])
        func commandClickOnDisclosureButton(isFloating: Bool) throws {
            showGallery(contentHeight: 1000)
            gallery.setExpanded(false, for: 2)
            if isFloating {
                scroll(to: 300)
            }
            let headerView = isFloating ? floatingHeaderView : try cardView(0).headerView
            headerView.currentModifierFlags = { .command }

            let button = headerView.disclosureButton
            #expect(button.sendAction(button.action, to: button.target))
            layout()
            #expect(log.expansions == ["[0, 1, 3] false"])
            #expect(!(0 ..< 4).contains(where: gallery.isExpanded))
            #expect(log.selections.isEmpty)

            try cardView(0).headerView.onDisclosureClick?(true)
            #expect(log.expansions.last == "[0, 1, 2, 3] true")
        }

        // MARK: Focus

        @Test("The ring is strong while the page has the keys, light while something in it or another window does")
        func ringAndFocus() throws {
            showGallery()
            gallery.selectedExhibitIdentifiers = [1]
            let cardView = try cardView(1)
            #expect(cardView.selection == .unemphasized)

            focusPage()
            #expect(cardView.selection == .emphasized)
            window.isKey = false
            #expect(cardView.selection == .unemphasized)
            window.isKey = true
            #expect(cardView.selection == .emphasized)

            #expect(window.makeFirstResponder(try content(of: 1).focusableView))
            #expect(cardView.selection == .unemphasized)
            focusPage()
            #expect(cardView.selection == .emphasized)
            #expect(window.makeFirstResponder(try headerTextField(in: cardView.headerView)))
            #expect(cardView.selection == .unemphasized)
        }

        @Test("A host can give the page the keyboard focus, so that its keys work without a click")
        func preferredFirstResponder() throws {
            showGallery()
            let preferredFirstResponder = try #require(gallery.preferredFirstResponder)
            #expect(window.makeFirstResponder(preferredFirstResponder))
            #expect(window.firstResponder === documentView)
        }

        @Test("Content that gets the keyboard focus has its card selected, a control in a header does not")
        func focusInContent() throws {
            showGallery()
            #expect(window.makeFirstResponder(try content(of: 1).focusableView))
            #expect(log.selections == [[1]])
            #expect(window.makeFirstResponder(try content(of: 2).textField))
            #expect(log.selections == [[1], [2]])

            // Elsewhere in the same content.
            gallery.selectedExhibitIdentifiers = [0, 2]
            #expect(window.makeFirstResponder(try content(of: 2).focusableView))
            #expect(gallery.selectedExhibitIdentifiers == [0, 2])

            #expect(window.makeFirstResponder(try headerTextField(in: cardView(3).headerView)))
            #expect(gallery.selectedExhibitIdentifiers == [0, 2])
            #expect(log.selections == [[1], [2]])
        }

        @Test("Content that gets the focus after the gallery was out of the window has its card selected again")
        func focusInContentAfterReturning() throws {
            showGallery()
            #expect(window.makeFirstResponder(try content(of: 1).focusableView))
            window.contentViewController = nil
            gallery.selectedExhibitIdentifiers = [2]

            window.contentViewController = gallery
            layout()
            #expect(window.makeFirstResponder(try content(of: 1).focusableView))
            #expect(gallery.selectedExhibitIdentifiers == [1])
        }

        @Test("Values that the host sets because a text field in a card being collapsed lost the focus are shown")
        func changedValuesWhileCollapsing() throws {
            showGallery()
            let textField = try content(of: 1).textField
            let delegate = EndEditingDelegate { [gallery] in
                gallery.exhibits[1].subtitle = "edited"
            }
            textField.delegate = delegate
            #expect(window.makeFirstResponder(textField))
            textField.currentEditor()?.insertText("text")

            gallery.setExpanded(false, for: 1)
            layout()
            #expect(try cardView(1).headerView.configuration.subtitle == "edited")
            #expect(try !cardView(1).headerView.configuration.isExpanded)
            #expect(gallery.contentViewController(for: 1) == nil)
        }

        @Test("In another window the gallery goes by the focus there")
        func movingToAnotherWindow() throws {
            showGallery()
            gallery.selectedExhibitIdentifiers = [1]
            focusPage()

            let otherWindow = KeyStatusWindow(
                contentRect: window.frame,
                styleMask: [.titled],
                backing: .buffered,
                defer: false
            )
            otherWindow.isReleasedWhenClosed = false
            window.contentViewController = nil
            otherWindow.contentViewController = gallery
            otherWindow.layoutIfNeeded()
            #expect(try cardView(1).selection == .unemphasized)

            #expect(otherWindow.makeFirstResponder(documentView))
            #expect(try cardView(1).selection == .emphasized)
            otherWindow.isKey = false
            #expect(try cardView(1).selection == .unemphasized)
            window.isKey = false
            window.isKey = true
            #expect(try cardView(1).selection == .unemphasized)
            otherWindow.contentViewController = nil
        }

        @Test("A control in a header that starts to float hands the keyboard focus to the page")
        func focusInHeaderThatStartsToFloat() throws {
            showGallery(contentHeight: 1000)
            let textField = try headerTextField(in: cardView(0).headerView)
            #expect(window.makeFirstResponder(textField))
            #expect(isEditing(textField))

            scroll(to: 5)
            #expect(isEditing(textField))
            scroll(to: 100)
            #expect(window.firstResponder === documentView)
        }

        @Test("A text field that refuses to end editing does not keep the focus in a header that is hidden")
        func focusInTextFieldThatRefuses() throws {
            showGallery(contentHeight: 1000)
            let textField = try headerTextField(in: cardView(0).headerView)
            let delegate = RefusingDelegate()
            textField.delegate = delegate
            #expect(window.makeFirstResponder(textField))
            textField.currentEditor()?.insertText("text")
            #expect(!window.makeFirstResponder(documentView))

            scroll(to: 100)
            #expect(window.firstResponder === documentView)
        }

        @Test(
            "A control in the floating header hands the keyboard focus to the page when the header leaves",
            arguments: [0, 1500] as [CGFloat]
        )
        func focusInFloatingHeader(y: CGFloat) throws {
            showGallery(contentHeight: 1000)
            scroll(to: 100)
            let textField = try headerTextField(in: floatingHeaderView)
            #expect(window.makeFirstResponder(textField))

            scroll(to: 200)
            #expect(isEditing(textField))
            scroll(to: y)
            #expect(window.firstResponder === documentView)
        }

        @Test("Content and cards that go away hand the keyboard focus to the page")
        func focusInRemovedContent() throws {
            showGallery()
            #expect(window.makeFirstResponder(try content(of: 1).focusableView))
            gallery.setExpanded(false, for: 1)
            #expect(window.firstResponder === documentView)

            #expect(window.makeFirstResponder(try content(of: 2).textField))
            gallery.reloadContent(of: [2])
            #expect(window.firstResponder === documentView)

            #expect(window.makeFirstResponder(try headerTextField(in: cardView(0).headerView)))
            gallery.exhibits.removeFirst()
            #expect(window.firstResponder === documentView)

            layout()
            #expect(window.makeFirstResponder(try content(of: 3).focusableView))
            gallery.exhibits = []
            #expect(window.firstResponder === documentView)
        }

        // MARK: Accessibility

        @Test("VoiceOver finds the selected cards, and whether each is expanded")
        func accessibilityState() throws {
            showGallery()
            gallery.setExpanded(false, for: 2)
            gallery.selectedExhibitIdentifiers = [2, 1]
            layout()

            let selectedLabels = (documentView.accessibilitySelectedChildren() ?? [])
                .compactMap { ($0 as? any NSAccessibilityProtocol)?.accessibilityLabel() }
            #expect(selectedLabels == ["1", "2"])
            #expect(try cardView(1).isAccessibilitySelected())
            #expect(try !cardView(0).isAccessibilitySelected())
            #expect(try cardView(1).isAccessibilityExpanded())
            #expect(try !cardView(2).isAccessibilityExpanded())
        }

        @Test("VoiceOver can select, expand, collapse and open a card")
        func accessibilityActions() throws {
            showGallery()
            func perform(_ name: String) throws -> Bool {
                let actions = try #require(try cardView(1).accessibilityCustomActions())
                return try #require(actions.first { $0.name == name }).handler?() == true
            }

            try cardView(1).setAccessibilitySelected(true)
            #expect(log.selections == [[1]])
            #expect(try perform("Collapse"))
            #expect(try perform("Expand"))
            #expect(log.expansions == ["[1] false", "[1] true"])
            #expect(try perform("Open"))
            #expect(log.openedIdentifiers == [1])

            gallery.onActivateExhibit = nil
            #expect(try cardView(1).accessibilityCustomActions()?.map(\.name) == ["Collapse"])
        }
    }
}
