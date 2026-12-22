import Foundation

/// A navigation step stored inside a tab's history.
///
/// `Equatable` (`==`) compares step identity so revisiting the same logical target does not create
/// duplicate history steps. Override `hasSameContent(as:)` when two equal steps can carry richer or
/// updated presentation forms (for example, a resolved subtype or specialized payload) that should
/// replace the stored form in place.
public protocol EditorNavigationEntry: Hashable, Sendable {
    func hasSameContent(as other: Self) -> Bool
}

public extension EditorNavigationEntry {
    func hasSameContent(as other: Self) -> Bool {
        self == other
    }
}

/// Ordered navigation history for a single editor tab, oldest entry first, with a cursor pointing
/// at the entry currently shown.
public struct NavigationHistory<Entry: EditorNavigationEntry>: Hashable, Sendable {
    public private(set) var entries: [Entry]

    /// The entry currently on screen, or `nil` while the tab has shown nothing.
    public private(set) var currentIndex: Int?

    /// Creates an empty navigation history.
    public init() {
        self.entries = []
        self.currentIndex = nil
    }

    /// Creates a navigation history containing `entry` as its only step.
    public init(entry: Entry) {
        self.entries = [entry]
        self.currentIndex = 0
    }

    public var currentEntry: Entry? {
        currentIndex.map { entries[$0] }
    }

    public var canGoBackward: Bool {
        guard let currentIndex else { return false }
        return currentIndex > 0
    }

    public var canGoForward: Bool {
        guard let currentIndex else { return false }
        return currentIndex < entries.count - 1
    }

    /// Records `entry` as the new current step, discarding any forward history beyond `currentIndex`.
    /// When the trailing step already matches `entry` by identity (`==`), it is refreshed in place
    /// if `hasSameContent(as:)` returns `false`.
    public mutating func record(_ entry: Entry) {
        if let currentIndex {
            entries.removeSubrange((currentIndex + 1)...)
        }
        if let lastEntry = entries.last, lastEntry == entry {
            if !lastEntry.hasSameContent(as: entry) {
                entries[entries.count - 1] = entry
            }
        } else {
            entries.append(entry)
        }
        currentIndex = entries.count - 1
    }

    /// Replaces the current entry in place when `entry` represents the same step (`==`) with
    /// different content (`!hasSameContent(as:)`), without dropping forward history.
    @discardableResult
    public mutating func takeOnForm(of entry: Entry) -> Bool {
        guard let currentIndex,
              entries[currentIndex] == entry,
              !entries[currentIndex].hasSameContent(as: entry)
        else { return false }
        entries[currentIndex] = entry
        return true
    }

    public mutating func goBackward() {
        guard let currentIndex, currentIndex > 0 else { return }
        self.currentIndex = currentIndex - 1
    }

    public mutating func goForward() {
        guard let currentIndex, currentIndex < entries.count - 1 else { return }
        self.currentIndex = currentIndex + 1
    }

    /// Moves `currentIndex` to `index` without changing `entries`. Out-of-bounds indices are ignored.
    public mutating func go(to index: Int) {
        guard entries.indices.contains(index) else { return }
        currentIndex = index
    }

    /// Replaces the entire history with `entry` alone.
    public mutating func reset(to entry: Entry) {
        entries = [entry]
        currentIndex = 0
    }
}

/// One page on a navigation stack that presents a tab's history one page per step.
public struct NavigationStackStep<Entry: EditorNavigationEntry>: Hashable, Sendable {
    public let tabIdentifier: DocumentTabIdentifier

    /// Zero for an empty tab's placeholder page.
    public let index: Int

    /// `nil` for an empty tab's placeholder page.
    public let entry: Entry?

    public init(tabIdentifier: DocumentTabIdentifier, index: Int, entry: Entry?) {
        self.tabIdentifier = tabIdentifier
        self.index = index
        self.entry = entry
    }

    /// Projects `tab`'s history up through its current index, or a single placeholder step when empty.
    public static func steps(showing tab: DocumentTab<Entry>) -> [NavigationStackStep<Entry>] {
        guard let currentIndex = tab.history.currentIndex else {
            return [NavigationStackStep(tabIdentifier: tab.id, index: 0, entry: nil)]
        }
        return tab.history.entries[...currentIndex].enumerated().map { entryIndex, entry in
            NavigationStackStep(tabIdentifier: tab.id, index: entryIndex, entry: entry)
        }
    }
}

/// Minimal transition transforming a navigation stack from `currentSteps` to `desiredSteps` while
/// preserving their shared bottom prefix.
public enum NavigationStackChange<Entry: EditorNavigationEntry>: Hashable, Sendable {
    case none
    case push(NavigationStackStep<Entry>)
    case pop(keepingCount: Int)
    case replace(keepingCount: Int, appending: [NavigationStackStep<Entry>], isAnimated: Bool)

    /// Computes the minimal stack transition from `currentSteps` to `desiredSteps`.
    ///
    /// - Parameter rebuildingTopPage: When `true` and `desiredSteps` shares all its steps with a
    ///   prefix of `currentSteps` (either unchanged or popped back to an earlier step), replaces
    ///   the resulting top page instead of returning `.none` or `.pop` so the host rebuilds that
    ///   page in place.
    public init(
        from currentSteps: [NavigationStackStep<Entry>],
        to desiredSteps: [NavigationStackStep<Entry>],
        rebuildingTopPage: Bool = false
    ) {
        let keepingCount = zip(currentSteps, desiredSteps).prefix { currentStep, desiredStep in
            currentStep == desiredStep
        }.count

        if rebuildingTopPage,
           keepingCount > 0,
           keepingCount == desiredSteps.count
        {
            self = .replace(
                keepingCount: keepingCount - 1,
                appending: [desiredSteps[keepingCount - 1]],
                isAnimated: keepingCount < currentSteps.count
            )
            return
        }

        if keepingCount == currentSteps.count, keepingCount == desiredSteps.count {
            self = .none
        } else if keepingCount == currentSteps.count, desiredSteps.count == keepingCount + 1 {
            self = .push(desiredSteps[keepingCount])
        } else if keepingCount == desiredSteps.count, keepingCount < currentSteps.count, keepingCount >= 1 {
            self = .pop(keepingCount: keepingCount)
        } else {
            let staysOnSameTab = currentSteps.first?.tabIdentifier == desiredSteps.first?.tabIdentifier
            self = .replace(
                keepingCount: keepingCount,
                appending: Array(desiredSteps[keepingCount...]),
                isAnimated: staysOnSameTab
            )
        }
    }
}
