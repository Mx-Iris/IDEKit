import Foundation
import IDEKitCore
import Testing

private enum SampleActivityCategory: ActivityCategoryDescribing {
    case indexing
    case crossReferences

    var runningTitle: String {
        switch self {
        case .indexing: "Indexing"
        case .crossReferences: "Preparing Cross References"
        }
    }

    var subject: String {
        switch self {
        case .indexing: "Indexing"
        case .crossReferences: "Cross References"
        }
    }

    func itemNoun(forCount count: Int) -> String {
        count == 1 ? "image" : "images"
    }

    func outcomeText(for outcome: ActivityOutcome) -> String {
        switch (outcome, self) {
        case (.succeeded, .indexing): "Succeeded"
        case (.succeeded, .crossReferences): "Prepared"
        case (.failed, _): "Failed"
        case (.cancelled, _): "Cancelled"
        }
    }
}

@Suite("Activity Scheduling and ToolbarActivityState")
struct ActivitySchedulingTests {
    @Test("ActivityRunTracker tracks active runs, vanished items, and outcome precedence")
    func runTrackerLifecycle() throws {
        let baseDate = Date(timeIntervalSinceReferenceDate: 1_000)
        var tracker = ActivityRunTracker<SampleActivityCategory>(kind: .indexing)

        // Pre-finished items never start a run.
        let idleResult = tracker.update(
            items: [ActivityWorkItem(identifier: "Old", state: .succeeded)],
            now: baseDate
        )
        #expect(idleResult == nil)
        #expect(tracker.currentReport == nil)

        // Starting with active items ignores unrelated already-finished items.
        let startResult = tracker.update(
            items: [
                ActivityWorkItem(identifier: "Old", state: .succeeded),
                ActivityWorkItem(identifier: "A", state: .running(fractionCompleted: 0.5)),
                ActivityWorkItem(identifier: "B", state: .waiting, isUserRequested: true),
                ActivityWorkItem(identifier: "C", state: .running(fractionCompleted: 0.25)),
            ],
            now: baseDate
        )
        #expect(startResult == nil)
        let activeReport = try #require(tracker.currentReport)
        #expect(activeReport.totalCount == 3)
        #expect(activeReport.finishedCount == 0)
        #expect(activeReport.isUserRequested)
        #expect(activeReport.fractionCompleted == 0.25)
        #expect(!tracker.isInCurrentRun("Old"))
        #expect(tracker.isInCurrentRun("A"))
        #expect(tracker.isInCurrentRun("C"))

        // Vanishing item B becomes .ended; A fails while active participant C cancels -> .failed wins over .cancelled.
        let finishResult = tracker.update(
            items: [
                ActivityWorkItem(identifier: "A", state: .failed),
                ActivityWorkItem(identifier: "C", state: .cancelled),
            ],
            now: baseDate.addingTimeInterval(5)
        )
        let completedReport = try #require(finishResult)
        #expect(completedReport.completion?.outcome == .failed)
        #expect(completedReport.totalCount == 3)
        #expect(completedReport.finishedCount == 3)
        #expect(completedReport.fractionCompleted == 1)
        #expect(tracker.currentReport == nil)

        // Second run verifies .cancelled wins over .succeeded.
        _ = tracker.update(
            items: [
                ActivityWorkItem(identifier: "D", state: .running(fractionCompleted: 0.5)),
                ActivityWorkItem(identifier: "E", state: .waiting),
            ],
            now: baseDate.addingTimeInterval(10)
        )
        let cancelledResult = tracker.update(
            items: [
                ActivityWorkItem(identifier: "D", state: .succeeded),
                ActivityWorkItem(identifier: "E", state: .cancelled),
            ],
            now: baseDate.addingTimeInterval(12)
        )
        let cancelledRun = try #require(cancelledResult)
        #expect(cancelledRun.completion?.outcome == .cancelled)
    }

    @Test("Activity work item fraction and tracker sanitize NaN and infinite progress safely")
    func activityProgressSanitizesNonFiniteValues() throws {
        #expect(ActivityWorkItem.State.running(fractionCompleted: .nan).fractionCompleted == 0)
        #expect(ActivityWorkItem.State.running(fractionCompleted: -.infinity).fractionCompleted == 0)
        #expect(ActivityWorkItem.State.running(fractionCompleted: .infinity).fractionCompleted == 1)

        var tracker = ActivityRunTracker<SampleActivityCategory>(kind: .indexing)
        let now = Date(timeIntervalSinceReferenceDate: 1_500)
        _ = tracker.update(
            items: [
                ActivityWorkItem(identifier: "NaNItem", state: .running(fractionCompleted: .nan)),
                ActivityWorkItem(identifier: "HalfItem", state: .running(fractionCompleted: 0.5)),
            ],
            now: now
        )
        let report = try #require(tracker.currentReport)
        #expect(report.fractionCompleted == 0.25)

        // ActivityTextFormatting.percent(of:) must never trap on NaN or infinities.
        #expect(ActivityTextFormatting.percent(of: .nan) == 0)
        #expect(ActivityTextFormatting.percent(of: -.infinity) == 0)
        #expect(ActivityTextFormatting.percent(of: .infinity) == 100)
        #expect(ActivityTextFormatting.percent(of: -0.25) == 0)
        #expect(ActivityTextFormatting.percent(of: 1.75) == 100)
    }

    @Test("ActivityReportSelector enforces 4s background delay, 3s dwell, and user-requested priority")
    func selectorTimingRules() {
        let baseDate = Date(timeIntervalSinceReferenceDate: 2_000)
        var selector = ActivityReportSelector<SampleActivityCategory>()

        let firstBackground = ActivityReport<SampleActivityCategory>(
            kind: .indexing,
            startDate: baseDate,
            isUserRequested: false,
            finishedCount: 1,
            totalCount: 4,
            fractionCompleted: 0.25
        )
        let snapshotAtZero = ActivityReportsSnapshot(runningReports: [firstBackground])

        // Before 4s delay: nothing shown, nextUpdateDate set at t+4s.
        let initialSelection = selector.update(with: snapshotAtZero, now: baseDate.addingTimeInterval(1))
        #expect(initialSelection.report == nil)
        #expect(initialSelection.activityCount == 0)
        #expect(initialSelection.nextUpdateDate == baseDate.addingTimeInterval(4))

        // At t+4s: background report appears.
        let shownSelection = selector.update(with: snapshotAtZero, now: baseDate.addingTimeInterval(4))
        #expect(shownSelection.report?.id == firstBackground.id)
        #expect(shownSelection.activityCount == 1)

        // Older second background report eligible at t+5s cannot preempt before 3s dwell (t+7s).
        let olderBackground = ActivityReport<SampleActivityCategory>(
            kind: .crossReferences,
            startDate: baseDate.addingTimeInterval(-1),
            isUserRequested: false
        )
        let twoBackgroundSnapshot = ActivityReportsSnapshot(runningReports: [firstBackground, olderBackground])
        let dwellingSelection = selector.update(with: twoBackgroundSnapshot, now: baseDate.addingTimeInterval(5))
        #expect(dwellingSelection.report?.id == firstBackground.id)
        #expect(dwellingSelection.activityCount == 2)
        #expect(dwellingSelection.nextUpdateDate == baseDate.addingTimeInterval(7))

        // User-requested run preempts immediately without waiting for dwell or delay.
        let urgentReport = ActivityReport<SampleActivityCategory>(
            kind: .crossReferences,
            startDate: baseDate.addingTimeInterval(5.5),
            isUserRequested: true
        )
        let urgentSnapshot = ActivityReportsSnapshot(runningReports: [urgentReport, firstBackground, olderBackground])
        let urgentSelection = selector.update(with: urgentSnapshot, now: baseDate.addingTimeInterval(5.5))
        #expect(urgentSelection.report?.id == urgentReport.id)
        #expect(urgentSelection.activityCount == 3)
    }

    @Test("ToolbarActivityState merges running/completed formatting and drops segments by priority")
    func toolbarActivityStateFormattingAndDropping() {
        let now = Date(timeIntervalSinceReferenceDate: 3_000)
        let report = ActivityReport<SampleActivityCategory>(
            kind: .indexing,
            startDate: now,
            finishedCount: 3,
            totalCount: 10,
            fractionCompleted: 0.349
        )
        let selection = ActivityReportSelector<SampleActivityCategory>.Selection(
            report: report,
            activityCount: 2,
            nextUpdateDate: nil
        )
        let runningState = ToolbarActivityState.make(for: selection, sourceName: "My Mac", readyDate: now)
        #expect(runningState.isRunning)
        #expect(runningState.progress == .determinate(percent: 34))
        #expect(runningState.activityCount == 2)
        #expect(runningState.segments.plainText(primarySeparator: " │ ") == "Indexing │ 3 of 10 images")

        let droppedVersions = runningState.segments.versionsDroppingSegmentsByPriority()
        #expect(droppedVersions.count == 2)
        #expect(droppedVersions[1].plainText(primarySeparator: " │ ") == "3 of 10 images")

        let idleState = ToolbarActivityState.idle(sourceName: "My Mac", readyDate: now)
        #expect(!idleState.isRunning)
        #expect(idleState.reportIdentifier == nil)
        #expect(idleState.segments.versionsDroppingSegmentsByPriority().count == 3)
    }
}
