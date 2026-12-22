import AppKit

/// Navigational back/forward segmented toolbar item supporting long-press history menus without
/// breaking plain-click navigation or popping empty menu boxes.
@MainActor
public final class NavigationHistoryToolbarItem: NSToolbarItem {
    public static let backwardSegmentIndex = 0
    public static let forwardSegmentIndex = 1

    public let segmentedControl = NSSegmentedControl()

    /// Long-press menu attached to the backward segment when non-empty.
    public let backwardHistoryMenu = NSMenu()

    /// Long-press menu attached to the forward segment when non-empty.
    public let forwardHistoryMenu = NSMenu()

    public var onGoBackward: (() -> Void)?
    public var onGoForward: (() -> Void)?

    public override init(itemIdentifier: NSToolbarItem.Identifier) {
        super.init(itemIdentifier: itemIdentifier)
        isNavigational = true
        view = segmentedControl

        segmentedControl.segmentCount = 2
        segmentedControl.segmentStyle = .automatic
        segmentedControl.trackingMode = .momentary
        segmentedControl.setImage(
            NSImage(systemSymbolName: "chevron.backward", accessibilityDescription: "Back"),
            forSegment: Self.backwardSegmentIndex
        )
        segmentedControl.setImage(
            NSImage(systemSymbolName: "chevron.forward", accessibilityDescription: "Forward"),
            forSegment: Self.forwardSegmentIndex
        )

        // AppKit only delays segment menus to press-and-hold while the control has a non-nil action.
        // Without a target/action pair, plain clicks open the menu immediately and break step clicks.
        segmentedControl.target = self
        segmentedControl.action = #selector(navigationSegmentPressed(_:))

        segmentedControl.setShowsMenuIndicator(false, forSegment: Self.backwardSegmentIndex)
        segmentedControl.setShowsMenuIndicator(false, forSegment: Self.forwardSegmentIndex)
    }

    public func setNavigationEnabled(canGoBackward: Bool, canGoForward: Bool) {
        segmentedControl.setEnabled(canGoBackward, forSegment: Self.backwardSegmentIndex)
        segmentedControl.setEnabled(canGoForward, forSegment: Self.forwardSegmentIndex)
    }

    /// Attaches each history menu only when it has rows; an empty attached `NSMenu` would still
    /// pop an empty menu rectangle on press-and-hold.
    public func attachHistoryMenus(hasBackwardItems: Bool, hasForwardItems: Bool) {
        segmentedControl.setMenu(
            hasBackwardItems ? backwardHistoryMenu : nil,
            forSegment: Self.backwardSegmentIndex
        )
        segmentedControl.setMenu(
            hasForwardItems ? forwardHistoryMenu : nil,
            forSegment: Self.forwardSegmentIndex
        )
    }

    @objc private func navigationSegmentPressed(_ sender: NSSegmentedControl) {
        switch sender.selectedSegment {
        case Self.backwardSegmentIndex:
            onGoBackward?()
        case Self.forwardSegmentIndex:
            onGoForward?()
        default:
            break
        }
    }
}
