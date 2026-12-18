import Testing
import Foundation
import FocusCore
import FocusData
@testable import FocusBar

/// today-worklog T9 (AC-05, AC-09, AC-10, AC-12, AC-13): `TodayModel.copy()` — what it writes, when
/// it writes nothing, and what it tells the Engineer about the write.
///
/// Where a case needs "the store changed behind the model's back" the `ScriptedWorklogStore`'s day is
/// edited directly, WITHOUT advancing `storeRevision`: the model's follow-the-store refresh then
/// cannot be what updated it, so a changed copy proves `copy()` read afresh. Where a case needs a
/// day to be a particular day (midnight) a real `WorklogStore` is used, because the scripted one
/// returns its day whatever interval it is asked for.
///
/// The pasteboard is always a `RecordingPasteboard`; no case touches `NSPasteboard`.
@MainActor
@Suite("TodayModel — copy (AC-05, AC-09, AC-10, AC-12, AC-13)", .timeLimit(.minutes(1)))
struct TodayModelCopyTests {

    private var confirmation: Duration { TodayModel.copyConfirmationDuration }

    private func mixedRig() async throws -> TodayModelRig {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        try #require(await rig.showAndWaitForLoad(), "sanity: the first load never landed")
        return rig
    }

    /// A moment on the 18th, the day after `WorklogFixtures`' day, in its zone.
    private func nextDay(hour: Int, minute: Int) -> Date {
        WorklogFixtures.calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: hour, minute: minute))!
    }

    /// Ends a case that left a confirmation wait pending, so no task outlives it.
    private func finish(_ rig: TodayModelRig, _ copying: Task<Void, Never>) async {
        rig.model.hide()
        await copying.value
    }

    // MARK: Accepted write

    @Test("copy on a loaded mixed day writes exactly the worklog text once and confirms")
    func copyWritesTheMixedDayOnce() async throws {
        let rig = try await mixedRig()

        let copying = rig.startCopy()
        #expect(await eventually { rig.model.copyStatus == .copied }, "the confirmation never appeared")

        #expect(rig.pasteboard.strings == [WorklogFixtures.mixedDayMarkdown])
        await finish(rig, copying)
    }

    @Test("the confirmation clears after exactly the confirmation duration on the injected sleeper")
    func confirmationClearsOnTheSleeper() async throws {
        let rig = try await mixedRig()

        let copying = rig.startCopy()
        #expect(await eventually { rig.model.copyStatus == .copied })
        #expect(await eventually { rig.sleeper.pendingCount(duration: confirmation) == 1 },
                "the model never asked the sleeper for the confirmation duration")
        #expect(confirmation == .seconds(2), "the spec's two seconds")
        #expect(rig.model.copyStatus == .copied, "still confirmed until the sleeper returns")

        rig.sleeper.fireNext(duration: confirmation)

        #expect(await eventually { rig.model.copyStatus == .idle }, "the confirmation never cleared")
        await finish(rig, copying)
    }

    @Test("a second copy while the first confirmation is pending keeps the confirmation until the latest copy's wait is over")
    func newerCopySupersedesTheOlderConfirmationTimer() async throws {
        let rig = try await mixedRig()

        let first = rig.startCopy()
        #expect(await eventually { rig.pasteboard.strings.count == 1 })
        let second = rig.startCopy()
        #expect(await eventually { rig.pasteboard.strings.count == 2 })
        #expect(await eventually { rig.model.copyStatus == .copied })
        #expect(await eventually { rig.sleeper.requested.filter { $0 == confirmation }.count == 2 })

        // Release the OLDEST confirmation wait. Whether the model cancelled it when the newer copy
        // arrived (nothing left to fire) or kept it and ignores it (one still pending), the older
        // copy's wait ending must not clear the newer copy's confirmation while that is still pending.
        rig.sleeper.fireNext(duration: confirmation)
        await rig.settle()
        if rig.sleeper.pendingCount(duration: confirmation) > 0 {
            #expect(rig.model.copyStatus == .copied, "an older copy's timer cleared a newer copy's confirmation")
        }

        while rig.sleeper.pendingCount(duration: confirmation) > 0 {
            rig.sleeper.fireNext(duration: confirmation)
        }
        #expect(await eventually { rig.model.copyStatus == .idle }, "the confirmation never cleared")
        rig.model.hide()
        await first.value
        await second.value
    }

    // MARK: Refused write

    @Test("a refused write shows the failure, asks for no confirmation, and keeps the failure until the next copy or hide")
    func refusedWriteFailsUntilNextCopyOrHide() async throws {
        let rig = try await mixedRig()
        rig.pasteboard.accepts = false

        let refused = rig.startCopy()
        #expect(await eventually { rig.model.copyStatus == .failed }, "the failure never appeared")
        #expect(rig.pasteboard.strings == [WorklogFixtures.mixedDayMarkdown], "the write was attempted once")
        #expect(!rig.sleeper.requested.contains(confirmation), "a refused write must not start a confirmation")

        rig.sleeper.fireAll()
        await rig.settle()
        #expect(rig.model.copyStatus == .failed, "no sleeper may clear a failure")

        rig.pasteboard.accepts = true
        let retried = rig.startCopy()
        #expect(await eventually { rig.model.copyStatus == .copied }, "the next copy must replace the failure")

        rig.pasteboard.accepts = false
        let refusedAgain = rig.startCopy()
        #expect(await eventually { rig.model.copyStatus == .failed })
        rig.model.hide()
        #expect(rig.model.copyStatus == .idle, "hide clears the failure")
        await refused.value
        await retried.value
        await refusedAgain.value
    }

    // MARK: Nothing to copy

    @Test("copy on an empty day writes nothing and leaves the status idle")
    func copyOnAnEmptyDayWritesNothing() async throws {
        let rig = try TodayModelRig(.scripted)
        try #require(await rig.showAndWaitForLoad())

        await rig.startCopy().value

        #expect(rig.pasteboard.strings.isEmpty)
        #expect(rig.model.copyStatus == .idle)
        #expect(rig.model.state.loadedDay?.isEmpty == true)
    }

    @Test("copy after the read starts failing writes nothing and moves a loaded day to failed")
    func copyAfterAReadFailureWritesNothing() async throws {
        let rig = try await mixedRig()
        rig.scripted.readError = WorklogTestFailure()

        await rig.startCopy().value

        #expect(rig.pasteboard.strings.isEmpty)
        #expect(rig.model.state == .failed, "the stale day must not stay on screen as if current")
        #expect(rig.model.copyStatus == .idle)
        #expect(rig.model.canCopy == false)
    }

    @Test("copy after the preference read starts failing writes nothing and moves a loaded day to failed")
    func copyAfterAPreferenceReadFailureWritesNothing() async throws {
        let rig = try await mixedRig()
        rig.scripted.loadError = WorklogTestFailure()

        await rig.startCopy().value

        #expect(rig.pasteboard.strings.isEmpty, "a worklog under a guessed overtime setting must not reach the clipboard")
        #expect(rig.model.state == .failed, "the stale day must not stay on screen as if current")
        #expect(rig.model.copyStatus == .idle)
        #expect(rig.model.canCopy == false)
    }

    @Test("copy when the day was emptied behind the model's back writes nothing and shows the empty day")
    func copyWhenTheDayBecameEmptyWritesNothing() async throws {
        let rig = try await mixedRig()
        rig.scripted.dayRead = WorklogDayRead(entries: [], damagedCount: 0)

        await rig.startCopy().value

        #expect(rig.pasteboard.strings.isEmpty)
        #expect(rig.model.state.loadedDay?.isEmpty == true)
        #expect(rig.model.copyStatus == .idle)
    }

    // MARK: Copy reads afresh

    @Test("copy reads the store again first: a note added behind the model's back is in the text")
    func copyReadsAfresh() async throws {
        let rig = try await mixedRig()
        let readsBefore = rig.scripted.readCalls
        let withNewNote = WorklogFixtures.mixedDay.map { entry in
            entry.id == WorklogFixtures.mixedDay[2].id
                ? WorklogFixtures.entry(
                    id: entry.id, recordedAt: entry.recordedAt, plannedSeconds: 25 * 60,
                    actualSeconds: 12 * 60, overtimeSeconds: 0, title: nil, note: "added after the load")
                : entry
        }
        rig.scripted.dayRead = WorklogDayRead(entries: withNewNote, damagedCount: 0)

        let copying = rig.startCopy()
        #expect(await eventually { rig.model.copyStatus == .copied })

        let copied = try #require(rig.pasteboard.strings.first)
        #expect(copied.contains("- 14:02 · 12m — Untitled — added after the load"), "copied: \(copied)")
        #expect(rig.scripted.readCalls > readsBefore, "copy must read before it writes")
        #expect(rig.model.state.loadedDay?.lines[2].note == "added after the load", "the fresh read is applied to state too")
        await finish(rig, copying)
    }

    @Test("copy reads the overtime preference afresh: switched off behind the model's back, the text says not included")
    func copyReadsThePreferenceAfresh() async throws {
        let rig = try await mixedRig()
        try #require(rig.model.state.loadedDay?.summary.overtimeCountsAsFocus == true, "sanity: loaded with the setting on")
        rig.scripted.preference = false

        let copying = rig.startCopy()
        #expect(await eventually { rig.model.copyStatus == .copied })

        #expect(rig.pasteboard.strings == [WorklogFixtures.mixedDayMarkdownSettingOff])
        await finish(rig, copying)
    }

    @Test("the incomplete statement line is in the copied text when the day is incomplete")
    func incompleteDayCopiesItsStatement() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 1)
        try #require(await rig.showAndWaitForLoad())

        let copying = rig.startCopy()
        #expect(await eventually { rig.model.copyStatus == .copied })

        #expect(rig.pasteboard.strings == [WorklogFixtures.mixedDayMarkdownIncomplete])
        await finish(rig, copying)
    }

    // MARK: The clock moved past midnight between load and copy (real store: which day is the point)

    @Test("clock past midnight, yesterday's sessions only: nothing is written and the new, empty day is shown")
    func pastMidnightWithOnlyYesterdayWritesNothing() async throws {
        let rig = try TodayModelRig(.real)
        let container = try #require(rig.container)
        try seedFocusRow(in: container, title: "Yesterday work", completedAt: WorklogFixtures.at(hour: 10, minute: 25))
        try #require(await rig.showAndWaitForLoad())
        try #require(rig.model.state.loadedDay?.lines.count == 1, "sanity: yesterday's session is shown")

        rig.clock.set(nextDay(hour: 0, minute: 30))
        await rig.startCopy().value

        #expect(rig.pasteboard.strings.isEmpty)
        #expect(rig.model.copyStatus == .idle)
        let newStart = nextDay(hour: 0, minute: 0)
        #expect(rig.model.state == .loaded(WorklogAggregator.day(
            entries: [], dayStart: newStart, overtimeCountsAsFocus: true, isIncomplete: false)))
    }

    @Test("clock past midnight, a session in the new day: the text is headed with the new date and has none of yesterday's lines")
    func pastMidnightCopiesTheNewDay() async throws {
        let rig = try TodayModelRig(.real)
        let container = try #require(rig.container)
        try seedFocusRow(in: container, title: "Yesterday work", completedAt: WorklogFixtures.at(hour: 10, minute: 25))
        try seedFocusRow(in: container, title: "Today work", completedAt: nextDay(hour: 0, minute: 10))
        try #require(await rig.showAndWaitForLoad())

        rig.clock.set(nextDay(hour: 0, minute: 30))
        let copying = rig.startCopy()
        #expect(await eventually { rig.model.copyStatus == .copied })

        let copied = try #require(rig.pasteboard.strings.first)
        #expect(copied.hasPrefix("## Worklog — 2026-12-18\n"), "copied: \(copied)")
        #expect(copied.contains("- 00:10 · "), "copied: \(copied)")
        #expect(copied.contains("Today work"))
        #expect(!copied.contains("Yesterday work"), "yesterday's line leaked into the new day's text")
        #expect(!copied.contains("2026-12-17"))
        await finish(rig, copying)
    }

    // MARK: Determinism

    @Test("two copies of an unchanged day write identical strings")
    func twoCopiesAreIdentical() async throws {
        let rig = try await mixedRig()

        let first = rig.startCopy()
        #expect(await eventually { rig.pasteboard.strings.count == 1 })
        let second = rig.startCopy()
        #expect(await eventually { rig.pasteboard.strings.count == 2 })

        #expect(rig.pasteboard.strings[0] == rig.pasteboard.strings[1])
        #expect(rig.pasteboard.strings[0] == WorklogFixtures.mixedDayMarkdown)
        rig.model.hide()
        await first.value
        await second.value
    }

    @Test("a string copied earlier is unchanged when a note is attached and the day is copied again")
    func earlierCopyIsUnchangedByALaterNote() async throws {
        let rig = try TodayModelRig(.real)
        let container = try #require(rig.container)
        let id = try seedFocusRow(in: container, title: "Review PR 482", completedAt: WorklogFixtures.at(hour: 10, minute: 25))
        try #require(await rig.showAndWaitForLoad())

        let first = rig.startCopy()
        #expect(await eventually { rig.pasteboard.strings.count == 1 })
        let firstText = try #require(rig.pasteboard.strings.first)
        #expect(!firstText.contains("merged after two fixes"), "sanity: no note yet")

        let outcome = await rig.coordinator.attachNote("merged after two fixes", to: id)
        try #require(outcome == .saved, "sanity: the note saved")
        let second = rig.startCopy()
        #expect(await eventually { rig.pasteboard.strings.count == 2 })

        #expect(rig.pasteboard.strings[0] == firstText, "the earlier copy changed")
        #expect(rig.pasteboard.strings[1].contains("merged after two fixes"))
        #expect(rig.pasteboard.strings[0] != rig.pasteboard.strings[1])
        rig.model.hide()
        await first.value
        await second.value
    }

    // MARK: Nothing but copy() writes

    @Test("show, refresh on a store change, the day-boundary wait, a notification, a preference change and hide never write to the pasteboard")
    func onlyCopyWritesToThePasteboard() async throws {
        let rig = try await mixedRig()

        let readsBeforeChange = rig.scripted.readCalls
        await rig.coordinator.saveOvertimeCountsAsFocus(false)
        #expect(await eventually { rig.scripted.readCalls > readsBeforeChange }, "sanity: the store change was followed")
        let readsBeforeBoundary = rig.scripted.readCalls
        // The boundary wait is parked by a task `show()` started; nothing above waits for it.
        // `fireAll()` with nothing parked resumes nothing, and the sanity check below would then
        // fail for a reason that has nothing to do with the pasteboard (the same race that failed
        // `TodayViewTests.clickDrivesTheConfirmation` on the CI runner).
        try #require(await eventually { rig.sleeper.pendingCount >= 1 }, "the boundary wait was never parked")
        rig.sleeper.fireAll()
        #expect(await eventually { rig.scripted.readCalls > readsBeforeBoundary }, "sanity: the boundary re-read happened")
        let readsBeforeNotice = rig.scripted.readCalls
        rig.notifications.post(name: .NSCalendarDayChanged, object: nil)
        #expect(await eventually { rig.scripted.readCalls > readsBeforeNotice }, "sanity: the notice re-read happened")
        rig.model.hide()
        await rig.settle()

        #expect(rig.pasteboard.strings.isEmpty)
    }
}
