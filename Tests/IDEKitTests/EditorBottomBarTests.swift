import AppKit
import AppKitPlus
@testable import IDEKit
import Testing
import TestingSupport

/// A view of a fixed size that counts how often it is put into another view or taken out of one.
private final class ItemView: NSView {
    private(set) var superviewChangeCount = 0

    init(width: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 20))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewWillMove(toSuperview newSuperview: NSView?) {
        super.viewWillMove(toSuperview: newSuperview)
        superviewChangeCount += 1
    }
}

@MainActor
private func makeItem(width: CGFloat = 40) -> NSControlBarItem {
    NSControlBarItem(view: ItemView(width: width))
}

/// A bar along the bottom of a window.
@MainActor
private final class BottomBarHost {
    let windowHost: TestWindowHost
    let bottomBar = EditorBottomBar()
    private let widthConstraint: NSLayoutConstraint

    init(width: CGFloat = 600) {
        windowHost = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 900, height: 300))
        let rootView = NSView()
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        rootView.addSubview(bottomBar)
        widthConstraint = bottomBar.widthAnchor.constraint(equalToConstant: width)
        NSLayoutConstraint.activate([
            widthConstraint,
            // Away from the corners of the window, where the control bar keeps more room.
            bottomBar.centerXAnchor.constraint(equalTo: rootView.centerXAnchor),
            bottomBar.centerYAnchor.constraint(equalTo: rootView.centerYAnchor),
        ])
        windowHost.host(rootView)
    }

    func setWidth(_ width: CGFloat) {
        widthConstraint.constant = width
        windowHost.layout()
    }

    /// The items' views that show, from left to right.
    var visibleViews: [NSView] {
        bottomBar.controlBar.subviews
            .filter { $0 is ItemView && !$0.isHidden }
            .sorted { $0.frame.minX < $1.frame.minX }
    }

    var visibleSeparatorCount: Int {
        let controlBar = bottomBar.controlBar
        let itemViews = (controlBar.leadingItemGroups + controlBar.trailingItemGroups).joined().map(\.view)
        return controlBar.subviews.filter { !itemViews.contains($0) && !$0.isHidden }.count
    }
}

/// A container with two scroll views side by side, each with more content than fits.
@MainActor
private final class ContainerHost {
    let windowHost = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 600, height: 300))
    let splitView = EditorSplitView(frame: .zero)
    let scrollViews: [NSScrollView]
    let container: EditorBottomBarContainerView

    init() {
        scrollViews = (0..<2).map { _ in
            let scrollView = NSScrollView()
            scrollView.hasVerticalScroller = true
            scrollView.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 1000))
            return scrollView
        }
        splitView.isVertical = true
        container = EditorBottomBarContainerView(contentView: splitView)
        for scrollView in scrollViews {
            splitView.addArrangedSubview(scrollView)
        }
        windowHost.host(container)
        splitView.setPosition(300, ofDividerAt: 0)
        windowHost.layout()
    }

    func scrollToEnd(_ scrollView: NSScrollView) {
        // The document isn't flipped, so its end is at 0.
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: -10_000))
        let constrainedBounds = scrollView.contentView.constrainBoundsRect(scrollView.contentView.bounds)
        scrollView.contentView.scroll(to: constrainedBounds.origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    func documentFrame(in scrollView: NSScrollView) -> NSRect {
        guard let documentView = scrollView.documentView else { return .null }
        return documentView.convert(documentView.bounds, to: container)
    }

    func isHitInContent(at point: NSPoint) -> Bool {
        container.hitTest(point)?.isDescendant(of: splitView) ?? false
    }
}

@Suite("Editor bottom bar")
@MainActor
struct EditorBottomBarTests {
    // MARK: - Bar

    @Test("The host's items are at the ends and the pane's between them, separated from them")
    func orderOfItems() {
        let host = BottomBarHost()
        let items = (0..<8).map { _ in makeItem() }
        host.bottomBar.areaContent.leadingItemGroups = [[items[0]], [items[1]]]
        host.bottomBar.areaContent.trailingItemGroups = [[items[6], items[7]]]
        host.bottomBar.editorContent = EditorBottomBarContent(
            leadingItemGroups: [[items[2], items[3]]],
            trailingItemGroups: [[items[4]], [items[5]]]
        )
        host.windowHost.layout()

        #expect(host.visibleViews == items.map(\.view))
        #expect(host.visibleSeparatorCount == 4)
        host.windowHost.tearDown()
    }

    @Test("The bar has the height of a control bar and a line along its top")
    func heightOfBar() {
        let host = BottomBarHost()
        let bottomBar = host.bottomBar

        let controlBarHeight = bottomBar.controlBar.intrinsicContentSize.height
        #expect(controlBarHeight > 0)
        #expect(bottomBar.frame.height == controlBarHeight + EditorBottomBar.borderThickness)
        #expect(bottomBar.controlBar.frame == NSRect(x: 0, y: 0, width: 600, height: controlBarHeight))
        #expect(bottomBar.borderView.frame == NSRect(x: 0, y: controlBarHeight, width: 600, height: 1))
        host.windowHost.tearDown()
    }

    @Test("Assistive apps present the bar's items as one group with a name")
    func accessibilityOfBar() {
        let bottomBar = EditorBottomBar()

        #expect(bottomBar.controlBar.isAccessibilityElement())
        #expect(bottomBar.controlBar.accessibilityRole() == .group)
        #expect(bottomBar.controlBar.accessibilityLabel() == "Editor Bottom Bar")
    }

    @Test("Another pane's content replaces the items of the last one, and the host's stay in the bar")
    func changeOfEditorContent() throws {
        let host = BottomBarHost()
        let areaItems = [makeItem(), makeItem()]
        let firstItem = makeItem()
        let secondItem = makeItem()
        host.bottomBar.areaContent.leadingItemGroups = [[areaItems[0]]]
        host.bottomBar.areaContent.trailingItemGroups = [[areaItems[1]]]
        host.bottomBar.editorContent = EditorBottomBarContent(trailingItemGroups: [[firstItem]])
        host.windowHost.layout()
        #expect(host.visibleViews == [areaItems[0].view, firstItem.view, areaItems[1].view])
        let areaViews = try areaItems.map { try #require($0.view as? ItemView) }
        let areaFrames = areaViews.map(\.frame)

        host.bottomBar.editorContent = EditorBottomBarContent(leadingItemGroups: [[secondItem]])
        host.windowHost.layout()

        #expect(host.visibleViews == [areaItems[0].view, secondItem.view, areaItems[1].view])
        #expect(firstItem.view.superview == nil)
        #expect(areaViews.map(\.frame) == areaFrames)
        #expect(areaViews.map(\.superviewChangeCount) == [1, 1])
        host.windowHost.tearDown()
    }

    @Test("The bar follows the content it shows, and other content waits until it is shown")
    func changesOfContent() {
        let host = BottomBarHost()
        let items = (0..<4).map { _ in makeItem() }
        let shownContent = EditorBottomBarContent(leadingItemGroups: [[items[0]]])
        let otherContent = EditorBottomBarContent(leadingItemGroups: [[items[1]]])
        host.bottomBar.editorContent = shownContent
        host.windowHost.layout()

        shownContent.leadingItemGroups[0].append(items[2])
        otherContent.trailingItemGroups = [[items[3]]]
        host.windowHost.layout()
        #expect(host.visibleViews == [items[0].view, items[2].view])

        host.bottomBar.editorContent = otherContent
        host.windowHost.layout()
        #expect(host.visibleViews == [items[1].view, items[3].view])

        // The first content is no longer the bar's to follow.
        shownContent.leadingItemGroups = []
        shownContent.trailingItemGroups = [[items[0]]]
        host.windowHost.layout()
        #expect(host.visibleViews == [items[1].view, items[3].view])
        host.windowHost.tearDown()
    }

    @Test("An item moves from one end to the other when its content lists it there")
    func moveToTheOtherEnd() {
        let host = BottomBarHost()
        let items = (0..<2).map { _ in makeItem() }
        let content = EditorBottomBarContent(leadingItemGroups: [items])
        host.bottomBar.editorContent = content
        host.windowHost.layout()

        content.leadingItemGroups = [[items[0]]]
        content.trailingItemGroups = [[items[1]]]
        host.windowHost.layout()
        #expect(host.visibleViews == items.map(\.view))
        #expect(items[1].view.frame.maxX == host.bottomBar.controlBar.bounds.maxX - 8)

        content.trailingItemGroups = []
        content.leadingItemGroups = [[items[1], items[0]]]
        host.windowHost.layout()
        #expect(host.visibleViews == [items[1].view, items[0].view])
        #expect(items[1].view.frame.minX == 8)

        // Listed at both ends for a while, as an item on its way from one to the other can be.
        content.leadingItemGroups = [[items[0]]]
        content.trailingItemGroups = [[items[1]]]
        content.leadingItemGroups = [items]
        host.windowHost.layout()
        content.leadingItemGroups = [[items[0]]]
        host.windowHost.layout()
        #expect(host.visibleViews == items.map(\.view))
        #expect(items[1].view.frame.maxX == host.bottomBar.controlBar.bounds.maxX - 8)
        host.windowHost.tearDown()
    }

    @Test("Without a pane's content only the host's items are left")
    func noEditorContent() {
        let host = BottomBarHost()
        let areaItem = makeItem()
        let editorItem = makeItem()
        host.bottomBar.areaContent.leadingItemGroups = [[areaItem]]
        host.bottomBar.editorContent = EditorBottomBarContent(leadingItemGroups: [[editorItem]])
        host.windowHost.layout()
        #expect(host.visibleSeparatorCount == 1)

        host.bottomBar.editorContent = nil
        host.windowHost.layout()

        #expect(host.visibleViews == [areaItem.view])
        #expect(host.visibleSeparatorCount == 0)
        host.windowHost.tearDown()
    }

    @Test("Content handed to another bar leaves the one it was in")
    func contentInAnotherBar() {
        let firstHost = BottomBarHost()
        let secondHost = BottomBarHost()
        let item = makeItem()
        let content = EditorBottomBarContent(leadingItemGroups: [[item]])
        firstHost.bottomBar.editorContent = content
        firstHost.windowHost.layout()

        secondHost.bottomBar.editorContent = content
        firstHost.windowHost.layout()
        secondHost.windowHost.layout()

        #expect(firstHost.bottomBar.editorContent == nil)
        #expect(firstHost.visibleViews.isEmpty)
        #expect(secondHost.visibleViews == [item.view])

        let addedItem = makeItem()
        content.leadingItemGroups.append([addedItem])
        firstHost.windowHost.layout()
        secondHost.windowHost.layout()
        #expect(firstHost.visibleViews.isEmpty)
        #expect(secondHost.visibleViews == [item.view, addedItem.view])
        firstHost.windowHost.tearDown()
        secondHost.windowHost.tearDown()
    }

    @Test("A bar's own content can't be the content of a pane")
    func areaContentAsEditorContent() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run {
                let bottomBar = EditorBottomBar()
                bottomBar.editorContent = bottomBar.areaContent
            }
        }
        await #expect(processExitsWith: .failure) {
            await MainActor.run {
                let bottomBar = EditorBottomBar()
                EditorBottomBar().editorContent = bottomBar.areaContent
            }
        }
    }

    @Test("In a narrow bar the pane's trailing items go first, then the host's, and leading ones stay")
    func narrowBar() {
        let host = BottomBarHost(width: 400)
        let items = (0..<4).map { _ in makeItem() }
        host.bottomBar.areaContent.leadingItemGroups = [[items[0]]]
        host.bottomBar.areaContent.trailingItemGroups = [[items[3]]]
        host.bottomBar.editorContent = EditorBottomBarContent(
            leadingItemGroups: [[items[1]]],
            trailingItemGroups: [[items[2]]]
        )
        host.windowHost.layout()
        #expect(host.visibleViews == items.map(\.view))

        host.setWidth(170)
        #expect(host.visibleViews == [items[0].view, items[1].view, items[3].view])

        host.setWidth(100)
        #expect(host.visibleViews == [items[0].view, items[1].view])

        host.setWidth(400)
        #expect(host.visibleViews == items.map(\.view))
        host.windowHost.tearDown()
    }

    @Test("Content doesn't keep the bar it was shown in")
    func lifetimeOfBar() {
        let content = EditorBottomBarContent(leadingItemGroups: [[makeItem()]])
        weak var weakBottomBar: EditorBottomBar?
        autoreleasepool {
            let bottomBar = EditorBottomBar()
            bottomBar.editorContent = content
            weakBottomBar = bottomBar
            #expect(content.bottomBar === bottomBar)
        }

        #expect(weakBottomBar == nil)
        content.leadingItemGroups = []

        let host = BottomBarHost()
        let item = makeItem()
        content.leadingItemGroups = [[item]]
        host.bottomBar.editorContent = content
        host.windowHost.layout()
        #expect(host.visibleViews == [item.view])
        host.windowHost.tearDown()
    }

    // MARK: - Text

    @Test("A text item looks like the caret position in Xcode")
    func appearanceOfText() throws {
        let item = EditorStatusTextItem(text: "Line: 12  Col: 5")
        let label = try #require(item.view as? NSTextField)

        #expect(label.stringValue == "Line: 12  Col: 5")
        #expect(label.font == .monospacedDigitSystemFont(ofSize: 11, weight: .medium))
        #expect(label.textColor == .secondaryLabelColor)
        #expect(!label.isEditable && !label.isSelectable)
        #expect(item.leadingMargin == 6)
        #expect(item.trailingMargin == 6)
    }

    @Test("The items beside a text move when it gets longer or shorter, without new groups")
    func changeOfText() throws {
        let host = BottomBarHost()
        let positionItem = EditorStatusTextItem(text: "Line: 1  Col: 1")
        let neighborItem = makeItem()
        let areaItem = makeItem()
        host.bottomBar.areaContent.trailingItemGroups = [[areaItem]]
        host.bottomBar.editorContent = EditorBottomBarContent(trailingItemGroups: [[neighborItem, positionItem]])
        host.windowHost.layout()
        let neighborView = try #require(neighborItem.view as? ItemView)
        let initialFrame = neighborView.frame
        let initialTextWidth = positionItem.view.frame.width

        positionItem.text = "Line: 123456  Col: 12"
        host.windowHost.layout()
        let addedWidth = positionItem.view.frame.width - initialTextWidth
        #expect(addedWidth > 0)
        #expect(neighborView.frame.minX == initialFrame.minX - addedWidth)

        positionItem.text = "Line: 1  Col: 1"
        host.windowHost.layout()
        #expect(neighborView.frame == initialFrame)
        #expect(neighborView.superviewChangeCount == 1)
        host.windowHost.tearDown()
    }

    @Test("An empty text leaves the bar along with its separator, and comes back with the next one")
    func emptyText() {
        let host = BottomBarHost()
        let positionItem = EditorStatusTextItem()
        host.bottomBar.areaContent.trailingItemGroups = [[makeItem()]]
        host.bottomBar.editorContent = EditorBottomBarContent(trailingItemGroups: [[positionItem]])
        host.windowHost.layout()
        #expect(positionItem.isHidden)
        #expect(host.visibleSeparatorCount == 0)

        positionItem.text = "3 lines"
        host.windowHost.layout()
        #expect(!positionItem.isHidden)
        #expect(!positionItem.view.isHidden)
        #expect(host.visibleSeparatorCount == 1)

        positionItem.text = ""
        host.windowHost.layout()
        #expect(positionItem.view.isHidden)
        #expect(host.visibleSeparatorCount == 0)
        host.windowHost.tearDown()
    }

    @Test("A text the host has hidden stays hidden while it changes")
    func textHiddenByHost() {
        let item = EditorStatusTextItem(text: "Line: 1  Col: 1")
        #expect(!item.isHidden)

        item.isHidden = true
        item.text = "Line: 2  Col: 1"
        #expect(item.isHidden)
        item.text = ""
        item.text = "Line: 3  Col: 1"
        #expect(item.isHidden)

        item.isHidden = false
        #expect(!item.isHidden)
        item.text = ""
        item.isHidden = false
        #expect(item.isHidden)
    }

    @Test("A text without room for all of it is hidden, never cut off")
    func textInNarrowBar() {
        let host = BottomBarHost(width: 300)
        let leadingItem = makeItem()
        let positionItem = EditorStatusTextItem(text: "Line: 12345  Col: 123")
        let textWidth = positionItem.view.frame.width
        host.bottomBar.areaContent.leadingItemGroups = [[leadingItem]]
        host.bottomBar.editorContent = EditorBottomBarContent(trailingItemGroups: [[positionItem]])
        host.windowHost.layout()
        #expect(!positionItem.view.isHidden)

        // From the leading edge: a margin of 8, the leading item, the text, its own margin of 6, and 8 again.
        // The room before the text gives way, as nothing is cut off by that.
        let neededWidth = 8 + 40 + textWidth + 6 + 8
        for (width, isHidden) in [(neededWidth + 1, false), (neededWidth - 1, true), (90, true), (300, false)] {
            host.setWidth(width)
            #expect(positionItem.view.isHidden == isHidden, "at a width of \(width)")
            #expect(positionItem.view.frame.width == textWidth)
        }
        host.windowHost.tearDown()
    }

    @Test("A text with line breaks stays on one line")
    func textWithLineBreaks() {
        let singleLineItem = EditorStatusTextItem(text: "3 errors")

        let item = EditorStatusTextItem(text: "3 errors\nin 2 files\r\nand more")

        #expect(item.view.frame.height == singleLineItem.view.frame.height)
        #expect(item.view.frame.width > singleLineItem.view.frame.width)

        // Nothing is left to show of these.
        item.text = "\n\r\n"
        #expect(item.isHidden)
        item.text = "\nDone\n"
        #expect(!item.isHidden)
    }

    @Test("All digits are equally wide")
    func widthOfDigits() {
        let item = EditorStatusTextItem(text: "111")
        let width = item.view.frame.width
        #expect(width > 0)

        item.text = "888"

        #expect(item.view.frame.width == width)
    }

    // MARK: - Container

    @Test("The content fills the container, and scroll views stop with their last line above the bar")
    func contentUnderBar() {
        let host = ContainerHost()
        let barHeight = host.container.bottomBar.frame.height
        #expect(barHeight == host.container.bottomBar.intrinsicContentSize.height)
        #expect(host.splitView.convert(host.splitView.bounds, to: host.container) == host.container.bounds)

        for scrollView in host.scrollViews {
            #expect(scrollView.convert(scrollView.bounds, to: host.container).minY == 0)
            #expect(scrollView.contentInsets.bottom == barHeight)

            host.scrollToEnd(scrollView)
            let documentFrame = host.documentFrame(in: scrollView)
            #expect(documentFrame.minY == barHeight)
        }
        host.windowHost.tearDown()
    }

    @Test("A hidden bar gives its room back, and takes it again")
    func hiddenBar() {
        let host = ContainerHost()
        let container = host.container
        let barHeight = container.bottomBar.frame.height

        container.isBottomBarHidden = true
        host.windowHost.layout()
        #expect(container.bottomBar.isHidden)
        #expect(container.bottomBarBackgroundView.isHidden)
        #expect(container.backgroundCaptureView?.isHidden ?? true)
        #expect(host.scrollViews.map(\.contentInsets.bottom) == [0, 0])
        #expect(host.isHitInContent(at: NSPoint(x: 300, y: 10)))

        container.isBottomBarHidden = false
        host.windowHost.layout()
        #expect(!container.bottomBar.isHidden)
        #expect(!container.bottomBarBackgroundView.isHidden)
        #expect(!(container.backgroundCaptureView?.isHidden ?? false))
        #expect(host.scrollViews.map(\.contentInsets.bottom) == [barHeight, barHeight])
        host.windowHost.tearDown()
    }

    @Test("The safe area the host adds to its own content is left alone")
    func safeAreaOfHost() {
        let host = ContainerHost()
        let barHeight = host.container.bottomBar.frame.height

        host.splitView.additionalSafeAreaInsets.bottom = 20
        host.windowHost.layout()
        #expect(host.splitView.safeAreaInsets.bottom == barHeight + 20)

        host.container.isBottomBarHidden = true
        host.windowHost.layout()
        #expect(host.splitView.safeAreaInsets.bottom == 20)
        #expect(host.splitView.additionalSafeAreaInsets.bottom == 20)
        host.windowHost.tearDown()
    }

    @Test("The bar lies above what already covers the bottom of the container, and so does the last line")
    func safeAreaOfContainer() {
        let host = ContainerHost()
        let container = host.container
        let barHeight = container.bottomBar.frame.height

        container.additionalSafeAreaInsets.bottom = 30
        host.windowHost.layout()

        #expect(container.bottomBar.frame.minY == 30)
        #expect(container.bottomBar.frame.height == barHeight)
        #expect(container.bottomBarBackgroundView.frame == container.bottomBar.frame)
        for scrollView in host.scrollViews {
            host.scrollToEnd(scrollView)
            #expect(host.documentFrame(in: scrollView).minY == container.bottomBar.frame.maxY)
        }
        host.windowHost.tearDown()
    }

    @Test("A container lower than the bar doesn't let it out at the top")
    func containerLowerThanBar() {
        let windowHost = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 600, height: 300))
        let rootView = NSView()
        let container = EditorBottomBarContainerView(contentView: NSView())
        container.translatesAutoresizingMaskIntoConstraints = false
        rootView.addSubview(container)
        NSLayoutConstraint.activate([
            container.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            container.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),
            container.heightAnchor.constraint(equalToConstant: 10),
        ])
        windowHost.host(rootView)

        #expect(container.frame.height == 10)
        #expect(container.bottomBar.frame.height == container.bottomBar.intrinsicContentSize.height)
        #expect(container.bottomBar.visibleRect.height == 10)
        windowHost.tearDown()
    }

    @Test("The background is the system's edge effect where there is one, and a material otherwise")
    func backgroundOfBar() throws {
        let host = ContainerHost()
        let container = host.container
        let backgroundView = container.bottomBarBackgroundView
        #expect(backgroundView.frame == container.bottomBar.frame)

        if let captureView = container.backgroundCaptureView {
            #expect(IDEKitModule.usesAppleInternal)
            #expect(captureView.frame == container.bottomBar.frame)
            #expect(
                container.subviews
                    == [captureView, container.contentSafeAreaView, backgroundView, container.bottomBar]
            )
        } else {
            let visualEffectView = try #require(backgroundView as? NSVisualEffectView)
            #expect(visualEffectView.material == .headerView)
            #expect(visualEffectView.blendingMode == .withinWindow)
            #expect(container.subviews == [container.contentSafeAreaView, backgroundView, container.bottomBar])
        }
        if #available(macOS 26.0, *) {
            #expect((container.backgroundCaptureView != nil) == IDEKitModule.usesAppleInternal)
        } else {
            #expect(container.backgroundCaptureView == nil)
        }
        host.windowHost.tearDown()
    }

    @Test("A click between the items stays with the bar, and one above it goes to the content")
    func clicksOnBar() throws {
        let host = ContainerHost()
        let bottomBar = host.container.bottomBar
        let button = NSButton(title: "Debug", target: nil, action: nil)
        button.sizeToFit()
        bottomBar.areaContent.leadingItemGroups = [[NSControlBarItem(view: button)]]
        host.windowHost.layout()

        let barHeight = bottomBar.frame.height
        for point in [NSPoint(x: 300, y: 10), NSPoint(x: 1, y: 1), NSPoint(x: 300, y: barHeight - 0.5)] {
            let hitView = try #require(host.container.hitTest(point))
            #expect(hitView.isDescendant(of: bottomBar), "at \(point)")
        }
        let buttonCenter = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: host.container)
        #expect(host.container.hitTest(buttonCenter) === button)
        #expect(host.isHitInContent(at: NSPoint(x: 100, y: barHeight + 1)))
        host.windowHost.tearDown()
    }

    @Test("The pointer over the bar is an arrow, not the I-beam of the text below")
    func pointerOverBar() throws {
        let container = EditorBottomBarContainerView(contentView: NSView())
        let interaction = try #require(container.bottomBar.interactions.first as? NSCursorInteraction)
        #expect(interaction.cursor == .arrow)
        #expect(interaction.isEnabled)
    }

    @Test("Beside a sidebar the items keep to the safe area, and the background doesn't")
    func barUnderSidebar() {
        let host = ContainerHost()
        let container = host.container
        let item = makeItem()
        container.bottomBar.areaContent.leadingItemGroups = [[item]]

        container.additionalSafeAreaInsets.left = 200
        host.windowHost.layout()

        let bottomBar = container.bottomBar
        #expect(bottomBar.controlBar.frame.minX == 200)
        #expect(bottomBar.controlBar.frame.maxX == container.bounds.maxX)
        #expect(item.view.convert(item.view.bounds, to: container).minX >= 208)
        #expect(bottomBar.borderView.frame.width == container.bounds.width)
        #expect(container.bottomBarBackgroundView.frame.width == container.bounds.width)
        host.windowHost.tearDown()
    }
}
