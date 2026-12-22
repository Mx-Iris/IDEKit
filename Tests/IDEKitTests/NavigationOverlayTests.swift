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

    // MARK: - Label and end dots

    private static let visibleBounds = NSRect(x: 10, y: 10, width: 400, height: 300)

    @Test("The label sits 12 points wider and 6 points taller than its text, in the middle of the highlight")
    func labelFrame() {
        #expect(
            NavigationOverlayGeometry.labelFrame(
                textSize: NSSize(width: 96, height: 16),
                highlightFrame: NSRect(x: 100, y: 50, width: 200, height: 200),
                visibleBounds: Self.visibleBounds
            ) == NSRect(x: 140, y: 136, width: 120, height: 28)
        )
    }

    @Test("A label that would leave the visible part of the overlay is pushed back into it", arguments: [
        // Left, right, bottom and top.
        (NSRect(x: 8, y: 50, width: 4, height: 200), NSPoint(x: 10, y: 136)),
        (NSRect(x: 408, y: 50, width: 4, height: 200), NSPoint(x: 290, y: 136)),
        (NSRect(x: 100, y: 8, width: 200, height: 4), NSPoint(x: 140, y: 10)),
        (NSRect(x: 100, y: 308, width: 200, height: 4), NSPoint(x: 140, y: 282)),
    ])
    func labelStaysVisible(highlightFrame: NSRect, expectedOrigin: NSPoint) {
        #expect(
            NavigationOverlayGeometry.labelFrame(
                textSize: NSSize(width: 96, height: 16),
                highlightFrame: highlightFrame,
                visibleBounds: Self.visibleBounds
            ) == NSRect(origin: expectedOrigin, size: NSSize(width: 120, height: 28))
        )
    }

    @Test("A label longer than the visible part of the overlay is cut to its width")
    func labelLongerThanOverlay() {
        let labelFrame = NavigationOverlayGeometry.labelFrame(
            textSize: NSSize(width: 900, height: 16),
            highlightFrame: NSRect(x: 100, y: 50, width: 200, height: 200),
            visibleBounds: Self.visibleBounds
        )
        #expect(labelFrame == NSRect(x: 10, y: 136, width: 400, height: 28))
    }

    @Test("The end dots are centered on the bar, 2 points inside its ends; a region has none")
    func endDotCenters() {
        #expect(
            NavigationOverlayGeometry.endDotCenters(
                highlightFrame: NSRect(x: 100, y: 48, width: 4, height: 204),
                shape: .edge(.maxX)
            ) == [NSPoint(x: 102, y: 50), NSPoint(x: 102, y: 250)]
        )
        #expect(
            NavigationOverlayGeometry.endDotCenters(
                highlightFrame: NSRect(x: 98, y: 50, width: 304, height: 4),
                shape: .edge(.minY)
            ) == [NSPoint(x: 100, y: 52), NSPoint(x: 400, y: 52)]
        )
        #expect(NavigationOverlayGeometry.endDotCenters(highlightFrame: Self.area, shape: .region) == [])
    }

    // MARK: - Overlay window

    @MainActor
    @Test("The overlay is a child of the window, 10 points larger on every side")
    func overlayCoversParentWindow() throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        #expect(fixture.host.window.childWindows == [fixture.overlayWindow])
        #expect(fixture.overlayWindow.frame == fixture.host.window.frame.insetBy(dx: -10, dy: -10))
        #expect(!fixture.overlayWindow.isOpaque)
        #expect(!fixture.overlayWindow.hasShadow)
        #expect(!fixture.overlayWindow.isMovable)
        #expect(fixture.overlayWindow.acceptsMouseMovedEvents)
        #expect(fixture.overlayWindow.isExcludedFromWindowsMenu)
        #expect(!fixture.overlayWindow.isRestorable)
    }

    @MainActor
    @Test("The overlay can become key, and never main")
    func overlayBecomesKeyOnly() {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        #expect(fixture.overlayWindow.canBecomeKey)
        #expect(!fixture.overlayWindow.canBecomeMain)
    }

    @MainActor
    @Test("The overlay and its highlight follow the window when it moves or is resized")
    func overlayFollowsParentWindow() {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }
        fixture.leftView.autoresizingMask = [.height]

        fixture.host.window.setFrameOrigin(NSPoint(x: 60, y: 80))
        #expect(fixture.overlayWindow.frame == fixture.host.window.frame.insetBy(dx: -10, dy: -10))
        #expect(fixture.highlightView.highlightLayer.frame == NSRect(x: 10, y: 10, width: 200, height: 300))

        fixture.host.window.setContentSize(NSSize(width: 500, height: 360))
        #expect(fixture.overlayWindow.frame == fixture.host.window.frame.insetBy(dx: -10, dy: -10))
        #expect(fixture.highlightView.highlightLayer.frame == NSRect(x: 10, y: 10, width: 200, height: 360))
    }

    @MainActor
    @Test("The highlight fits a pane of an EditorSplitView as soon as the window is resized")
    func highlightFollowsSplitViewPane() throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }
        let rootView = try #require(fixture.leftView.superview)
        let splitView = EditorSplitView()
        splitView.isVertical = false
        splitView.translatesAutoresizingMaskIntoConstraints = false
        rootView.addSubview(splitView)
        NSLayoutConstraint.activate([
            splitView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            splitView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            splitView.topAnchor.constraint(equalTo: rootView.topAnchor),
            splitView.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),
        ])
        splitView.addArrangedSubview(fixture.leftView)
        fixture.host.layout()

        fixture.host.window.setContentSize(NSSize(width: 500, height: 360))
        #expect(fixture.highlightView.highlightLayer.frame == NSRect(x: 10, y: 10, width: 500, height: 360))
    }

    @MainActor
    @Test("Finishing removes the overlay and reports the result once")
    func finishingReportsOnce() {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        fixture.session.confirm()
        fixture.session.finish(with: nil)

        #expect(fixture.results == [0])
        #expect(fixture.host.window.childWindows?.isEmpty ?? true)
    }

    // MARK: - Highlight

    @MainActor
    @Test("A region is filled a quarter with the accent color and has a 2-point border, but no dots or contrast")
    func regionHighlight() throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }
        let highlightLayer = fixture.highlightView.highlightLayer

        #expect(highlightLayer.frame == NSRect(x: 10, y: 10, width: 200, height: 300))
        #expect(highlightLayer.cornerRadius == CGFloat(5))
        #expect(highlightLayer.borderWidth == CGFloat(2))
        #expect(highlightLayer.opacity == Float(1))
        #expect(try abs(#require(highlightLayer.backgroundColor).alpha - 0.25) < 0.001)
        #expect(try #require(highlightLayer.borderColor).alpha == CGFloat(1))
        #expect(fixture.highlightView.contrastLayers.allSatisfy { $0.opacity == 0 })
        #expect(fixture.highlightView.endDotLayers.allSatisfy { $0.opacity == 0 })
    }

    @MainActor
    @Test("A region is filled a little more while pressed")
    func pressedRegionHighlight() throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        fixture.highlightView.isPressed = true
        #expect(try abs(#require(fixture.highlightView.highlightLayer.backgroundColor).alpha - 0.35) < 0.001)
        fixture.highlightView.isPressed = false
        #expect(try abs(#require(fixture.highlightView.highlightLayer.backgroundColor).alpha - 0.25) < 0.001)
    }

    @MainActor
    @Test("An edge is a solid bar with a dot at each end, all outlined by 1 point", arguments: [
        (NSAppearance.Name.aqua, CGFloat(1)),
        (NSAppearance.Name.darkAqua, CGFloat(0)),
    ])
    func edgeHighlight(appearanceName: NSAppearance.Name, expectedContrastWhite: CGFloat) throws {
        let fixture = PresentedOverlay(appearanceName: appearanceName, initialTargetIndex: 1)
        defer { fixture.tearDown() }
        let highlightView = fixture.highlightView

        // The pane's right side is at x 200 of the window, 210 of the overlay.
        #expect(highlightView.highlightLayer.frame == NSRect(x: 209.5, y: 8, width: 4, height: 304))
        #expect(highlightView.highlightLayer.cornerRadius == CGFloat(2))
        #expect(try #require(highlightView.highlightLayer.backgroundColor).alpha == CGFloat(1))
        #expect(highlightView.endDotLayers.map(\.frame) == [
            NSRect(x: 207.5, y: 6, width: 8, height: 8),
            NSRect(x: 207.5, y: 306, width: 8, height: 8),
        ])
        #expect(highlightView.endDotLayers.allSatisfy { $0.opacity == 1 && $0.cornerRadius == 4 })

        #expect(highlightView.contrastLayers.map(\.frame) == [
            NSRect(x: 208.5, y: 7, width: 6, height: 306),
            NSRect(x: 206.5, y: 5, width: 10, height: 10),
            NSRect(x: 206.5, y: 305, width: 10, height: 10),
        ])
        for contrastLayer in highlightView.contrastLayers {
            let contrastColor = try #require(contrastLayer.backgroundColor.flatMap(NSColor.init(cgColor:)))
            #expect(contrastColor.usingColorSpace(.genericGray)?.whiteComponent == expectedContrastWhite)
            #expect(contrastLayer.opacity == Float(1))
        }
    }

    @MainActor
    @Test("The contrast outline is resolved again when the appearance changes under the overlay")
    func contrastFollowsAppearance() throws {
        let fixture = PresentedOverlay(appearanceName: .aqua, initialTargetIndex: 1)
        defer { fixture.tearDown() }

        fixture.host.window.appearance = NSAppearance(named: .darkAqua)
        fixture.highlightView.displayIfNeeded()

        let contrastColor = try #require(fixture.highlightView.contrastLayers[0].backgroundColor.flatMap(NSColor.init(cgColor:)))
        #expect(contrastColor.usingColorSpace(.genericGray)?.whiteComponent == CGFloat(0))
    }

    @MainActor
    @Test("The label shows the target's text in the middle of the highlight, and disappears when there is none")
    func label() {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }
        let highlightView = fixture.highlightView

        #expect(highlightView.textLayer.string as? String == "Open in Editor")
        #expect(highlightView.labelLayer.opacity == Float(1))
        #expect(highlightView.labelLayer.cornerRadius == CGFloat(5))
        #expect(abs(highlightView.labelLayer.frame.midX - 110) <= 0.5)
        #expect(abs(highlightView.labelLayer.frame.midY - 160) <= 0.5)
        #expect(highlightView.textLayer.frame == highlightView.labelLayer.bounds.insetBy(dx: 12, dy: 6))

        fixture.session.highlightTarget(at: 2)
        #expect(highlightView.labelLayer.opacity == Float(0))
    }

    @MainActor
    @Test("The label of a bar along the window's edge stays inside the window")
    func labelStaysInsideParentWindow() {
        let fixture = PresentedOverlay(initialTargetIndex: 3)
        defer { fixture.tearDown() }

        // The window begins 10 points into the overlay.
        #expect(fixture.highlightView.labelLayer.frame.minX == CGFloat(10))
        #expect(fixture.highlightView.highlightLayer.frame.midX == CGFloat(8.5))
    }

    @MainActor
    @Test("The highlight glides to the next target in 0.15 seconds, and first appears where it belongs")
    func highlightMovesAnimated() throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }
        fixture.overlayWindow.traitOverrides.reduceMotion = .off
        let highlightLayer = fixture.highlightView.highlightLayer
        #expect(highlightLayer.animationKeys() ?? [] == [])

        // Core Animation animates only what it has shown before.
        CATransaction.flush()
        fixture.session.highlightTarget(at: 2)
        #expect(try #require(highlightLayer.animation(forKey: "position")).duration == 0.15)
    }

    @MainActor
    @Test("With reduced motion the highlight jumps to the next target")
    func highlightJumpsWithReducedMotion() {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }
        fixture.overlayWindow.traitOverrides.reduceMotion = .on

        CATransaction.flush()
        fixture.session.highlightTarget(at: 2)
        #expect(fixture.highlightView.highlightLayer.animationKeys() ?? [] == [])
        #expect(fixture.highlightView.highlightLayer.frame == NSRect(x: 213, y: 10, width: 197, height: 300))
    }

    @MainActor
    @Test("A target whose views left the window is not highlighted and cannot be confirmed")
    func targetWithoutAreaIsNotHighlighted() {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        fixture.rightView.removeFromSuperview()
        fixture.session.highlightTarget(at: 2)
        #expect(fixture.highlightView.layer?.sublayers?.allSatisfy { $0.opacity == 0 } == true)
        fixture.session.confirm()
        #expect(fixture.results == [])

        fixture.session.highlightTarget(at: 0)
        #expect(fixture.highlightView.highlightLayer.opacity == Float(1))
    }

    // MARK: - Accessibility

    @MainActor
    @Test("VoiceOver finds the purpose on the window and one button named after the highlighted target")
    func accessibility() throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        #expect(fixture.overlayWindow.accessibilityTitle() == "Choose where to open")
        let children = try #require(fixture.overlayWindow.accessibilityChildren())
        #expect(children.count == 1)
        let element = try #require(children.first as? NSAccessibilityElement)
        #expect(element.accessibilityRole() == .button)
        #expect(element.isAccessibilityEnabled())
        #expect(element.accessibilityTitle() == "Left Pane")
        #expect(element.accessibilityFrame() == fixture.host.window.convertToScreen(NSRect(x: 0, y: 0, width: 200, height: 300)))

        fixture.session.highlightTarget(at: 1)
        #expect(element.accessibilityTitle() == "New Pane Right of Left Pane")

        #expect(element.accessibilityPerformPress())
        #expect(fixture.results == [1])
    }

    // MARK: - Public entry point

    @MainActor
    @Test("The initial target is highlighted, or the first one when none is named", arguments: [
        ("right", "Right Pane"),
        (nil, "Left Pane"),
        ("unknown", "Left Pane"),
    ] as [(String?, String)])
    func initialTarget(identifier: String?, expectedTitle: String) async throws {
        let (host, rootView) = makeHost()
        defer { host.tearDown() }
        let leftView = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 300))
        let rightView = NSView(frame: NSRect(x: 200, y: 0, width: 200, height: 300))
        rootView.addSubview(leftView)
        rootView.addSubview(rightView)
        let overlay = NavigationOverlay(
            targets: [
                NavigationOverlayTarget(id: "left", views: [leftView], accessibilityLabel: "Left Pane"),
                NavigationOverlayTarget(id: "right", views: [rightView], accessibilityLabel: "Right Pane"),
            ],
            initialTargetIdentifier: identifier,
            accessibilityTitle: "Choose where to open"
        )

        async let selection = overlay.selectTarget(in: host.window)
        while host.window.childWindows?.isEmpty ?? true {
            await Task.yield()
        }
        let element = try #require(
            host.window.childWindows?.first?.accessibilityChildren()?.first as? NSAccessibilityElement
        )
        #expect(element.accessibilityTitle() == expectedTitle)

        overlay.cancel()
        #expect(await selection == nil)
        #expect(host.window.childWindows?.isEmpty ?? true)
    }

    @MainActor
    @Test("With no targets there is nothing to pick, and no overlay")
    func noTargets() async {
        let (host, _) = makeHost()
        defer { host.tearDown() }
        let overlay = NavigationOverlay<String>(targets: [], accessibilityTitle: "Choose where to open")

        #expect(await overlay.selectTarget(in: host.window) == nil)
        #expect(host.window.childWindows?.isEmpty ?? true)
    }

    @MainActor
    private func makeHost() -> (host: TestWindowHost, rootView: NSView) {
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300))
        let rootView = NSView()
        host.host(rootView)
        return (host, rootView)
    }
}

/// A 400 × 300 window split at x 200 into two panes 3 points apart, with an overlay over it. The
/// targets are the left pane, its right edge, the right pane, which has no label, and the left pane's
/// left edge, which is also the window's.
@MainActor
private final class PresentedOverlay {
    let host: TestWindowHost
    let leftView = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 300))
    let rightView = NSView(frame: NSRect(x: 203, y: 0, width: 197, height: 300))
    let session: NavigationOverlaySession

    /// What the session reported, in order.
    private(set) var results: [Int?] = []

    var overlayWindow: NavigationOverlayWindow { session.overlayWindow }
    var highlightView: NavigationOverlayHighlightView { session.overlayWindow.highlightView }

    init(appearanceName: NSAppearance.Name = .aqua, initialTargetIndex: Int = 0) {
        host = TestWindowHost(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
            styleMask: [.borderless, .resizable],
            appearanceName: appearanceName
        )
        let rootView = NSView()
        host.host(rootView)
        rootView.addSubview(leftView)
        rootView.addSubview(rightView)

        session = NavigationOverlaySession(
            targets: [
                NavigationOverlayTarget(
                    id: 0,
                    views: [leftView],
                    label: "Open in Editor",
                    accessibilityLabel: "Left Pane"
                ),
                NavigationOverlayTarget(
                    id: 1,
                    views: [leftView],
                    shape: .edge(.maxX),
                    label: "Open in New Editor",
                    accessibilityLabel: "New Pane Right of Left Pane"
                ),
                NavigationOverlayTarget(id: 2, views: [rightView], accessibilityLabel: "Right Pane"),
                NavigationOverlayTarget(
                    id: 3,
                    views: [leftView],
                    shape: .edge(.minX),
                    label: "Open in New Editor",
                    accessibilityLabel: "New Pane Left of Left Pane"
                ),
            ],
            initialTargetIndex: initialTargetIndex,
            accessibilityTitle: "Choose where to open"
        )
        session.present(over: host.window) { [unowned self] result in
            results.append(result)
        }
    }

    func tearDown() {
        session.finish(with: nil)
        host.tearDown()
    }
}
