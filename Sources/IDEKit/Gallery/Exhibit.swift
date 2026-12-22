import AppKit

/// One card of an exhibit gallery: a header, and content made when it is first shown.
public struct Exhibit<Identifier: Hashable>: Identifiable {
    public typealias ID = Identifier

    public let id: ID
    public var title: String
    public var subtitle: String
    public var icon: NSImage?
    public var toolTip: String?

    /// Whether the card starts expanded; what the user does to it afterwards wins.
    public var isInitiallyExpanded: Bool

    /// The content's height until the content sets its `preferredContentSize`.
    public var estimatedContentHeight: CGFloat

    /// Controls at the trailing end of the header, made once per header view.
    ///
    /// A card has a second header view while its header floats at the top of the page, so return new
    /// views from every call. Their size comes from their constraints or intrinsic size.
    public var makeHeaderControls: @MainActor () -> [NSView]

    /// The card's content, made when the card first shows expanded and again after it was dropped.
    /// It reports its height through `preferredContentSize`.
    public var makeContentViewController: @MainActor () -> NSViewController

    public init(
        id: ID,
        title: String,
        subtitle: String = "",
        icon: NSImage? = nil,
        toolTip: String? = nil,
        isInitiallyExpanded: Bool = true,
        estimatedContentHeight: CGFloat = 400,
        makeHeaderControls: @escaping @MainActor () -> [NSView] = { [] },
        makeContentViewController: @escaping @MainActor () -> NSViewController
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.toolTip = toolTip
        self.isInitiallyExpanded = isInitiallyExpanded
        self.estimatedContentHeight = estimatedContentHeight
        self.makeHeaderControls = makeHeaderControls
        self.makeContentViewController = makeContentViewController
    }
}

/// Adopted by content that lays out only what is on screen and cannot tell from `visibleRect` itself.
@MainActor
public protocol ExhibitVisibleRectObserving: NSViewController {
    /// The part of the content on screen changed, in the content view's coordinates. Empty when none is.
    func exhibitVisibleRectDidChange(_ visibleRect: NSRect)
}
