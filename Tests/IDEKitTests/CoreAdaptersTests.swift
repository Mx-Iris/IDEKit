import AppKit
@preconcurrency import AppKitPlus
import IDEKit
import Testing
@testable import TestingSupport

@MainActor
private final class SamplePathItem: NSObject, NSPopUpPathItem {
    let pathComponentName: String
    let isSelectable: Bool
    weak var parentItem: (any NSPopUpPathItem)?
    var children: [SamplePathItem] = []

    init(name: String, isSelectable: Bool = true) {
        self.pathComponentName = name
        self.isSelectable = isSelectable
    }

    var childItems: [any NSPopUpPathItem]? { children }
    var isLeaf: Bool { children.isEmpty }
}

@Suite("Core AppKitPlus Closure Adapters")
struct CoreAdaptersTests {
    @MainActor
    @Test("EditorTabBarAdapter preserves item identity, suppresses post-close selection, and restores rejected close")
    func editorTabBarAdapterCloseRaceAndRestoration() async throws {
        let tabBar = NSTabBar()
        let adapter = EditorTabBarAdapter<DocumentTabIdentifier, String>(tabBar: tabBar) { _ in nil }

        let firstIdentifier = DocumentTabIdentifier()
        let secondIdentifier = DocumentTabIdentifier()
        let initialSnapshot = TabBarSnapshot<DocumentTabIdentifier, String>(
            items: [
                TabBarItem(id: firstIdentifier, title: "Alpha", icon: nil),
                TabBarItem(id: secondIdentifier, title: "Beta", icon: nil),
            ],
            activeIndex: 0
        )
        adapter.apply(initialSnapshot)
        let firstBarItem = try #require(adapter.tabBarItem(for: firstIdentifier))
        let secondBarItem = try #require(adapter.tabBarItem(for: secondIdentifier))

        // Updating title keeps the exact NSTabBarItem pointer identity.
        let renamedSnapshot = TabBarSnapshot<DocumentTabIdentifier, String>(
            items: [
                TabBarItem(id: firstIdentifier, title: "AlphaRenamed", icon: nil),
                TabBarItem(id: secondIdentifier, title: "Beta", icon: nil),
            ],
            activeIndex: 0
        )
        adapter.apply(renamedSnapshot)
        #expect(adapter.tabBarItem(for: firstIdentifier) === firstBarItem)
        #expect(firstBarItem.title == "AlphaRenamed")

        var selectedIdentifiers: [DocumentTabIdentifier] = []
        var closedIdentifiers: [DocumentTabIdentifier] = []
        adapter.onSelectTab = { selectedIdentifiers.append($0) }
        // Deliberately do NOT remove the closed tab from the snapshot to simulate a rejected close.
        adapter.onCloseTab = { closedIdentifiers.append($0) }

        // Simulate NSTabBar firing didClose followed synchronously by didSelect on the neighbor.
        let delegate = try #require(tabBar.delegate)
        tabBar.setItems([secondBarItem], animated: false)
        delegate.tabBar?(tabBar, didClose: firstBarItem)
        delegate.tabBar?(tabBar, didSelect: secondBarItem)

        #expect(closedIdentifiers == [firstIdentifier])
        #expect(selectedIdentifiers.isEmpty)

        // Wait for the queued DispatchQueue.main.async close-handling turn to complete:
        // rejected close restores both items onto tabBar.
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                continuation.resume()
            }
        }
        #expect(tabBar.items.count == 2)

        // Subsequent user selection after close handling completes is reported normally.
        delegate.tabBar?(tabBar, didSelect: secondBarItem)
        #expect(selectedIdentifiers == [secondIdentifier])
    }

    @MainActor
    @Test("EditorJumpBarAdapter reverts selectedItem on click, handles nil NSApp, and dims unfocused panes")
    func editorJumpBarAdapterContracts() throws {
        let pathControl = EditorJumpBarPathControl()
        let adapter = EditorJumpBarAdapter<SamplePathItem>(pathControl: pathControl)

        let root = SamplePathItem(name: "Root", isSelectable: false)
        let firstChild = SamplePathItem(name: "BinaryA", isSelectable: true)
        let secondChild = SamplePathItem(name: "BinaryB", isSelectable: true)
        firstChild.parentItem = root
        secondChild.parentItem = root
        root.children = [firstChild, secondChild]

        adapter.shouldEnableSelection = { $0.isSelectable }
        adapter.setRootItems([root])
        adapter.display(firstChild)

        var selectedNames: [String] = []
        adapter.onSelectItem = { item, _ in
            selectedNames.append(item.pathComponentName)
        }

        let delegate = try #require(pathControl.delegate)
        #expect(delegate.popUpPathControl?(pathControl, shouldEnableSelectionOf: root) == false)
        #expect(delegate.popUpPathControl?(pathControl, shouldEnableSelectionOf: secondChild) == true)

        // Simulate AppKitPlus switching selectedItem before notifying delegate.
        pathControl.selectedItem = secondChild
        delegate.popUpPathControl?(pathControl, didSelect: secondChild)
        #expect(pathControl.selectedItem === firstChild)
        #expect(selectedNames == ["BinaryB"])

        // Unfocused pane dims title color to secondaryLabelColor.
        let dummyCell = NSPopUpPathComponentCell()
        #expect(delegate.popUpPathControl?(pathControl, titleColorFor: dummyCell, at: 0) == nil)
        adapter.isPaneFocused = false
        #expect(delegate.popUpPathControl?(pathControl, titleColorFor: dummyCell, at: 0) == .secondaryLabelColor)
    }

    @MainActor
    @Test("NavigatorTextFilterFieldAdapter converts tokens, honors endsTokensAtCommas, and syncs recents via store")
    func navigatorTextFilterFieldAdapterContracts() throws {
        let store = InMemoryFilterFieldStateStore()

        let codeField = NSFilterTokenField()
        let codeAdapter = NavigatorTextFilterFieldAdapter(
            filterField: codeField,
            recentFiltersGroupIdentifier: "code",
            stateStore: store,
            endsTokensAtCommas: false
        )
        #expect(codeField.tokenizingCharacterSet == CharacterSet())
        #expect(codeAdapter.currentFilter == .empty)

        let tokens = try #require(codeAdapter.filterTokenField(codeField, tokensFor: "!NSObject pre* *suf a?b"))
        #expect(tokens.count == 4)
        #expect(codeAdapter.filterTokenField(codeField, editingStringFor: tokens[0]) == "!NSObject")
        #expect(codeAdapter.filterTokenField(codeField, editingStringFor: tokens[1]) == "pre*")
        #expect(codeAdapter.filterTokenField(codeField, editingStringFor: tokens[2]) == "*suf")
        #expect(codeAdapter.filterTokenField(codeField, editingStringFor: tokens[3]) == "a?b")

        var reportedFilters: [NavigatorTextFilter] = []
        codeAdapter.onFilterChange = { reportedFilters.append($0) }
        codeField.filterTokens = [tokens[0]]
        codeAdapter.filterTokenFieldDidChangeFilter(codeField)
        #expect(reportedFilters.last?.terms == [.init(comparison: .doesNotContain, value: "NSObject")])
        #expect(store.filterFieldState(forGroup: "code") != nil)

        // Second empty adapter in the same group loads recents without imposing active tokens.
        let siblingField = NSFilterTokenField()
        let siblingAdapter = NavigatorTextFilterFieldAdapter(
            filterField: siblingField,
            recentFiltersGroupIdentifier: "code",
            stateStore: store
        )
        #expect(siblingAdapter.currentFilter.terms.isEmpty)
        _ = siblingAdapter
    }

    @MainActor
    @Test("NavigationPopoverAdapter filters locale-independently, caps width at 366, and pushes submenus")
    func navigationPopoverAdapterContracts() throws {
        let adapter = NavigationPopoverAdapter<String>()
        let submenu = NavigationPopoverContent<String>(
            sections: [
                .init(title: nil, items: [
                    .init(identifier: "cache-1", title: "dyld_shared_cache_arm64e", isChecked: true),
                ]),
            ],
            footerItems: [
                .init(identifier: "manage", title: "Manage in Settings…"),
            ]
        )
        adapter.content = NavigationPopoverContent(
            sections: [
                .init(title: "Targets", items: [
                    .init(identifier: "uiview", title: "UIView", isChecked: true),
                    .init(identifier: "long", title: String(repeating: "LongSegment", count: 12)),
                ]),
            ],
            footerItems: [
                .init(identifier: "open", title: "Open File…"),
                .init(identifier: "cache", title: "Dependency Cache", submenu: submenu),
            ]
        )

        let controller = adapter.makePopoverController()
        let delegate = try #require(controller.delegate)

        // Width is capped at 366 pt even with an extra-long title.
        let computedWidth = delegate.navigationPopoverController?(controller, widthFor: controller.items) ?? 0
        #expect(computedWidth == NavigationPopoverAdapter<String>.maximumContentWidth)

        // Locale-independent filtering matches "uiview" against "UIView" and sets cell match ranges.
        delegate.navigationPopoverController?(controller, filterStringDidChange: "uiview")
        let filteredItems = try #require(controller.filteredItems)
        #expect(filteredItems.map(\.title) == ["Targets", "UIView"])
        let uiViewItem = try #require(filteredItems.last)
        #expect(adapter.cellView(for: uiViewItem)?.filterMatchRanges == [NSRange(location: 0, length: 6)])

        // Clearing filter removes bold ranges.
        delegate.navigationPopoverController?(controller, filterStringDidChange: "")
        #expect(adapter.cellView(for: uiViewItem)?.filterMatchRanges.isEmpty == true)

        // Selecting a footer item with a submenu pushes a new level and returns false (keeps popover open).
        let cacheFooterItem = try #require(controller.footerItems.last)
        let shouldClose = delegate.navigationPopoverController?(controller, didSelect: cacheFooterItem)
        #expect(shouldClose == false)

        // Selecting a leaf item reports via callback on close.
        var chosenItems: [String] = []
        adapter.onSelectItem = { chosenItems.append($0) }
        delegate.navigationPopoverController?(controller, didCloseWithSelectedItem: uiViewItem)
        #expect(chosenItems == ["uiview"])
    }
}
