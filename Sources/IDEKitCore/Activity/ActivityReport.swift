import Foundation

/// How a tracked background activity run ended.
public enum ActivityOutcome: Hashable, Sendable {
    case succeeded
    case failed
    case cancelled
}

/// Describes how a category of background work formats its running and completed toolbar messages.
public protocol ActivityCategoryDescribing: Hashable, Sendable {
    /// Title shown while a run of this category is under way (for example, `"Indexing"`).
    var runningTitle: String { get }

    /// Subject noun used in completed messages (for example, `"Indexing"` in `"Indexing Succeeded"`).
    var subject: String { get }

    /// Singular or plural unit counted by the run (for example, `"image"` / `"images"`).
    func itemNoun(forCount count: Int) -> String

    /// Verb or status word describing `outcome` for this category (for example, `"Succeeded"`, `"Failed"`).
    func outcomeText(for outcome: ActivityOutcome) -> String
}

public extension ActivityCategoryDescribing {
    func outcomeText(for outcome: ActivityOutcome) -> String {
        switch outcome {
        case .succeeded:
            "Succeeded"
        case .failed:
            "Failed"
        case .cancelled:
            "Cancelled"
        }
    }
}

/// Snapshot of a single unit of background work at one instant.
public struct ActivityWorkItem: Hashable, Sendable {
    public enum State: Hashable, Sendable {
        /// Queued, not yet started.
        case waiting
        /// Executing, with optional progress in `0...1`.
        case running(fractionCompleted: Double?)
        case succeeded
        case failed
        case cancelled
        /// Evicted or vanished without an explicit terminal state; counts as done without affecting
        /// the run's outcome.
        case ended

        public var isActive: Bool {
            switch self {
            case .waiting, .running:
                true
            case .succeeded, .failed, .cancelled, .ended:
                false
            }
        }

        /// Contribution to the run's average progress, clamped to `0...1` (non-finite `NaN` yields `0`).
        public var fractionCompleted: Double {
            switch self {
            case .waiting:
                return 0
            case .running(let fractionCompleted):
                guard let fractionCompleted, !fractionCompleted.isNaN else { return 0 }
                return min(max(fractionCompleted, 0), 1)
            case .succeeded, .failed, .cancelled, .ended:
                return 1
            }
        }
    }

    public let identifier: String

    public let state: State

    /// Whether the user explicitly requested or is waiting on this work item.
    public let isUserRequested: Bool

    public init(identifier: String, state: State, isUserRequested: Bool = false) {
        self.identifier = identifier
        self.state = state
        self.isUserRequested = isUserRequested
    }
}

/// One run of one category of background work, from its first active item until no active item
/// remains.
public struct ActivityReport<Category: Hashable & Sendable>: Hashable, Identifiable, Sendable {
    public typealias ID = UUID

    public struct Completion: Hashable, Sendable {
        public var outcome: ActivityOutcome
        public var date: Date

        public init(outcome: ActivityOutcome, date: Date) {
            self.outcome = outcome
            self.date = date
        }
    }

    public let id: ID
    public let kind: Category
    public let startDate: Date
    public var isUserRequested: Bool
    public var finishedCount: Int
    public var totalCount: Int
    public var fractionCompleted: Double?
    public var completion: Completion?

    public var isCompleted: Bool {
        completion != nil
    }

    public init(
        id: ID = ID(),
        kind: Category,
        startDate: Date,
        isUserRequested: Bool = false,
        finishedCount: Int = 0,
        totalCount: Int = 0,
        fractionCompleted: Double? = nil,
        completion: Completion? = nil
    ) {
        self.id = id
        self.kind = kind
        self.startDate = startDate
        self.isUserRequested = isUserRequested
        self.finishedCount = finishedCount
        self.totalCount = totalCount
        self.fractionCompleted = fractionCompleted
        self.completion = completion
    }
}

/// All currently running reports (newest first) and the most recently completed report across one
/// or more engines.
public struct ActivityReportsSnapshot<Category: Hashable & Sendable>: Hashable, Sendable {
    /// Active runs ordered newest first.
    public var runningReports: [ActivityReport<Category>]

    /// Most recently finished run of any category, or `nil` if none has finished yet.
    public var lastCompletedReport: ActivityReport<Category>?

    public init(
        runningReports: [ActivityReport<Category>] = [],
        lastCompletedReport: ActivityReport<Category>? = nil
    ) {
        self.runningReports = runningReports
        self.lastCompletedReport = lastCompletedReport
    }

    public static var empty: ActivityReportsSnapshot<Category> {
        ActivityReportsSnapshot()
    }

    /// Merges snapshots from multiple sources into one combined snapshot.
    public static func merged(_ snapshots: [ActivityReportsSnapshot<Category>]) -> ActivityReportsSnapshot<Category> {
        let runningReports = snapshots
            .flatMap(\.runningReports)
            .sorted { $0.startDate > $1.startDate }
        let lastCompletedReport = snapshots
            .compactMap(\.lastCompletedReport)
            .max { leftReport, rightReport in
                (leftReport.completion?.date ?? .distantPast) < (rightReport.completion?.date ?? .distantPast)
            }
        return ActivityReportsSnapshot(
            runningReports: runningReports,
            lastCompletedReport: lastCompletedReport
        )
    }
}
