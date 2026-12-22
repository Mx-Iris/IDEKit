import AppKit
import IDEKit
import Testing
@testable import TestingSupport

@MainActor
private final class ToolbarTestDelegate: NSObject, NSToolbarDelegate {
    let itemsByIdentifier: [NSToolbarItem.Identifier: NSToolbarItem]
    let orderedIdentifiers: [NSToolbarItem.Identifier]

    init(items: [NSToolbarItem], orderedIdentifiers: [NSToolbarItem.Identifier]? = nil) {
        self.itemsByIdentifier = Dictionary(uniqueKeysWithValues: items.map { ($0.itemIdentifier, $0) })
        self.orderedIdentifiers = orderedIdentifiers ?? items.map(\.itemIdentifier)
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

@Suite("TitleToolbarItem, TitleActivityIndicatorView, and NavigationHistoryToolbarItem", .serialized)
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
    @Test("TitleToolbarItem preserves centered item alignment and prefersWholeText overflows trailing item first")
    func titleToolbarItemCenteredAlignmentAndPrefersWholeText() throws {
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 640, height: 300))
        defer { host.tearDown() }
        host.window.titleVisibility = .hidden
        host.window.toolbarStyle = .unified

        let titleItem = TitleToolbarItem(
            itemIdentifier: NSToolbarItem.Identifier("IDEKit.Title"),
            showsActivity: false
        )
        titleItem.displayTitle = "Short"

        let centerItem = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("IDEKit.Center"))
        centerItem.label = "Center"
        let centerButton = NSButton(title: "Target", target: nil, action: nil)
        centerItem.view = centerButton

        let trailingItem = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("IDEKit.Trailing"))
        trailingItem.label = "Trailing"
        trailingItem.view = NSButton(title: "Action", target: nil, action: nil)

        let delegate = ToolbarTestDelegate(
            items: [titleItem, centerItem, trailingItem],
            orderedIdentifiers: [
                titleItem.itemIdentifier,
                .flexibleSpace,
                centerItem.itemIdentifier,
                .flexibleSpace,
                trailingItem.itemIdentifier,
            ]
        )
        let toolbar = NSToolbar(identifier: "IDEKit.TitleCenteredTest")
        toolbar.delegate = delegate
        toolbar.displayMode = .iconOnly
        toolbar.centeredItemIdentifiers = [centerItem.itemIdentifier]
        host.window.toolbar = toolbar
        host.layout()

        let shortCenterMidX = centerButton.convert(centerButton.bounds, to: nil).midX

        // Extending title beyond the window width with prefersWholeText = false must NOT shift the centered item.
        titleItem.displayTitle = String(repeating: "LongDocumentName", count: 10)
        host.layout()
        let longCenterMidX = centerButton.convert(centerButton.bounds, to: nil).midX
        #expect(abs(longCenterMidX - shortCenterMidX) <= 1.5)

        // Enabling prefersWholeText activates wholeTextWidthConstraint at priority 300 (> 200),
        // keeping the title wider and pushing overflowable trailing items into overflow before compressing.
        #expect(!titleItem.wholeTextWidthConstraint.isActive)
        titleItem.prefersWholeText = true
        host.layout()
        #expect(titleItem.wholeTextWidthConstraint.isActive)
        #expect(titleItem.wholeTextWidthConstraint.priority == TitleToolbarItem.wholeTextPriority)
        let visibleAfterWholeText = toolbar.visibleItems?.map(\.itemIdentifier) ?? []
        #expect(!visibleAfterWholeText.contains(trailingItem.itemIdentifier))
    }

    @MainActor
    @Test("TitleActivityIndicatorView starts indeterminate rotation non-animated, stops cleanly, avoids duplicate timers, and dims in non-key window")
    func titleActivityIndicatorIndeterminateAndNonKeyContracts() async throws {
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 200, height: 120))
        defer { host.tearDown() }

        let indicator = TitleActivityIndicatorView()
        host.host(indicator)
        // Offscreen TestWindowHost window is not key, so indicator must dim to 0.5 opacity.
        #expect(!indicator.isInKeyWindow)
        #expect(indicator.alphaValue == 0.5)

        let indeterminateState = ToolbarActivityState(
            reportIdentifier: UUID(),
            isCompleted: false,
            segments: [ActivityTextSegment("Loading", priority: 1)],
            progress: .indeterminate,
            activityCount: 3
        )
        // Non-animated / initial indeterminate transition must start rotating immediately.
        // Per Xcode 27 IDEActivityWindowTitleView contract, count badge stays hidden while indeterminate.
        indicator.apply(indeterminateState, animated: false)
        #expect(indicator.trackLayer.opacity == 1)
        #expect(indicator.iconLayer.opacity == 0)
        #expect(indicator.countLabel.isHidden)
        #expect(indicator.isRotatingIndeterminately)
        #expect(indicator.indeterminateStepCount == 1)

        // Non-animated transition back to determinate must stop indeterminate rotation and show count badge.
        let determinateState = ToolbarActivityState(
            reportIdentifier: UUID(),
            isCompleted: false,
            segments: [ActivityTextSegment("Indexing", priority: 1)],
            progress: .determinate(percent: 50),
            activityCount: 3
        )
        indicator.apply(determinateState, animated: false)
        #expect(!indicator.countLabel.isHidden)
        #expect(indicator.countLabel.stringValue == "3")
        #expect(!indicator.isRotatingIndeterminately)

        let stepCountAfterStop = indicator.indeterminateStepCount
        try await Task.sleep(for: .milliseconds(320))
        #expect(indicator.indeterminateStepCount == stepCountAfterStop)

        // Rapid indeterminate -> determinate -> indeterminate within one 0.25s step must cancel the
        // older rotation chain instead of running two chains at double speed.
        indicator.apply(indeterminateState, animated: true)
        indicator.apply(determinateState, animated: true)
        indicator.apply(indeterminateState, animated: true)
        let stepsRightAfterToggle = indicator.indeterminateStepCount
        try await Task.sleep(for: .milliseconds(320))
        // Exactly one 0.25s interval elapsed -> at most 1 additional step (2 would indicate duplicate chain).
        #expect(indicator.indeterminateStepCount == stepsRightAfterToggle + 1)

        // Stop rotation before test ends.
        indicator.apply(determinateState, animated: false)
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
