import IDEKitCore
import Testing

private let before = EditorPaneIdentifier()
private let groupFirst = EditorPaneIdentifier()
private let groupMiddle = EditorPaneIdentifier()
private let groupLast = EditorPaneIdentifier()
private let after = EditorPaneIdentifier()
private let nextGroupFirst = EditorPaneIdentifier()
private let nextGroupLast = EditorPaneIdentifier()

/// One of the two root orientations, with the arrow keys and placements spelled out for it, so that
/// each rule is written once and checked both ways round.
private struct Arrangement: CustomTestStringConvertible, Sendable {
    let testDescription: String
    let orientation: EditorPaneOrientation
    let forwardAlongRoot: MoveDirection
    let backwardAlongRoot: MoveDirection
    let forwardAcrossRoot: MoveDirection
    let backwardAcrossRoot: MoveDirection
    let alongRoot: EditorPanePlacement
    let acrossRoot: EditorPanePlacement

    static let all: [Arrangement] = [
        Arrangement(
            testDescription: "side-by-side root",
            orientation: .sideBySide,
            forwardAlongRoot: .right,
            backwardAlongRoot: .left,
            forwardAcrossRoot: .down,
            backwardAcrossRoot: .up,
            alongRoot: .onRight,
            acrossRoot: .below
        ),
        Arrangement(
            testDescription: "stacked root",
            orientation: .stacked,
            forwardAlongRoot: .down,
            backwardAlongRoot: .up,
            forwardAcrossRoot: .right,
            backwardAcrossRoot: .left,
            alongRoot: .below,
            acrossRoot: .onRight
        ),
    ]

    /// `before`, `after`: two root panes and no child split.
    var twoPanes: EditorLayout {
        var layout = EditorLayout(pane: before)
        layout.insert(after, placed: .onRight, relativeTo: before)
        return oriented(layout)
    }

    /// `before`, the child split of `groupFirst`, `groupMiddle` and `groupLast`, `after`.
    var groupBetweenPanes: EditorLayout {
        var layout = EditorLayout(pane: before)
        layout.insert(groupFirst, placed: .onRight, relativeTo: before)
        layout.insert(after, placed: .onRight, relativeTo: groupFirst)
        layout.insert(groupMiddle, placed: .below, relativeTo: groupFirst)
        layout.insert(groupLast, placed: .below, relativeTo: groupMiddle)
        return oriented(layout)
    }

    /// The child split of `groupFirst` and `groupLast`, then the one of `nextGroupFirst` and `nextGroupLast`.
    var twoGroups: EditorLayout {
        var layout = EditorLayout(pane: groupFirst)
        layout.insert(nextGroupFirst, placed: .onRight, relativeTo: groupFirst)
        layout.insert(groupLast, placed: .below, relativeTo: groupFirst)
        layout.insert(nextGroupLast, placed: .below, relativeTo: nextGroupFirst)
        return oriented(layout)
    }

    /// A child split that is the root's only item, left behind by closing the pane beside it.
    var loneGroup: EditorLayout {
        var layout = EditorLayout(pane: before)
        layout.insert(groupFirst, placed: .onRight, relativeTo: before)
        layout.insert(groupLast, placed: .below, relativeTo: groupFirst)
        layout.remove(before)
        return oriented(layout)
    }

    var singlePane: EditorLayout {
        oriented(EditorLayout(pane: before))
    }

    var layouts: [EditorLayout] {
        [singlePane, twoPanes, groupBetweenPanes, twoGroups, loneGroup]
    }

    private func oriented(_ layout: EditorLayout) -> EditorLayout {
        var layout = layout
        if layout.orientation != orientation {
            layout.changeOrientation()
        }
        return layout
    }
}

@Suite("Editor pane targets")
struct EditorPaneTargetTests {
    // MARK: - Listing

    @Test("a single pane offers itself, its right edge and its bottom edge", arguments: Arrangement.all)
    private func singlePaneTargets(arrangement: Arrangement) {
        #expect(arrangement.singlePane.paneTargets() == [
            .pane(before),
            .newPane(.onRight, relativeTo: before),
            .newPane(.below, relativeTo: before),
        ])
    }

    @Test("two root panes offer six targets", arguments: Arrangement.all)
    private func twoPaneTargets(arrangement: Arrangement) {
        #expect(arrangement.twoPanes.paneTargets() == [
            .pane(before),
            .newPane(.onRight, relativeTo: before),
            .newPane(.below, relativeTo: before),
            .pane(after),
            .newPane(.onRight, relativeTo: after),
            .newPane(.below, relativeTo: after),
        ])
    }

    @Test("a pane in a child split has one edge, and the whole split has another", arguments: Arrangement.all)
    private func childSplitTargets(arrangement: Arrangement) {
        #expect(arrangement.groupBetweenPanes.paneTargets() == [
            .pane(before),
            .newPane(.onRight, relativeTo: before),
            .newPane(.below, relativeTo: before),
            .pane(groupFirst),
            .newPane(arrangement.acrossRoot, relativeTo: groupFirst),
            .pane(groupMiddle),
            .newPane(arrangement.acrossRoot, relativeTo: groupMiddle),
            .pane(groupLast),
            .newPane(arrangement.acrossRoot, relativeTo: groupLast),
            .newPane(arrangement.alongRoot, relativeTo: groupLast),
            .pane(after),
            .newPane(.onRight, relativeTo: after),
            .newPane(.below, relativeTo: after),
        ])
    }

    @Test("leaving out new panes lists the panes alone", arguments: Arrangement.all)
    private func targetsWithoutNewPanes(arrangement: Arrangement) {
        #expect(arrangement.groupBetweenPanes.paneTargets(includingNewPanes: false) == [
            .pane(before),
            .pane(groupFirst),
            .pane(groupMiddle),
            .pane(groupLast),
            .pane(after),
        ])
    }

    // MARK: - Spanned panes

    @Test("the edge of a whole split spans every pane in it", arguments: Arrangement.all)
    private func wholeSplitEdgeSpansSplit(arrangement: Arrangement) {
        let target = EditorPaneTarget.newPane(arrangement.alongRoot, relativeTo: groupLast)
        #expect(arrangement.groupBetweenPanes.paneIdentifiers(spannedBy: target) == [groupFirst, groupMiddle, groupLast])
    }

    @Test("every other target spans its own pane", arguments: Arrangement.all)
    private func otherTargetsSpanOnePane(arrangement: Arrangement) {
        let layout = arrangement.groupBetweenPanes
        #expect(layout.paneIdentifiers(spannedBy: .pane(before)) == [before])
        #expect(layout.paneIdentifiers(spannedBy: .newPane(.onRight, relativeTo: before)) == [before])
        #expect(layout.paneIdentifiers(spannedBy: .newPane(.below, relativeTo: before)) == [before])
        #expect(layout.paneIdentifiers(spannedBy: .pane(groupLast)) == [groupLast])
        #expect(layout.paneIdentifiers(spannedBy: .newPane(arrangement.acrossRoot, relativeTo: groupLast)) == [groupLast])
    }

    // MARK: - Moving from a pane

    @Test("pane, forward, own direction: its own edge", arguments: Arrangement.all)
    private func paneForwardOwnDirection(arrangement: Arrangement) {
        let layout = arrangement.groupBetweenPanes
        #expect(layout.paneTarget(arrangement.forwardAlongRoot, from: .pane(before)) == .newPane(arrangement.alongRoot, relativeTo: before))
        #expect(layout.paneTarget(arrangement.forwardAcrossRoot, from: .pane(groupFirst)) == .newPane(arrangement.acrossRoot, relativeTo: groupFirst))
        #expect(layout.paneTarget(arrangement.forwardAcrossRoot, from: .pane(groupLast)) == .newPane(arrangement.acrossRoot, relativeTo: groupLast))
    }

    @Test("pane, forward, other direction: its other edge, or the whole split's", arguments: Arrangement.all)
    private func paneForwardOtherDirection(arrangement: Arrangement) {
        let layout = arrangement.groupBetweenPanes
        #expect(layout.paneTarget(arrangement.forwardAcrossRoot, from: .pane(before)) == .newPane(arrangement.acrossRoot, relativeTo: before))
        #expect(layout.paneTarget(arrangement.forwardAlongRoot, from: .pane(groupFirst)) == .newPane(arrangement.alongRoot, relativeTo: groupLast))
    }

    @Test("pane, backward, own direction: the previous sibling's edge, or nowhere", arguments: Arrangement.all)
    private func paneBackwardOwnDirection(arrangement: Arrangement) {
        let layout = arrangement.groupBetweenPanes
        #expect(arrangement.twoPanes.paneTarget(arrangement.backwardAlongRoot, from: .pane(after)) == .newPane(arrangement.alongRoot, relativeTo: before))
        #expect(layout.paneTarget(arrangement.backwardAlongRoot, from: .pane(after)) == .newPane(arrangement.alongRoot, relativeTo: groupLast))
        #expect(layout.paneTarget(arrangement.backwardAlongRoot, from: .pane(before)) == nil)
        #expect(layout.paneTarget(arrangement.backwardAcrossRoot, from: .pane(groupMiddle)) == .newPane(arrangement.acrossRoot, relativeTo: groupFirst))
        #expect(layout.paneTarget(arrangement.backwardAcrossRoot, from: .pane(groupFirst)) == nil)
    }

    @Test("pane, backward, other direction: nowhere, or the edge of the item before the split", arguments: Arrangement.all)
    private func paneBackwardOtherDirection(arrangement: Arrangement) {
        let layout = arrangement.groupBetweenPanes
        #expect(layout.paneTarget(arrangement.backwardAcrossRoot, from: .pane(after)) == nil)
        #expect(layout.paneTarget(arrangement.backwardAlongRoot, from: .pane(groupMiddle)) == .newPane(arrangement.alongRoot, relativeTo: before))
        #expect(arrangement.twoGroups.paneTarget(arrangement.backwardAlongRoot, from: .pane(nextGroupFirst)) == .newPane(arrangement.alongRoot, relativeTo: groupLast))
        #expect(arrangement.twoGroups.paneTarget(arrangement.backwardAlongRoot, from: .pane(groupFirst)) == nil)
    }

    // MARK: - Moving from a pane's edge

    @Test("pane edge, backward, the way it faces: the pane itself", arguments: Arrangement.all)
    private func edgeBackwardAlongFacing(arrangement: Arrangement) {
        let layout = arrangement.groupBetweenPanes
        #expect(layout.paneTarget(arrangement.backwardAlongRoot, from: .newPane(arrangement.alongRoot, relativeTo: before)) == .pane(before))
        #expect(layout.paneTarget(arrangement.backwardAcrossRoot, from: .newPane(arrangement.acrossRoot, relativeTo: before)) == .pane(before))
        #expect(layout.paneTarget(arrangement.backwardAcrossRoot, from: .newPane(arrangement.acrossRoot, relativeTo: groupLast)) == .pane(groupLast))
    }

    @Test("pane edge, forward, the way it faces: the next sibling, or nowhere", arguments: Arrangement.all)
    private func edgeForwardAlongFacing(arrangement: Arrangement) {
        let layout = arrangement.groupBetweenPanes
        #expect(arrangement.twoPanes.paneTarget(arrangement.forwardAlongRoot, from: .newPane(arrangement.alongRoot, relativeTo: before)) == .pane(after))
        #expect(layout.paneTarget(arrangement.forwardAlongRoot, from: .newPane(arrangement.alongRoot, relativeTo: before)) == .pane(groupFirst))
        #expect(layout.paneTarget(arrangement.forwardAlongRoot, from: .newPane(arrangement.alongRoot, relativeTo: after)) == nil)
        #expect(layout.paneTarget(arrangement.forwardAcrossRoot, from: .newPane(arrangement.acrossRoot, relativeTo: before)) == nil)
        #expect(layout.paneTarget(arrangement.forwardAcrossRoot, from: .newPane(arrangement.acrossRoot, relativeTo: groupFirst)) == .pane(groupMiddle))
        #expect(layout.paneTarget(arrangement.forwardAcrossRoot, from: .newPane(arrangement.acrossRoot, relativeTo: groupLast)) == nil)
    }

    @Test("pane edge, forward, perpendicular: the other edge, or the whole split's", arguments: Arrangement.all)
    private func edgeForwardPerpendicular(arrangement: Arrangement) {
        let layout = arrangement.groupBetweenPanes
        #expect(layout.paneTarget(arrangement.forwardAcrossRoot, from: .newPane(arrangement.alongRoot, relativeTo: before)) == .newPane(arrangement.acrossRoot, relativeTo: before))
        #expect(layout.paneTarget(arrangement.forwardAlongRoot, from: .newPane(arrangement.acrossRoot, relativeTo: before)) == .newPane(arrangement.alongRoot, relativeTo: before))
        #expect(layout.paneTarget(arrangement.forwardAlongRoot, from: .newPane(arrangement.acrossRoot, relativeTo: groupFirst)) == .newPane(arrangement.alongRoot, relativeTo: groupLast))
    }

    @Test("pane edge, backward, perpendicular: the edge of the item before, or nowhere", arguments: Arrangement.all)
    private func edgeBackwardPerpendicular(arrangement: Arrangement) {
        let layout = arrangement.groupBetweenPanes
        #expect(arrangement.twoPanes.paneTarget(arrangement.backwardAlongRoot, from: .newPane(arrangement.acrossRoot, relativeTo: after)) == .newPane(arrangement.alongRoot, relativeTo: before))
        #expect(layout.paneTarget(arrangement.backwardAlongRoot, from: .newPane(arrangement.acrossRoot, relativeTo: after)) == .newPane(arrangement.alongRoot, relativeTo: groupLast))
        #expect(layout.paneTarget(arrangement.backwardAlongRoot, from: .newPane(arrangement.acrossRoot, relativeTo: before)) == nil)
        #expect(layout.paneTarget(arrangement.backwardAcrossRoot, from: .newPane(arrangement.alongRoot, relativeTo: after)) == nil)
        #expect(layout.paneTarget(arrangement.backwardAlongRoot, from: .newPane(arrangement.acrossRoot, relativeTo: groupMiddle)) == .newPane(arrangement.alongRoot, relativeTo: before))
        #expect(arrangement.twoGroups.paneTarget(arrangement.backwardAlongRoot, from: .newPane(arrangement.acrossRoot, relativeTo: nextGroupLast)) == .newPane(arrangement.alongRoot, relativeTo: groupLast))
    }

    // MARK: - Moving from the edge of a whole split

    @Test("split edge, backward either way: the split's first pane", arguments: Arrangement.all)
    private func splitEdgeBackward(arrangement: Arrangement) {
        let layout = arrangement.groupBetweenPanes
        let splitEdge = EditorPaneTarget.newPane(arrangement.alongRoot, relativeTo: groupLast)
        #expect(layout.paneTarget(arrangement.backwardAlongRoot, from: splitEdge) == .pane(groupFirst))
        #expect(layout.paneTarget(arrangement.backwardAcrossRoot, from: splitEdge) == .pane(groupFirst))
    }

    @Test("split edge, forward, the split's direction: the split's last pane", arguments: Arrangement.all)
    private func splitEdgeForwardAcrossRoot(arrangement: Arrangement) {
        let splitEdge = EditorPaneTarget.newPane(arrangement.alongRoot, relativeTo: groupLast)
        #expect(arrangement.groupBetweenPanes.paneTarget(arrangement.forwardAcrossRoot, from: splitEdge) == .pane(groupLast))
    }

    @Test("split edge, forward, the root's direction: the next item's first pane, or nowhere", arguments: Arrangement.all)
    private func splitEdgeForwardAlongRoot(arrangement: Arrangement) {
        let splitEdge = EditorPaneTarget.newPane(arrangement.alongRoot, relativeTo: groupLast)
        #expect(arrangement.groupBetweenPanes.paneTarget(arrangement.forwardAlongRoot, from: splitEdge) == .pane(after))
        #expect(arrangement.twoGroups.paneTarget(arrangement.forwardAlongRoot, from: splitEdge) == .pane(nextGroupFirst))
        #expect(arrangement.loneGroup.paneTarget(arrangement.forwardAlongRoot, from: splitEdge) == nil)
    }

    // MARK: - Every target

    @Test("every move from every target ends at a listed target or nowhere", arguments: Arrangement.all)
    private func movesStayWithinListedTargets(arrangement: Arrangement) {
        for layout in arrangement.layouts {
            let targets = layout.paneTargets()
            #expect(!targets.isEmpty)
            #expect(Set(targets).count == targets.count)
            for target in targets {
                for direction in MoveDirection.allCases {
                    guard let destination = layout.paneTarget(direction, from: target) else { continue }
                    #expect(targets.contains(destination), "\(direction) from \(target)")
                }
            }
        }
    }

    @Test("a split's edge named by any pane in the split is the same edge", arguments: Arrangement.all)
    private func splitEdgeNamedByAnotherPane(arrangement: Arrangement) {
        let layout = arrangement.groupBetweenPanes
        for paneIdentifier in [groupFirst, groupMiddle] {
            let splitEdge = EditorPaneTarget.newPane(arrangement.alongRoot, relativeTo: paneIdentifier)
            #expect(layout.paneIdentifiers(spannedBy: splitEdge) == [groupFirst, groupMiddle, groupLast])
            #expect(layout.paneTarget(arrangement.forwardAlongRoot, from: splitEdge) == .pane(after))
            #expect(layout.paneTarget(arrangement.forwardAcrossRoot, from: splitEdge) == .pane(groupLast))
            #expect(layout.paneTarget(arrangement.backwardAlongRoot, from: splitEdge) == .pane(groupFirst))
            #expect(layout.paneTarget(arrangement.backwardAcrossRoot, from: splitEdge) == .pane(groupFirst))
        }
    }

    @Test("a pane that is not in the layout spans nothing and leads nowhere", arguments: Arrangement.all)
    private func missingPane(arrangement: Arrangement) {
        let missingPane = EditorPaneIdentifier()
        let targets: [EditorPaneTarget] = [
            .pane(missingPane),
            .newPane(.onRight, relativeTo: missingPane),
            .newPane(.below, relativeTo: missingPane),
        ]
        for target in targets {
            #expect(arrangement.groupBetweenPanes.paneIdentifiers(spannedBy: target).isEmpty)
            for direction in MoveDirection.allCases {
                #expect(arrangement.groupBetweenPanes.paneTarget(direction, from: target) == nil)
            }
        }
    }
}

/// Test entry identified by its name alone.
private struct SymbolEntry: EditorNavigationEntry {
    let name: String
}

private let openedEntry = SymbolEntry(name: "opened")

/// An editor area laid out as `leading`, the child split of `splitFirst`, `splitMiddle` and
/// `splitLast`, `trailing`. Each pane shows an entry of its own, and `leading` has focus.
private struct SplitArea {
    let area: EditorArea<SymbolEntry>
    let leading: EditorPaneIdentifier
    let splitFirst: EditorPaneIdentifier
    let splitMiddle: EditorPaneIdentifier
    let splitLast: EditorPaneIdentifier
    let trailing: EditorPaneIdentifier

    init(_ arrangement: Arrangement) {
        var area = EditorArea<SymbolEntry>()
        if area.layout.orientation != arrangement.orientation {
            area.changeOrientation()
        }
        func addPane(_ placement: EditorPanePlacement, showing name: String) -> EditorPaneIdentifier {
            area.addPane(placed: placement)
            area.resetFocusedTab(to: SymbolEntry(name: name))
            return area.focusedPaneIdentifier
        }
        leading = area.focusedPaneIdentifier
        area.open(SymbolEntry(name: "leading"), in: .focusedTab)
        splitFirst = addPane(arrangement.alongRoot, showing: "splitFirst")
        trailing = addPane(arrangement.alongRoot, showing: "trailing")
        area.focus(splitFirst)
        splitMiddle = addPane(arrangement.acrossRoot, showing: "splitMiddle")
        splitLast = addPane(arrangement.acrossRoot, showing: "splitLast")
        area.focus(leading)
        self.area = area
    }

    var split: EditorLayout.Item {
        .split([splitFirst, splitMiddle, splitLast])
    }
}

@Suite("Opening at an editor pane target")
struct EditorAreaOpenAtTargetTests {
    // MARK: - An existing pane

    @Test("opening at a pane records the entry in its active tab and focuses it", arguments: Arrangement.all)
    private func existingPane(arrangement: Arrangement) throws {
        let fixture = SplitArea(arrangement)
        var area = fixture.area
        area.focus(fixture.splitMiddle)
        area.open(SymbolEntry(name: "second tab"), in: .newTab)
        area.focus(fixture.leading)
        let paneBefore = try #require(area[fixture.splitMiddle])

        let shownPaneIdentifier = area.open(openedEntry, at: .pane(fixture.splitMiddle))

        #expect(shownPaneIdentifier == fixture.splitMiddle)
        #expect(area.focusedPaneIdentifier == fixture.splitMiddle)
        #expect(area.focusedPane.tabs.map(\.id) == paneBefore.tabs.map(\.id))
        #expect(area.focusedPane.activeTabIdentifier == paneBefore.activeTabIdentifier)
        #expect(area.focusedPane.tabs.map(\.history.entries) == [
            [SymbolEntry(name: "splitMiddle")],
            [SymbolEntry(name: "second tab"), openedEntry],
        ])
        #expect(area.focusedPane.activeTab.currentEntry == openedEntry)
        #expect(area.layout == fixture.area.layout)
        #expect(area[fixture.leading] == fixture.area[fixture.leading])
    }

    // MARK: - A new pane

    @Test("a new pane holds the opened entry alone, takes focus and leaves the others as they were", arguments: Arrangement.all)
    private func newPaneContents(arrangement: Arrangement) throws {
        let fixture = SplitArea(arrangement)
        for target in fixture.area.layout.paneTargets() {
            guard case .newPane = target else { continue }
            var area = fixture.area
            let shownPaneIdentifier = area.open(openedEntry, at: target)
            let newPaneIdentifier = try #require(shownPaneIdentifier)

            #expect(fixture.area[newPaneIdentifier] == nil)
            #expect(area.focusedPaneIdentifier == newPaneIdentifier)
            #expect(area.focusedPane.tabs.map(\.history.entries) == [[openedEntry]])
            #expect(area.focusedPane.activeTab.currentEntry == openedEntry)
            #expect(area.panes.filter { $0.key != newPaneIdentifier } == fixture.area.panes)
        }
    }

    @Test("a root pane's edges put the new pane beside that pane, not the focused one", arguments: Arrangement.all)
    private func edgesOfRootPane(arrangement: Arrangement) throws {
        let fixture = SplitArea(arrangement)

        var alongRoot = fixture.area
        let shownPaneAlongRoot = alongRoot.open(openedEntry, at: .newPane(arrangement.alongRoot, relativeTo: fixture.trailing))
        let paneAlongRoot = try #require(shownPaneAlongRoot)
        #expect(alongRoot.layout.items == [.pane(fixture.leading), fixture.split, .pane(fixture.trailing), .pane(paneAlongRoot)])

        var acrossRoot = fixture.area
        let shownPaneAcrossRoot = acrossRoot.open(openedEntry, at: .newPane(arrangement.acrossRoot, relativeTo: fixture.trailing))
        let paneAcrossRoot = try #require(shownPaneAcrossRoot)
        #expect(acrossRoot.layout.items == [.pane(fixture.leading), fixture.split, .split([fixture.trailing, paneAcrossRoot])])
    }

    @Test("the edge of a pane in a child split puts the new pane after it in the split", arguments: Arrangement.all)
    private func edgeOfPaneInSplit(arrangement: Arrangement) throws {
        let fixture = SplitArea(arrangement)
        var area = fixture.area
        let shownPaneIdentifier = area.open(openedEntry, at: .newPane(arrangement.acrossRoot, relativeTo: fixture.splitFirst))
        let newPaneIdentifier = try #require(shownPaneIdentifier)
        #expect(area.layout.items == [
            .pane(fixture.leading),
            .split([fixture.splitFirst, newPaneIdentifier, fixture.splitMiddle, fixture.splitLast]),
            .pane(fixture.trailing),
        ])
    }

    @Test("the edge of a whole split, named by any of its panes, puts the new pane after the split", arguments: Arrangement.all)
    private func edgeOfWholeSplit(arrangement: Arrangement) throws {
        let fixture = SplitArea(arrangement)
        for paneIdentifier in [fixture.splitFirst, fixture.splitMiddle, fixture.splitLast] {
            var area = fixture.area
            let shownPaneIdentifier = area.open(openedEntry, at: .newPane(arrangement.alongRoot, relativeTo: paneIdentifier))
            let newPaneIdentifier = try #require(shownPaneIdentifier)
            #expect(area.layout.orientation == arrangement.orientation)
            #expect(area.layout.items == [.pane(fixture.leading), fixture.split, .pane(newPaneIdentifier), .pane(fixture.trailing)])
        }
    }

    @Test("below the only pane, the root turns to stacked")
    func belowOnlyPane() throws {
        var area = EditorArea<SymbolEntry>()
        let onlyPane = area.focusedPaneIdentifier
        #expect(area.layout.orientation == .sideBySide)

        let shownPaneIdentifier = area.open(openedEntry, at: .newPane(.below, relativeTo: onlyPane))
        let newPaneIdentifier = try #require(shownPaneIdentifier)

        #expect(area.layout.orientation == .stacked)
        #expect(area.layout.items == [.pane(onlyPane), .pane(newPaneIdentifier)])
    }

    // MARK: - A pane that is gone

    @Test("a target whose pane was closed opens nothing and changes nothing", arguments: Arrangement.all)
    private func closedPane(arrangement: Arrangement) {
        let fixture = SplitArea(arrangement)
        var area = fixture.area
        area.closePane(fixture.splitLast)
        let areaBefore = area
        let targets: [EditorPaneTarget] = [
            .pane(fixture.splitLast),
            .newPane(.onRight, relativeTo: fixture.splitLast),
            .newPane(.below, relativeTo: fixture.splitLast),
        ]
        for target in targets {
            let shownPaneIdentifier = area.open(openedEntry, at: target)
            #expect(shownPaneIdentifier == nil)
            #expect(area == areaBefore)
        }
    }

    // MARK: - Adding a pane

    @Test("adding a pane still places it beside the focused pane, showing that pane's current entry", arguments: Arrangement.all)
    private func addingPane(arrangement: Arrangement) {
        let fixture = SplitArea(arrangement)
        var area = fixture.area
        area.focus(fixture.splitMiddle)
        area.open(openedEntry, in: .focusedTab)

        area.addPane(placed: arrangement.acrossRoot)

        let newPaneIdentifier = area.focusedPaneIdentifier
        #expect(area.layout.items == [
            .pane(fixture.leading),
            .split([fixture.splitFirst, fixture.splitMiddle, newPaneIdentifier, fixture.splitLast]),
            .pane(fixture.trailing),
        ])
        #expect(area.focusedPane.tabs.map(\.history.entries) == [[openedEntry]])
    }
}
