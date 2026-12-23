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

@Suite("Core AppKitPlus Closure Adapters", .serialized)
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

        // Context menu provider bridges through EditorJumpBarPathControl and respects isEnabled.
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 320, height: 32))
        defer { host.tearDown() }
        pathControl.frame = NSRect(x: 0, y: 0, width: 320, height: 24)
        host.host(pathControl)
        host.layout()

        var contextMenuRequestedFor: [String] = []
        let expectedMenu = NSMenu(title: "JumpBar")
        adapter.contextMenuProvider = { item in
            contextMenuRequestedFor.append(item.pathComponentName)
            return expectedMenu
        }
        let pathCell = try #require(pathControl.cell as? NSPopUpPathCell)
        let firstComponent = try #require(pathCell.pathComponentCells.first)
        let componentRect = pathCell.rect(of: firstComponent, withFrame: pathControl.bounds, in: pathControl)
        let componentMidpoint = NSPoint(x: componentRect.midX, y: componentRect.midY)

        #expect(pathControl.resolvedContextMenu(at: componentMidpoint) === expectedMenu)
        #expect(contextMenuRequestedFor == ["Root"])

        pathControl.isEnabled = false
        #expect(pathControl.resolvedContextMenu(at: componentMidpoint) == nil)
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
    @Test("NavigatorTextFilterFieldAdapter unregisters store observer on deinit, syncs live empty siblings, and saves Clear Recents")
    func navigatorTextFilterFieldAdapterObserverCleanupAndLiveSync() throws {
        let store = InMemoryFilterFieldStateStore()

        // Create and immediately release an adapter; its store observer must be unregistered.
        weak var weakEphemeralAdapter: NavigatorTextFilterFieldAdapter?
        autoreleasepool {
            let ephemeralField = NSFilterTokenField()
            let ephemeralAdapter = NavigatorTextFilterFieldAdapter(
                filterField: ephemeralField,
                recentFiltersGroupIdentifier: "cleanup-group",
                stateStore: store
            )
            weakEphemeralAdapter = ephemeralAdapter
            _ = ephemeralAdapter
        }
        #expect(weakEphemeralAdapter == nil)
        store.setFilterFieldState(Data([0x01]), forGroup: "cleanup-group")
        #expect(store.deliveredNotificationCount == 0)

        // UserDefaultsFilterFieldStateStore must also stop delivering after adapter deallocation.
        let suiteName = "IDEKit.Test.FilterStore.\(UUID().uuidString)"
        let isolatedDefaults = try #require(UserDefaults(suiteName: suiteName))
        defer { isolatedDefaults.removePersistentDomain(forName: suiteName) }
        let userDefaultsStore = UserDefaultsFilterFieldStateStore(userDefaults: isolatedDefaults)
        weak var weakUserDefaultsAdapter: NavigatorTextFilterFieldAdapter?
        autoreleasepool {
            let ephemeralField = NSFilterTokenField()
            let ephemeralAdapter = NavigatorTextFilterFieldAdapter(
                filterField: ephemeralField,
                recentFiltersGroupIdentifier: "defaults-cleanup",
                stateStore: userDefaultsStore
            )
            weakUserDefaultsAdapter = ephemeralAdapter
            _ = ephemeralAdapter
        }
        #expect(weakUserDefaultsAdapter == nil)
        userDefaultsStore.setFilterFieldState(Data([0x02]), forGroup: "defaults-cleanup")
        #expect(userDefaultsStore.deliveredNotificationCount == 0)

        // Two live empty adapters in the same group: saving in adapterA updates adapterB without adding active tokens.
        let firstField = NSFilterTokenField()
        let secondField = NSFilterTokenField()
        let firstAdapter = NavigatorTextFilterFieldAdapter(
            filterField: firstField,
            recentFiltersGroupIdentifier: "shared-group",
            stateStore: store
        )
        let secondAdapter = NavigatorTextFilterFieldAdapter(
            filterField: secondField,
            recentFiltersGroupIdentifier: "shared-group",
            stateStore: store
        )

        let token = try #require(firstAdapter.filterTokenField(firstField, tokensFor: "NSObject")?.first)
        let secondToken = try #require(firstAdapter.filterTokenField(firstField, tokensFor: "NSView")?.first)
        firstField.filterTokens = [token]
        // Replacing tokens moves `token` into NSFilterTokenField's recent filters list.
        firstField.filterTokens = [secondToken]
        #expect(store.deliveredNotificationCount >= 1)
        #expect(secondAdapter.currentFilter.terms.isEmpty)

        // Genuine Clear Recents contract: clearRecentFilters() does NOT notify the delegate, so
        // store stays stale until NSMenu.didSendActionNotification triggers saveState().
        let stateWithRecents = try #require(store.filterFieldState(forGroup: "shared-group"))
        let deliveriesBeforeClear = store.deliveredNotificationCount
        firstField.clearRecentFilters()
        #expect(store.filterFieldState(forGroup: "shared-group") == stateWithRecents)
        #expect(store.deliveredNotificationCount == deliveriesBeforeClear)

        NotificationCenter.default.post(name: NSMenu.didSendActionNotification, object: nil)
        #expect(store.filterFieldState(forGroup: "shared-group") != stateWithRecents)
        #expect(store.filterFieldState(forGroup: "shared-group") == firstField.encodedState)
        #expect(store.deliveredNotificationCount > deliveriesBeforeClear)

        // R3-1: Even when a sibling adapter has uncommitted free text, clearing recents in firstField
        // must NOT be overwritten by the sibling's stale recents during NSMenu.didSendActionNotification.
        firstField.filterTokens = [token]
        firstField.filterTokens = [secondToken]
        let stateBeforeSecondClear = try #require(store.filterFieldState(forGroup: "shared-group"))
        secondField.stringValue = "uncommitted-free-text"
        secondAdapter.filterTokenFieldDidChangeFilter(secondField)

        firstField.clearRecentFilters()
        NotificationCenter.default.post(name: NSMenu.didSendActionNotification, object: nil)
        #expect(store.filterFieldState(forGroup: "shared-group") != stateBeforeSecondClear)
        #expect(store.filterFieldState(forGroup: "shared-group") == firstField.encodedState)
        _ = secondAdapter
    }

    /// Types `text` at the end of the field editor one character at a time, as a keyboard does.
    @MainActor
    private func type(_ text: String, into fieldEditor: NSTextView) {
        for character in text {
            let endOfText = NSRange(location: (fieldEditor.string as NSString).length, length: 0)
            fieldEditor.selectedRange = endOfText
            fieldEditor.insertText(String(character), replacementRange: endOfText)
        }
    }

    // NSFilterTokenField reports typed text once typing has paused for 0.2 seconds, and hosts that filter a long list
    // on every report rely on it. Reading the field's whole value while it is edited reports the text at once.
    @MainActor
    @Test("NavigatorTextFilterFieldAdapter reports typed text once, after a pause, not at every key")
    func navigatorTextFilterFieldAdapterReportsTypingAfterAPause() async throws {
        let filterField = NSFilterTokenField(frame: NSRect(x: 0, y: 0, width: 240, height: 22))
        let adapter = NavigatorTextFilterFieldAdapter(
            filterField: filterField,
            recentFiltersGroupIdentifier: "typing",
            stateStore: InMemoryFilterFieldStateStore()
        )
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 320, height: 32))
        defer { host.tearDown() }
        host.host(filterField)
        var reportedTexts: [String] = []
        adapter.onFilterChange = { reportedTexts.append($0.typedText) }

        filterField.window?.makeFirstResponder(filterField)
        let fieldEditor = try #require(filterField.currentEditor() as? NSTextView)
        type("NSVi", into: fieldEditor)
        #expect(reportedTexts.isEmpty)

        let deadline = ContinuousClock.now + .seconds(5)
        while reportedTexts.isEmpty, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(reportedTexts == ["NSVi"])
        #expect(fieldEditor.string == "NSVi")
    }

    @MainActor
    @Test("A sibling NavigatorTextFilterFieldAdapter in the middle of typing does not write stale recents over Clear Recents")
    func navigatorTextFilterFieldAdapterTypingSiblingKeepsClearedRecents() throws {
        let store = InMemoryFilterFieldStateStore()
        let clearedField = NSFilterTokenField()
        let clearedAdapter = NavigatorTextFilterFieldAdapter(
            filterField: clearedField,
            recentFiltersGroupIdentifier: "shared-group",
            stateStore: store
        )
        let firstToken = try #require(clearedAdapter.filterTokenField(clearedField, tokensFor: "NSObject")?.first)
        let secondToken = try #require(clearedAdapter.filterTokenField(clearedField, tokensFor: "NSView")?.first)
        clearedField.filterTokens = [firstToken]
        clearedField.filterTokens = [secondToken]

        let typingField = NSFilterTokenField(frame: NSRect(x: 0, y: 0, width: 240, height: 22))
        let typingAdapter = NavigatorTextFilterFieldAdapter(
            filterField: typingField,
            recentFiltersGroupIdentifier: "shared-group",
            stateStore: store
        )
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 320, height: 32))
        defer { host.tearDown() }
        host.host(typingField)
        typingField.window?.makeFirstResponder(typingField)
        type("NSVi", into: try #require(typingField.currentEditor() as? NSTextView))

        clearedField.clearRecentFilters()
        NotificationCenter.default.post(name: NSMenu.didSendActionNotification, object: nil)

        #expect(store.filterFieldState(forGroup: "shared-group") == clearedField.encodedState)
        withExtendedLifetime(typingAdapter) {}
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

        // Pushing an empty-sections (footer-only) submenu and filtering must NEVER leak root items into it.
        let emptySectionsSubmenu = NavigationPopoverContent<String>(
            sections: [],
            footerItems: [.init(identifier: "footer-only", title: "Add Custom…")]
        )
        let emptyLevelAdapter = NavigationPopoverAdapter<String>()
        emptyLevelAdapter.content = NavigationPopoverContent(
            sections: [.init(title: "Root", items: [.init(identifier: "root-view", title: "UIView")])],
            footerItems: [.init(identifier: "empty-sub", title: "Empty Submenu", submenu: emptySectionsSubmenu)]
        )
        let emptyLevelController = emptyLevelAdapter.makePopoverController()
        let emptyLevelDelegate = try #require(emptyLevelController.delegate)
        let emptySubmenuFooter = try #require(emptyLevelController.footerItems.first)
        #expect(emptyLevelDelegate.navigationPopoverController?(emptyLevelController, didSelect: emptySubmenuFooter) == false)
        emptyLevelDelegate.navigationPopoverController?(emptyLevelController, filterStringDidChange: "uiview")
        #expect((emptyLevelController.filteredItems ?? []).isEmpty)

        // Selecting a leaf item reports via callback on close.
        var chosenItems: [String] = []
        adapter.onSelectItem = { chosenItems.append($0) }
        var simulatedTimestamp: TimeInterval = 42.5
        adapter.currentEventTimestamp = { simulatedTimestamp }
        delegate.navigationPopoverController?(controller, didCloseWithSelectedItem: uiViewItem)
        #expect(chosenItems == ["uiview"])

        // Reopening during the same mouse event timestamp that closed the popover must be ignored.
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 320, height: 200))
        defer { host.tearDown() }
        let picker = ToolbarPopoverPicker(style: .toolbar, accessibilityLabel: "Target")
        picker.title = "UIView"
        picker.frame = NSRect(x: 20, y: 20, width: 120, height: 28)
        host.host(picker)

        adapter.showPopover(from: picker)
        #expect(!picker.isShowingPopover)

        // Once the event timestamp advances, showPopover presents normally.
        simulatedTimestamp = 43.0
        adapter.showPopover(from: picker)
        #expect(picker.isShowingPopover)
        adapter.closePopover()
    }
}
