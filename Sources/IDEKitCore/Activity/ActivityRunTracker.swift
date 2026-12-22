import Foundation

/// Tracks a single category of background work across successive runs.
///
/// A run starts on the first update containing an active item while no run is active, absorbs any
/// newly active items joining while it lasts, ignores items that already finished before the run
/// began, marks active items that disappear from subsequent snapshots as `.ended`, and emits a
/// completed `ActivityReport` once no active items remain.
public struct ActivityRunTracker<Category: Hashable & Sendable>: Sendable {
    public let kind: Category

    /// The run currently under way, or `nil` between runs.
    public private(set) var currentReport: ActivityReport<Category>?

    /// Last observed state of every work item that has joined the current run.
    private var runItemStates: [String: ActivityWorkItem.State] = [:]

    public init(kind: Category) {
        self.kind = kind
    }

    /// Returns whether `identifier` has participated in the active run.
    public func isInCurrentRun(_ identifier: String) -> Bool {
        runItemStates[identifier] != nil
    }

    /// Consumes the latest `items` for this category and returns a completed report if this update
    /// ended the active run.
    public mutating func update(items: [ActivityWorkItem], now: Date) -> ActivityReport<Category>? {
        let hasActiveItem = items.contains { $0.state.isActive }
        if currentReport == nil {
            guard hasActiveItem else { return nil }
            currentReport = ActivityReport(kind: kind, startDate: now)
            runItemStates = [:]
        }
        guard var report = currentReport else { return nil }

        var reportedIdentifiers: Set<String> = []
        reportedIdentifiers.reserveCapacity(items.count)
        for item in items where item.state.isActive || runItemStates[item.identifier] != nil {
            reportedIdentifiers.insert(item.identifier)
            runItemStates[item.identifier] = item.state
            if item.isUserRequested, item.state.isActive {
                report.isUserRequested = true
            }
        }

        // An active item dropped from the input ended without reporting a terminal outcome.
        for (identifier, state) in runItemStates where state.isActive && !reportedIdentifiers.contains(identifier) {
            runItemStates[identifier] = .ended
        }

        report.totalCount = runItemStates.count
        report.finishedCount = runItemStates.values.lazy.filter { !$0.isActive }.count
        if report.totalCount > 0 {
            let completedAmount = runItemStates.values.reduce(0.0) { $0 + $1.fractionCompleted }
            report.fractionCompleted = completedAmount / Double(report.totalCount)
        } else {
            report.fractionCompleted = nil
        }

        guard !runItemStates.values.contains(where: \.isActive) else {
            currentReport = report
            return nil
        }

        report.completion = ActivityReport<Category>.Completion(outcome: resolvedOutcome(), date: now)
        report.fractionCompleted = 1
        currentReport = nil
        runItemStates = [:]
        return report
    }

    private func resolvedOutcome() -> ActivityOutcome {
        if runItemStates.values.contains(.failed) {
            return .failed
        }
        if runItemStates.values.contains(.cancelled) {
            return .cancelled
        }
        return .succeeded
    }
}

/// Picks which report a window's activity display shows following Xcode's
/// `ActivityViewReportCoordinator` rules:
///
/// - A user-requested run is shown immediately, newest first.
/// - Otherwise the oldest background run that has lasted at least `backgroundDisplayDelay` (4 s).
/// - Otherwise the most recently completed report.
/// - Once shown, a running report remains on screen for at least `minimumDisplayDuration` (3 s)
///   unless it completes, disappears, or a user-requested run supersedes it.
public struct ActivityReportSelector<Category: Hashable & Sendable>: Sendable {
    /// Delay before a non-user-requested background run becomes eligible for display.
    public static var backgroundDisplayDelay: TimeInterval { 4 }

    /// Minimum dwell time before one displayed running report is replaced by another non-urgent one.
    public static var minimumDisplayDuration: TimeInterval { 3 }

    public struct Selection: Hashable, Sendable {
        /// The report selected for display, or `nil` when idle.
        public var report: ActivityReport<Category>?

        /// Number of running reports plus the displayed report if it is no longer running; 0 when idle.
        public var activityCount: Int

        /// Earliest future time when the selection may change without a new snapshot.
        public var nextUpdateDate: Date?

        public init(
            report: ActivityReport<Category>?,
            activityCount: Int,
            nextUpdateDate: Date?
        ) {
            self.report = report
            self.activityCount = activityCount
            self.nextUpdateDate = nextUpdateDate
        }
    }

    private var displayedReport: ActivityReport<Category>?
    private var displayStartDate: Date?

    public init() {}

    public mutating func update(
        with snapshot: ActivityReportsSnapshot<Category>,
        now: Date
    ) -> Selection {
        let candidate = Self.nextReport(in: snapshot, now: now)
        var nextUpdateDate = Self.nextDisplayDelayEnd(in: snapshot, now: now)

        let refreshedDisplayedReport = displayedReport.flatMap { currentDisplayedReport in
            snapshot.runningReports.first { $0.id == currentDisplayedReport.id }
                ?? (snapshot.lastCompletedReport?.id == currentDisplayedReport.id ? snapshot.lastCompletedReport : nil)
        }

        if let candidate, candidate.id == displayedReport?.id {
            displayedReport = candidate
        } else {
            let hasMetMinimumDuration = displayStartDate.map {
                now.timeIntervalSince($0) >= Self.minimumDisplayDuration
            } ?? true
            let canReplace = displayedReport == nil
                || refreshedDisplayedReport == nil
                || refreshedDisplayedReport?.isCompleted == true
                || candidate?.isUserRequested == true
                || hasMetMinimumDuration
            if canReplace {
                displayedReport = candidate
                displayStartDate = candidate == nil ? nil : now
            } else {
                displayedReport = refreshedDisplayedReport
                if let displayStartDate {
                    nextUpdateDate = Self.earlier(
                        nextUpdateDate,
                        displayStartDate.addingTimeInterval(Self.minimumDisplayDuration)
                    )
                }
            }
        }

        let activityCount: Int
        if let displayedReport {
            let isDisplayedReportRunning = snapshot.runningReports.contains { $0.id == displayedReport.id }
            activityCount = snapshot.runningReports.count + (isDisplayedReportRunning ? 0 : 1)
        } else {
            activityCount = 0
        }

        return Selection(
            report: displayedReport,
            activityCount: activityCount,
            nextUpdateDate: nextUpdateDate
        )
    }

    public static func nextReport(
        in snapshot: ActivityReportsSnapshot<Category>,
        now: Date
    ) -> ActivityReport<Category>? {
        if let userRequestedReport = snapshot.runningReports.first(where: \.isUserRequested) {
            return userRequestedReport
        }
        // Running reports are sorted newest first, so the last eligible one is the oldest.
        if let backgroundReport = snapshot.runningReports.last(where: { hasMetDisplayDelay($0, now: now) }) {
            return backgroundReport
        }
        return snapshot.lastCompletedReport
    }

    private static func hasMetDisplayDelay(_ report: ActivityReport<Category>, now: Date) -> Bool {
        report.isUserRequested || now.timeIntervalSince(report.startDate) >= backgroundDisplayDelay
    }

    private static func nextDisplayDelayEnd(
        in snapshot: ActivityReportsSnapshot<Category>,
        now: Date
    ) -> Date? {
        snapshot.runningReports
            .filter { !hasMetDisplayDelay($0, now: now) }
            .map { $0.startDate.addingTimeInterval(backgroundDisplayDelay) }
            .min()
    }

    private static func earlier(_ first: Date?, _ second: Date) -> Date {
        guard let first else { return second }
        return min(first, second)
    }
}
