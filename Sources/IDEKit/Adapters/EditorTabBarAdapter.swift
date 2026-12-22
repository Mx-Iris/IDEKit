import AppKit
@preconcurrency import AppKitPlus

/// Closure-driven, zero-RxSwift adapter binding an `NSTabBar` to a generic `TabBarSnapshot`.
///
/// Preserves `NSTabBarItem` object identity across `apply(_:)` calls for smooth animations, blocks
/// spurious focus-stealing `didSelect` callbacks fired synchronously by `NSTabBar` right after a
/// close (`isHandlingClose`), and restores the snapshot on the next run-loop turn if the host
/// declines the close.
@MainActor
public final class EditorTabBarAdapter<TabIdentifier: Hashable & Sendable, Icon: Hashable & Sendable> {
    private let tabBar: NSTabBar
    private let iconImageProvider: @MainActor (Icon) -> NSImage?
    private let delegateProxy = DelegateProxy()

    private var itemsByTabIdentifier: [TabIdentifier: NSTabBarItem] = [:]
    private var displayedRowsByTabIdentifier: [TabIdentifier: TabBarItem<TabIdentifier, Icon>] = [:]
    private var currentSnapshot = TabBarSnapshot<TabIdentifier, Icon>(items: [], activeIndex: -1)
    private var isHandlingClose = false

    public var onSelectTab: ((TabIdentifier) -> Void)?
    public var onCloseTab: ((TabIdentifier) -> Void)?
    public var onReorderTabs: (([TabIdentifier]) -> Void)?
    public var menuProvider: ((TabIdentifier) -> NSMenu?)?

    public init(
        tabBar: NSTabBar,
        iconImageProvider: @escaping @MainActor (Icon) -> NSImage? = { _ in nil }
    ) {
        self.tabBar = tabBar
        self.iconImageProvider = iconImageProvider

        delegateProxy.onSelectItem = { [weak self] item in
            self?.handleSelect(item)
        }
        delegateProxy.onCloseItem = { [weak self] item in
            self?.handleClose(item)
        }
        delegateProxy.onMoveItem = { [weak self] bar in
            self?.handleReorder(in: bar)
        }
        delegateProxy.menuProvider = { [weak self] item in
            self?.handleMenu(for: item)
        }

        tabBar.delegate = delegateProxy
    }

    public func apply(_ snapshot: TabBarSnapshot<TabIdentifier, Icon>) {
        currentSnapshot = snapshot
        var keptItemsByIdentifier: [TabIdentifier: NSTabBarItem] = [:]
        var keptRowsByIdentifier: [TabIdentifier: TabBarItem<TabIdentifier, Icon>] = [:]

        let orderedItems = snapshot.items.map { row in
            let item = itemsByTabIdentifier[row.id] ?? makeItem(for: row.id)
            update(item, toShow: row, previousRow: displayedRowsByTabIdentifier[row.id])
            keptItemsByIdentifier[row.id] = item
            keptRowsByIdentifier[row.id] = row
            return item
        }

        itemsByTabIdentifier = keptItemsByIdentifier
        displayedRowsByTabIdentifier = keptRowsByIdentifier
        tabBar.setItems(orderedItems, animated: true)
        tabBar.selectedItem = orderedItems.indices.contains(snapshot.activeIndex)
            ? orderedItems[snapshot.activeIndex]
            : nil
    }

    package func tabBarItem(for tabIdentifier: TabIdentifier) -> NSTabBarItem? {
        itemsByTabIdentifier[tabIdentifier]
    }

    private func makeItem(for tabIdentifier: TabIdentifier) -> NSTabBarItem {
        let item = NSTabBarItem()
        item.representedObject = BoxedTabIdentifier(tabIdentifier)
        return item
    }

    private func update(
        _ item: NSTabBarItem,
        toShow row: TabBarItem<TabIdentifier, Icon>,
        previousRow: TabBarItem<TabIdentifier, Icon>?
    ) {
        if previousRow?.title != row.title {
            item.title = row.title
        }
        if previousRow?.icon != row.icon {
            item.image = row.icon.flatMap(iconImageProvider)
        }
    }

    private func tabIdentifier(of item: NSTabBarItem) -> TabIdentifier? {
        (item.representedObject as? BoxedTabIdentifier)?.value
    }

    private func handleSelect(_ item: NSTabBarItem) {
        guard !isHandlingClose, let identifier = tabIdentifier(of: item) else { return }
        onSelectTab?(identifier)
    }

    private func handleClose(_ item: NSTabBarItem) {
        guard let identifier = tabIdentifier(of: item) else { return }
        isHandlingClose = true
        onCloseTab?(identifier)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isHandlingClose = false
            if self.currentSnapshot.items.contains(where: { $0.id == identifier }) {
                self.apply(self.currentSnapshot)
            }
        }
    }

    private func handleReorder(in bar: NSTabBar) {
        let reorderedIdentifiers = bar.items.compactMap(tabIdentifier(of:))
        guard reorderedIdentifiers.count == bar.items.count else { return }
        onReorderTabs?(reorderedIdentifiers)
    }

    private func handleMenu(for item: NSTabBarItem?) -> NSMenu? {
        guard let item, let identifier = tabIdentifier(of: item) else { return nil }
        return menuProvider?(identifier)
    }

    private final class BoxedTabIdentifier {
        let value: TabIdentifier
        init(_ value: TabIdentifier) {
            self.value = value
        }
    }
}

/// Non-generic Objective-C delegate proxy backing generic `EditorTabBarAdapter`.
@MainActor
private final class DelegateProxy: NSObject, NSTabBarDelegate {
    var onSelectItem: ((NSTabBarItem) -> Void)?
    var onCloseItem: ((NSTabBarItem) -> Void)?
    var onMoveItem: ((NSTabBar) -> Void)?
    var menuProvider: ((NSTabBarItem?) -> NSMenu?)?

    func tabBar(_ tabBar: NSTabBar, didSelect item: NSTabBarItem) {
        onSelectItem?(item)
    }

    func tabBar(_ tabBar: NSTabBar, didClose item: NSTabBarItem) {
        onCloseItem?(item)
    }

    func tabBar(_ tabBar: NSTabBar, didMove item: NSTabBarItem, from fromIndex: Int, to toIndex: Int) {
        onMoveItem?(tabBar)
    }

    func tabBar(_ tabBar: NSTabBar, menuFor item: NSTabBarItem?, event: NSEvent) -> NSMenu? {
        menuProvider?(item)
    }
}
