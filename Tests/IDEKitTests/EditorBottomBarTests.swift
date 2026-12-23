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
        bottomBar.controlBar.subviews.filter { !($0 is ItemView) && !$0.isHidden }.count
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
}
