import Foundation

/// One tab of an editor pane, carrying a stable identity and its own navigation history.
public struct DocumentTab<Entry: EditorNavigationEntry>: Hashable, Identifiable, Sendable {
    public typealias ID = DocumentTabIdentifier

    public let id: ID

    public var history: NavigationHistory<Entry>

    public init(id: ID = ID(), history: NavigationHistory<Entry> = NavigationHistory()) {
        self.id = id
        self.history = history
    }

    public var currentEntry: Entry? {
        history.currentEntry
    }

    public var isEmpty: Bool {
        history.entries.isEmpty
    }
}

/// One editor pane holding a non-empty ordered list of tabs and the currently active tab.
public struct EditorPane<Entry: EditorNavigationEntry>: Hashable, Identifiable, Sendable {
    public typealias ID = EditorPaneIdentifier

    public let id: ID

    /// Always non-empty when managed by `EditorArea`.
    public internal(set) var tabs: [DocumentTab<Entry>]

    public internal(set) var activeTabIdentifier: DocumentTabIdentifier

    public init(id: ID = ID(), tab: DocumentTab<Entry> = DocumentTab()) {
        self.id = id
        self.tabs = [tab]
        self.activeTabIdentifier = tab.id
    }

    public var activeTab: DocumentTab<Entry> {
        tabs[activeTabIndex]
    }

    public var activeTabIndex: Int {
        tabs.firstIndex { $0.id == activeTabIdentifier } ?? 0
    }

    public func index(ofTab tabIdentifier: DocumentTabIdentifier) -> Int? {
        tabs.firstIndex { $0.id == tabIdentifier }
    }

    /// `true` when the pane holds a single empty tab.
    public var isEmpty: Bool {
        tabs.count == 1 && tabs[0].history.entries.isEmpty
    }
}

/// Value-type state machine for a multi-pane, multi-tab desktop IDE editor area.
///
/// Every mutating method preserves three structural invariants:
/// 1. There is always at least one pane.
/// 2. Every pane always holds at least one tab.
/// 3. `focusedPaneIdentifier` always refers to an existing pane in `panes`.
public struct EditorArea<Entry: EditorNavigationEntry>: Hashable, Sendable {
    /// What ⌘W closes, ordered tab -> pane -> window.
    public enum CloseTarget: Hashable, Sendable {
        case tab(DocumentTabIdentifier)
        case pane(EditorPaneIdentifier)
        case window
    }

    public private(set) var layout: EditorLayout

    public private(set) var panes: [EditorPaneIdentifier: EditorPane<Entry>]

    public private(set) var focusedPaneIdentifier: EditorPaneIdentifier

    /// Starts with a single pane holding one empty tab.
    public init() {
        let initialPane = EditorPane<Entry>()
        self.layout = EditorLayout(pane: initialPane.id)
        self.panes = [initialPane.id: initialPane]
        self.focusedPaneIdentifier = initialPane.id
    }

    public var focusedPane: EditorPane<Entry> {
        guard let pane = panes[focusedPaneIdentifier] else {
            preconditionFailure("The focused editor pane is not one of the editor area's panes")
        }
        return pane
    }

    /// Panes ordered by `layout.paneIdentifiers` (left to right, top to bottom).
    public var orderedPanes: [EditorPane<Entry>] {
        layout.paneIdentifiers.compactMap { panes[$0] }
    }

    public subscript(paneIdentifier: EditorPaneIdentifier) -> EditorPane<Entry>? {
        panes[paneIdentifier]
    }

    public func paneIdentifier(containing tabIdentifier: DocumentTabIdentifier) -> EditorPaneIdentifier? {
        panes.values.first { $0.index(ofTab: tabIdentifier) != nil }?.id
    }

    /// Whether closing `paneIdentifier` changes anything: it is one of multiple panes, or the sole
    /// pane while non-empty.
    public func canClosePane(_ paneIdentifier: EditorPaneIdentifier) -> Bool {
        guard let pane = panes[paneIdentifier] else { return false }
        return panes.count > 1 || !pane.isEmpty
    }

    /// `true` when no tab in any pane has recorded an entry.
    public var hasShownNothing: Bool {
        panes.values.allSatisfy { pane in
            pane.tabs.allSatisfy(\.isEmpty)
        }
    }

    /// What ⌘W closes: the active tab if the focused pane has multiple tabs, else the focused pane
    /// if multiple panes exist, else the window.
    public var closeTarget: CloseTarget {
        let currentFocusedPane = focusedPane
        if currentFocusedPane.tabs.count > 1 {
            return .tab(currentFocusedPane.activeTabIdentifier)
        }
        if panes.count > 1 {
            return .pane(focusedPaneIdentifier)
        }
        return .window
    }

    // MARK: - Opening

    /// Shows `entry` at `destination`, returning the pane that displays it and now has focus.
    @discardableResult
    public mutating func open(_ entry: Entry, in destination: EditorOpenDestination) -> EditorPaneIdentifier {
        switch destination {
        case .focusedTab:
            updateActiveTab(ofPane: focusedPaneIdentifier) { $0.history.record(entry) }
        case .newTab:
            addTab(DocumentTab(history: NavigationHistory(entry: entry)), toPane: focusedPaneIdentifier)
        case .nextEditorPane:
            if panes.count == 1 {
                let placement: EditorPanePlacement = layout.orientation == .sideBySide ? .onRight : .below
                insertPane(
                    EditorPane(tab: DocumentTab(history: NavigationHistory(entry: entry))),
                    placed: placement,
                    relativeTo: focusedPaneIdentifier
                )
            } else {
                focusedPaneIdentifier = layout.paneIdentifier(after: focusedPaneIdentifier)
                updateActiveTab(ofPane: focusedPaneIdentifier) { $0.history.record(entry) }
            }
        }
        return focusedPaneIdentifier
    }

    /// Shows `entry` at `target`, returning the pane that displays it and now has focus, or `nil`
    /// when the target's pane is no longer in the area.
    @discardableResult
    public mutating func open(_ entry: Entry, at target: EditorPaneTarget) -> EditorPaneIdentifier? {
        switch target {
        case .pane(let paneIdentifier):
            guard panes[paneIdentifier] != nil else { return nil }
            focusedPaneIdentifier = paneIdentifier
            updateActiveTab(ofPane: paneIdentifier) { $0.history.record(entry) }
        case .newPane(let placement, let sourcePaneIdentifier):
            guard panes[sourcePaneIdentifier] != nil else { return nil }
            insertPane(
                EditorPane(tab: DocumentTab(history: NavigationHistory(entry: entry))),
                placed: placement,
                relativeTo: sourcePaneIdentifier
            )
        }
        return focusedPaneIdentifier
    }

    /// Returns an existing tab already showing `entry` when opening in `.newTab` or
    /// `.nextEditorPane` should reuse it instead of opening a duplicate; always `nil` for
    /// `.focusedTab`.
    public func tabIdentifierToBringForward(
        insteadOfOpening entry: Entry,
        in destination: EditorOpenDestination
    ) -> DocumentTabIdentifier? {
        switch destination {
        case .focusedTab:
            nil
        case .newTab, .nextEditorPane:
            tabIdentifier(showing: entry)
        }
    }

    /// Searches for a tab currently displaying `entry`, checking the focused pane first and then
    /// remaining panes in layout order, with each pane's active tab checked before its inactive tabs.
    public func tabIdentifier(showing entry: Entry) -> DocumentTabIdentifier? {
        let prioritizedPanes = [focusedPane] + orderedPanes.filter { $0.id != focusedPaneIdentifier }
        for pane in prioritizedPanes {
            let prioritizedTabs = [pane.activeTab] + pane.tabs.filter { $0.id != pane.activeTabIdentifier }
            if let matchingTab = prioritizedTabs.first(where: { $0.currentEntry == entry }) {
                return matchingTab.id
            }
        }
        return nil
    }

    /// Searches currently displayed entries in the same priority order as `tabIdentifier(showing:)`
    /// and returns the first entry matching `predicate`.
    public func shownEntry(matching predicate: (Entry) -> Bool) -> Entry? {
        let prioritizedPanes = [focusedPane] + orderedPanes.filter { $0.id != focusedPaneIdentifier }
        for pane in prioritizedPanes {
            let prioritizedTabs = [pane.activeTab] + pane.tabs.filter { $0.id != pane.activeTabIdentifier }
            if let matchedEntry = prioritizedTabs.lazy.compactMap(\.currentEntry).first(where: predicate) {
                return matchedEntry
            }
        }
        return nil
    }

    /// Activates `tabIdentifier` and focuses its pane while refreshing its current entry's form to
    /// `entry` without truncating forward history. Returns `true` if focus, selection, or entry form
    /// changed.
    @discardableResult
    public mutating func bringForward(_ tabIdentifier: DocumentTabIdentifier, showing entry: Entry) -> Bool {
        guard let targetPaneIdentifier = paneIdentifier(containing: tabIdentifier),
              let tabIndex = panes[targetPaneIdentifier]?.index(ofTab: tabIdentifier)
        else { return false }
        let didSelectTab = selectTab(tabIdentifier)
        let didTakeOnForm = panes[targetPaneIdentifier]?.tabs[tabIndex].history.takeOnForm(of: entry) ?? false
        return didSelectTab || didTakeOnForm
    }

    // MARK: - History of the focused tab

    @discardableResult
    public mutating func goBackward() -> Bool {
        guard focusedPane.activeTab.history.canGoBackward else { return false }
        updateActiveTab(ofPane: focusedPaneIdentifier) { $0.history.goBackward() }
        return true
    }

    @discardableResult
    public mutating func goForward() -> Bool {
        guard focusedPane.activeTab.history.canGoForward else { return false }
        updateActiveTab(ofPane: focusedPaneIdentifier) { $0.history.goForward() }
        return true
    }

    @discardableResult
    public mutating func goToHistoryEntry(at index: Int) -> Bool {
        let history = focusedPane.activeTab.history
        guard history.entries.indices.contains(index), index != history.currentIndex else { return false }
        updateActiveTab(ofPane: focusedPaneIdentifier) { $0.history.go(to: index) }
        return true
    }

    /// Returns the history index to jump to when a navigation stack shrinks back to `topStep`, or
    /// `nil` when the active tab or history no longer stands past that step.
    public func historyIndex(afterStackShrankTo topStep: NavigationStackStep<Entry>?) -> Int? {
        guard let topStep else { return nil }
        let activeTab = focusedPane.activeTab
        let history = activeTab.history
        guard topStep.tabIdentifier == activeTab.id,
              let currentIndex = history.currentIndex,
              currentIndex > topStep.index,
              history.entries.indices.contains(topStep.index),
              history.entries[topStep.index] == topStep.entry
        else { return nil }
        return topStep.index
    }

    /// Resets the focused tab's history to `entry` alone.
    public mutating func resetFocusedTab(to entry: Entry) {
        updateActiveTab(ofPane: focusedPaneIdentifier) { $0.history.reset(to: entry) }
    }

    // MARK: - Tabs

    /// Appends an empty tab to the focused pane and activates it.
    public mutating func addEmptyTab() {
        addTab(DocumentTab(), toPane: focusedPaneIdentifier)
    }

    /// Activates `tabIdentifier` within its pane and focuses that pane. Returns `false` if already
    /// active and focused, or if the tab does not exist.
    @discardableResult
    public mutating func selectTab(_ tabIdentifier: DocumentTabIdentifier) -> Bool {
        guard let targetPaneIdentifier = paneIdentifier(containing: tabIdentifier),
              let pane = panes[targetPaneIdentifier]
        else { return false }
        guard pane.activeTabIdentifier != tabIdentifier || focusedPaneIdentifier != targetPaneIdentifier else {
            return false
        }
        panes[targetPaneIdentifier]?.activeTabIdentifier = tabIdentifier
        focusedPaneIdentifier = targetPaneIdentifier
        return true
    }

    /// Selects the previous or next tab in `paneIdentifier` (wrapping around). Returns `false` if
    /// the pane has fewer than two tabs or does not exist.
    @discardableResult
    public mutating func selectAdjacentTab(
        in paneIdentifier: EditorPaneIdentifier,
        direction: EditorTabDirection
    ) -> Bool {
        guard let pane = panes[paneIdentifier], pane.tabs.count > 1 else { return false }
        let currentIndex = pane.activeTabIndex
        let nextIndex = switch direction {
        case .previous:
            (currentIndex + pane.tabs.count - 1) % pane.tabs.count
        case .next:
            (currentIndex + 1) % pane.tabs.count
        }
        return selectTab(pane.tabs[nextIndex].id)
    }

    /// Closes `tabIdentifier`. When closing the active tab, selects the tab to its right (or to its
    /// left if it was last). Closing a pane's last tab closes that pane when another pane exists;
    /// the sole tab of the sole pane remains open and returns `false`.
    @discardableResult
    public mutating func closeTab(_ tabIdentifier: DocumentTabIdentifier) -> Bool {
        guard let targetPaneIdentifier = paneIdentifier(containing: tabIdentifier),
              var pane = panes[targetPaneIdentifier],
              let tabIndex = pane.index(ofTab: tabIdentifier)
        else { return false }
        guard pane.tabs.count > 1 else {
            guard panes.count > 1 else { return false }
            return closePane(targetPaneIdentifier)
        }
        let wasActive = pane.activeTabIdentifier == tabIdentifier
        pane.tabs.remove(at: tabIndex)
        if wasActive {
            pane.activeTabIdentifier = pane.tabs[min(tabIndex, pane.tabs.count - 1)].id
        }
        panes[targetPaneIdentifier] = pane
        return true
    }

    /// Moves `tabIdentifier` to `destinationIndex` within its pane.
    @discardableResult
    public mutating func moveTab(_ tabIdentifier: DocumentTabIdentifier, to destinationIndex: Int) -> Bool {
        guard let targetPaneIdentifier = paneIdentifier(containing: tabIdentifier),
              var pane = panes[targetPaneIdentifier],
              let tabIndex = pane.index(ofTab: tabIdentifier),
              pane.tabs.indices.contains(destinationIndex),
              tabIndex != destinationIndex
        else { return false }
        let tab = pane.tabs.remove(at: tabIndex)
        pane.tabs.insert(tab, at: destinationIndex)
        panes[targetPaneIdentifier] = pane
        return true
    }

    // MARK: - Panes

    /// Opens a new pane placed relative to the focused pane, seeded with the focused tab's current
    /// entry alone (without back/forward history), and focuses it.
    public mutating func addPane(placed placement: EditorPanePlacement) {
        let initialHistory = focusedPane.activeTab.currentEntry.map(NavigationHistory.init(entry:)) ?? NavigationHistory()
        insertPane(EditorPane(tab: DocumentTab(history: initialHistory)), placed: placement, relativeTo: focusedPaneIdentifier)
    }

    /// Closes `paneIdentifier`, transferring focus to its layout successor when focused. Closing the
    /// sole non-empty pane replaces its tabs with one empty tab while preserving its identity.
    @discardableResult
    public mutating func closePane(_ paneIdentifier: EditorPaneIdentifier) -> Bool {
        guard canClosePane(paneIdentifier) else { return false }
        guard panes.count > 1 else {
            panes[paneIdentifier] = EditorPane(id: paneIdentifier)
            return true
        }
        let succeedingPaneIdentifier = layout.paneIdentifier(succeeding: paneIdentifier)
        layout.remove(paneIdentifier)
        panes[paneIdentifier] = nil
        if focusedPaneIdentifier == paneIdentifier, let succeedingPaneIdentifier {
            focusedPaneIdentifier = succeedingPaneIdentifier
        }
        return true
    }

    /// Removes every pane except the focused pane while preserving the root orientation.
    @discardableResult
    public mutating func closeOtherPanes() -> Bool {
        guard panes.count > 1 else { return false }
        for paneIdentifier in layout.paneIdentifiers where paneIdentifier != focusedPaneIdentifier {
            layout.remove(paneIdentifier)
            panes[paneIdentifier] = nil
        }
        return true
    }

    /// Moves focus to `paneIdentifier`. Returns `false` if already focused or unknown.
    @discardableResult
    public mutating func focus(_ paneIdentifier: EditorPaneIdentifier) -> Bool {
        guard paneIdentifier != focusedPaneIdentifier, panes[paneIdentifier] != nil else { return false }
        focusedPaneIdentifier = paneIdentifier
        return true
    }

    /// Transposes the editor layout orientation.
    public mutating func changeOrientation() {
        layout.changeOrientation()
    }

    // MARK: - Helpers

    /// Adds `pane` beside `sourcePaneIdentifier`, which must be one of `panes`, and focuses it.
    private mutating func insertPane(
        _ pane: EditorPane<Entry>,
        placed placement: EditorPanePlacement,
        relativeTo sourcePaneIdentifier: EditorPaneIdentifier
    ) {
        panes[pane.id] = pane
        layout.insert(pane.id, placed: placement, relativeTo: sourcePaneIdentifier)
        focusedPaneIdentifier = pane.id
    }

    private mutating func addTab(_ tab: DocumentTab<Entry>, toPane paneIdentifier: EditorPaneIdentifier) {
        panes[paneIdentifier]?.tabs.append(tab)
        panes[paneIdentifier]?.activeTabIdentifier = tab.id
    }

    private mutating func updateActiveTab(
        ofPane paneIdentifier: EditorPaneIdentifier,
        _ update: (inout DocumentTab<Entry>) -> Void
    ) {
        guard var pane = panes[paneIdentifier] else { return }
        update(&pane.tabs[pane.activeTabIndex])
        panes[paneIdentifier] = pane
    }
}

// MARK: - TabBarSnapshot

/// Platform-agnostic projection of a single tab for a tab bar.
public struct TabBarItem<TabIdentifier: Hashable & Sendable, Icon: Hashable & Sendable>: Hashable, Identifiable, Sendable {
    public typealias ID = TabIdentifier

    public let id: ID

    public let title: String

    public let icon: Icon?

    public init(id: ID, title: String, icon: Icon?) {
        self.id = id
        self.title = title
        self.icon = icon
    }
}

/// Immutable projection of an editor pane's tabs and active tab index.
public struct TabBarSnapshot<TabIdentifier: Hashable & Sendable, Icon: Hashable & Sendable>: Hashable, Sendable {
    public let items: [TabBarItem<TabIdentifier, Icon>]

    /// Index of the active tab in `items`, or `-1` when empty.
    public let activeIndex: Int

    public init(items: [TabBarItem<TabIdentifier, Icon>], activeIndex: Int) {
        self.items = items
        self.activeIndex = activeIndex
    }
}

public extension TabBarSnapshot where TabIdentifier == DocumentTabIdentifier {
    /// Projects `pane`'s tabs using caller-provided title and icon extractors.
    init<Entry: EditorNavigationEntry>(
        pane: EditorPane<Entry>,
        emptyTitle: String = "New Tab",
        title: (Entry) -> String,
        icon: (Entry) -> Icon?
    ) {
        let projectedItems = pane.tabs.map { tab in
            TabBarItem<DocumentTabIdentifier, Icon>(
                id: tab.id,
                title: tab.currentEntry.map(title) ?? emptyTitle,
                icon: tab.currentEntry.flatMap(icon)
            )
        }
        self.init(items: projectedItems, activeIndex: pane.activeTabIndex)
    }
}
