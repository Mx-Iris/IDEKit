import AppKit
import AppKitPlus

/// Value-type tree node describing a find-mode path component (for example, `Find ▸ Text ▸ Containing`).
public struct FindModePathNode<ChoiceIdentifier: Hashable & Sendable>: Hashable, Sendable {
    public var title: String
    /// Choice reported when the user picks this node; `nil` for a non-selectable root title node.
    public var choice: ChoiceIdentifier?
    public var isAccented: Bool
    public var isPrecededBySeparator: Bool
    public var children: [FindModePathNode<ChoiceIdentifier>]

    public init(
        title: String,
        choice: ChoiceIdentifier? = nil,
        isAccented: Bool = false,
        isPrecededBySeparator: Bool = false,
        children: [FindModePathNode<ChoiceIdentifier>] = []
    ) {
        self.title = title
        self.choice = choice
        self.isAccented = isAccented
        self.isPrecededBySeparator = isPrecededBySeparator
        self.children = children
    }
}

/// Closure-driven, zero-RxSwift adapter binding an `NSPopUpPathControl` to a single-level-at-a-time
/// mode path tree (such as Xcode's Find navigator mode bar).
///
/// Reverts `pathControl.selectedItem` on `didSelect`, disables clicking and popping menus on the
/// root title node, and highlights accented choices in `.controlAccentColor`.
@MainActor
public final class FindModePathControlAdapter<ChoiceIdentifier: Hashable & Sendable> {
    private let pathControl: NSPopUpPathControl
    private let rootItem: PathItem
    private let delegateProxy = FindModeDelegateProxy()
    private var displayedChoices: [ChoiceIdentifier] = []

    public var onSelectChoice: ((ChoiceIdentifier) -> Void)?

    public init(
        pathControl: NSPopUpPathControl,
        rootNode: FindModePathNode<ChoiceIdentifier>
    ) {
        self.pathControl = pathControl
        self.rootItem = Self.buildItem(from: rootNode, parent: nil, groupIdentifier: nil)

        delegateProxy.didSelectItem = { [weak self] rawItem in
            self?.handleSelect(rawItem)
        }
        delegateProxy.shouldPopUpMenu = { [weak self] rawItem in
            guard let self else { return false }
            return rawItem !== self.rootItem
        }
        delegateProxy.shouldEnableSelection = { [weak self] rawItem in
            guard let self else { return false }
            return rawItem !== self.rootItem
        }
        delegateProxy.titleColorProvider = { componentCell in
            (componentCell.representedObject as? PathItem)?.isAccented == true ? .controlAccentColor : nil
        }

        pathControl.selectsComponentsOneAtATime = true
        pathControl.rootItems = [rootItem]
        pathControl.delegate = delegateProxy
    }

    /// Walks down from the root matching each choice identifier in order and selects the last match.
    public func show(choices: [ChoiceIdentifier]) {
        displayedChoices = choices
        pathControl.selectedItem = item(for: choices)
    }

    package func item(for choices: [ChoiceIdentifier]) -> (any NSPopUpPathItem)? {
        var currentItem = rootItem
        for choice in choices {
            guard let child = currentItem.children.first(where: { $0.choice == choice }) else { break }
            currentItem = child
        }
        return currentItem
    }

    private func handleSelect(_ rawItem: any NSPopUpPathItem) {
        pathControl.selectedItem = item(for: displayedChoices)
        guard let typedItem = rawItem as? PathItem, let choice = typedItem.choice else { return }
        onSelectChoice?(choice)
    }

    private static func buildItem(
        from node: FindModePathNode<ChoiceIdentifier>,
        parent: PathItem?,
        groupIdentifier: String?
    ) -> PathItem {
        let item = PathItem(
            title: node.title,
            choice: node.choice,
            isAccented: node.isAccented,
            groupIdentifier: groupIdentifier
        )
        item.parentItem = parent

        var groupIndex = 0
        item.children = node.children.map { childNode in
            if childNode.isPrecededBySeparator {
                groupIndex += 1
            }
            return buildItem(
                from: childNode,
                parent: item,
                groupIdentifier: groupIndex == 0 ? nil : String(groupIndex)
            )
        }
        return item
    }

    @MainActor
    private final class PathItem: NSObject, NSPopUpPathItem {
        let pathComponentName: String
        let choice: ChoiceIdentifier?
        let isAccented: Bool
        let groupIdentifier: String?
        weak var parentItem: (any NSPopUpPathItem)?
        var children: [PathItem] = []

        init(
            title: String,
            choice: ChoiceIdentifier?,
            isAccented: Bool,
            groupIdentifier: String?
        ) {
            self.pathComponentName = title
            self.choice = choice
            self.isAccented = isAccented
            self.groupIdentifier = groupIdentifier
        }

        var childItems: [any NSPopUpPathItem]? { children }
        var isLeaf: Bool { children.isEmpty }
    }
}

@MainActor
private final class FindModeDelegateProxy: NSObject, NSPopUpPathControlDelegate {
    var didSelectItem: ((any NSPopUpPathItem) -> Void)?
    var shouldPopUpMenu: (((any NSPopUpPathItem)?) -> Bool)?
    var shouldEnableSelection: ((any NSPopUpPathItem) -> Bool)?
    var titleColorProvider: ((NSPopUpPathComponentCell) -> NSColor?)?

    func popUpPathControl(_ pathControl: NSPopUpPathControl, didSelect item: any NSPopUpPathItem) {
        didSelectItem?(item)
    }

    func popUpPathControl(
        _ pathControl: NSPopUpPathControl,
        shouldPopUpMenuFor componentCell: NSPopUpPathComponentCell,
        item: (any NSPopUpPathItem)?
    ) -> Bool {
        shouldPopUpMenu?(item) ?? false
    }

    func popUpPathControl(_ pathControl: NSPopUpPathControl, shouldEnableSelectionOf item: any NSPopUpPathItem) -> Bool {
        shouldEnableSelection?(item) ?? false
    }

    func popUpPathControl(
        _ pathControl: NSPopUpPathControl,
        titleColorFor componentCell: NSPopUpPathComponentCell,
        at index: Int
    ) -> NSColor? {
        titleColorProvider?(componentCell)
    }
}
