import AppKit
@preconcurrency import AppKitPlus
import UIFoundation

/// Navigation controller base for sidebars, inspectors, and editor panes that hides AppKitPlus's
/// chrome bars cleanly (including `navigationBar.isHidden = true` so pushed pages never paint a
/// back button above an unclipped macOS 14+ subview bounds).
@MainActor
open class IDENavigationController: NSNavigationController {
    open override func viewDidLoad() {
        super.viewDidLoad()
        isToolbarHidden = true
        isNavigationBarHidden = true
        navigationBar.isHidden = true
        interactivePopGestureRecognizer?.isEnabled = false
    }
}

/// A tab page whose scroll view runs beneath a `NavigatorTabViewController`'s floating tab-switcher
/// bar (`PageLayout.underSegmentedControl`).
@MainActor
public protocol NavigatorTabPage: AnyObject {
    /// Overlay bar views currently floating above this page's list, handed over to
    /// `NavigatorScrollViewLayout` as inherited top scroll-pocket containers.
    var tabSwitcherOverlayViews: [NSView] { get set }
}

/// One tab inside a `NavigatorTabViewController`, free of `RxSwift` and `SFSymbols`.
@MainActor
public struct NavigatorTabItem {
    public var normalImage: NSImage
    public var selectedImage: NSImage
    public var viewController: NSViewController
    public var accessibilityLabel: String?

    public init(
        normalImage: NSImage,
        selectedImage: NSImage,
        viewController: NSViewController,
        accessibilityLabel: String? = nil
    ) {
        self.normalImage = normalImage
        self.selectedImage = selectedImage
        self.viewController = viewController
        self.accessibilityLabel = accessibilityLabel
    }
}

/// Xcode-style navigator/inspector tab switcher supporting in-place tab reconciliation, macOS 26/27
/// scroll-pocket overlays (when `AppleInternal` is enabled), `FloatingBarSafeAreaLayout`, safe
/// `preferredFirstResponder` forwarding, and per-tab activity dot badges.
@MainActor
open class NavigatorTabViewController: NSLayerBackedViewController {
    /// Page placement relative to the segmented control bar from macOS 26 onward.
    public enum PageLayout: Hashable, Sendable {
        /// Pages extend under the floating bar; bar height is propagated via `additionalSafeAreaInsets`.
        case underSegmentedControl
        /// Pages start below the bar separated by `pageTopSpacing`.
        case belowSegmentedControl
    }

    /// Override in navigator subclasses to run pages beneath the floating tab switcher bar.
    open var pageLayout: PageLayout { .belowSegmentedControl }

    /// Standard 8 pt vertical spacing below the segmented control bar (matching Xcode's navigator).
    #if AppleInternal
    public static let pageTopSpacing: CGFloat = NavigatorScrollViewLayout.topContentInsetBeyondSafeArea
    #else
    public static let pageTopSpacing: CGFloat = 8
    #endif

    private let contentView: NSView = if #available(macOS 26.0, *) {
        NSLayerBackedView()
    } else {
        NSVisualEffectView()
    }

    package let segmentedControl: any SegmentedControl = {
        if #available(macOS 26.0, *) {
            let control = NSSegmentedControl()
            control.selectedSegmentBezelColor = .controlAccentColor
            control.isSpringLoaded = true
            #if compiler(>=6.4)
            if #available(macOS 27.0, *) {
                control.role = .tabs
            }
            #endif
            if #available(macOS 27.0, *) {
                control.clipsToBounds = false
            }
            return control
        } else {
            return AreaSegmentedControl()
        }
    }()

    #if AppleInternal
    package let segmentedControlBarView: NSView = ScrollPocketBarView()
    #else
    package let segmentedControlBarView: NSView = LayerBackedView()
    #endif

    private weak var pageHoldingSegmentedControlBar: (any NavigatorTabPage)?
    private var segmentedControlBarSafeAreaLayout: FloatingBarSafeAreaLayout?

    /// Configured immediately at property initialization (before `viewDidLoad`) because `setTabItems`
    /// frequently runs before the view loads; delaying border/tab removal triggers negative content
    /// rects and "Invalid view geometry" warnings on macOS 27.
    package let tabView: NSTabView = {
        let view = NSTabView()
        view.tabViewType = .noTabsNoBorder
        view.tabPosition = .none
        view.tabViewBorderType = .none
        return view
    }()

    /// Invoked only when the user clicks a segment in the switcher (never on programmatic selection).
    public var onUserSelectIndex: ((Int) -> Void)?

    /// Optional `UserDefaults` key persisting the last selected tab index.
    public var autosaveName: String? {
        didSet {
            let itemCount = min(tabView.numberOfTabViewItems, segmentedControl.segmentCount)
            guard let savedIndex = savedAutosaveIndex(forItemCount: itemCount) else { return }
            tabView.selectTabViewItem(at: savedIndex)
            segmentedControl.selectedSegment = savedIndex
            handSegmentedControlBarToSelectedPage()
        }
    }

    private func savedAutosaveIndex(forItemCount itemCount: Int) -> Int? {
        guard let autosaveName,
              let savedIndex = UserDefaults.standard.object(forKey: autosaveName) as? Int,
              savedIndex >= 0,
              savedIndex < itemCount
        else { return nil }
        return savedIndex
    }

    private var tabItems: [NavigatorTabItem] = []
    private var activeTabIndices: Set<Int> = []

    open override func viewDidLoad() {
        super.viewDidLoad()

        contentView.translatesAutoresizingMaskIntoConstraints = false
        segmentedControl.translatesAutoresizingMaskIntoConstraints = false
        tabView.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(contentView)
        NSLayoutConstraint.activate([
            contentView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            contentView.topAnchor.constraint(equalTo: view.topAnchor),
            contentView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        if #available(macOS 26.0, *) {
            layoutSegmentedControlBar()
        } else {
            contentView.addSubview(segmentedControl)
            contentView.addSubview(tabView)
            NSLayoutConstraint.activate([
                segmentedControl.topAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.topAnchor),
                segmentedControl.leadingAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.leadingAnchor),
                segmentedControl.trailingAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.trailingAnchor),

                tabView.topAnchor.constraint(equalTo: segmentedControl.bottomAnchor, constant: Self.pageTopSpacing),
                tabView.leadingAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.leadingAnchor),
                tabView.trailingAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.trailingAnchor),
                tabView.bottomAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.bottomAnchor),
            ])
        }

        segmentedControl.controlSize = .large
        if segmentedControl.segmentCount > 0, segmentedControl.selectedSegment < 0 {
            segmentedControl.selectedSegment = 0
        }
        segmentedControl.target = self
        segmentedControl.action = #selector(handleSegmentedControlAction(_:))
        handSegmentedControlBarToSelectedPage()
    }

    @available(macOS 26.0, *)
    private func layoutSegmentedControlBar() {
        segmentedControlBarView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(tabView)
        segmentedControlBarView.addSubview(segmentedControl)
        contentView.addSubview(segmentedControlBarView)

        NSLayoutConstraint.activate([
            segmentedControlBarView.topAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.topAnchor),
            segmentedControlBarView.leadingAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.leadingAnchor),
            segmentedControlBarView.trailingAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.trailingAnchor),

            segmentedControl.topAnchor.constraint(equalTo: segmentedControlBarView.topAnchor),
            segmentedControl.bottomAnchor.constraint(equalTo: segmentedControlBarView.bottomAnchor),
            segmentedControl.leadingAnchor.constraint(equalTo: segmentedControlBarView.leadingAnchor, constant: 8),
            segmentedControl.trailingAnchor.constraint(equalTo: segmentedControlBarView.trailingAnchor, constant: -8),
        ])

        switch pageLayout {
        case .underSegmentedControl:
            NSLayoutConstraint.activate([
                tabView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
                tabView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
                tabView.topAnchor.constraint(equalTo: contentView.topAnchor),
                tabView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            ])
            segmentedControlBarSafeAreaLayout = FloatingBarSafeAreaLayout(
                barView: segmentedControlBarView,
                coveredView: tabView
            )
        case .belowSegmentedControl:
            NSLayoutConstraint.activate([
                tabView.topAnchor.constraint(equalTo: segmentedControlBarView.bottomAnchor, constant: Self.pageTopSpacing),
                tabView.leadingAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.leadingAnchor),
                tabView.trailingAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.trailingAnchor),
                tabView.bottomAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.bottomAnchor),
            ])
        }
    }

    private func handSegmentedControlBarToSelectedPage() {
        guard #available(macOS 26.0, *), pageLayout == .underSegmentedControl else { return }
        let selectedPage = tabView.selectedTabViewItem?.viewController as? any NavigatorTabPage
        guard selectedPage !== pageHoldingSegmentedControlBar else { return }
        pageHoldingSegmentedControlBar?.tabSwitcherOverlayViews = []
        selectedPage?.tabSwitcherOverlayViews = [segmentedControlBarView]
        pageHoldingSegmentedControlBar = selectedPage
    }

    @objc private func handleSegmentedControlAction(_ sender: Any) {
        let index = segmentedControl.selectedSegment
        guard index >= 0, index < tabView.numberOfTabViewItems else { return }
        tabView.selectTabViewItem(at: index)
        handSegmentedControlBarToSelectedPage()
        if let autosaveName {
            UserDefaults.standard.set(index, forKey: autosaveName)
        }
        onUserSelectIndex?(index)
    }

    /// Forwards first-responder preference to the active tab's view controller, filtering out
    /// container views that refuse focus so focus never parks on an ancestor container.
    open override var preferredFirstResponder: NSResponder? {
        guard let preferred = tabView.selectedTabViewItem?.viewController?.preferredFirstResponder else {
            return nil
        }
        if let preferredView = preferred as? NSView, !preferredView.acceptsFirstResponder {
            return nil
        }
        return preferred
    }

    public var selectedTabIndex: Int {
        get {
            tabView.selectedTabViewItem.map { tabView.indexOfTabViewItem($0) } ?? NSNotFound
        }
        set {
            selectTab(at: newValue)
        }
    }

    public func selectTab(at index: Int) {
        guard index >= 0, index < tabView.numberOfTabViewItems else { return }
        tabView.selectTabViewItem(at: index)
        if index < segmentedControl.segmentCount {
            segmentedControl.selectedSegment = index
        }
        handSegmentedControlBarToSelectedPage()
    }

    /// Reconciles tabs in place so surviving view controllers keep their views without tearing down
    /// and flashing during kind switches.
    public func setTabItems(_ items: [NavigatorTabItem], initialIndex: Int? = nil) {
        let currentIndex = selectedTabIndex
        let fallbackIndex: Int
        if items.isEmpty {
            fallbackIndex = NSNotFound
        } else if currentIndex == NSNotFound || currentIndex < 0 {
            fallbackIndex = savedAutosaveIndex(forItemCount: items.count) ?? 0
        } else {
            fallbackIndex = min(currentIndex, items.count - 1)
        }
        let clampedInitialIndex = initialIndex.flatMap { items.indices.contains($0) ? $0 : nil }
        let targetIndex = clampedInitialIndex ?? fallbackIndex
        segmentedControl.segmentCount = items.count
        tabItems = items
        activeTabIndices = []

        for (index, item) in items.enumerated() {
            applyImages(of: item, at: index)
            segmentedControl.setToolTip(item.accessibilityLabel, forSegment: index)
        }

        let targetViewControllers = items.map(\.viewController)

        // Move selection to the surviving target first so removing the old selected item does not
        // make NSTabView transiently instantiate a neighbor tab.
        if targetViewControllers.indices.contains(targetIndex),
           let existingIndex = indexOfTabViewItem(for: targetViewControllers[targetIndex]) {
            tabView.selectTabViewItem(at: existingIndex)
        }

        for existingItem in tabView.tabViewItems {
            guard !targetViewControllers.contains(where: { $0 === existingItem.viewController }) else { continue }
            tabView.removeTabViewItem(existingItem)
        }

        for (destinationIndex, viewController) in targetViewControllers.enumerated() {
            if let existingIndex = indexOfTabViewItem(for: viewController) {
                guard existingIndex != destinationIndex else { continue }
                let existingItem = tabView.tabViewItems[existingIndex]
                tabView.removeTabViewItem(existingItem)
                tabView.insertTabViewItem(existingItem, at: destinationIndex)
            } else {
                tabView.insertTabViewItem(NSTabViewItem(viewController: viewController), at: destinationIndex)
            }
        }

        if targetViewControllers.indices.contains(targetIndex) {
            selectTab(at: targetIndex)
        } else {
            handSegmentedControlBarToSelectedPage()
        }
    }

    /// Shows or hides the top-trailing activity indicator dot on the tab at `index`.
    public func setActivity(_ isActive: Bool, forTabAt index: Int) {
        guard tabItems.indices.contains(index) else { return }
        if isActive {
            guard activeTabIndices.insert(index).inserted else { return }
        } else {
            guard activeTabIndices.remove(index) != nil else { return }
        }
        applyImages(of: tabItems[index], at: index)
    }

    private func indexOfTabViewItem(for viewController: NSViewController) -> Int? {
        tabView.tabViewItems.firstIndex { $0.viewController === viewController }
    }

    private func applyImages(of item: NavigatorTabItem, at index: Int) {
        let isActive = activeTabIndices.contains(index)
        let normalImage = isActive ? item.normalImage.withActivityDot() : item.normalImage
        let selectedImage = isActive ? item.selectedImage.withActivityDot() : item.selectedImage
        segmentedControl.setImage(normalImage, forSegment: index)
        segmentedControl.setAlternateImage(selectedImage, forSegment: index)
    }
}

private extension NSImage {
    /// Returns a template image carrying a punched-out activity dot in its top-trailing corner.
    func withActivityDot() -> NSImage {
        let dotDiameter = (min(size.width, size.height) * 0.38).rounded()
        let gap: CGFloat = 1.5
        let badgedImage = NSImage(size: size, flipped: false) { [self] bounds in
            draw(in: bounds)
            let dotRectangle = NSRect(
                x: bounds.maxX - dotDiameter,
                y: bounds.maxY - dotDiameter,
                width: dotDiameter,
                height: dotDiameter
            )
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: dotRectangle.insetBy(dx: -gap, dy: -gap)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.black.setFill()
            NSBezierPath(ovalIn: dotRectangle).fill()
            return true
        }
        badgedImage.isTemplate = true
        badgedImage.accessibilityDescription = accessibilityDescription
        return badgedImage
    }
}
