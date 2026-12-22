import AppKit

/// The list of `DemoCatalog.all`.
final class DemoSidebarViewController: NSViewController {
    /// Called with the selected demo, including the one selected at launch.
    var selectionHandler: ((Demo) -> Void)?

    private let initialIndex: Int

    private let tableView = NSTableView()

    init(initialIndex: Int) {
        self.initialIndex = initialIndex
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let scrollView = NSScrollView()
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        view = scrollView
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        tableView.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("title")))
        tableView.headerView = nil
        tableView.style = .sourceList
        tableView.dataSource = self
        tableView.delegate = self
        tableView.reloadData()
        tableView.selectRowIndexes(IndexSet(integer: initialIndex), byExtendingSelection: false)
        // Set before the rows load, it makes the table select the first one on its own, which would open
        // that page and use up the state meant for the one asked for.
        tableView.allowsEmptySelection = false
    }
}

extension DemoSidebarViewController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int {
        DemoCatalog.all.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let titleLabel = NSTextField(labelWithString: DemoCatalog.all[row].title)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let cellView = NSTableCellView()
        cellView.addSubview(titleLabel)
        cellView.textField = titleLabel
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: cellView.leadingAnchor, constant: 4),
            titleLabel.trailingAnchor.constraint(equalTo: cellView.trailingAnchor, constant: -4),
            titleLabel.centerYAnchor.constraint(equalTo: cellView.centerYAnchor),
        ])
        return cellView
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard DemoCatalog.all.indices.contains(tableView.selectedRow) else { return }
        selectionHandler?(DemoCatalog.all[tableView.selectedRow])
    }
}
