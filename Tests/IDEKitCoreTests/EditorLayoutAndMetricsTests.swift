import Foundation
import IDEKitCore
import Testing

@Suite("EditorLayout and Bar Metrics")
struct EditorLayoutAndMetricsTests {
    @Test("EditorLayout handles two-level insertion, collapse, transposition, and equalization")
    func layoutInsertionCollapseAndEqualization() {
        let firstPane = EditorPaneIdentifier()
        let secondPane = EditorPaneIdentifier()
        let thirdPane = EditorPaneIdentifier()
        let fourthPane = EditorPaneIdentifier()

        var layout = EditorLayout(pane: firstPane)
        #expect(layout.orientation == .sideBySide)
        #expect(layout.paneIdentifiers == [firstPane])

        // Inserting below when only one pane turns the root orientation to stacked.
        var turnedRootLayout = layout
        turnedRootLayout.insert(secondPane, placed: .below, relativeTo: firstPane)
        #expect(turnedRootLayout.orientation == .stacked)
        #expect(turnedRootLayout.items == [.pane(firstPane), .pane(secondPane)])

        // Inserting onRight keeps sideBySide root.
        let beforeSecond = layout
        layout.insert(secondPane, placed: .onRight, relativeTo: firstPane)
        #expect(layout.items == [.pane(firstPane), .pane(secondPane)])
        #expect(layout.splitsToEqualize(comparedWith: beforeSecond) == .all)

        // Inserting across the root wraps sourcePane in a child split.
        let beforeChildWrap = layout
        layout.insert(thirdPane, placed: .below, relativeTo: firstPane)
        #expect(layout.items == [.split([firstPane, thirdPane]), .pane(secondPane)])
        #expect(layout.paneIdentifiers == [firstPane, thirdPane, secondPane])
        #expect(layout.splitsToEqualize(comparedWith: beforeChildWrap) == .all)

        // Inserting inside a child split in its own orientation equalizes only that child.
        let beforeChildSibling = layout
        layout.insert(fourthPane, placed: .below, relativeTo: firstPane)
        #expect(layout.items == [.split([firstPane, fourthPane, thirdPane]), .pane(secondPane)])
        #expect(layout.splitsToEqualize(comparedWith: beforeChildSibling) == .children(IndexSet(integer: 0)))

        // Transposition preserves sizes (no equalization) and flips orientation.
        let beforeTranspose = layout
        layout.changeOrientation()
        #expect(layout.orientation == .stacked)
        #expect(layout.splitsToEqualize(comparedWith: beforeTranspose) == .none)

        // Removing until child has one pane collapses child split back to root pane.
        layout.remove(fourthPane)
        #expect(layout.items == [.split([firstPane, thirdPane]), .pane(secondPane)])
        layout.remove(thirdPane)
        #expect(layout.items == [.pane(firstPane), .pane(secondPane)])

        // Removing the only remaining pane is a no-op.
        layout.remove(secondPane)
        layout.remove(firstPane)
        #expect(layout.items == [.pane(firstPane)])
    }

    @Test("EditorLayout cycles focus order and picks closing successors")
    func layoutFocusCycleAndSuccessor() {
        let firstPane = EditorPaneIdentifier()
        let secondPane = EditorPaneIdentifier()
        let thirdPane = EditorPaneIdentifier()

        var layout = EditorLayout(pane: firstPane)
        #expect(layout.paneIdentifier(succeeding: firstPane) == nil)

        layout.insert(secondPane, placed: .onRight, relativeTo: firstPane)
        layout.insert(thirdPane, placed: .below, relativeTo: secondPane)

        // Reading order: first, second, third
        #expect(layout.paneIdentifier(after: firstPane) == secondPane)
        #expect(layout.paneIdentifier(after: secondPane) == thirdPane)
        #expect(layout.paneIdentifier(after: thirdPane) == firstPane)
        #expect(layout.paneIdentifier(before: firstPane) == thirdPane)

        // Closing root pane hands focus to sibling child split's first pane.
        #expect(layout.paneIdentifier(succeeding: firstPane) == secondPane)
        // Closing last pane in child split hands focus to its previous sibling.
        #expect(layout.paneIdentifier(succeeding: thirdPane) == secondPane)
        // Closing first pane in child split hands focus to its next sibling.
        #expect(layout.paneIdentifier(succeeding: secondPane) == thirdPane)
    }

    @Test("EditorPaneBarMetrics matches Xcode 27.2 bar heights and jump bar centering")
    func editorPaneBarMetrics() {
        // Under toolbar, tab bar visible, jump bar visible: tab 32, jump 33, total 65
        let underToolbarBoth = EditorPaneBarMetrics(isToolbarAdjacent: true, isTabBarHidden: false, isJumpBarHidden: false)
        #expect(underToolbarBoth.tabBarHeight == 32)
        #expect(underToolbarBoth.jumpBarHeight == 33)
        #expect(underToolbarBoth.jumpBarTopOffset == 32)
        #expect(underToolbarBoth.jumpBarTopPadding == 0)
        #expect(underToolbarBoth.barsHeight == 65)

        // Lower pane without tab bar: jump bar gets 4pt top padding (37pt total), row centered at 4pt
        let lowerJumpOnly = EditorPaneBarMetrics(isToolbarAdjacent: false, isTabBarHidden: true, isJumpBarHidden: false)
        #expect(lowerJumpOnly.tabBarHeight == 36)
        #expect(lowerJumpOnly.jumpBarHeight == 37)
        #expect(lowerJumpOnly.jumpBarTopOffset == 0)
        #expect(lowerJumpOnly.jumpBarTopPadding == 4)
        #expect(lowerJumpOnly.barsHeight == 37)

        // Under toolbar without tab bar: jump bar is 33pt, row centered at 2pt above border
        let underToolbarJumpOnly = EditorPaneBarMetrics(isToolbarAdjacent: true, isTabBarHidden: true, isJumpBarHidden: false)
        #expect(underToolbarJumpOnly.jumpBarHeight == 33)
        #expect(underToolbarJumpOnly.jumpBarTopPadding == 2)
        #expect(underToolbarJumpOnly.barsHeight == 33)

        // Both bars hidden
        let noneVisible = EditorPaneBarMetrics(isToolbarAdjacent: false, isTabBarHidden: true, isJumpBarHidden: true)
        #expect(noneVisible.barsHeight == 0)
    }

    @Test("EditorTabStripMetrics shares width equally, clamps to minimum, and guards zero items")
    func editorTabStripMetrics() {
        #expect(EditorTabStripMetrics.itemWidth(forItemCount: 0, rowWidth: 500) == 120)
        #expect(EditorTabStripMetrics.itemWidth(forItemCount: 2, rowWidth: 407) == 200)
        #expect(EditorTabStripMetrics.itemWidth(forItemCount: 10, rowWidth: 500) == 120)
    }
}
