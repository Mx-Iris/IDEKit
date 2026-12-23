import AppKit
import AppKitPlus

/// One recent query entry displayed in a `FindQueryFieldMenuAdapter` menu.
@MainActor
public struct FindRecentQueryItem<Payload> {
    public var payload: Payload
    public var title: String
    public var attributedTitle: ((NSFont) -> NSAttributedString)?
    public var findPatternComponents: NSFindPatternComponents

    public init(
        payload: Payload,
        title: String,
        attributedTitle: ((NSFont) -> NSAttributedString)? = nil,
        findPatternComponents: NSFindPatternComponents
    ) {
        self.payload = payload
        self.title = title
        self.attributedTitle = attributedTitle
        self.findPatternComponents = findPatternComponents
    }
}

/// Closure-driven, zero-RxSwift adapter building the search menu of an `NSFindPatternSearchField`
/// (optional Insert Pattern, 10 pt menu font, indented Recent Queries, and Clear Recents).
@MainActor
public final class FindQueryFieldMenuAdapter<Payload> {
    public static var menuFontSize: CGFloat { 10 }

    private let queryField: NSFindPatternSearchField
    private let delegateProxy = FindQueryMenuDelegateProxy()

    /// Most recent queries first.
    public var recentQueries: [FindRecentQueryItem<Payload>] = []

    public var onSelectRecentQuery: ((Payload) -> Void)?
    public var onClearRecentQueries: (() -> Void)?

    public init(queryField: NSFindPatternSearchField) {
        self.queryField = queryField
        delegateProxy.menuProvider = { [weak self] in
            self?.makeMenu()
        }
        delegateProxy.onChooseRecentQuery = { [weak self] representedObject in
            guard let recentQuery = representedObject as? FindRecentQueryItem<Payload> else { return }
            self?.handleRecentQueryChosen(recentQuery)
        }
        delegateProxy.onChooseClearRecents = { [weak self] in
            self?.onClearRecentQueries?()
        }
        queryField.delegate = delegateProxy
    }

    public func makeMenu() -> NSMenu {
        let menu = NSMenu(title: "Find")
        let menuFont = NSFont.menuFont(ofSize: Self.menuFontSize)
        menu.font = menuFont

        if queryField.allowsPatternInsertion {
            menu.addItem(queryField.insertPatternMenuItem())
            menu.addItem(.separator())
        }

        // Disabled header item with no action.
        menu.addItem(NSMenuItem(title: "Recent Queries", action: nil, keyEquivalent: ""))
        guard !recentQueries.isEmpty else { return menu }

        for recentQuery in recentQueries {
            let menuItem = NSMenuItem(
                title: recentQuery.title,
                action: #selector(FindQueryMenuDelegateProxy.recentQueryChosen(_:)),
                keyEquivalent: ""
            )
            if let attributedTitle = recentQuery.attributedTitle?(menuFont) {
                menuItem.attributedTitle = attributedTitle
            }
            menuItem.indentationLevel = 1
            // The query itself, not its index: the recents may change while the menu is open.
            menuItem.representedObject = recentQuery
            menuItem.target = delegateProxy
            menu.addItem(menuItem)
        }

        menu.addItem(.separator())
        let clearItem = NSMenuItem(
            title: "Clear Recents",
            action: #selector(FindQueryMenuDelegateProxy.clearRecentQueriesChosen(_:)),
            keyEquivalent: ""
        )
        clearItem.target = delegateProxy
        menu.addItem(clearItem)
        return menu
    }

    private func handleRecentQueryChosen(_ selectedQuery: FindRecentQueryItem<Payload>) {
        // Write components into the field first to end any in-progress text editing before reporting.
        queryField.findPatternComponents = selectedQuery.findPatternComponents
        onSelectRecentQuery?(selectedQuery.payload)
    }
}

@MainActor
private final class FindQueryMenuDelegateProxy: NSObject, NSFilterSearchFieldDelegate {
    var menuProvider: (() -> NSMenu?)?
    var onChooseRecentQuery: ((Any?) -> Void)?
    var onChooseClearRecents: (() -> Void)?

    func menu(for searchField: NSFilterSearchField) -> NSMenu? {
        menuProvider?()
    }

    @objc func recentQueryChosen(_ sender: NSMenuItem) {
        onChooseRecentQuery?(sender.representedObject)
    }

    @objc func clearRecentQueriesChosen(_ sender: NSMenuItem) {
        onChooseClearRecents?()
    }
}
