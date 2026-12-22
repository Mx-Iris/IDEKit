import AppKit
@testable import IDEKit
import Testing
import TestingSupport

/// A view whose own coordinates run downward, as a pane with a document in it usually has.
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

@Suite("NavigationOverlay", .serialized)
struct NavigationOverlayTests {
    // MARK: - Highlight and hit frames

    /// Right edge at x 400, top edge at y 250, in window coordinates.
    private static let area = NSRect(x: 100, y: 50, width: 300, height: 200)

    @Test("A region is highlighted over its whole area and hit 2 points inside it")
    func regionFrames() {
        #expect(NavigationOverlayGeometry.highlightFrame(area: Self.area, shape: .region) == Self.area)
        #expect(
            NavigationOverlayGeometry.hitFrame(area: Self.area, shape: .region)
                == NSRect(x: 102, y: 52, width: 296, height: 196)
        )
    }

    @Test("An edge is highlighted as a 4-point bar on the divider beside the area, 2 points longer at each end", arguments: [
        (NSRectEdge.maxX, NSRect(x: 399.5, y: 48, width: 4, height: 204)),
        (NSRectEdge.minY, NSRect(x: 98, y: 46.5, width: 304, height: 4)),
        (NSRectEdge.minX, NSRect(x: 96.5, y: 48, width: 4, height: 204)),
        (NSRectEdge.maxY, NSRect(x: 98, y: 249.5, width: 304, height: 4)),
    ])
    func edgeHighlightFrame(edge: NSRectEdge, expectedFrame: NSRect) {
        #expect(NavigationOverlayGeometry.highlightFrame(area: Self.area, shape: .edge(edge)) == expectedFrame)
    }

    @Test("An edge is hit up to 50 points to each side of its bar, and not past the ends of the area", arguments: [
        (NSRectEdge.maxX, NSRect(x: 349.5, y: 52, width: 104, height: 196)),
        (NSRectEdge.minY, NSRect(x: 102, y: -3.5, width: 296, height: 104)),
        (NSRectEdge.minX, NSRect(x: 46.5, y: 52, width: 104, height: 196)),
        (NSRectEdge.maxY, NSRect(x: 102, y: 199.5, width: 296, height: 104)),
    ])
    func edgeHitFrame(edge: NSRectEdge, expectedFrame: NSRect) {
        #expect(NavigationOverlayGeometry.hitFrame(area: Self.area, shape: .edge(edge)) == expectedFrame)
    }

    @MainActor
    @Test("The bar between two panes of an EditorSplitView is centered on the divider", arguments: [true, false])
    func edgeBarIsCenteredOnDivider(isVertical: Bool) {
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300))
        defer { host.tearDown() }
        let splitView = EditorSplitView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        splitView.isVertical = isVertical
        let firstPane = NSView()
        let secondPane = NSView()
        splitView.addArrangedSubview(firstPane)
        splitView.addArrangedSubview(secondPane)
        host.host(splitView)
        splitView.setPosition(150, ofDividerAt: 0)
        host.layout()

        let firstArea = NavigationOverlayGeometry.area(of: [firstPane], in: host.window)
        let secondArea = NavigationOverlayGeometry.area(of: [secondPane], in: host.window)
        if isVertical {
            let bar = NavigationOverlayGeometry.highlightFrame(area: firstArea, shape: .edge(.maxX))
            #expect(secondArea.minX - firstArea.maxX == CGFloat(3))
            #expect(bar.midX == (firstArea.maxX + secondArea.minX) / 2)
        } else {
            // The first pane of a stacked split view is the upper one.
            let bar = NavigationOverlayGeometry.highlightFrame(area: firstArea, shape: .edge(.minY))
            #expect(firstArea.minY - secondArea.maxY == CGFloat(3))
            #expect(bar.midY == (firstArea.minY + secondArea.maxY) / 2)
        }
    }

    private static let everyShape: [NavigationOverlayTargetShape] = [
        .region, .edge(.minX), .edge(.maxX), .edge(.minY), .edge(.maxY),
    ]

    @Test("An empty area has no highlight and cannot be hit", arguments: everyShape)
    func emptyArea(shape: NavigationOverlayTargetShape) {
        #expect(NavigationOverlayGeometry.highlightFrame(area: .zero, shape: shape) == .zero)
        #expect(NavigationOverlayGeometry.hitFrame(area: .zero, shape: shape) == .zero)
    }

    @Test("An area thinner than the insets keeps its hit frame inside the highlight, with no negative size", arguments: everyShape)
    func thinArea(shape: NavigationOverlayTargetShape) {
        // `width` and `height` of a CGRect hide a negative size, so read the stored one.
        let hitSize = NavigationOverlayGeometry.hitFrame(
            area: NSRect(x: 10, y: 10, width: 3, height: 1),
            shape: shape
        ).size
        #expect(hitSize.width >= CGFloat(0))
        #expect(hitSize.height >= CGFloat(0))
    }

    // MARK: - Hit-test order

    @Test("Edges are tried before regions, each kind in the order it was given")
    func hitTestOrder() {
        #expect(
            NavigationOverlayGeometry.hitTestOrder([.region, .edge(.maxX), .region, .edge(.minY), .edge(.maxX)])
                == [1, 3, 4, 0, 2]
        )
        #expect(NavigationOverlayGeometry.hitTestOrder([]) == [])
    }

    @Test("Where an edge's band overlaps a region the edge is hit, and past the band the region is", arguments: [
        (NSPoint(x: 360, y: 150), 1),
        (NSPoint(x: 340, y: 150), 0),
        // Over the pane on the other side of the divider.
        (NSPoint(x: 440, y: 150), 1),
        (NSPoint(x: 460, y: 150), 2),
    ])
    func edgeWinsOverRegion(point: NSPoint, expectedIndex: Int) {
        let targets: [(area: NSRect, shape: NavigationOverlayTargetShape)] = [
            (Self.area, .region),
            (Self.area, .edge(.maxX)),
            (NSRect(x: 403, y: 50, width: 300, height: 200), .region),
        ]
        let hitIndex = NavigationOverlayGeometry.hitTestOrder(targets.map(\.shape)).first { index in
            NavigationOverlayGeometry.hitFrame(area: targets[index].area, shape: targets[index].shape).contains(point)
        }
        #expect(hitIndex == expectedIndex)
    }

    // MARK: - Nearest target

    /// The middle cell of a 3 × 3 grid of 100-point cells, and the four cells beside it.
    private static let center = NSRect(x: 100, y: 100, width: 100, height: 100)
    private static let neighbors = [
        NSRect(x: 0, y: 100, width: 100, height: 100),
        NSRect(x: 200, y: 100, width: 100, height: 100),
        NSRect(x: 100, y: 0, width: 100, height: 100),
        NSRect(x: 100, y: 200, width: 100, height: 100),
    ]

    @Test("A move takes the neighbor on that side, up being toward larger y", arguments: [
        (MoveDirection.left, 0),
        (MoveDirection.right, 1),
        (MoveDirection.down, 2),
        (MoveDirection.up, 3),
    ])
    func nearestNeighbor(direction: MoveDirection, expectedIndex: Int) {
        #expect(NavigationOverlayGeometry.nearest(direction, from: Self.center, among: Self.neighbors) == expectedIndex)
    }

    @Test("A move takes the closest of several targets on the same side")
    func nearestOfSeveral() {
        let candidates = [
            NSRect(x: 400, y: 100, width: 100, height: 100),
            NSRect(x: 200, y: 100, width: 100, height: 100),
            NSRect(x: 300, y: 100, width: 100, height: 100),
        ]
        #expect(NavigationOverlayGeometry.nearest(.right, from: Self.center, among: candidates) == 1)
    }

    @Test("Closeness is measured to the facing edge, not to the center")
    func nearestMeasuresFacingEdge() {
        let candidates = [
            // Center 160 points away, facing edge 110.
            NSRect(x: 310, y: 100, width: 100, height: 100),
            // Center 300 points away, facing edge 10.
            NSRect(x: 210, y: 100, width: 580, height: 100),
        ]
        #expect(NavigationOverlayGeometry.nearest(.right, from: Self.center, among: candidates) == 1)
    }

    @Test("Of two equally close targets the earlier one is taken")
    func nearestTie() {
        let candidates = [
            NSRect(x: 200, y: 150, width: 100, height: 100),
            NSRect(x: 200, y: 50, width: 100, height: 100),
        ]
        #expect(NavigationOverlayGeometry.nearest(.right, from: Self.center, among: candidates) == 0)
        #expect(NavigationOverlayGeometry.nearest(.right, from: Self.center, among: candidates.reversed()) == 0)
    }

    @Test("A target overlapping the current one counts as further when its near side is", arguments: [
        (MoveDirection.left, NSRect(x: 50, y: 100, width: 100, height: 100)),
        (MoveDirection.right, NSRect(x: 150, y: 100, width: 100, height: 100)),
        (MoveDirection.down, NSRect(x: 100, y: 50, width: 100, height: 100)),
        (MoveDirection.up, NSRect(x: 100, y: 150, width: 100, height: 100)),
    ])
    func nearestAcceptsOverlap(direction: MoveDirection, candidate: NSRect) {
        #expect(NavigationOverlayGeometry.nearest(direction, from: Self.center, among: [candidate]) == 0)
    }

    @Test("Nothing further in the direction gives no target", arguments: MoveDirection.allCases)
    func nearestAtTheEnd(direction: MoveDirection) {
        #expect(NavigationOverlayGeometry.nearest(direction, from: Self.center, among: []) == nil)
        // The current target itself is among the candidates, and is never its own neighbor.
        #expect(NavigationOverlayGeometry.nearest(direction, from: Self.center, among: [Self.center]) == nil)
    }

    @Test("A target with no area left is never the nearest")
    func nearestSkipsEmptyTargets() {
        #expect(NavigationOverlayGeometry.nearest(.left, from: Self.center, among: [.zero, Self.neighbors[0]]) == 1)
        #expect(NavigationOverlayGeometry.nearest(.down, from: Self.center, among: [.zero]) == nil)
    }

    // MARK: - Area

    @MainActor
    @Test("A target covers its whole area and shows no text unless told otherwise")
    func targetDefaults() {
        let target = NavigationOverlayTarget(id: "pane", views: [], accessibilityLabel: "Pane")
        #expect(target.shape == .region)
        #expect(target.label.isEmpty)
    }

    @MainActor
    @Test("The area is in window coordinates, also for a view inside a flipped one")
    func areaInWindowCoordinates() {
        let (host, rootView) = makeHost()
        defer { host.tearDown() }
        let container = FlippedView(frame: NSRect(x: 50, y: 40, width: 300, height: 200))
        rootView.addSubview(container)
        let view = NSView(frame: NSRect(x: 10, y: 20, width: 100, height: 60))
        container.addSubview(view)

        // 20 points below the container's top at y 240.
        #expect(
            NavigationOverlayGeometry.area(of: [view], in: host.window)
                == NSRect(x: 60, y: 160, width: 100, height: 60)
        )
    }

    @MainActor
    @Test("The area leaves out what the safe area and the enclosing views cut off")
    func areaIsSafeAndVisible() {
        let (host, rootView) = makeHost()
        defer { host.tearDown() }
        let clippingView = NSView(frame: NSRect(x: 50, y: 40, width: 200, height: 200))
        clippingView.clipsToBounds = true
        rootView.addSubview(clippingView)
        // 60 points stick out past the clipping view's right side.
        let view = NSView(frame: NSRect(x: 60, y: 0, width: 200, height: 200))
        view.additionalSafeAreaInsets = NSEdgeInsets(top: 30, left: 0, bottom: 0, right: 0)
        clippingView.addSubview(view)
        host.layout()

        #expect(
            NavigationOverlayGeometry.area(of: [view], in: host.window)
                == NSRect(x: 110, y: 40, width: 140, height: 170)
        )
    }

    @MainActor
    @Test("Several views make up the smallest area around all of them, read again on every call")
    func areaOfSeveralViews() {
        let (host, rootView) = makeHost()
        defer { host.tearDown() }
        let upperView = NSView(frame: NSRect(x: 100, y: 153, width: 200, height: 100))
        let lowerView = NSView(frame: NSRect(x: 100, y: 50, width: 200, height: 100))
        rootView.addSubview(upperView)
        rootView.addSubview(lowerView)

        #expect(
            NavigationOverlayGeometry.area(of: [upperView, lowerView], in: host.window)
                == NSRect(x: 100, y: 50, width: 200, height: 203)
        )
        lowerView.frame = NSRect(x: 100, y: 20, width: 200, height: 130)
        #expect(
            NavigationOverlayGeometry.area(of: [upperView, lowerView], in: host.window)
                == NSRect(x: 100, y: 20, width: 200, height: 233)
        )
    }

    @MainActor
    @Test("Views that are hidden, in no window or in another window add nothing to the area")
    func areaIgnoresViewsElsewhere() {
        let (host, rootView) = makeHost()
        defer { host.tearDown() }
        let (otherHost, otherRootView) = makeHost()
        defer { otherHost.tearDown() }
        let view = NSView(frame: NSRect(x: 100, y: 50, width: 200, height: 100))
        rootView.addSubview(view)
        let hiddenView = NSView(frame: NSRect(x: 0, y: 0, width: 50, height: 50))
        hiddenView.isHidden = true
        rootView.addSubview(hiddenView)
        let viewInOtherWindow = NSView(frame: NSRect(x: 0, y: 0, width: 50, height: 50))
        otherRootView.addSubview(viewInOtherWindow)
        let viewInNoWindow = NSView(frame: NSRect(x: 0, y: 0, width: 50, height: 50))

        let viewsElsewhere = [hiddenView, viewInOtherWindow, viewInNoWindow]
        #expect(
            NavigationOverlayGeometry.area(of: viewsElsewhere + [view], in: host.window)
                == NSRect(x: 100, y: 50, width: 200, height: 100)
        )
        #expect(NavigationOverlayGeometry.area(of: viewsElsewhere, in: host.window) == .zero)
        #expect(NavigationOverlayGeometry.area(of: [], in: host.window) == .zero)
    }

    @MainActor
    private func makeHost() -> (host: TestWindowHost, rootView: NSView) {
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300))
        let rootView = NSView()
        host.host(rootView)
        return (host, rootView)
    }
}
