import AppKit
@preconcurrency import AppKitPlus

/// Hierarchical content model for `NavigationPopoverAdapter`, supporting sectioned selectable rows,
/// footer command items, and recursive push-navigation submenus.
public struct NavigationPopoverContent<ItemIdentifier: Hashable & Sendable>: Sendable {
    public struct Item: Sendable {
        public var identifier: ItemIdentifier
        public var title: String
        public var icon: NSImage?
        public var isChecked: Bool
        public var isEnabled: Bool
        public var submenu: NavigationPopoverContent<ItemIdentifier>?

        public init(
            identifier: ItemIdentifier,
            title: String,
            icon: NSImage? = nil,
            isChecked: Bool = false,
            isEnabled: Bool = true,
            submenu: NavigationPopoverContent<ItemIdentifier>? = nil
        ) {
            self.identifier = identifier
            self.title = title
            self.icon = icon
            self.isChecked = isChecked
            self.isEnabled = isEnabled
            self.submenu = submenu
        }
    }

    public struct Section: Sendable {
        public var title: String?
        public var items: [Item]

        public init(title: String? = nil, items: [Item]) {
            self.title = title
            self.items = items
        }
    }

    public struct FooterItem: Sendable {
        public var identifier: ItemIdentifier
        public var title: String
        public var submenu: NavigationPopoverContent<ItemIdentifier>?

        public init(
            identifier: ItemIdentifier,
            title: String,
            submenu: NavigationPopoverContent<ItemIdentifier>? = nil
        ) {
            self.identifier = identifier
            self.title = title
            self.submenu = submenu
        }
    }

    public var sections: [Section]
    public var footerItems: [FooterItem]

    public init(sections: [Section] = [], footerItems: [FooterItem] = []) {
        self.sections = sections
        self.footerItems = footerItems
    }

    public static var empty: NavigationPopoverContent<ItemIdentifier> {
        NavigationPopoverContent()
    }
}

/// Closure-driven, zero-RxSwift adapter presenting an Xcode 27-style `NSNavigationPopoverController`
/// from a `ToolbarPopoverPicker` with multi-level push navigation, locale-independent substring
/// filtering, 366 pt content width capping, and click-to-close reopen protection.
@MainActor
public final class NavigationPopoverAdapter<ItemIdentifier: Hashable & Sendable> {
    public static var maximumContentWidth: CGFloat { 366 }
    public static var checkedRowExtraWidth: CGFloat { 36 }

    private static func makeSizingLabel() -> NSTextField {
        let label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: NSFont.systemFontSize)
        return label
    }

    private let sizingLabel = NavigationPopoverAdapter.makeSizingLabel()

    private enum RowDescriptor {
        case item(identifier: ItemIdentifier, submenu: NavigationPopoverContent<ItemIdentifier>?)
        case footer(identifier: ItemIdentifier, submenu: NavigationPopoverContent<ItemIdentifier>?)
    }

    package struct ItemGroup {
        var header: NSNavigationPopoverItem?
        var rows: [NSNavigationPopoverItem]

        var items: [NSNavigationPopoverItem] {
            (header.map { [$0] } ?? []) + rows
        }
    }

    public var content: NavigationPopoverContent<ItemIdentifier> = .empty

    public var onSelectItem: ((ItemIdentifier) -> Void)?
    public var onSelectFooterItem: ((ItemIdentifier) -> Void)?

    private let delegateProxy = PopoverDelegateProxy()
    package private(set) var popoverController: NSNavigationPopoverController?
    private weak var presentingPicker: ToolbarPopoverPicker?
    private var rowsByItem: [ObjectIdentifier: RowDescriptor] = [:]
    private var cellViewsByItem: [ObjectIdentifier: PopoverMenuItemCellView] = [:]
    /// Groups built for each pushed level, identified by their item identifiers.
    private var levelGroupsHistory: [[ItemGroup]] = []
    private var lastCloseEventTimestamp: TimeInterval?
    package var currentEventTimestamp: () -> TimeInterval? = { NSApp?.currentEvent?.timestamp }

    public init() {
        delegateProxy.didSelectItem = { [weak self] controller, item in
            self?.handleDidSelect(item, in: controller) ?? true
        }
        delegateProxy.didCloseWithItem = { [weak self] controller, item in
            self?.handleDidClose(controller, selectedItem: item)
        }
        delegateProxy.viewForItem = { [weak self] item in
            self?.cellView(for: item)
        }
        delegateProxy.widthForItems = { [weak self] items in
            self?.contentWidth(for: items) ?? 0
        }
        delegateProxy.filterStringDidChange = { [weak self] controller, filterString in
            self?.handleFilterStringChange(filterString, in: controller)
        }
    }

    /// Shows the popover anchored to `picker.componentWidth`, or closes it if already visible.
    public func showPopover(from picker: ToolbarPopoverPicker) {
        if let popoverController, popoverController.isShown {
            popoverController.closePopover()
            return
        }
        if let timestamp = currentEventTimestamp(), timestamp == lastCloseEventTimestamp {
            return
        }
        let controller = makePopoverController()
        presentingPicker = picker
        picker.isShowingPopover = true
        let anchorRect = NSRect(x: 0, y: 0, width: picker.componentWidth, height: picker.bounds.height)
        controller.show(relativeTo: anchorRect, of: picker, preferredEdge: .maxY, animated: false)
    }

    public func closePopover() {
        popoverController?.closePopover()
    }

    package func makePopoverController() -> NSNavigationPopoverController {
        rowsByItem = [:]
        cellViewsByItem = [:]
        levelGroupsHistory = []

        let rootGroups = buildGroups(from: content)
        levelGroupsHistory = [rootGroups]
        let controller = NSNavigationPopoverController(
            items: rootGroups.flatMap(\.items),
            footerItems: buildFooterItems(from: content),
            title: nil
        )
        controller.delegate = delegateProxy
        controller.hierarchyStyle = .pushNavigation
        controller.usesFilterIcon = true
        controller.resizingBehavior = [.grows, .shrinks, .keepsTopStable, .preservesWidthWhenChangingItemGroup]
        popoverController = controller
        return controller
    }

    package func cellView(for item: NSNavigationPopoverItem) -> PopoverMenuItemCellView? {
        cellViewsByItem[ObjectIdentifier(item)]
    }

    package static func matchedRange(of filterString: String, in title: String) -> NSRange? {
        let range = (title as NSString).range(of: filterString, options: [.caseInsensitive])
        return range.location == NSNotFound ? nil : range
    }

    package func contentWidth(for items: [NSNavigationPopoverItem]) -> CGFloat {
        var widest: CGFloat = 0
        for item in items where item.style != .separator {
            sizingLabel.stringValue = item.title
            let titleWidth = sizingLabel.fittingSize.width
            let rowWidth = cellView(for: item) == nil ? titleWidth : titleWidth + Self.checkedRowExtraWidth
            widest = max(widest, rowWidth)
        }
        return min(widest, Self.maximumContentWidth)
    }

    // MARK: - Building Levels

    private func buildGroups(from levelContent: NavigationPopoverContent<ItemIdentifier>) -> [ItemGroup] {
        levelContent.sections.compactMap { section in
            guard !section.items.isEmpty else { return nil }
            let header = section.title.map { NSNavigationPopoverItem.headerItem(withTitle: $0) }
            let rows = section.items.map(makeSelectableItem)
            return ItemGroup(header: header, rows: rows)
        }
    }

    private func makeSelectableItem(_ itemModel: NavigationPopoverContent<ItemIdentifier>.Item) -> NSNavigationPopoverItem {
        let popoverItem = NSNavigationPopoverItem(title: itemModel.title)
        popoverItem.isEnabled = itemModel.isEnabled
        if itemModel.submenu != nil {
            popoverItem.style = .group
        }
        let cellView = PopoverMenuItemCellView()
        cellView.title = itemModel.title
        cellView.icon = itemModel.icon
        cellView.isChecked = itemModel.isChecked
        cellView.isEnabled = itemModel.isEnabled
        rowsByItem[ObjectIdentifier(popoverItem)] = .item(
            identifier: itemModel.identifier,
            submenu: itemModel.submenu
        )
        cellViewsByItem[ObjectIdentifier(popoverItem)] = cellView
        return popoverItem
    }

    private func buildFooterItems(from levelContent: NavigationPopoverContent<ItemIdentifier>) -> [NSNavigationPopoverItem] {
        levelContent.footerItems.map { footerModel in
            let footerItem = NSNavigationPopoverItem(title: footerModel.title)
            if footerModel.submenu != nil {
                footerItem.style = .group
            }
            rowsByItem[ObjectIdentifier(footerItem)] = .footer(
                identifier: footerModel.identifier,
                submenu: footerModel.submenu
            )
            return footerItem
        }
    }

    // MARK: - Delegate Handling

    private func handleDidSelect(
        _ item: NSNavigationPopoverItem,
        in controller: NSNavigationPopoverController
    ) -> Bool {
        guard let descriptor = rowsByItem[ObjectIdentifier(item)] else { return true }
        let submenu: NavigationPopoverContent<ItemIdentifier>? = switch descriptor {
        case .item(_, let nested), .footer(_, let nested):
            nested
        }
        guard let submenu else { return true }
        let childGroups = buildGroups(from: submenu)
        levelGroupsHistory.append(childGroups)
        controller.pushItems(
            childGroups.flatMap(\.items),
            footerItems: buildFooterItems(from: submenu),
            title: nil,
            animated: true
        )
        return false
    }

    private func handleDidClose(
        _ controller: NSNavigationPopoverController,
        selectedItem item: NSNavigationPopoverItem?
    ) {
        guard controller === popoverController else { return }
        presentingPicker?.isShowingPopover = false
        presentingPicker = nil
        lastCloseEventTimestamp = currentEventTimestamp()
        guard let item, let descriptor = rowsByItem[ObjectIdentifier(item)] else { return }
        switch descriptor {
        case .item(let identifier, nil):
            onSelectItem?(identifier)
        case .footer(let identifier, nil):
            onSelectFooterItem?(identifier)
        case .item(_, .some), .footer(_, .some):
            break
        }
    }

    private func activeGroups(for controller: NSNavigationPopoverController) -> [ItemGroup] {
        guard !controller.items.isEmpty else { return [] }
        let visibleIdentifiers = Set(controller.items.map(ObjectIdentifier.init))
        // Pop via back button has no delegate callback, so inspect the controller's active items.
        for groups in levelGroupsHistory.reversed() {
            let groupIdentifiers = groups.flatMap(\.items).map(ObjectIdentifier.init)
            if groupIdentifiers.contains(where: visibleIdentifiers.contains) {
                return groups
            }
        }
        return []
    }

    private func handleFilterStringChange(
        _ filterString: String,
        in controller: NSNavigationPopoverController
    ) {
        let groups = activeGroups(for: controller)
        guard !filterString.isEmpty else {
            for row in groups.flatMap(\.rows) {
                cellView(for: row)?.filterMatchRanges = []
            }
            return
        }
        var filtered: [NSNavigationPopoverItem] = []
        for group in groups {
            let matchedRows = group.rows.filter { row in
                let range = Self.matchedRange(of: filterString, in: row.title)
                cellView(for: row)?.filterMatchRanges = range.map { [$0] } ?? []
                return range != nil
            }
            guard !matchedRows.isEmpty else { continue }
            if let header = group.header {
                filtered.append(header)
            }
            filtered.append(contentsOf: matchedRows)
        }
        controller.filteredItems = filtered
    }
}

@MainActor
private final class PopoverDelegateProxy: NSObject, NSNavigationPopoverControllerDelegate {
    var didSelectItem: ((NSNavigationPopoverController, NSNavigationPopoverItem) -> Bool)?
    var didCloseWithItem: ((NSNavigationPopoverController, NSNavigationPopoverItem?) -> Void)?
    var viewForItem: ((NSNavigationPopoverItem) -> NSView?)?
    var widthForItems: (([NSNavigationPopoverItem]) -> CGFloat)?
    var filterStringDidChange: ((NSNavigationPopoverController, String) -> Void)?

    func navigationPopoverController(
        _ controller: NSNavigationPopoverController,
        didSelect item: NSNavigationPopoverItem
    ) -> Bool {
        didSelectItem?(controller, item) ?? true
    }

    func navigationPopoverController(
        _ controller: NSNavigationPopoverController,
        didCloseWithSelectedItem item: NSNavigationPopoverItem?
    ) {
        didCloseWithItem?(controller, item)
    }

    func navigationPopoverController(
        _ controller: NSNavigationPopoverController,
        viewFor item: NSNavigationPopoverItem
    ) -> NSView? {
        viewForItem?(item)
    }

    func navigationPopoverController(
        _ controller: NSNavigationPopoverController,
        widthFor items: [NSNavigationPopoverItem]
    ) -> CGFloat {
        widthForItems?(items) ?? 0
    }

    func navigationPopoverController(
        _ controller: NSNavigationPopoverController,
        filterStringDidChange filterString: String
    ) {
        filterStringDidChange?(controller, filterString)
    }
}
