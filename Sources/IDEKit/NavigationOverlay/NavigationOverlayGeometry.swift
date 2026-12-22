import AppKit

/// Where a navigation overlay's targets are, in window coordinates: y grows upward, so `.minY` is a
/// rectangle's bottom edge. The numbers are those of Xcode 27.2's `IDENavigationOverlay`.
enum NavigationOverlayGeometry {
    static let edgeThickness: CGFloat = 4
    static let edgeHitOutset: CGFloat = 50
    static let regionHitInset: CGFloat = 2

    /// How far a bar extends past each end of the area's edge.
    private static let edgeEndOutset: CGFloat = 2

    /// How much shorter than its bar an edge's hit frame is at each end.
    private static let edgeHitEndInset: CGFloat = 4

    /// How far outside the area a bar is centered, which puts it on the middle of the divider: half of
    /// `EditorSplitView.dividerThickness`, 3. Xcode shifts its bars by 1 point for the same reason.
    private static let edgeCenterOffset: CGFloat = 1.5

    // MARK: - Area

    /// The smallest rectangle around the parts of `views` that are visible and inside their safe areas.
    /// Views that are not in `window` are left out; with none left, the area is empty.
    @MainActor
    static func area(of views: [NSView], in window: NSWindow) -> NSRect {
        views
            .filter { $0.window === window }
            .map { $0.convert($0.safeAreaRect.intersection($0.visibleRect), to: nil) }
            // A union would stretch to the origin of an empty rectangle.
            .filter { !$0.isEmpty }
            .reduce(NSRect?.none) { $0?.union($1) ?? $1 } ?? .zero
    }

    // MARK: - Frames

    /// `area` for a region; a bar on the divider along the edge, slightly longer than it, otherwise.
    static func highlightFrame(area: NSRect, shape: NavigationOverlayTargetShape) -> NSRect {
        guard !area.isEmpty else { return .zero }
        switch shape {
        case .region:
            return area
        case .edge(let edge):
            let edgeMidpoint = midpoint(of: edge, in: area)
            let length = (edge.isVertical ? area.height : area.width) + edgeEndOutset * 2
            let size = edge.isVertical
                ? NSSize(width: edgeThickness, height: length)
                : NSSize(width: length, height: edgeThickness)
            let centerOffset = edge.isAtMaximum ? edgeCenterOffset : -edgeCenterOffset
            return NSRect(
                x: edgeMidpoint.x + (edge.isVertical ? centerOffset : 0) - size.width / 2,
                y: edgeMidpoint.y + (edge.isVertical ? 0 : centerOffset) - size.height / 2,
                width: size.width,
                height: size.height
            )
        }
    }

    /// Where the pointer picks the target: just inside a region, and a wide band around an edge's bar.
    static func hitFrame(area: NSRect, shape: NavigationOverlayTargetShape) -> NSRect {
        let highlightFrame = highlightFrame(area: area, shape: shape)
        guard !highlightFrame.isEmpty else { return .zero }
        return switch shape {
        case .region:
            inset(highlightFrame, horizontally: regionHitInset, vertically: regionHitInset)
        case .edge(let edge) where edge.isVertical:
            inset(highlightFrame, horizontally: -edgeHitOutset, vertically: edgeHitEndInset)
        case .edge:
            inset(highlightFrame, horizontally: edgeHitEndInset, vertically: -edgeHitOutset)
        }
    }

    /// Insets each side, stopping where opposite sides meet.
    private static func inset(_ rect: NSRect, horizontally: CGFloat, vertically: CGFloat) -> NSRect {
        rect.insetBy(dx: min(horizontally, rect.width / 2), dy: min(vertically, rect.height / 2))
    }

    // MARK: - Choosing

    /// The indices of `shapes` in the order to hit-test them: edges before regions, so an edge wins
    /// where its band overlaps a region.
    static func hitTestOrder(_ shapes: [NavigationOverlayTargetShape]) -> [Int] {
        shapes.indices.filter { shapes[$0] != .region } + shapes.indices.filter { shapes[$0] == .region }
    }

    /// The index of the closest candidate that lies further in `direction` than `current`, or `nil` when
    /// there is none. Expects hit frames; empty candidates are skipped.
    ///
    /// Further means that the side facing `current` is further than the same side of `current`, so
    /// overlapping rectangles count. Distance runs from the midpoint of the side of `current` the move
    /// leaves through to the midpoint of the candidate's facing side; the earlier candidate wins a tie.
    static func nearest(_ direction: MoveDirection, from current: NSRect, among candidates: [NSRect]) -> Int? {
        let start = midpoint(of: direction.leavingEdge, in: current)
        func distance(to index: Int) -> CGFloat {
            let end = midpoint(of: direction.facingEdge, in: candidates[index])
            return hypot(end.x - start.x, end.y - start.y)
        }
        return candidates.indices
            .filter { !candidates[$0].isEmpty && isFurther(candidates[$0], than: current, in: direction) }
            .min { distance(to: $0) < distance(to: $1) }
    }

    private static func isFurther(_ candidate: NSRect, than current: NSRect, in direction: MoveDirection) -> Bool {
        switch direction {
        case .up: candidate.minY > current.minY
        case .down: candidate.maxY < current.maxY
        case .left: candidate.maxX < current.maxX
        case .right: candidate.minX > current.minX
        }
    }

    private static func midpoint(of edge: NSRectEdge, in rect: NSRect) -> NSPoint {
        switch edge {
        case .minX: NSPoint(x: rect.minX, y: rect.midY)
        case .maxX: NSPoint(x: rect.maxX, y: rect.midY)
        case .minY: NSPoint(x: rect.midX, y: rect.minY)
        case .maxY: NSPoint(x: rect.midX, y: rect.maxY)
        @unknown default: NSPoint(x: rect.midX, y: rect.midY)
        }
    }
}

extension NSRectEdge {
    /// Whether the edge itself runs up and down, as the left and right ones do.
    fileprivate var isVertical: Bool {
        self == .minX || self == .maxX
    }

    fileprivate var isAtMaximum: Bool {
        self == .maxX || self == .maxY
    }
}

extension MoveDirection {
    /// The side of a rectangle a move in this direction leaves through.
    fileprivate var leavingEdge: NSRectEdge {
        switch self {
        case .up: .maxY
        case .down: .minY
        case .left: .minX
        case .right: .maxX
        }
    }

    /// The side of a rectangle a move in this direction arrives at.
    fileprivate var facingEdge: NSRectEdge {
        switch self {
        case .up: .minY
        case .down: .maxY
        case .left: .maxX
        case .right: .minX
        }
    }
}
