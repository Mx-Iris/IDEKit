import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// The heights of an editor pane's two bars — the tab bar and, under it, the jump bar — and where
/// the jump bar's row of controls sits, matching Xcode 27.2's measurements.
///
/// Each bar has a 28-point row with 4 points below and 4 points above, omitting the top padding
/// directly under the toolbar (and on the jump bar when placed under a visible tab bar), plus a
/// 1-point border along the jump bar's bottom: a tab bar of 32 or 36 points, and a jump bar of 33
/// or 37 points. When the tab bar is hidden, the jump bar's control row is centered vertically
/// between the bar's top and its bottom border.
public struct EditorPaneBarMetrics: Hashable, Sendable {
    /// The height of either bar's row of controls.
    public static let rowHeight: CGFloat = 28

    /// The vertical padding under either bar's row, and above it when room is reserved.
    public static let padding: CGFloat = 4

    /// The border along the jump bar's bottom edge.
    public static let jumpBarBorderWidth: CGFloat = 1

    /// Whether the pane sits directly beneath the window toolbar (top row of the layout).
    public var isToolbarAdjacent: Bool

    /// Whether the tab bar is hidden (for example, no pane holds a second tab).
    public var isTabBarHidden: Bool

    /// Whether the jump bar is hidden (for example, the active tab shows nothing).
    public var isJumpBarHidden: Bool

    public init(isToolbarAdjacent: Bool, isTabBarHidden: Bool, isJumpBarHidden: Bool) {
        self.isToolbarAdjacent = isToolbarAdjacent
        self.isTabBarHidden = isTabBarHidden
        self.isJumpBarHidden = isJumpBarHidden
    }

    /// The room above the tab bar's row: none under the toolbar.
    public var tabBarTopPadding: CGFloat {
        isToolbarAdjacent ? 0 : Self.padding
    }

    /// The tab bar's total height, whether visible or hidden.
    public var tabBarHeight: CGFloat {
        tabBarTopPadding + Self.rowHeight + Self.padding
    }

    /// Vertical offset where the jump bar begins below the pane's top edge.
    public var jumpBarTopOffset: CGFloat {
        isTabBarHidden ? 0 : tabBarHeight
    }

    /// The jump bar's total height, border included, whether visible or hidden.
    public var jumpBarHeight: CGFloat {
        let roomAboveRow = isToolbarAdjacent || !isTabBarHidden ? 0 : Self.padding
        return roomAboveRow + Self.rowHeight + Self.padding + Self.jumpBarBorderWidth
    }

    /// Vertical inset above the jump bar's row: centered when the tab bar is hidden, 0 under it.
    public var jumpBarTopPadding: CGFloat {
        isTabBarHidden ? (jumpBarHeight - Self.jumpBarBorderWidth - Self.rowHeight) / 2 : 0
    }

    /// Combined height of all visible bars, used to reserve top safe-area inset for pane content.
    public var barsHeight: CGFloat {
        jumpBarTopOffset + (isJumpBarHidden ? 0 : jumpBarHeight)
    }
}

/// Measurements and equal-share item width rules for a horizontal tab strip.
public enum EditorTabStripMetrics {
    /// The strip's height.
    public static let height: CGFloat = 36

    /// The narrowest a tab becomes before horizontal scrolling begins.
    public static let minimumItemWidth: CGFloat = 120

    /// Horizontal spacing between adjacent tabs.
    public static let itemSpacing: CGFloat = 6

    /// Leading inset, gap between the strip and its add button, and trailing inset.
    public static let horizontalInset: CGFloat = 8

    /// Vertical inset above and below tabs inside the strip.
    public static let verticalInset: CGFloat = 3

    /// Width of the square add-tab button.
    public static let addButtonWidth: CGFloat = 36

    /// Equal share of `rowWidth` for `itemCount` tabs, floored to whole points and never narrower
    /// than `minimumItemWidth`. Returns `minimumItemWidth` when `itemCount <= 0`.
    public static func itemWidth(forItemCount itemCount: Int, rowWidth: CGFloat) -> CGFloat {
        guard itemCount > 0 else { return minimumItemWidth }
        let totalSpacing = itemSpacing * CGFloat(itemCount - 1)
        let equalShare = (rowWidth - totalSpacing) / CGFloat(itemCount)
        return max(minimumItemWidth, equalShare.rounded(.down))
    }
}
