import AppKit

/// Three-point thin split view for editor panes, clipping dividers beneath the top safe area and
/// invalidating its backing layer on subview changes to prevent macOS 27 divider ghosting.
@MainActor
public final class EditorSplitView: NSSplitView {
    public override var dividerThickness: CGFloat {
        3
    }

    public override var dividerColor: NSColor {
        .separatorColor
    }

    /// Last top safe area inset used when drawing dividers; toolbar/fullscreen toggles can move it
    /// without changing the split view's bounds.
    private var dividerTopSafeAreaInset: CGFloat = 0

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        dividerStyle = .thin
        arrangesAllSubviews = true
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func layout() {
        super.layout()
        if safeAreaInsets.top != dividerTopSafeAreaInset {
            dividerTopSafeAreaInset = safeAreaInsets.top
            needsDisplay = true
        }
    }

    /// Clips dividers to the region below `safeAreaInsets.top` so vertical dividers do not slice
    /// upward through a translucent toolbar scroll pocket.
    public override func drawDivider(in rect: NSRect) {
        let clampedTopInset = min(safeAreaInsets.top, bounds.height)
        var drawableRect = bounds
        drawableRect.size.height -= clampedTopInset
        if isFlipped {
            drawableRect.origin.y += clampedTopInset
        }
        let clippedDividerRect = rect.intersection(drawableRect)
        guard !clippedDividerRect.isEmpty else { return }
        super.drawDivider(in: clippedDividerRect)
    }

    /// Forces a redraw whenever panes are added or removed: on macOS 27.2, `NSSplitView` with
    /// divider-constraining delegates leaves closed-pane divider pixels behind until resized.
    public override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        needsDisplay = true
    }

    public override func willRemoveSubview(_ subview: NSView) {
        super.willRemoveSubview(subview)
        needsDisplay = true
    }
}
