import AppKit
@preconcurrency import AppKitPlus

/// Closure-driven, zero-RxSwift adapter for `NSPopUpPathControl` / `EditorJumpBarPathControl`.
///
/// Reverts `pathControl.selectedItem` to the last displayed item immediately inside `didSelect` so
/// the host's router remains the single source of truth, reads modifier flags safely when `NSApp`
/// is `nil` (for example, in unit tests), and dims path titles when the pane loses focus.
@MainActor
public final class EditorJumpBarAdapter<Item: NSPopUpPathItem> {
    private let pathControl: NSPopUpPathControl
    private let delegateProxy = JumpBarDelegateProxy()
    private var displayedItem: Item?

    /// Whether the hosting editor pane is focused; unfocused panes render titles in secondary label color.
    public var isPaneFocused = true {
        didSet {
            guard isPaneFocused != oldValue else { return }
            pathControl.invalidateContent()
        }
    }

    /// Invoked after reverting `pathControl.selectedItem`, carrying the chosen item and modifier flags.
    public var onSelectItem: ((Item, NSEvent.ModifierFlags) -> Void)?

    /// Controls which items in pop-up menus can be selected; defaults to enabling every `Item`.
    public var shouldEnableSelection: ((Item) -> Bool)?

    /// Controls whether child items open in a submenu (`true`) or render inline indented (`false`).
    public var shouldSeparateChildItems: ((Item) -> Bool)?

    /// Optional context menu provider wired automatically when `pathControl` is an `EditorJumpBarPathControl`.
    public var contextMenuProvider: ((Item) -> NSMenu?)?

    public init(pathControl: NSPopUpPathControl) {
        self.pathControl = pathControl

        delegateProxy.onSelectItem = { [weak self] rawItem in
            self?.handleSelect(rawItem)
        }
        delegateProxy.shouldEnableSelection = { [weak self] rawItem in
            guard let self, let typedItem = rawItem as? Item else { return false }
            return self.shouldEnableSelection?(typedItem) ?? true
        }
        delegateProxy.shouldSeparateChildItems = { [weak self] rawItem in
            guard let self, let typedItem = rawItem as? Item else { return true }
            return self.shouldSeparateChildItems?(typedItem) ?? true
        }
        delegateProxy.titleColorProvider = { [weak self] in
            guard let self else { return nil }
            return self.isPaneFocused ? nil : .secondaryLabelColor
        }

        pathControl.delegate = delegateProxy
        (pathControl as? EditorJumpBarPathControl)?.contextMenuProvider = { [weak self] rawItem in
            guard let self, let typedItem = rawItem as? Item else { return nil }
            return self.contextMenuProvider?(typedItem)
        }
    }

    public func setRootItems(_ rootItems: [any NSPopUpPathItem]) {
        pathControl.rootItems = rootItems
        pathControl.selectedItem = displayedItem
    }

    public func display(_ item: Item?) {
        displayedItem = item
        pathControl.selectedItem = item
    }

    public func invalidateContent() {
        pathControl.invalidateContent()
    }

    private func handleSelect(_ rawItem: any NSPopUpPathItem) {
        // AppKitPlus mutates `selectedItem` before calling the delegate; restore displayed state
        // immediately so the host controls navigation state transitions.
        pathControl.selectedItem = displayedItem
        guard let typedItem = rawItem as? Item else { return }
        let modifierFlags = NSApp?.currentEvent?.modifierFlags ?? []
        onSelectItem?(typedItem, modifierFlags)
    }
}

@MainActor
private final class JumpBarDelegateProxy: NSObject, NSPopUpPathControlDelegate {
    var onSelectItem: ((any NSPopUpPathItem) -> Void)?
    var shouldEnableSelection: ((any NSPopUpPathItem) -> Bool)?
    var shouldSeparateChildItems: ((any NSPopUpPathItem) -> Bool)?
    var titleColorProvider: (() -> NSColor?)?

    func popUpPathControl(_ pathControl: NSPopUpPathControl, didSelect item: any NSPopUpPathItem) {
        onSelectItem?(item)
    }

    func popUpPathControl(_ pathControl: NSPopUpPathControl, shouldEnableSelectionOf item: any NSPopUpPathItem) -> Bool {
        shouldEnableSelection?(item) ?? true
    }

    func popUpPathControl(_ pathControl: NSPopUpPathControl, shouldSeparateDisplayOfChildItemsFor item: any NSPopUpPathItem) -> Bool {
        shouldSeparateChildItems?(item) ?? true
    }

    func popUpPathControl(
        _ pathControl: NSPopUpPathControl,
        titleColorFor componentCell: NSPopUpPathComponentCell,
        at index: Int
    ) -> NSColor? {
        titleColorProvider?()
    }
}
