import AppKit
import IDEKit
import Testing
@testable import TestingSupport

@MainActor
private final class ToolbarTestDelegate: NSObject, NSToolbarDelegate {
    let itemsByIdentifier: [NSToolbarItem.Identifier: NSToolbarItem]
    let orderedIdentifiers: [NSToolbarItem.Identifier]

    init(items: [NSToolbarItem]) {
        self.itemsByIdentifier = Dictionary(uniqueKeysWithValues: items.map { ($0.itemIdentifier, $0) })
        self.orderedIdentifiers = items.map(\.itemIdentifier)
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        orderedIdentifiers
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        orderedIdentifiers
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        itemsByIdentifier[itemIdentifier]
    }
}

@Suite("TitleToolbarItem, TitleActivityIndicatorView, and NavigationHistoryToolbarItem")
struct TitleToolbarItemAndIndicatorTests {
    @MainActor
    @Test("TitleToolbarItem preserves layout priorities, compressedMinSize padding, and hover width ratchet")
    func titleToolbarItemLayoutAndHoverRatchet() {
        let item = TitleToolbarItem(
            itemIdentifier: NSToolbarItem.Identifier("IDEKit.Title"),
            showsActivity: true
        )
        item.displayTitle = "Machina — Very Long Workspace Document Title That Should Compress Cleanly"
        item.displaySubtitle = "arm64e"

        // Minimum width is strictly positive (never 0) and compressedMinSize includes 8pt viewer padding.
        let minimumWidth = item.minimumWidthConstraint.constant
        #expect(minimumWidth > 0)
        #expect(item.compressedMinSize.width == minimumWidth + 8)
        #expect(item.compressedMinSize.height == 0)

        // Applying an activity and hovering switches subtitle to activity text and ratchets width up in 20pt steps.
        let reportIdentifier = UUID()
        let longState = ToolbarActivityState(
            reportIdentifier: reportIdentifier,
            isCompleted: false,
            segments: [
                ActivityTextSegment("Indexing", priority: 2, separator: .primary),
                ActivityTextSegment("12 of 480 images", priority: 1),
            ],
            progress: .determinate(percent: 25),
            activityCount: 1
        )
        item.applyActivity(longState, animated: false)
        #expect(item.shownSubtitle == "arm64e")

        item.setPointerInside(true, animated: false)
        #expect(item.shownSubtitle == "Indexing \u{2022} 12 of 480 images")
        let widenedMaximum = item.maximumWidthConstraint.constant
        #expect(widenedMaximum.truncatingRemainder(dividingBy: 20) == 0)

        // Shorter text within the same report does not shrink the hovered width.
        let shorterSameReport = ToolbarActivityState(
            reportIdentifier: reportIdentifier,
            isCompleted: false,
            segments: [ActivityTextSegment("1/2", priority: 1)],
            progress: .determinate(percent: 50),
            activityCount: 1
        )
        item.applyActivity(shorterSameReport, animated: false)
        #expect(item.maximumWidthConstraint.constant >= widenedMaximum)

        // Leaving hover resets the ratchet and restores the item's own subtitle.
        item.setPointerInside(false, animated: false)
        #expect(item.shownSubtitle == "arm64e")
    }

    @MainActor
    @Test("TitleToolbarItem does not push trailing items into overflow in a real NSToolbar")
    func titleToolbarItemDoesNotOverflowTrailingItems() {
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 520, height: 300))
        defer { host.tearDown() }

        let titleItem = TitleToolbarItem(
            itemIdentifier: NSToolbarItem.Identifier("IDEKit.Title"),
            showsActivity: false
        )
        titleItem.displayTitle = String(repeating: "LongDocumentName", count: 8)
        let trailingItem = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("IDEKit.Trailing"))
        trailingItem.label = "Action"
        trailingItem.view = NSButton(title: "Run", target: nil, action: nil)

        let delegate = ToolbarTestDelegate(items: [titleItem, trailingItem])
        let toolbar = NSToolbar(identifier: "IDEKit.TitleOverflowTest")
        toolbar.delegate = delegate
        toolbar.displayMode = .iconOnly
        host.window.toolbar = toolbar
        host.layout()

        let visibleIdentifiers = toolbar.visibleItems?.map(\.itemIdentifier) ?? []
        #expect(visibleIdentifiers.contains(trailingItem.itemIdentifier))
    }

    @MainActor
    @Test("TitleActivityIndicatorView keeps trackLayer on view layer with group opacity off and caps count at 99")
    func titleActivityIndicatorLayerHierarchyAndCountCap() throws {
        let indicator = TitleActivityIndicatorView()
        let rootLayer = try #require(indicator.layer)

        #expect(rootLayer.allowsGroupOpacity == false)
        #expect(indicator.ringContainerLayer.allowsGroupOpacity == false)
        #expect(indicator.trackLayer.superlayer === rootLayer)
        #expect(indicator.progressLayer.superlayer === indicator.ringContainerLayer)

        let runningState = ToolbarActivityState(
            reportIdentifier: UUID(),
            isCompleted: false,
            segments: [ActivityTextSegment("Indexing", priority: 1)],
            progress: .determinate(percent: 40),
            activityCount: 150
        )
        indicator.apply(runningState, animated: false)
        #expect(!indicator.countLabel.isHidden)
        #expect(indicator.countLabel.stringValue == "99")
        #expect(indicator.trackLayer.opacity == 1)
        #expect(indicator.iconLayer.opacity == 0)

        let idleState = ToolbarActivityState(
            reportIdentifier: nil,
            isCompleted: false,
            segments: [],
            progress: nil,
            activityCount: 0
        )
        indicator.apply(idleState, animated: false)
        #expect(indicator.countLabel.isHidden)
        #expect(indicator.trackLayer.opacity == 0)
        #expect(indicator.iconLayer.opacity == 1)
    }

    @MainActor
    @Test("TitleDocumentIcon renders an at-least-slotSize non-template image")
    func titleDocumentIconDimensions() throws {
        let symbol = try #require(NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil))
        let rendered = TitleDocumentIcon.image(symbol: symbol, color: .systemBlue)
        #expect(!rendered.isTemplate)
        #expect(rendered.size.width >= TitleDocumentIcon.slotSize.width)
        #expect(rendered.size.height >= TitleDocumentIcon.slotSize.height)
    }

    @MainActor
    @Test("NavigationHistoryToolbarItem keeps action non-nil and attaches menus only when populated")
    func navigationHistoryToolbarItemContracts() {
        let item = NavigationHistoryToolbarItem(itemIdentifier: NSToolbarItem.Identifier("IDEKit.NavHistory"))
        #expect(item.segmentedControl.target != nil)
        #expect(item.segmentedControl.action != nil)

        var wentBackwardCount = 0
        var wentForwardCount = 0
        item.onGoBackward = { wentBackwardCount += 1 }
        item.onGoForward = { wentForwardCount += 1 }

        item.attachHistoryMenus(hasBackwardItems: false, hasForwardItems: false)
        #expect(item.segmentedControl.menu(forSegment: NavigationHistoryToolbarItem.backwardSegmentIndex) == nil)
        #expect(item.segmentedControl.menu(forSegment: NavigationHistoryToolbarItem.forwardSegmentIndex) == nil)

        item.attachHistoryMenus(hasBackwardItems: true, hasForwardItems: false)
        #expect(item.segmentedControl.menu(forSegment: NavigationHistoryToolbarItem.backwardSegmentIndex) === item.backwardHistoryMenu)
        #expect(item.segmentedControl.menu(forSegment: NavigationHistoryToolbarItem.forwardSegmentIndex) == nil)

        item.segmentedControl.selectedSegment = NavigationHistoryToolbarItem.backwardSegmentIndex
        item.segmentedControl.performClick(nil)
        item.segmentedControl.selectedSegment = NavigationHistoryToolbarItem.forwardSegmentIndex
        item.segmentedControl.performClick(nil)
        #expect(wentBackwardCount == 1)
        #expect(wentForwardCount == 1)
    }
}
