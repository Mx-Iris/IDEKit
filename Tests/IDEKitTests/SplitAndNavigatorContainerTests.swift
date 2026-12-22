import AppKit
import IDEKit
import Testing
@testable import TestingSupport

@MainActor
private final class UnderBarNavigatorTabViewController: NavigatorTabViewController {
    override var pageLayout: PageLayout { .underSegmentedControl }
}

@MainActor
private final class SampleNavigatorPageController: NSViewController, NavigatorTabPage {
    var tabSwitcherOverlayViews: [NSView] = []
    let focusableField: NSTextField?

    init(focusableField: NSTextField? = nil) {
        self.focusableField = focusableField
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let rootView = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 300))
        if let focusableField {
            rootView.addSubview(focusableField)
        }
        view = rootView
    }

    override var preferredFirstResponder: NSResponder? {
        focusableField ?? view
    }
}

@MainActor
private final class ConstrainingSplitDelegate: NSObject, NSSplitViewDelegate {
    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        max(proposedMinimumPosition, 80)
    }

    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        min(proposedMaximumPosition, splitView.bounds.width - 80)
    }
}

@Suite("EditorSplitView, AreaSegmentedControl, NavigatorTabViewController, and IDENavigationController", .serialized)
struct SplitAndNavigatorContainerTests {
    @MainActor
    @Test("EditorSplitView draws 3pt divider and clears divider ghosting when a pane is removed")
    func editorSplitViewRemovesDividerGhosting() throws {
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 400, height: 240))
        defer { host.tearDown() }

        let splitView = EditorSplitView(frame: NSRect(x: 0, y: 0, width: 400, height: 240))
        splitView.isVertical = true
        let delegate = ConstrainingSplitDelegate()
        splitView.delegate = delegate

        let leftPane = NSView(frame: NSRect(x: 0, y: 0, width: 198, height: 240))
        let rightPane = NSView(frame: NSRect(x: 201, y: 0, width: 199, height: 240))
        splitView.addArrangedSubview(leftPane)
        splitView.addArrangedSubview(rightPane)
        host.host(splitView)
        splitView.setPosition(198, ofDividerAt: 0)
        splitView.layoutSubtreeIfNeeded()

        #expect(splitView.dividerThickness == 3)

        // Render with 2 panes, then remove right pane and render again into an off-screen bitmap.
        let initialBitmap = try #require(splitView.bitmapImageRepForCachingDisplay(in: splitView.bounds))
        splitView.cacheDisplay(in: splitView.bounds, to: initialBitmap)

        rightPane.removeFromSuperview()
        splitView.layoutSubtreeIfNeeded()

        let afterRemovalBitmap = try #require(splitView.bitmapImageRepForCachingDisplay(in: splitView.bounds))
        splitView.cacheDisplay(in: splitView.bounds, to: afterRemovalBitmap)

        // At former divider center (x = 199, y = 120), alpha must be 0 with no ghost divider left.
        let sampleColor = afterRemovalBitmap.colorAt(x: 199, y: 120)
        #expect((sampleColor?.alphaComponent ?? 0) == 0)
    }

    @MainActor
    @Test("AreaSegmentedControl restores normal image on deselection and reports 27pt intrinsic height")
    func areaSegmentedControlRestoresNormalImage() throws {
        let control = AreaSegmentedControl(frame: NSRect(x: 0, y: 0, width: 200, height: 27))
        #expect(control.intrinsicContentSize.height == 27)

        let normalFirst = try #require(NSImage(systemSymbolName: "folder", accessibilityDescription: nil))
        let selectedFirst = try #require(NSImage(systemSymbolName: "folder.fill", accessibilityDescription: nil))
        let normalSecond = try #require(NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil))

        control.segmentCount = 2
        control.setImage(normalFirst, forSegment: 0)
        control.setAlternateImage(selectedFirst, forSegment: 0)
        control.setImage(normalSecond, forSegment: 1)
        control.setTag(42, forSegment: 1)

        control.selectedSegment = 0
        #expect(control.displayedImage(forSegment: 0) === selectedFirst)

        // Switching to segment 1 must restore segment 0 back to normalFirst (not leave selectedFirst).
        #expect(control.selectSegment(withTag: 42))
        #expect(control.selectedSegment == 1)
        #expect(control.displayedImage(forSegment: 0) === normalFirst)

        // Re-clicking an already-selected segment in .selectOne mode must keep it selected (.on + selectedImage).
        control.selectedSegment = 0
        control.simulateClick(forSegment: 0)
        #expect(control.selectedSegment == 0)
        #expect(control.buttonState(forSegment: 0) == .on)
        #expect(control.displayedImage(forSegment: 0) === selectedFirst)

        // Clicking a segment in .momentary mode must return the button state to .off.
        control.trackingMode = .momentary
        control.simulateClick(forSegment: 1)
        #expect(control.buttonState(forSegment: 1) == .off)
    }

    @MainActor
    @Test("NavigatorTabViewController reconciles tabs before viewDidLoad, forwards focus safely, and toggles activity dots")
    func navigatorTabViewControllerContracts() throws {
        let symbolA = try #require(NSImage(systemSymbolName: "folder", accessibilityDescription: nil))
        let symbolB = try #require(NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil))
        let focusableField = NSTextField(string: "Editable")
        let nonFocusablePage = SampleNavigatorPageController(focusableField: nil)
        let focusablePage = SampleNavigatorPageController(focusableField: focusableField)

        let controller = UnderBarNavigatorTabViewController()
        // Setting tabs before viewDidLoad must not fail because NSTabView is configured at property init.
        #expect(controller.tabView.tabViewType == .noTabsNoBorder)
        controller.setTabItems(
            [
                NavigatorTabItem(normalImage: symbolA, selectedImage: symbolA, viewController: nonFocusablePage),
                NavigatorTabItem(normalImage: symbolB, selectedImage: symbolB, viewController: focusablePage),
            ],
            initialIndex: 0
        )

        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 260, height: 400))
        defer { host.tearDown() }
        host.host(controller)

        // Non-focusable root view must not be returned as preferredFirstResponder.
        #expect(controller.preferredFirstResponder == nil)
        if #available(macOS 26.0, *) {
            #expect(nonFocusablePage.tabSwitcherOverlayViews.count == 1)
            #expect(nonFocusablePage.tabSwitcherOverlayViews.first === controller.segmentedControlBarView)
            #expect(controller.tabView.additionalSafeAreaInsets.top > 0)
        }

        // Switching to the focusable tab forwards preferredFirstResponder and transfers the bar overlay.
        controller.selectTab(at: 1)
        #expect(controller.preferredFirstResponder === focusableField)
        if #available(macOS 26.0, *) {
            #expect(nonFocusablePage.tabSwitcherOverlayViews.isEmpty)
            #expect(focusablePage.tabSwitcherOverlayViews.first === controller.segmentedControlBarView)
        }

        // Activity badge swaps segment image and restores cleanly.
        let imageBeforeActivity = controller.segmentedControl.image(forSegment: 0)
        controller.setActivity(true, forTabAt: 0)
        let imageDuringActivity = controller.segmentedControl.image(forSegment: 0)
        #expect(imageDuringActivity !== imageBeforeActivity)
        controller.setActivity(false, forTabAt: 0)
        #expect(controller.segmentedControl.image(forSegment: 0) === symbolA)
    }

    @MainActor
    @Test("NavigatorTabViewController defaults initialIndex: nil to 0, clears stale tooltips, and ignores unset autosaveName")
    func navigatorTabViewControllerInitialSelectionTooltipsAndAutosave() throws {
        let symbol = try #require(NSImage(systemSymbolName: "folder", accessibilityDescription: nil))
        let page0 = SampleNavigatorPageController()
        let page1 = SampleNavigatorPageController()
        let page2 = SampleNavigatorPageController()

        let controller = NavigatorTabViewController()
        controller.setTabItems([
            NavigatorTabItem(normalImage: symbol, selectedImage: symbol, viewController: page0, accessibilityLabel: "Files"),
            NavigatorTabItem(normalImage: symbol, selectedImage: symbol, viewController: page1, accessibilityLabel: "Find"),
            NavigatorTabItem(normalImage: symbol, selectedImage: symbol, viewController: page2, accessibilityLabel: "Symbols"),
        ])

        // First call with default initialIndex: nil must select index 0, never the last tab.
        #expect(controller.selectedTabIndex == 0)
        #expect(controller.segmentedControl.toolTip(forSegment: 0) == "Files")

        // Clearing accessibilityLabel on subsequent reconciliation removes the stale tooltip.
        controller.selectTab(at: 1)
        controller.setTabItems([
            NavigatorTabItem(normalImage: symbol, selectedImage: symbol, viewController: page0, accessibilityLabel: nil),
            NavigatorTabItem(normalImage: symbol, selectedImage: symbol, viewController: page1, accessibilityLabel: "Find"),
            NavigatorTabItem(normalImage: symbol, selectedImage: symbol, viewController: page2, accessibilityLabel: "Symbols"),
        ])
        #expect(controller.selectedTabIndex == 1)
        #expect(controller.segmentedControl.toolTip(forSegment: 0) == nil)

        // Assigning an autosaveName with no stored value must not reset selection to 0.
        let unsetKey = "IDEKit.Test.UnsetAutosave.\(UUID().uuidString)"
        UserDefaults.standard.removeObject(forKey: unsetKey)
        defer { UserDefaults.standard.removeObject(forKey: unsetKey) }
        controller.autosaveName = unsetKey
        #expect(controller.selectedTabIndex == 1)

        // Assigning an autosaveName with a stored value restores that saved index.
        let savedKey = "IDEKit.Test.SavedAutosave.\(UUID().uuidString)"
        UserDefaults.standard.set(2, forKey: savedKey)
        defer { UserDefaults.standard.removeObject(forKey: savedKey) }
        controller.autosaveName = savedKey
        #expect(controller.selectedTabIndex == 2)

        // Setting autosaveName BEFORE the initial setTabItems must also restore the saved index.
        let preConfiguredController = NavigatorTabViewController()
        preConfiguredController.autosaveName = savedKey
        preConfiguredController.setTabItems([
            NavigatorTabItem(normalImage: symbol, selectedImage: symbol, viewController: SampleNavigatorPageController()),
            NavigatorTabItem(normalImage: symbol, selectedImage: symbol, viewController: SampleNavigatorPageController()),
            NavigatorTabItem(normalImage: symbol, selectedImage: symbol, viewController: SampleNavigatorPageController()),
        ])
        #expect(preConfiguredController.selectedTabIndex == 2)

        // Out-of-bounds initialIndex falls back cleanly instead of leaving tabView and segmentedControl out of sync.
        let outOfBoundsController = NavigatorTabViewController()
        outOfBoundsController.setTabItems(
            [
                NavigatorTabItem(normalImage: symbol, selectedImage: symbol, viewController: SampleNavigatorPageController()),
                NavigatorTabItem(normalImage: symbol, selectedImage: symbol, viewController: SampleNavigatorPageController()),
            ],
            initialIndex: 99
        )
        #expect(outOfBoundsController.selectedTabIndex == 0)
        #expect(outOfBoundsController.segmentedControl.selectedSegment == 0)
    }

    @MainActor
    @Test("IDENavigationController hides navigationBar and toolbar explicitly")
    func ideNavigationControllerHidesBars() {
        let rootViewController = SampleNavigatorPageController()
        let navigationController = IDENavigationController(rootViewController: rootViewController)
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 300, height: 300))
        defer { host.tearDown() }
        host.host(navigationController)

        #expect(navigationController.isToolbarHidden)
        #expect(navigationController.isNavigationBarHidden)
        #expect(navigationController.navigationBar.isHidden)
    }
}
