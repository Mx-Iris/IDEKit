import AppKit

/// What a `NavigationOverlayTarget` covers of its area.
///
/// A type of its own because a type nested in the generic target would be a different one for every
/// kind of identifier. Spelled `NavigationOverlayTarget.Shape` where the identifier is known.
public enum NavigationOverlayTargetShape: Hashable, Sendable {
    /// The whole area, filled.
    case region
    /// A bar along one edge of the area, for inserting something there. The edges are those of window
    /// coordinates, where y grows upward: `.minY` is the bottom one, whether or not the views are flipped.
    case edge(NSRectEdge)
}

/// One place a `NavigationOverlay` offers.
public struct NavigationOverlayTarget<Identifier: Hashable>: Identifiable {
    public typealias Shape = NavigationOverlayTargetShape

    public typealias ID = Identifier

    public let id: ID

    /// The views whose visible parts, inside their safe areas, make up the area.
    public var views: [NSView]

    public var shape: Shape

    /// Shown in the middle of the highlight; empty shows nothing.
    public var label: String

    /// Read by VoiceOver when the target is highlighted.
    public var accessibilityLabel: String

    public init(
        id: ID,
        views: [NSView],
        shape: Shape = .region,
        label: String = "",
        accessibilityLabel: String
    ) {
        self.id = id
        self.views = views
        self.shape = shape
        self.label = label
        self.accessibilityLabel = accessibilityLabel
    }
}
