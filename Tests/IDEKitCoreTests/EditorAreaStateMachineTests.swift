import Foundation
import IDEKitCore
import Testing

/// Test entry whose identity is `symbolName`, while `detail` models a richer presentation form.
private struct SampleNavigationEntry: EditorNavigationEntry {
    let symbolName: String
    let detail: String

    static func == (left: SampleNavigationEntry, right: SampleNavigationEntry) -> Bool {
        left.symbolName == right.symbolName
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(symbolName)
    }

    func hasSameContent(as other: SampleNavigationEntry) -> Bool {
        symbolName == other.symbolName && detail == other.detail
    }
}

@Suite("EditorArea State Machine")
struct EditorAreaStateMachineTests {
    @Test("NavigationHistory deduplicates identity, refreshes richer form, and truncates forward branch")
    func navigationHistorySemantics() {
        let baseView = SampleNavigationEntry(symbolName: "NSView", detail: "plain")
        let specializedView = SampleNavigationEntry(symbolName: "NSView", detail: "specialized")
        let windowEntry = SampleNavigationEntry(symbolName: "NSWindow", detail: "plain")
        let panelEntry = SampleNavigationEntry(symbolName: "NSPanel", detail: "plain")

        var history = NavigationHistory<SampleNavigationEntry>()
        #expect(history.currentEntry == nil)
        #expect(!history.canGoBackward)
        #expect(!history.canGoForward)

        history.record(baseView)
        history.record(specializedView)
        #expect(history.entries.count == 1)
        #expect(history.currentEntry?.detail == "specialized")

        history.record(windowEntry)
        #expect(history.entries.count == 2)
        #expect(history.canGoBackward)

        history.goBackward()
        #expect(history.currentIndex == 0)
        #expect(history.canGoForward)

        // takeOnForm updates current step without dropping forward history.
        let didTakeOnBaseForm = history.takeOnForm(of: baseView)
        #expect(didTakeOnBaseForm)
        #expect(history.currentEntry?.detail == "plain")
        #expect(history.entries.count == 2)
        let didRepeatTakeOnForm = history.takeOnForm(of: baseView)
        #expect(!didRepeatTakeOnForm)

        // Recording a new branch truncates forward history.
        history.record(panelEntry)
        #expect(history.entries == [baseView, panelEntry])
        #expect(history.currentIndex == 1)

        history.reset(to: windowEntry)
        #expect(history.entries == [windowEntry])
        #expect(history.currentIndex == 0)
    }

    @Test("NavigationStackChange computes none, push, pop, rebuild, and cross-tab replace")
    func navigationStackChangeTransitions() {
        let firstTab = DocumentTabIdentifier()
        let secondTab = DocumentTabIdentifier()
        let alpha = SampleNavigationEntry(symbolName: "Alpha", detail: "v1")
        let beta = SampleNavigationEntry(symbolName: "Beta", detail: "v1")

        let stepZero = NavigationStackStep(tabIdentifier: firstTab, index: 0, entry: alpha)
        let stepOne = NavigationStackStep(tabIdentifier: firstTab, index: 1, entry: beta)
        let secondTabZero = NavigationStackStep(tabIdentifier: secondTab, index: 0, entry: alpha)

        #expect(NavigationStackChange(from: [stepZero], to: [stepZero]) == .none)
        #expect(NavigationStackChange(from: [stepZero], to: [stepZero, stepOne]) == .push(stepOne))
        #expect(NavigationStackChange(from: [stepZero, stepOne], to: [stepZero]) == .pop(keepingCount: 1))
        let alphaUpdated = SampleNavigationEntry(symbolName: "Alpha", detail: "v2")
        let stepZeroUpdated = NavigationStackStep(tabIdentifier: firstTab, index: 0, entry: alphaUpdated)

        #expect(
            NavigationStackChange(from: [stepZero], to: [stepZero], rebuildingTopPage: true)
                == .replace(keepingCount: 0, appending: [stepZero], isAnimated: false)
        )
        #expect(
            NavigationStackChange(from: [stepZero, stepOne], to: [stepZeroUpdated], rebuildingTopPage: true)
                == .replace(keepingCount: 0, appending: [stepZeroUpdated], isAnimated: true)
        )
        #expect(
            NavigationStackChange(from: [stepZero], to: [secondTabZero])
                == .replace(keepingCount: 0, appending: [secondTabZero], isAnimated: false)
        )
    }

    @Test("EditorArea preserves invariants across opening, bringForward, closing, and TabBarSnapshot")
    func editorAreaLifecycleAndInvariants() throws {
        let firstEntry = SampleNavigationEntry(symbolName: "NSView", detail: "initial")
        let enrichedFirst = SampleNavigationEntry(symbolName: "NSView", detail: "enriched")
        let secondEntry = SampleNavigationEntry(symbolName: "NSControl", detail: "initial")
        let thirdEntry = SampleNavigationEntry(symbolName: "NSButton", detail: "initial")

        var area = EditorArea<SampleNavigationEntry>()
        let initialPaneIdentifier = area.focusedPaneIdentifier
        #expect(area.hasShownNothing)
        #expect(!area.canClosePane(initialPaneIdentifier))
        #expect(area.closeTarget == .window)

        area.open(firstEntry, in: .focusedTab)
        #expect(!area.hasShownNothing)
        #expect(area.canClosePane(initialPaneIdentifier))

        // Opening in newTab makes ⌘W target the active tab.
        area.open(secondEntry, in: .newTab)
        let secondTabIdentifier = area.focusedPane.activeTabIdentifier
        #expect(area.focusedPane.tabs.count == 2)
        #expect(area.closeTarget == .tab(secondTabIdentifier))

        // TabBarSnapshot projects titles and active index faithfully.
        let snapshot = TabBarSnapshot(pane: area.focusedPane, title: \.symbolName, icon: { $0.detail })
        #expect(snapshot.items.map(\.title) == ["NSView", "NSControl"])
        #expect(snapshot.activeIndex == 1)

        // Reuse check finds existing tab for newTab/nextEditorPane, never for focusedTab.
        let existingFirstTab = try #require(area.tabIdentifierToBringForward(insteadOfOpening: firstEntry, in: .newTab))
        #expect(area.tabIdentifierToBringForward(insteadOfOpening: firstEntry, in: .focusedTab) == nil)
        let didBringForward = area.bringForward(existingFirstTab, showing: enrichedFirst)
        #expect(didBringForward)
        #expect(area.shownEntry { $0.symbolName == "NSView" }?.detail == "enriched")

        // Moving tabs and adjacent tab cycling preserve invariants.
        let didMoveTab = area.moveTab(existingFirstTab, to: 1)
        #expect(didMoveTab)
        #expect(area.focusedPane.tabs.map(\.id) == [secondTabIdentifier, existingFirstTab])
        let didSelectAdjacent = area.selectAdjacentTab(in: initialPaneIdentifier, direction: .next)
        #expect(didSelectAdjacent)
        #expect(area.focusedPane.activeTabIdentifier == secondTabIdentifier)

        // Closing a tab removes it while keeping remaining tabs; closing the sole tab of the sole
        // pane returns false and keeps it open; closing the sole tab of a secondary pane closes that pane.
        let didCloseInactiveTab = area.closeTab(existingFirstTab)
        #expect(didCloseInactiveTab)
        #expect(area.focusedPane.tabs.map(\.id) == [secondTabIdentifier])
        #expect(area.focusedPane.activeTabIdentifier == secondTabIdentifier)
        let didCloseSoleTabOfSolePane = area.closeTab(secondTabIdentifier)
        #expect(!didCloseSoleTabOfSolePane)
        #expect(area.focusedPane.tabs.map(\.id) == [secondTabIdentifier])

        let didReopenFirst = area.open(firstEntry, in: .newTab)
        #expect(didReopenFirst == initialPaneIdentifier)
        #expect(area.focusedPane.tabs.count == 2)
        let reopenedTabIdentifier = area.focusedPane.activeTabIdentifier
        let didCloseActiveTab = area.closeTab(reopenedTabIdentifier)
        #expect(didCloseActiveTab)
        #expect(area.focusedPane.tabs.map(\.id) == [secondTabIdentifier])
        #expect(area.focusedPane.activeTabIdentifier == secondTabIdentifier)

        // Next editor pane creates a second pane when only one exists; closing its sole tab closes that pane.
        let tempSecondPaneIdentifier = area.open(thirdEntry, in: .nextEditorPane)
        #expect(area.panes.count == 2)
        let tempSoleTabIdentifier = area.focusedPane.activeTabIdentifier
        let didCloseSoleTabOfSecondPane = area.closeTab(tempSoleTabIdentifier)
        #expect(didCloseSoleTabOfSecondPane)
        #expect(area.panes.count == 1)
        #expect(tempSecondPaneIdentifier != initialPaneIdentifier)

        // Next editor pane creates a second pane when only one exists.
        let secondPaneIdentifier = area.open(thirdEntry, in: .nextEditorPane)
        #expect(secondPaneIdentifier != initialPaneIdentifier)
        #expect(area.panes.count == 2)
        #expect(area.closeTarget == .pane(secondPaneIdentifier))

        // historyIndex(afterStackShrankTo:) resolves back-navigation steps cleanly.
        area.open(secondEntry, in: .focusedTab)
        let topStep = NavigationStackStep(
            tabIdentifier: area.focusedPane.activeTabIdentifier,
            index: 0,
            entry: thirdEntry
        )
        #expect(area.historyIndex(afterStackShrankTo: topStep) == 0)
        let didJumpToZero = area.goToHistoryEntry(at: 0)
        #expect(didJumpToZero)
        #expect(area.historyIndex(afterStackShrankTo: topStep) == nil)

        // Closing other panes leaves focused pane; closing sole non-empty pane empties it keeping its ID.
        let didCloseOtherPanes = area.closeOtherPanes()
        #expect(didCloseOtherPanes)
        #expect(area.panes.count == 1)
        let solePaneIdentifier = area.focusedPaneIdentifier
        let didCloseSolePane = area.closePane(solePaneIdentifier)
        #expect(didCloseSolePane)
        #expect(area.focusedPaneIdentifier == solePaneIdentifier)
        #expect(area.focusedPane.isEmpty)
        #expect(!area.canClosePane(solePaneIdentifier))
    }
}
