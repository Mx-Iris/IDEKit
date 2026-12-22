import AppKit

final class DemoBrowserSplitViewController: NSSplitViewController {
    private let sidebarViewController: DemoSidebarViewController
    private let detailViewController = DemoDetailViewController()

    /// Handed to the first demo shown, then used up.
    private var pendingStateName: String?

    /// The page on screen.
    var demoViewController: NSViewController? { detailViewController.children.first }

    init(launchArguments: ExampleLaunchArguments) {
        sidebarViewController = DemoSidebarViewController(
            initialIndex: DemoCatalog.initialIndex(for: launchArguments.demoIdentifier)
        )
        pendingStateName = launchArguments.stateName
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        sidebarViewController.selectionHandler = { [weak self] demo in
            self?.show(demo)
        }

        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebarViewController)
        sidebarItem.minimumThickness = 200
        sidebarItem.maximumThickness = 300
        sidebarItem.canCollapse = false
        addSplitViewItem(sidebarItem)

        let detailItem = NSSplitViewItem(viewController: detailViewController)
        detailItem.minimumThickness = 480
        addSplitViewItem(detailItem)
    }

    private func show(_ demo: Demo) {
        let demoViewController = demo.makeViewController(pendingStateName)
        pendingStateName = nil
        demoViewController.title = demo.title
        detailViewController.show(demoViewController)
        title = demo.title
    }
}

/// Holds the selected demo as its only child.
private final class DemoDetailViewController: NSViewController {
    override func loadView() {
        view = NSView()
    }

    func show(_ demoViewController: NSViewController) {
        for child in children {
            child.view.removeFromSuperview()
            child.removeFromParent()
        }

        addChild(demoViewController)
        let demoView = demoViewController.view
        demoView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(demoView)
        NSLayoutConstraint.activate([
            demoView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            demoView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            demoView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            demoView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])
    }
}
