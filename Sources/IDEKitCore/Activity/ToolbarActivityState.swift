import Foundation
import os

/// One piece of an activity's text, modeled after Xcode's `IDEActivityReportStringSegment`: when
/// room runs short, whole segments with the highest `priority` numbers are dropped first before any
/// remaining text is truncated.
public struct ActivityTextSegment: Hashable, Sendable {
    /// Separator placed between this segment and the following segment when another segment remains.
    public enum Separator: Hashable, Sendable {
        /// Primary separator between activity clauses (` │ ` in capsule, ` • ` in window title).
        case primary
        case space
    }

    public var text: String

    /// Lower numbers survive longer when segments are dropped for width.
    public var priority: Int

    /// Rendered bold in the toolbar capsule (for example, `"Ready"` or run outcomes).
    public var isEmphasized: Bool

    public var separator: Separator?

    public init(
        _ text: String,
        priority: Int,
        isEmphasized: Bool = false,
        separator: Separator? = nil
    ) {
        self.text = text
        self.priority = priority
        self.isEmphasized = isEmphasized
        self.separator = separator
    }
}

public extension Array where Element == ActivityTextSegment {
    /// Returns candidate segment sequences ordered longest first, dropping the last segment of the
    /// highest priority number at each step until a single segment remains.
    func versionsDroppingSegmentsByPriority() -> [[ActivityTextSegment]] {
        guard !isEmpty else { return [[]] }
        var versions: [[ActivityTextSegment]] = [self]
        var remaining = self
        while remaining.count > 1 {
            let highestPriority = remaining.map(\.priority).max() ?? 0
            guard let dropIndex = remaining.lastIndex(where: { $0.priority == highestPriority }) else { break }
            remaining.remove(at: dropIndex)
            versions.append(remaining)
        }
        return versions
    }

    /// Joins segments into one plain string using `primarySeparator` for `.primary` separators.
    func plainText(primarySeparator: String) -> String {
        var result = ""
        for (index, segment) in enumerated() {
            result += segment.text
            guard index < count - 1, let separator = segment.separator else { continue }
            switch separator {
            case .primary:
                result += primarySeparator
            case .space:
                result += " "
            }
        }
        return result
    }
}

/// Unified value-type model driving both the toolbar activity capsule (< macOS 27) and the window
/// title progress indicator (macOS 27+).
public struct ToolbarActivityState: Hashable, Sendable {
    /// Progress displayed by the activity indicator.
    public enum Progress: Hashable, Sendable {
        /// Whole percent done, `0...100`.
        case determinate(percent: Int)
        /// Work is active with unknown completion fraction.
        case indeterminate
    }

    /// Identifier of the displayed report, or `nil` while idle. Changing this signals a distinct
    /// activity transition.
    public var reportIdentifier: UUID?

    /// Whether the displayed report has completed (text describes its outcome).
    public var isCompleted: Bool

    public var segments: [ActivityTextSegment]

    /// `nil` while idle or once completed.
    public var progress: Progress?

    /// Number of running reports plus the displayed report if not running; `0` while idle.
    public var activityCount: Int

    public init(
        reportIdentifier: UUID?,
        isCompleted: Bool,
        segments: [ActivityTextSegment],
        progress: Progress?,
        activityCount: Int
    ) {
        self.reportIdentifier = reportIdentifier
        self.isCompleted = isCompleted
        self.segments = segments
        self.progress = progress
        self.activityCount = activityCount
    }

    /// Whether a report is shown and still running.
    public var isRunning: Bool {
        reportIdentifier != nil && !isCompleted
    }
}

public extension ToolbarActivityState {
    /// Builds an idle state (`<sourceName>: Ready │ <relativeDate>`), dropping the timestamp first.
    static func idle(sourceName: String, readyDate: Date) -> ToolbarActivityState {
        ToolbarActivityState(
            reportIdentifier: nil,
            isCompleted: false,
            segments: [
                ActivityTextSegment("\(sourceName): ", priority: 1),
                ActivityTextSegment("Ready", priority: 1, isEmphasized: true, separator: .primary),
                ActivityTextSegment(ActivityTextFormatting.dateText(readyDate), priority: 3),
            ],
            progress: nil,
            activityCount: 0
        )
    }

    /// Builds a toolbar state for a selector's `Selection` using `Category`'s textual descriptions.
    static func make<Category: ActivityCategoryDescribing>(
        for selection: ActivityReportSelector<Category>.Selection,
        sourceName: String,
        readyDate: Date
    ) -> ToolbarActivityState {
        guard let report = selection.report else {
            return .idle(sourceName: sourceName, readyDate: readyDate)
        }
        guard let completion = report.completion else {
            let progress: Progress = report.fractionCompleted.map {
                .determinate(percent: ActivityTextFormatting.percent(of: $0))
            } ?? .indeterminate
            return ToolbarActivityState(
                reportIdentifier: report.id,
                isCompleted: false,
                segments: ActivityTextFormatting.runningSegments(for: report),
                progress: progress,
                activityCount: selection.activityCount
            )
        }
        return ToolbarActivityState(
            reportIdentifier: report.id,
            isCompleted: true,
            segments: ActivityTextFormatting.completedSegments(for: report.kind, completion: completion),
            progress: nil,
            activityCount: selection.activityCount
        )
    }
}

/// Helpers for formatting activity reports into priority-ordered `ActivityTextSegment` arrays.
public enum ActivityTextFormatting {
    /// Formats a running report as `<runningTitle> │ <finished> of <total> <noun>`, preserving the
    /// count segment longest when width narrows.
    public static func runningSegments<Category: ActivityCategoryDescribing>(
        for report: ActivityReport<Category>
    ) -> [ActivityTextSegment] {
        let title = report.kind.runningTitle
        guard report.totalCount > 0 else {
            return [ActivityTextSegment(title, priority: 1)]
        }
        let noun = report.kind.itemNoun(forCount: report.totalCount)
        return [
            ActivityTextSegment(title, priority: 2, separator: .primary),
            ActivityTextSegment("\(report.finishedCount) of \(report.totalCount) \(noun)", priority: 1),
        ]
    }

    /// Formats a completed report as `<subject> <outcome> │ <relativeDate>`.
    public static func completedSegments<Category: ActivityCategoryDescribing>(
        for kind: Category,
        completion: ActivityReport<Category>.Completion
    ) -> [ActivityTextSegment] {
        [
            ActivityTextSegment(kind.subject, priority: 2, separator: .space),
            ActivityTextSegment(kind.outcomeText(for: completion.outcome), priority: 1, isEmphasized: true, separator: .primary),
            ActivityTextSegment(dateText(completion.date), priority: 3),
        ]
    }

    /// Floors `fractionCompleted` clamped to `0...1` into an integer percentage `0...100`
    /// (treating `NaN` safely as `0`).
    public static func percent(of fractionCompleted: Double) -> Int {
        guard !fractionCompleted.isNaN else { return 0 }
        return Int((min(max(fractionCompleted, 0), 1) * 100).rounded(.down))
    }

    /// Formats `date` using short relative date + short time formatting (for example, `"Today at 19:33"`).
    public static func dateText(_ date: Date) -> String {
        relativeDateFormatterLock.withLockUnchecked { formatter in
            formatter.string(from: date)
        }
    }

    private static let relativeDateFormatterLock: OSAllocatedUnfairLock<DateFormatter> = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return OSAllocatedUnfairLock(uncheckedState: formatter)
    }()
}
