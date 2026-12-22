import AppKit
@testable import IDEKit
import Testing
import TestingSupport

/// A view whose own coordinates run downward, as a pane with a document in it usually has.
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Counts how often it is asked to become key. A test's app is never active, so its windows never are.
private final class KeyRecordingWindow: NSWindow {
    private(set) var makeKeyCount = 0

    override func makeKey() {
        makeKeyCount += 1
        super.makeKey()
    }
}

private final class KeyRecordingOverlayWindow: NavigationOverlayWindow {
    private(set) var makeKeyCount = 0

    override func makeKey() {
        makeKeyCount += 1
        super.makeKey()
    }
}

/// Runs something while its window lays it out.
private final class LayoutObservingView: NSView {
    var layoutHandler: (() -> Void)?

    override func layout() {
        super.layout()
        layoutHandler?()
    }
}

/// A key as `NSEvent` spells it: the characters it types without modifiers.
struct KeyStroke: Sendable {
    static let returnKey = KeyStroke("\r")
    /// On the numeric keypad.
    static let enter = KeyStroke("\u{3}")
    static let escape = KeyStroke("\u{1B}")
    static let upArrow = KeyStroke("\u{F700}")
    static let downArrow = KeyStroke("\u{F701}")
    static let leftArrow = KeyStroke("\u{F702}")
    static let rightArrow = KeyStroke("\u{F703}")

    let characters: String

    init(_ characters: String) {
        self.characters = characters
    }
}

/// An event to hand to a window's or view's own methods. It is never posted: `swift test` is ended,
/// with exit status 0, once its app handles window events.
private func keyEvent(
    _ keyStroke: KeyStroke,
    modifierFlags: NSEvent.ModifierFlags = [],
    isRepeat: Bool = false
) throws -> NSEvent {
    try #require(
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifierFlags,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: keyStroke.characters,
            charactersIgnoringModifiers: keyStroke.characters,
            isARepeat: isRepeat,
            keyCode: 0
        )
    )
}

/// An event to hand to a window's or view's own methods, never posted. `location` is in the window's
/// coordinates.
private func mouseEvent(_ type: NSEvent.EventType, at location: NSPoint) throws -> NSEvent {
    try #require(
        NSEvent.mouseEvent(
            with: type,
            location: location,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 0
        )
    )
}

/// The panes of an `EditorPaneFixture`.
private let leftPane = EditorPaneIdentifier()
private let upperPane = EditorPaneIdentifier()
private let lowerPane = EditorPaneIdentifier()
private let rightPane = EditorPaneIdentifier()

/// Lets selections begin over windows that are not on screen, as those of the tests never are.
private struct OffscreenWindowsTrait: SuiteTrait, TestTrait, TestScoping {
    let isRecursive = true

    func provideScope(
        for test: Test,
        testCase: Test.Case?,
        performing function: @Sendable () async throws -> Void
    ) async throws {
        try await NavigationOverlayRequirements.$needsWindowOnScreen.withValue(false) {
            try await function()
        }
    }
}

@Suite("NavigationOverlay", .serialized, OffscreenWindowsTrait())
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

    @MainActor
    @Test("A highlighted target disappears, and comes back, with its views", arguments: [true, false])
    func highlightFollowsViewsLeavingAndReturning(removesView: Bool) throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }
        let rootView = try #require(fixture.leftView.superview)

        if removesView {
            fixture.leftView.removeFromSuperview()
        } else {
            fixture.leftView.isHidden = true
        }
        fixture.host.window.update()
        #expect(fixture.highlightView.highlight == nil)
        fixture.overlayWindow.keyDown(with: try keyEvent(.returnKey))
        #expect(fixture.results == [])

        rootView.addSubview(fixture.leftView)
        fixture.leftView.isHidden = false
        fixture.host.window.update()
        #expect(fixture.highlightView.highlight?.frame == NSRect(x: 10, y: 10, width: 200, height: 300))
    }

    @MainActor
    @Test("A target whose views just left cannot be confirmed, even before the window has updated")
    func confirmReadsAreaAgain() {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        fixture.leftView.removeFromSuperview()
        fixture.session.confirm()
        #expect(fixture.results == [])
    }

    @MainActor
    @Test("A window update that moves nothing leaves the layers alone")
    func updateWithoutChange() {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }
        // Anything the view draws again gets its own corner radius back.
        fixture.highlightView.highlightLayer.cornerRadius = 7

        fixture.host.window.update()
        #expect(fixture.highlightView.highlightLayer.cornerRadius == CGFloat(7))

        fixture.leftView.setFrameSize(NSSize(width: 150, height: 300))
        fixture.host.window.update()
        #expect(fixture.highlightView.highlightLayer.frame == NSRect(x: 10, y: 10, width: 150, height: 300))
        #expect(fixture.highlightView.highlightLayer.cornerRadius == CGFloat(5))
    }

    // MARK: - Keys

    @MainActor
    @Test("Return and Enter pick the highlighted target", arguments: [KeyStroke.returnKey, .enter])
    func confirmKeys(keyStroke: KeyStroke) throws {
        let fixture = PresentedOverlay(initialTargetIndex: 1)
        defer { fixture.tearDown() }

        fixture.overlayWindow.keyDown(with: try keyEvent(keyStroke))
        #expect(fixture.results == [1])
    }

    @MainActor
    @Test("A Return held down since before the overlay came up picks nothing")
    func repeatedReturnIsIgnored() throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        fixture.overlayWindow.keyDown(with: try keyEvent(.returnKey, isRepeat: true))
        #expect(fixture.results == [])
    }

    @MainActor
    @Test("Holding on to the shortcut that brought up the overlay does not move the highlight", arguments: [
        NSEvent.ModifierFlags.command, [],
    ])
    func repeatsOfTheShortcutAreIgnored(modifierFlags: NSEvent.ModifierFlags) throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        // ⌘ may be let go of before the letter.
        for keyStroke in [KeyStroke("l"), .rightArrow] {
            #expect(fixture.overlayWindow.performKeyEquivalent(
                with: try keyEvent(keyStroke, modifierFlags: modifierFlags, isRepeat: true)
            ))
        }
        #expect(fixture.session.highlightedTargetIndex == 0)

        // A key pressed while the overlay is up goes on moving when held.
        var moveCount = 0
        fixture.session.targetIndexForMove = { _, _ in
            moveCount += 1
            return nil
        }
        fixture.overlayWindow.keyDown(with: try keyEvent(KeyStroke("l")))
        fixture.overlayWindow.keyDown(with: try keyEvent(KeyStroke("l"), isRepeat: true))
        #expect(moveCount == 2)
    }

    @MainActor
    @Test("Escape, Command-period and cancelOperation(_:) end the selection with nothing")
    func cancelKeys() throws {
        let cancellations: [(NavigationOverlayWindow) throws -> Void] = [
            { $0.keyDown(with: try keyEvent(.escape)) },
            { _ = $0.performKeyEquivalent(with: try keyEvent(KeyStroke("."), modifierFlags: .command)) },
            { $0.cancelOperation(nil) },
        ]
        for cancel in cancellations {
            let fixture = PresentedOverlay()
            defer { fixture.tearDown() }
            try cancel(fixture.overlayWindow)
            #expect(fixture.results == [nil])
        }
    }

    @MainActor
    @Test("The arrow keys and h, j, k, l move the highlight alike", arguments: [
        (KeyStroke.leftArrow, MoveDirection.left), (KeyStroke("h"), .left), (KeyStroke("H"), .left),
        (KeyStroke.downArrow, .down), (KeyStroke("j"), .down),
        (KeyStroke.upArrow, .up), (KeyStroke("k"), .up),
        (KeyStroke.rightArrow, .right), (KeyStroke("l"), .right),
    ])
    func moveKeys(keyStroke: KeyStroke, expectedDirection: MoveDirection) throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }
        var moves: [MoveDirection] = []
        fixture.session.targetIndexForMove = { direction, _ in
            moves.append(direction)
            return 2
        }

        fixture.overlayWindow.keyDown(with: try keyEvent(keyStroke))
        #expect(moves == [expectedDirection])
        #expect(fixture.session.highlightedTargetIndex == 2)
    }

    @MainActor
    @Test("Control and Option take h, j, k, l away, and leave the other keys alone", arguments: [
        NSEvent.ModifierFlags.control, .option,
    ])
    func controlAndOption(modifierFlags: NSEvent.ModifierFlags) throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        fixture.overlayWindow.keyDown(with: try keyEvent(KeyStroke("l"), modifierFlags: modifierFlags))
        #expect(fixture.session.highlightedTargetIndex == 0)
        fixture.overlayWindow.keyDown(with: try keyEvent(.rightArrow, modifierFlags: modifierFlags))
        #expect(fixture.session.highlightedTargetIndex == 2)
        fixture.overlayWindow.keyDown(with: try keyEvent(.returnKey, modifierFlags: modifierFlags))
        #expect(fixture.results == [2])
    }

    @MainActor
    @Test("No shortcut gets past the overlay, and those it knows work as key equivalents too")
    func keyEquivalents() throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        for character in ["n", "w", "q", "j", "`"] {
            #expect(fixture.overlayWindow.performKeyEquivalent(with: try keyEvent(KeyStroke(character), modifierFlags: .command)))
        }
        #expect(fixture.overlayWindow.performKeyEquivalent(with: try keyEvent(KeyStroke("x"))))
        #expect(fixture.results == [])
        #expect(fixture.session.highlightedTargetIndex == 0)

        #expect(fixture.overlayWindow.performKeyEquivalent(with: try keyEvent(.rightArrow, modifierFlags: .command)))
        #expect(fixture.session.highlightedTargetIndex == 2)
        #expect(fixture.overlayWindow.performKeyEquivalent(with: try keyEvent(.returnKey)))
        #expect(fixture.results == [2])
    }

    // MARK: - Moving the highlight

    @MainActor
    @Test("With Command the highlight goes to the nearest region, past the edges and the host's own rule")
    func moveSkippingEdges() throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }
        fixture.session.targetIndexForMove = { _, _ in 1 }

        fixture.overlayWindow.keyDown(with: try keyEvent(.rightArrow))
        #expect(fixture.session.highlightedTargetIndex == 1)
        fixture.overlayWindow.keyDown(with: try keyEvent(.rightArrow, modifierFlags: .command))
        #expect(fixture.session.highlightedTargetIndex == 2)
        fixture.overlayWindow.keyDown(with: try keyEvent(KeyStroke("h"), modifierFlags: .command))
        #expect(fixture.session.highlightedTargetIndex == 0)
        fixture.overlayWindow.keyDown(with: try keyEvent(.leftArrow, modifierFlags: .command))
        #expect(fixture.session.highlightedTargetIndex == 0)
    }

    @MainActor
    @Test("Without a rule of the host's an edge can be the nearest target")
    func moveToNearestEdge() {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        fixture.session.move(.left, skippingEdges: false)
        #expect(fixture.session.highlightedTargetIndex == 3)
    }

    @MainActor
    @Test("The highlight stays where it is when the host's rule names nothing, or a target that is gone")
    func moveNowhere() {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        fixture.session.targetIndexForMove = { _, _ in nil }
        fixture.session.move(.right, skippingEdges: false)
        #expect(fixture.session.highlightedTargetIndex == 0)

        fixture.rightView.removeFromSuperview()
        fixture.session.targetIndexForMove = { _, _ in 2 }
        fixture.session.move(.right, skippingEdges: false)
        #expect(fixture.session.highlightedTargetIndex == 0)
    }

    @MainActor
    @Test("From a target that is gone, any arrow key goes to the first region that is left", arguments: MoveDirection.allCases)
    func moveFromLostTarget(direction: MoveDirection) {
        let fixture = PresentedOverlay(initialTargetIndex: 1)
        defer { fixture.tearDown() }
        fixture.session.targetIndexForMove = { _, _ in 3 }

        fixture.leftView.removeFromSuperview()
        fixture.session.move(direction, skippingEdges: false)
        #expect(fixture.session.highlightedTargetIndex == 2)
        #expect(fixture.highlightView.highlight != nil)

        fixture.rightView.removeFromSuperview()
        fixture.session.move(direction, skippingEdges: false)
        #expect(fixture.session.highlightedTargetIndex == 2)
    }

    // MARK: - Pointer

    /// Points of the overlay window, which begins 10 points left of and below the covered one.
    private static let pointInLeftPane = NSPoint(x: 110, y: 160)
    private static let pointInRightPane = NSPoint(x: 340, y: 160)
    private static let pointNearDivider = NSPoint(x: 230, y: 160)
    private static let pointOutside = NSPoint(x: 340, y: 316)

    @MainActor
    @Test("The highlight follows the pointer, edges first, and stays when there is no target under it")
    func pointerMoves() throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        for (point, expectedIndex) in [
            (Self.pointInRightPane, 2),
            (Self.pointNearDivider, 1),
            (Self.pointInLeftPane, 0),
            (Self.pointOutside, 0),
        ] {
            fixture.overlayWindow.mouseMoved(with: try mouseEvent(.mouseMoved, at: point))
            #expect(fixture.session.highlightedTargetIndex == expectedIndex)
        }
    }

    @MainActor
    @Test("Pressing highlights the target under the pointer, and releasing on it picks it")
    func click() throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        fixture.highlightView.mouseDown(with: try mouseEvent(.leftMouseDown, at: Self.pointInRightPane))
        #expect(fixture.session.highlightedTargetIndex == 2)
        #expect(fixture.highlightView.isPressed)
        #expect(fixture.results == [])

        fixture.highlightView.mouseUp(with: try mouseEvent(.leftMouseUp, at: Self.pointInRightPane))
        #expect(fixture.results == [2])
    }

    @MainActor
    @Test("Dragging changes no target; released elsewhere the press comes to nothing, and the overlay waits on")
    func dragAway() throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        fixture.highlightView.mouseDown(with: try mouseEvent(.leftMouseDown, at: Self.pointInLeftPane))
        fixture.highlightView.mouseDragged(with: try mouseEvent(.leftMouseDragged, at: Self.pointInRightPane))
        #expect(fixture.session.highlightedTargetIndex == 0)
        #expect(!fixture.highlightView.isPressed)
        fixture.overlayWindow.keyDown(with: try keyEvent(.rightArrow))
        #expect(fixture.session.highlightedTargetIndex == 0)

        fixture.highlightView.mouseUp(with: try mouseEvent(.leftMouseUp, at: Self.pointInRightPane))
        #expect(fixture.results == [])
        #expect(fixture.session.highlightedTargetIndex == 0)

        fixture.overlayWindow.keyDown(with: try keyEvent(.rightArrow))
        #expect(fixture.session.highlightedTargetIndex == 2)
    }

    @MainActor
    @Test("Dragged back onto its target, a press counts again")
    func dragAwayAndBack() throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        fixture.highlightView.mouseDown(with: try mouseEvent(.leftMouseDown, at: Self.pointInLeftPane))
        fixture.highlightView.mouseDragged(with: try mouseEvent(.leftMouseDragged, at: Self.pointInRightPane))
        fixture.highlightView.mouseDragged(with: try mouseEvent(.leftMouseDragged, at: Self.pointInLeftPane))
        #expect(fixture.highlightView.isPressed)
        fixture.highlightView.mouseUp(with: try mouseEvent(.leftMouseUp, at: Self.pointInLeftPane))
        #expect(fixture.results == [0])
    }

    @MainActor
    @Test("A press on no target picks nothing, wherever it is released")
    func pressOutside() throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        fixture.highlightView.mouseDown(with: try mouseEvent(.leftMouseDown, at: Self.pointOutside))
        #expect(!fixture.highlightView.isPressed)
        fixture.highlightView.mouseUp(with: try mouseEvent(.leftMouseUp, at: Self.pointInLeftPane))
        #expect(fixture.results == [])
    }

    @MainActor
    @Test("A press on a target that disappears before the release picks nothing")
    func pressedTargetDisappears() throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        fixture.highlightView.mouseDown(with: try mouseEvent(.leftMouseDown, at: Self.pointInLeftPane))
        fixture.leftView.removeFromSuperview()
        fixture.highlightView.mouseUp(with: try mouseEvent(.leftMouseUp, at: Self.pointInLeftPane))
        #expect(fixture.results == [])
        #expect(!fixture.highlightView.isPressed)
    }

    @MainActor
    @Test("A press the system takes back picks nothing")
    func pressCancelledBySystem() throws {
        guard #available(macOS 26.0, *) else { return }
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        fixture.highlightView.mouseDown(with: try mouseEvent(.leftMouseDown, at: Self.pointInLeftPane))
        fixture.highlightView.mouseCancelled(with: try mouseEvent(.leftMouseUp, at: Self.pointInLeftPane))
        #expect(!fixture.highlightView.isPressed)
        fixture.highlightView.mouseUp(with: try mouseEvent(.leftMouseUp, at: Self.pointInLeftPane))
        #expect(fixture.results == [])
    }

    @MainActor
    @Test("The overlay takes the first click, and keeps every mouse event from the window below")
    func overlayTakesMouseEvents() throws {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }
        let frameView = try #require(fixture.highlightView.superview)

        for point in [Self.pointInLeftPane, Self.pointNearDivider, Self.pointOutside, NSPoint(x: 1, y: 1)] {
            let isHighlightViewHit = frameView.hitTest(point) === fixture.highlightView
            #expect(isHighlightViewHit)
        }
        #expect(fixture.highlightView.acceptsFirstMouse(for: nil))
        #expect(!fixture.overlayWindow.ignoresMouseEvents)
        // What nobody handles, such as a right click or a scroll, ends here.
        let hasResponderBeyondWindow = fixture.overlayWindow.nextResponder != nil
        #expect(!hasResponderBeyondWindow)
    }

    // MARK: - Ways to end without a pick

    /// One row of the proposal's table of cancellations each.
    enum Cancellation: CaseIterable {
        case escapeKey
        case cancelMethod
        case anotherOverlayOverTheWindow
        case appResigningActive
        case menuTracking
        case anotherWindowBecomingKey
        case coveredWindowBecomingKeyAgain
        case coveredWindowClosing
        case coveredWindowMiniaturizing
        case coveredWindowOrderedOut
        case taskCancellation
    }

    @MainActor
    @Test("Each of these ends the selection with nothing and takes the overlay down", .timeLimit(.minutes(1)), arguments: Cancellation.allCases)
    func cancellation(_ cancellation: Cancellation) async throws {
        let (host, rootView) = makeHost()
        defer { host.tearDown() }
        if cancellation == .coveredWindowOrderedOut {
            host.window.alphaValue = 0
            host.window.orderFrontRegardless()
        }
        let overlay = makeOverlay(in: rootView)
        let selection = Task { await overlay.selectTarget(in: host.window) }
        let overlayWindow = try await presentedOverlayWindow(over: host.window)
        let notificationCenter = NotificationCenter.default
        var secondSelection: Task<Int?, Never>?

        switch cancellation {
        case .escapeKey:
            overlayWindow.keyDown(with: try keyEvent(.escape))
        case .cancelMethod:
            overlay.cancel()
        case .anotherOverlayOverTheWindow:
            // Of another type, so that nothing generic can be keeping track.
            let secondOverlay = NavigationOverlay(
                targets: [NavigationOverlayTarget(id: 1, views: [rootView], accessibilityLabel: "Window")],
                accessibilityTitle: "Choose something else"
            )
            secondSelection = Task { await secondOverlay.selectTarget(in: host.window) }
        case .appResigningActive:
            notificationCenter.post(name: NSApplication.didResignActiveNotification, object: NSApplication.shared)
        case .menuTracking:
            notificationCenter.post(name: NSMenu.didBeginTrackingNotification, object: NSMenu())
        case .anotherWindowBecomingKey:
            let (otherHost, _) = makeHost()
            defer { otherHost.tearDown() }
            notificationCenter.post(name: NSWindow.didBecomeKeyNotification, object: otherHost.window)
        case .coveredWindowBecomingKeyAgain:
            notificationCenter.post(name: NSWindow.didBecomeKeyNotification, object: overlayWindow)
            notificationCenter.post(name: NSWindow.didBecomeKeyNotification, object: host.window)
        case .coveredWindowClosing:
            host.window.close()
        case .coveredWindowMiniaturizing:
            notificationCenter.post(name: NSWindow.didMiniaturizeNotification, object: host.window)
        case .coveredWindowOrderedOut:
            host.window.orderOut(nil)
        case .taskCancellation:
            selection.cancel()
        }

        try await requireOverlayIsDown(overlayWindow)
        #expect(await selection.value == nil)

        if let secondSelection {
            let secondOverlayWindow = try await presentedOverlayWindow(over: host.window)
            secondOverlayWindow.keyDown(with: try keyEvent(.returnKey))
            #expect(await secondSelection.value == 1)
        }
    }

    @MainActor
    @Test("Further reasons to end, after the first, change nothing")
    func endingTwice() {
        let fixture = PresentedOverlay()
        defer { fixture.tearDown() }

        NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: NSMenu())
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApplication.shared)
        fixture.overlayWindow.cancelOperation(nil)
        fixture.session.confirm()
        #expect(fixture.results == [nil])
    }

    @MainActor
    @Test("A task that was cancelled before never shows an overlay, and leaves the one that is up alone", .timeLimit(.minutes(1)))
    func taskCancelledBefore() async throws {
        let (host, rootView) = makeHost()
        defer { host.tearDown() }
        let overlay = makeOverlay(in: rootView)
        let selection = Task { await overlay.selectTarget(in: host.window) }
        let overlayWindow = try await presentedOverlayWindow(over: host.window)

        let cancelledSelection = Task { await overlay.selectTarget(in: host.window) }
        cancelledSelection.cancel()
        for _ in 0..<100 {
            await Task.yield()
        }
        try #require(host.window.childWindows == [overlayWindow])
        #expect(await cancelledSelection.value == nil)

        overlayWindow.keyDown(with: try keyEvent(.returnKey))
        #expect(await selection.value == "left")
    }

    @MainActor
    @Test("A window that is not on screen gets no overlay, since no one could answer it")
    func windowOffScreen() async throws {
        let (host, rootView) = makeHost()
        defer { host.tearDown() }
        let overlay = makeOverlay(in: rootView)

        try await NavigationOverlayRequirements.$needsWindowOnScreen.withValue(true) {
            let selection = Task { await overlay.selectTarget(in: host.window) }
            for _ in 0..<100 {
                await Task.yield()
            }
            let hasOverlay = host.window.childWindows?.isEmpty == false
            overlay.cancel()
            #expect(await selection.value == nil)
            #expect(!hasOverlay)

            host.window.alphaValue = 0
            host.window.orderFrontRegardless()
            let secondSelection = Task { await overlay.selectTarget(in: host.window) }
            _ = try await presentedOverlayWindow(over: host.window)
            overlay.cancel()
            #expect(await secondSelection.value == nil)
        }
    }

    @MainActor
    @Test("An overlay that came up in the background takes the keyboard from its window instead of ending")
    func coveredWindowBecomingKeyFirst() {
        let overlayWindow = KeyRecordingOverlayWindow(title: "Choose where to open")
        let fixture = PresentedOverlay(overlayWindow: overlayWindow)
        defer { fixture.tearDown() }
        #expect(overlayWindow.makeKeyCount == 1)

        // As when the app is activated. The overlay has not been key yet.
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: fixture.host.window)
        #expect(fixture.results == [])
        #expect(overlayWindow.makeKeyCount == 2)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: fixture.overlayWindow)
        #expect(fixture.results == [])
    }

    @MainActor
    @Test("A selection that ends while its window is laid out for it puts up no overlay")
    func endingDuringLayout() {
        let (host, rootView) = makeHost()
        defer { host.tearDown() }
        let observingView = LayoutObservingView(frame: rootView.bounds)
        rootView.addSubview(observingView)
        let session = NavigationOverlaySession(
            targets: [NavigationOverlayTarget(id: 0, views: [rootView], accessibilityLabel: "Pane")],
            initialTargetIndex: 0,
            accessibilityTitle: "Choose where to open"
        )
        observingView.layoutHandler = { session.finish(with: nil) }
        observingView.needsLayout = true

        var results: [Int?] = []
        session.present(over: host.window) { results.append($0) }
        #expect(results == [nil])
        #expect(host.window.childWindows?.isEmpty ?? true)
        session.overlayWindow.dismiss(returningKeyStatus: false)
    }

    @MainActor
    @Test("Overlays over two windows do not end each other by themselves")
    func overlaysOverTwoWindows() {
        let firstFixture = PresentedOverlay()
        defer { firstFixture.tearDown() }
        let secondFixture = PresentedOverlay()
        defer { secondFixture.tearDown() }

        secondFixture.session.confirm()
        #expect(firstFixture.results == [])
        #expect(secondFixture.results == [0])
    }

    // MARK: - After the selection

    @MainActor
    @Test("The covered window keeps its first responder throughout")
    func firstResponderIsKept() throws {
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300))
        defer { host.tearDown() }
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 300))
        let rootView = NSView()
        host.host(rootView)
        rootView.addSubview(textView)
        #expect(host.window.makeFirstResponder(textView))
        let session = NavigationOverlaySession(
            targets: [NavigationOverlayTarget(id: 0, views: [textView], accessibilityLabel: "Text")],
            initialTargetIndex: 0,
            accessibilityTitle: "Choose where to open"
        )

        session.present(over: host.window) { _ in }
        #expect(host.window.firstResponder === textView)
        session.confirm()
        #expect(host.window.firstResponder === textView)
    }

    @MainActor
    @Test("The covered window becomes key again if the overlay was, and only then", arguments: [true, false])
    func keyWindowIsHandedBack(overlayIsKey: Bool) throws {
        let parentWindow = KeyRecordingWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        parentWindow.isReleasedWhenClosed = false
        let overlayWindow = NavigationOverlayWindow(title: "Choose where to open")
        overlayWindow.present(over: parentWindow)
        #expect(parentWindow.makeKeyCount == 0)

        overlayWindow.dismiss(returningKeyStatus: overlayIsKey)
        #expect(parentWindow.makeKeyCount == (overlayIsKey ? 1 : 0))
        #expect(parentWindow.childWindows?.isEmpty ?? true)
    }

    @MainActor
    @Test("A selection holds on to its overlay and window until it ends, and lets go of them then", .timeLimit(.minutes(1)))
    func lifetimes() async throws {
        weak var overlay: NavigationOverlay<String>?
        weak var window: NSWindow?
        weak var overlayWindow: NavigationOverlayWindow?
        let selection: Task<String?, Never>
        do {
            let (host, rootView) = makeHost()
            let newOverlay = makeOverlay(in: rootView)
            overlay = newOverlay
            window = host.window
            selection = Task { await newOverlay.selectTarget(in: host.window) }
            overlayWindow = try await presentedOverlayWindow(over: host.window)
        }
        #expect(overlay != nil)

        autoreleasepool { window?.close() }
        try await requireOverlayIsDown(overlayWindow)
        #expect(await selection.value == nil)
        // The task lets go of what it captured a moment after it has its value.
        for _ in 0..<100 where window != nil || overlay != nil {
            await Task.yield()
        }
        #expect(overlay == nil)
        #expect(window == nil)
    }

    // MARK: - Public entry point

    @MainActor
    @Test("The host's rule for the arrow keys goes by identifiers; an unknown one moves nothing", .timeLimit(.minutes(1)))
    func targetIdentifierForMove() async throws {
        let (host, rootView) = makeHost()
        defer { host.tearDown() }
        let overlay = makeOverlay(in: rootView)
        var moves: [String] = []
        overlay.targetIdentifierForMove = { direction, current in
            moves.append("\(direction) from \(current)")
            return switch direction {
            case .down: "right"
            case .up: "unknown"
            case .left, .right: nil
            }
        }
        let selection = Task { await overlay.selectTarget(in: host.window) }
        let overlayWindow = try await presentedOverlayWindow(over: host.window)

        for keyStroke in [KeyStroke.rightArrow, .downArrow, .upArrow] {
            overlayWindow.keyDown(with: try keyEvent(keyStroke))
        }
        overlayWindow.keyDown(with: try keyEvent(.returnKey))
        #expect(await selection.value == "right")
        #expect(moves == ["right from left", "down from left", "up from right"])
    }

    @MainActor
    @Test("The same overlay can be used again after a selection", .timeLimit(.minutes(1)))
    func selectingAgain() async throws {
        let (host, rootView) = makeHost()
        defer { host.tearDown() }
        let overlay = makeOverlay(in: rootView)

        for (keyStrokes, expectedIdentifier) in [
            ([KeyStroke.escape], nil),
            ([.rightArrow, .returnKey], "right"),
            ([.returnKey], "left"),
        ] as [([KeyStroke], String?)] {
            let selection = Task { await overlay.selectTarget(in: host.window) }
            let overlayWindow = try await presentedOverlayWindow(over: host.window)
            for keyStroke in keyStrokes {
                overlayWindow.keyDown(with: try keyEvent(keyStroke))
            }
            #expect(await selection.value == expectedIdentifier)
        }
    }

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

    // MARK: - Editor panes

    @MainActor
    @Test("The targets of an editor layout are those the layout lists, over the views of the panes they span")
    func editorPaneTargets() {
        let fixture = EditorPaneFixture()
        defer { fixture.tearDown() }

        let targets = fixture.makeTargets(includingNewPanes: true)
        #expect(targets.map(\.id) == fixture.layout.paneTargets())
        let expectedTargets: [(shape: NavigationOverlayTargetShape, panes: [EditorPaneIdentifier], accessibilityLabel: String)] = [
            (.region, [leftPane], "Left"),
            (.edge(.maxX), [leftPane], "New editor to the right of Left"),
            (.edge(.minY), [leftPane], "New editor below Left"),
            (.region, [upperPane], "Upper"),
            (.edge(.minY), [upperPane], "New editor below Upper"),
            (.region, [lowerPane], "Lower"),
            (.edge(.minY), [lowerPane], "New editor below Lower"),
            (.edge(.maxX), [upperPane, lowerPane], "New editor to the right of Upper and Lower"),
            (.region, [rightPane], "Right"),
            (.edge(.maxX), [rightPane], "New editor to the right of Right"),
            (.edge(.minY), [rightPane], "New editor below Right"),
        ]
        #expect(targets.map(\.shape) == expectedTargets.map(\.shape))
        #expect(targets.map(\.views) == expectedTargets.map { $0.panes.compactMap { fixture.paneViews[$0] } })
        #expect(targets.map(\.accessibilityLabel) == expectedTargets.map(\.accessibilityLabel))
        #expect(targets.map(\.label) == expectedTargets.map { $0.shape == .region ? "Pane Label" : "New Pane Label" })
    }

    @MainActor
    @Test("Without places for new panes only the panes are offered")
    func editorPaneTargetsWithoutNewPanes() {
        let fixture = EditorPaneFixture()
        defer { fixture.tearDown() }

        #expect(
            fixture.makeTargets(includingNewPanes: false).map(\.id)
                == [.pane(leftPane), .pane(upperPane), .pane(lowerPane), .pane(rightPane)]
        )
    }

    @MainActor
    @Test("A pane without a view is not offered, nor are its edges; a split's edge is as long as one of its panes has a view")
    func editorPaneTargetsWithoutViews() throws {
        let fixture = EditorPaneFixture()
        defer { fixture.tearDown() }

        fixture.paneViews[lowerPane] = nil
        let targets = fixture.makeTargets(includingNewPanes: true)
        #expect(targets.map(\.id) == [
            .pane(leftPane), .newPane(.onRight, relativeTo: leftPane), .newPane(.below, relativeTo: leftPane),
            .pane(upperPane), .newPane(.below, relativeTo: upperPane),
            .newPane(.onRight, relativeTo: lowerPane),
            .pane(rightPane), .newPane(.onRight, relativeTo: rightPane), .newPane(.below, relativeTo: rightPane),
        ])
        let splitEdge = try #require(targets.first { $0.id == .newPane(.onRight, relativeTo: lowerPane) })
        #expect(splitEdge.views == [fixture.paneViews[upperPane]])
        #expect(splitEdge.accessibilityLabel == "New editor to the right of Upper")

        fixture.paneViews[upperPane] = nil
        #expect(
            fixture.makeTargets(includingNewPanes: true).map(\.id)
                == fixture.layout.paneTargets().filter { [leftPane, rightPane].contains(fixture.layout.paneIdentifiers(spannedBy: $0)[0]) }
        )
    }

    @MainActor
    @Test("The arrow keys follow the structure of the layout, through the places for new panes", .timeLimit(.minutes(1)), arguments: [
        ([], .pane(leftPane)),
        ([.rightArrow], .newPane(.onRight, relativeTo: leftPane)),
        ([.rightArrow, .rightArrow], .pane(upperPane)),
        ([.rightArrow, .rightArrow, .rightArrow], .newPane(.onRight, relativeTo: lowerPane)),
        ([.rightArrow, .rightArrow, .rightArrow, .rightArrow], .pane(rightPane)),
        ([.rightArrow, .rightArrow, .downArrow], .newPane(.below, relativeTo: upperPane)),
        ([.rightArrow, .rightArrow, .downArrow, .downArrow], .pane(lowerPane)),
        ([.downArrow], .newPane(.below, relativeTo: leftPane)),
    ] as [([KeyStroke], EditorPaneTarget)])
    func editorPaneArrowKeys(keyStrokes: [KeyStroke], expectedTarget: EditorPaneTarget) async throws {
        let fixture = EditorPaneFixture()
        defer { fixture.tearDown() }
        let selection = Task { await fixture.selectTarget(startingAt: leftPane) }
        let overlayWindow = try await presentedOverlayWindow(over: fixture.host.window)

        for keyStroke in keyStrokes + [.returnKey] {
            overlayWindow.keyDown(with: try keyEvent(keyStroke))
        }
        #expect(await selection.value == expectedTarget)
    }

    @MainActor
    @Test("The arrow keys pass over panes that were closed, and stay when nothing is left that way", .timeLimit(.minutes(1)), arguments: [
        // The split still has a pane, so its edge is there.
        (leftPane, [upperPane], [.rightArrow, .rightArrow], .newPane(.onRight, relativeTo: lowerPane)),
        (leftPane, [upperPane, lowerPane], [.rightArrow, .rightArrow], .pane(rightPane)),
        (rightPane, [upperPane, lowerPane], [.leftArrow], .newPane(.onRight, relativeTo: leftPane)),
        (lowerPane, [upperPane], [.upArrow], .pane(lowerPane)),
        (leftPane, [upperPane, lowerPane, rightPane], [.rightArrow, .rightArrow], .newPane(.onRight, relativeTo: leftPane)),
    ] as [(EditorPaneIdentifier, [EditorPaneIdentifier], [KeyStroke], EditorPaneTarget)])
    func editorPaneArrowKeysPassClosedPanes(
        initialPane: EditorPaneIdentifier,
        closedPanes: [EditorPaneIdentifier],
        keyStrokes: [KeyStroke],
        expectedTarget: EditorPaneTarget
    ) async throws {
        let fixture = EditorPaneFixture()
        defer { fixture.tearDown() }
        let selection = Task { await fixture.selectTarget(startingAt: initialPane) }
        let overlayWindow = try await presentedOverlayWindow(over: fixture.host.window)

        for closedPane in closedPanes {
            fixture.paneViews[closedPane]?.removeFromSuperview()
        }
        for keyStroke in keyStrokes + [.returnKey] {
            overlayWindow.keyDown(with: try keyEvent(keyStroke))
        }
        #expect(await selection.value == expectedTarget)
    }

    @MainActor
    @Test("The arrow keys pass over a pane that had no view to begin with", .timeLimit(.minutes(1)))
    func editorPaneArrowKeysPassPaneWithoutView() async throws {
        let fixture = EditorPaneFixture()
        defer { fixture.tearDown() }
        fixture.paneViews[upperPane] = nil
        fixture.paneViews[lowerPane] = nil
        let selection = Task { await fixture.selectTarget(startingAt: leftPane) }
        let overlayWindow = try await presentedOverlayWindow(over: fixture.host.window)

        for keyStroke in [KeyStroke.rightArrow, .rightArrow, .returnKey] {
            overlayWindow.keyDown(with: try keyEvent(keyStroke))
        }
        #expect(await selection.value == .pane(rightPane))
    }

    @MainActor
    @Test("The edge of a split whose last pane was closed meanwhile is named by one that is left", .timeLimit(.minutes(1)), arguments: [true, false])
    func edgeOfSplitWithClosedLastPane(removesView: Bool) async throws {
        let fixture = EditorPaneFixture()
        defer { fixture.tearDown() }
        let selection = Task { await fixture.selectTarget(startingAt: upperPane) }
        let overlayWindow = try await presentedOverlayWindow(over: fixture.host.window)

        if removesView {
            fixture.paneViews[lowerPane]?.removeFromSuperview()
        } else {
            fixture.paneViews[lowerPane]?.isHidden = true
        }
        overlayWindow.keyDown(with: try keyEvent(.rightArrow))
        overlayWindow.keyDown(with: try keyEvent(.returnKey))
        // Named by the closed pane, it would be no place in the layout any more, and nothing would open.
        #expect(await selection.value == .newPane(.onRight, relativeTo: upperPane))
    }

    @MainActor
    @Test("A pane closed while the overlay is up can no longer be picked, by key or by pointer", .timeLimit(.minutes(1)))
    func closedEditorPaneCannotBePicked() async throws {
        let fixture = EditorPaneFixture()
        defer { fixture.tearDown() }
        let selection = Task { await fixture.selectTarget(startingAt: rightPane, includingNewPanes: false) }
        let overlayWindow = try await presentedOverlayWindow(over: fixture.host.window)
        let rightView = try #require(fixture.paneViews[rightPane])
        let location = overlayWindow.convertPoint(
            fromScreen: fixture.host.window.convertPoint(toScreen: NSPoint(x: rightView.frame.midX, y: rightView.frame.midY))
        )

        rightView.removeFromSuperview()
        overlayWindow.keyDown(with: try keyEvent(.returnKey))
        overlayWindow.mouseDown(with: try mouseEvent(.leftMouseDown, at: location))
        overlayWindow.mouseUp(with: try mouseEvent(.leftMouseUp, at: location))
        try #require(overlayWindow.parent != nil)

        overlayWindow.keyDown(with: try keyEvent(.escape))
        #expect(await selection.value == nil)
    }

    @MainActor
    @Test("Among panes alone the arrow keys go to the nearest one, and empty labels show no capsule", .timeLimit(.minutes(1)))
    func editorPanesOnly() async throws {
        let fixture = EditorPaneFixture()
        defer { fixture.tearDown() }
        let selection = Task { await fixture.selectTarget(startingAt: rightPane, includingNewPanes: false, paneLabel: "") }
        let overlayWindow = try await presentedOverlayWindow(over: fixture.host.window)

        #expect(overlayWindow.highlightView.highlight?.label == "")
        // The structure of the layout would lead to an edge, which is not there.
        overlayWindow.keyDown(with: try keyEvent(.leftArrow))
        overlayWindow.keyDown(with: try keyEvent(.downArrow))
        overlayWindow.keyDown(with: try keyEvent(.returnKey))
        #expect(await selection.value == .pane(lowerPane))
    }

    @MainActor
    @Test("With no pane on screen there is nothing to pick, and no overlay", .timeLimit(.minutes(1)))
    func noEditorPaneViews() async {
        let fixture = EditorPaneFixture()
        defer { fixture.tearDown() }
        fixture.paneViews = [:]

        #expect(await fixture.selectTarget(startingAt: leftPane) == nil)
        #expect(fixture.host.window.childWindows?.isEmpty ?? true)
    }

    /// Two panes side by side, "left" and "right", in a 400 × 300 view.
    @MainActor
    private func makeOverlay(in rootView: NSView) -> NavigationOverlay<String> {
        let leftView = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 300))
        let rightView = NSView(frame: NSRect(x: 200, y: 0, width: 200, height: 300))
        rootView.addSubview(leftView)
        rootView.addSubview(rightView)
        return NavigationOverlay(
            targets: [
                NavigationOverlayTarget(id: "left", views: [leftView], accessibilityLabel: "Left Pane"),
                NavigationOverlayTarget(id: "right", views: [rightView], accessibilityLabel: "Right Pane"),
            ],
            accessibilityTitle: "Choose where to open"
        )
    }

    /// Waits for the task that asked for the selection to get its turn.
    @MainActor
    private func presentedOverlayWindow(over window: NSWindow) async throws -> NavigationOverlayWindow {
        while window.childWindows?.isEmpty ?? true {
            try Task.checkCancellation()
            await Task.yield()
        }
        return try #require(window.childWindows?.first as? NavigationOverlayWindow)
    }

    /// Waiting for the value of a selection that does not end would hang the run, so this comes first.
    @MainActor
    private func requireOverlayIsDown(_ overlayWindow: NavigationOverlayWindow?) async throws {
        for _ in 0..<1000 where overlayWindow?.parent != nil {
            await Task.yield()
        }
        try #require(overlayWindow?.parent == nil)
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

    init(
        appearanceName: NSAppearance.Name = .aqua,
        initialTargetIndex: Int = 0,
        overlayWindow: NavigationOverlayWindow? = nil
    ) {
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
            accessibilityTitle: "Choose where to open",
            overlayWindow: overlayWindow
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

/// An editor area in a 400 × 300 window: "Left", "Upper" above "Lower", and "Right", side by side.
@MainActor
private final class EditorPaneFixture {
    let host: TestWindowHost
    let layout: EditorLayout
    var paneViews: [EditorPaneIdentifier: NSView]

    init() {
        var layout = EditorLayout(pane: leftPane)
        layout.insert(upperPane, placed: .onRight, relativeTo: leftPane)
        layout.insert(rightPane, placed: .onRight, relativeTo: upperPane)
        layout.insert(lowerPane, placed: .below, relativeTo: upperPane)
        self.layout = layout

        paneViews = [
            leftPane: NSView(frame: NSRect(x: 0, y: 0, width: 130, height: 300)),
            upperPane: NSView(frame: NSRect(x: 133, y: 153, width: 130, height: 147)),
            lowerPane: NSView(frame: NSRect(x: 133, y: 0, width: 130, height: 150)),
            rightPane: NSView(frame: NSRect(x: 266, y: 0, width: 134, height: 300)),
        ]
        host = TestWindowHost(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
            styleMask: [.borderless, .resizable]
        )
        let rootView = NSView()
        host.host(rootView)
        for paneView in paneViews.values {
            rootView.addSubview(paneView)
        }
    }

    private func title(of paneIdentifier: EditorPaneIdentifier) -> String {
        switch paneIdentifier {
        case leftPane: "Left"
        case upperPane: "Upper"
        case lowerPane: "Lower"
        default: "Right"
        }
    }

    func makeTargets(includingNewPanes includesNewPanes: Bool) -> [NavigationOverlayTarget<EditorPaneTarget>] {
        NavigationOverlay.editorPaneTargets(
            of: layout,
            includingNewPanes: includesNewPanes,
            paneLabel: "Pane Label",
            newPaneLabel: "New Pane Label",
            paneTitle: title(of:),
            paneView: { paneViews[$0] }
        )
    }

    func selectTarget(
        startingAt paneIdentifier: EditorPaneIdentifier,
        includingNewPanes includesNewPanes: Bool = true,
        paneLabel: String = "Open in Editor"
    ) async -> EditorPaneTarget? {
        await NavigationOverlay.selectEditorPaneTarget(
            in: host.window,
            layout: layout,
            initialPaneIdentifier: paneIdentifier,
            includesNewPanes: includesNewPanes,
            paneLabel: paneLabel,
            paneTitle: title(of:),
            paneView: { paneViews[$0] }
        )
    }

    func tearDown() {
        host.tearDown()
    }
}
