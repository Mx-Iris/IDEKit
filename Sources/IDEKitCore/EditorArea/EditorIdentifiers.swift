import Foundation

/// Stable identity of an editor pane, kept distinct from a tab's identifier so the two cannot be
/// confused at compile time.
public struct EditorPaneIdentifier: Hashable, Sendable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }
}

/// Stable identity of a document tab, kept distinct from a pane's identifier.
public struct DocumentTabIdentifier: Hashable, Sendable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }
}

/// How the panes of one editor split sit next to each other.
public enum EditorPaneOrientation: Hashable, Sendable {
    /// Next to each other, divided by vertical lines.
    case sideBySide

    /// On top of each other, divided by horizontal lines.
    case stacked

    /// The perpendicular orientation used by child splits of a layout.
    public var opposite: EditorPaneOrientation {
        switch self {
        case .sideBySide: .stacked
        case .stacked: .sideBySide
        }
    }
}

/// Where a new editor pane goes relative to the pane it is created from.
public enum EditorPanePlacement: Hashable, Sendable {
    case onRight
    case below

    /// The split orientation required to place a new pane beside the source pane.
    public var orientation: EditorPaneOrientation {
        switch self {
        case .onRight: .sideBySide
        case .below: .stacked
        }
    }
}

/// Which neighbor of a pane's active tab to select, wrapping around at either end.
public enum EditorTabDirection: Hashable, Sendable {
    case previous
    case next
}

/// Where an entry should be opened in an `EditorArea`.
public enum EditorOpenDestination: Hashable, Sendable {
    case focusedTab
    case newTab
    case nextEditorPane
}
