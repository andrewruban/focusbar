import Testing
import Foundation
import FocusCore
import FocusData
@testable import FocusBar

/// today-worklog T10 (AC-04, AC-05, AC-08, AC-16; ADR-0003): a shown `TodayModel` follows the store
/// and the day boundary, and a hidden one does neither.
///
/// Two kinds of case. Those about WHAT shows up after a write use a real `WorklogStore` and drive
/// the write through the real controller / coordinator, so the whole chain from the write to the
/// model's `state` is exercised. Those about reads — how many, in which order, which interval, a
/// slow one — use a `ScriptedWorklogStore`, which can count and park a read.
///
/// Negative assertions ("no read after hide") wait a fixed grace period (`TodayModelRig.settle`):
/// they show that nothing happened in that window, which is all an absence can show.
@MainActor
@Suite("TodayModel — live refresh and the day boundary (AC-04, AC-05, AC-08, AC-16)", .timeLimit(.minutes(1)))
struct TodayModelRefreshTests {

    private func nextDay(hour: Int, minute: Int, second: Int = 0) -> Date {
        WorklogFixtures.calendar.date(
            from: DateComponents(year: 2026, month: 12, day: 18, hour: hour, minute: minute, second: second))!
    }

    /// Advances `storeRevision` without changing what the scripted store holds: a preference write
    /// of the value it already has.
    private func bumpRevision(_ rig: TodayModelRig) async {
        await rig.coordinator.saveOvertimeCountsAsFocus(rig.scripted.preference)
    }

    private func lineCount(_ rig: TodayModelRig) -> Int? { rig.model.state.loadedDay?.lines.count }

    // MARK: What shows up after a write (real store)

    @Test("a focus completed through the controller appears without a new show()")
    func completedFocusAppears() async throws {
        let rig = try TodayModelRig(.real)
        try #require(await rig.showAndWaitForLoad())
        try #require(lineCount(rig) == 0, "sanity: an empty day to start with")

        await rig.completeOneFocus(title: "write the report")

        // The one-second bound is the spec's (AC-04), not the helper's default.
        #expect(await eventually(timeout: .seconds(1)) { lineCount(rig) == 1 }, "the completed focus never appeared; state = \(rig.model.state)")
        #expect(rig.model.state.loadedDay?.lines.first?.title == "write the report")
        #expect(rig.model.canCopy == true)
    }

    @Test("while a focus is running nothing changes and nothing is read")
    func runningFocusChangesNothing() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        try #require(await rig.showAndWaitForLoad())
        let stateBefore = rig.model.state
        let readsBefore = rig.scripted.readCalls

        await rig.startFocus(title: "in progress")
        rig.controller.pause()
        await rig.coordinator.drainPendingOperations()
        rig.controller.resume()
        await rig.coordinator.drainPendingOperations()
        await rig.settle()

        #expect(rig.model.state == stateBefore)
        #expect(rig.scripted.readCalls == readsBefore, "a start, pause and resume store a snapshot only")
    }

    @Test("a note saved through the coordinator appears on its line")
    func savedNoteAppears() async throws {
        let rig = try TodayModelRig(.real)
        let container = try #require(rig.container)
        let id = try seedFocusRow(in: container, title: "Review PR 482", completedAt: WorklogFixtures.at(hour: 10, minute: 25))
        try #require(await rig.showAndWaitForLoad())
        try #require(rig.model.state.loadedDay?.lines.first?.note == nil, "sanity: no note yet")

        let outcome = await rig.coordinator.attachNote("merged after two fixes", to: id)

        try #require(outcome == .saved, "sanity: the note saved")
        // The one-second bound is the spec's (AC-08), not the helper's default.
        #expect(await eventually(timeout: .seconds(1)) { rig.model.state.loadedDay?.lines.first?.note == "merged after two fixes" },
                "the note never appeared; state = \(rig.model.state)")
    }

    @Test("an inherited intent written onto a chained focus's record appears on its line")
    func inheritedTitleAppears() async throws {
        let rig = try TodayModelRig(.real)
        try #require(await rig.showAndWaitForLoad())
        await rig.completeOneFocus(title: "write the report")
        await rig.startNext()          // the break
        await rig.finishRunningPhase()
        await rig.startNext()          // the chained focus: its record carries no title, the intent is inherited

        await rig.finishRunningPhase() // record lands, then the inherited title is written onto it

        // The one-second bound is the spec's (AC-04), not the helper's default.
        #expect(await eventually(timeout: .seconds(1)) { rig.model.state.loadedDay?.lines.map(\.title) == ["write the report", "write the report"] },
                "the inherited title never appeared; titles = \(String(describing: rig.model.state.loadedDay?.lines.map(\.title)))")
    }

    @Test("a saved overtime preference changes the focus figure")
    func savedPreferenceChangesTheFigures() async throws {
        let rig = try TodayModelRig(.real)
        let container = try #require(rig.container)
        try seedFocusRow(
            in: container, plannedSeconds: 25 * 60, actualSeconds: 35 * 60, overtimeSeconds: 10 * 60,
            title: "Draft the migration plan", completedAt: WorklogFixtures.at(hour: 11, minute: 10))
        try #require(await rig.showAndWaitForLoad())
        try #require(rig.model.state.loadedDay?.summary.focusMinutes == 35, "sanity: overtime counted")

        let saved = await rig.coordinator.saveOvertimeCountsAsFocus(false)

        try #require(saved, "sanity: the preference saved")
        #expect(await eventually { rig.model.state.loadedDay?.summary.focusMinutes == 25 },
                "the figure never changed; state = \(rig.model.state)")
        #expect(rig.model.state.loadedDay?.summary.overtimeCountsAsFocus == false)
        #expect(rig.model.state.loadedDay?.summary.overtimeMinutes == 10, "the overtime total itself does not change")
    }

    @Test("a completed focus whose record failed to save leaves no line and makes the day incomplete")
    func failedRecordMakesTheDayIncomplete() async throws {
        let rig = try TodayModelRig(.real)
        await rig.backed.setFailsRecordWrites(true)
        try #require(await rig.showAndWaitForLoad())
        try #require(rig.model.state.loadedDay?.isIncomplete == false, "sanity: complete before")

        await rig.completeOneFocus(title: "write the report")

        #expect(await eventually { rig.model.state.loadedDay?.isIncomplete == true },
                "the statement never appeared; state = \(rig.model.state)")
        #expect(rig.model.state.loadedDay?.isEmpty == true, "nothing was stored, so no line")
    }

    @Test("a visible day stays incomplete after the write-failure notice is dismissed and after a further reload (AC-13)")
    func dismissingTheNoticeKeepsTheStatement() async throws {
        let rig = try TodayModelRig(.scripted)
        try #require(await rig.showAndWaitForLoad())
        await rig.spy.setShouldThrowOnWrite(true)
        await rig.startFocus()          // snapshot write fails
        await rig.finishRunningPhase()  // record write fails: the notice is raised
        try #require(rig.coordinator.pendingNotice == .writeFailure, "sanity: the notice is raised")
        try #require(await eventually { rig.model.state.loadedDay?.isIncomplete == true },
                     "sanity: the statement shows; state = \(rig.model.state)")

        await rig.coordinator.dismissNotice()
        #expect(rig.coordinator.pendingNotice == nil)
        #expect(rig.model.state.loadedDay?.isIncomplete == true, "dismissing the banner removed the statement")

        // The further reload must be seen to have been APPLIED before the statement is checked: the
        // stored day is changed first, so "reloaded and still incomplete" cannot be confused with
        // "not reloaded yet" (review round 2).
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        await bumpRevision(rig)
        try #require(await eventually { rig.model.state.loadedDay?.lines.count == WorklogFixtures.mixedDay.count },
                     "sanity: the further reload was applied; state = \(rig.model.state)")
        #expect(rig.model.state.loadedDay?.isIncomplete == true, "a reload after the dismissal lost the statement")
    }

    @Test("a day on a store that is not durable stays incomplete after the history-unavailable notice is dismissed and after a reload (AC-13)")
    func dismissingTheNotDurableNoticeKeepsTheStatement() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.coordinator.markStoreNotDurable()
        try #require(rig.coordinator.pendingNotice == .historyUnavailable, "sanity: the notice is raised")
        try #require(await rig.showAndWaitForLoad())
        try #require(rig.model.state.loadedDay?.isIncomplete == true, "sanity: incomplete before")

        await rig.coordinator.dismissNotice()
        // A preference write is refused on a non-durable store and moves no revision, so the
        // further reload is a hide and a show.
        rig.model.hide()
        let reads = rig.scripted.readCalls
        rig.model.show()
        try #require(await eventually { rig.scripted.readCalls > reads && rig.model.state != .notLoaded },
                     "sanity: a further reload happened")

        #expect(rig.coordinator.pendingNotice == nil)
        #expect(rig.model.state.loadedDay?.isIncomplete == true)
    }

    // MARK: Failure on refresh

    @Test("a read that fails on refresh moves a loaded day to failed")
    func failedRefreshReplacesTheStaleDay() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        try #require(await rig.showAndWaitForLoad())
        try #require(rig.model.state.loadedDay != nil, "sanity: loaded")
        rig.scripted.readError = WorklogTestFailure()

        await bumpRevision(rig)

        #expect(await eventually { rig.model.state == .failed }, "the stale day stayed; state = \(rig.model.state)")
        #expect(rig.model.canCopy == false)
    }

    // MARK: Ordering

    @Test("two quick store changes end on the latest stored state")
    func twoQuickChangesEndOnTheLatest() async throws {
        let rig = try TodayModelRig(.scripted)
        try #require(await rig.showAndWaitForLoad())
        rig.scripted.dayRead = WorklogDayRead(entries: Array(WorklogFixtures.mixedDay.prefix(1)), damagedCount: 0)
        await bumpRevision(rig)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        await bumpRevision(rig)

        #expect(await eventually { lineCount(rig) == 5 }, "state = \(rig.model.state)")
        await rig.settle()
        #expect(lineCount(rig) == 5, "a late, older read overwrote the latest")
    }

    @Test("an older, slower read that finishes after a newer one does not overwrite it")
    func olderSlowReadDoesNotOverwrite() async throws {
        let rig = try TodayModelRig(.scripted)
        try #require(await rig.showAndWaitForLoad())
        // The first refresh's read starts while the store holds ONE session, and parks.
        rig.scripted.dayRead = WorklogDayRead(entries: Array(WorklogFixtures.mixedDay.prefix(1)), damagedCount: 0)
        rig.scripted.holdNextReads(1)
        await bumpRevision(rig)
        try #require(await eventually { rig.scripted.heldReadCount == 1 }, "the older read never started")
        // The second refresh starts after the store changed to FIVE, and finishes first.
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        await bumpRevision(rig)
        try #require(await eventually { lineCount(rig) == 5 }, "the newer read never landed; state = \(rig.model.state)")

        rig.scripted.releaseHeldRead()
        await rig.settle()

        #expect(lineCount(rig) == 5, "the older read's one-line day replaced the newer five-line day")
        rig.scripted.releaseAllHeldReads()
    }

    @Test("a refresh read that finishes after hide() is not applied")
    func refreshReadFinishingAfterHideIsDropped() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        try #require(await rig.showAndWaitForLoad())
        rig.scripted.holdNextReads(1)
        await bumpRevision(rig)
        try #require(await eventually { rig.scripted.heldReadCount == 1 }, "the read never started")

        rig.model.hide()
        rig.scripted.releaseHeldRead()
        await rig.settle()

        #expect(rig.model.state == .notLoaded, "a read finishing after hide() must be dropped")
        #expect(rig.model.copyStatus == .idle)
        rig.scripted.releaseAllHeldReads()
    }

    @Test("the first read finishing after hide() is not applied either")
    func firstReadFinishingAfterHideIsDropped() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        rig.scripted.holdNextReads(1)
        rig.model.show()
        try #require(await eventually { rig.scripted.heldReadCount == 1 }, "the first read never started")

        rig.model.hide()
        rig.scripted.releaseHeldRead()
        await rig.settle()

        #expect(rig.model.state == .notLoaded)
        rig.scripted.releaseAllHeldReads()
    }

    // MARK: Hidden

    @Test("after hide() a store change, a day notice, a clock notice and a sleeper return cause no read")
    func nothingReadsWhileHidden() async throws {
        let rig = try TodayModelRig(.scripted)
        try #require(await rig.showAndWaitForLoad())
        try #require(await eventually { rig.sleeper.pendingCount == 1 }, "sanity: the boundary wait is pending")
        rig.model.hide()
        #expect(await eventually { rig.sleeper.pendingCount == 0 }, "hide() must cancel the boundary wait")
        let readsAfterHide = rig.scripted.readCalls

        await bumpRevision(rig)
        rig.sleeper.fireAll()
        rig.notifications.post(name: .NSCalendarDayChanged, object: nil)
        rig.notifications.post(name: .NSSystemTimeZoneDidChange, object: nil)
        rig.notifications.post(name: .NSSystemClockDidChange, object: nil)
        await rig.settle()

        #expect(rig.scripted.readCalls == readsAfterHide)
        #expect(rig.model.state == .notLoaded)
    }

    // MARK: The day boundary

    @Test("after show() the sleeper is asked to wait exactly until the end of today's window")
    func boundaryWaitIsUntilTheEndOfTheDay() async throws {
        let rig = try TodayModelRig(.scripted)
        try #require(await rig.showAndWaitForLoad())

        #expect(await eventually { !rig.sleeper.requested.isEmpty }, "the model never waited for the boundary")

        let window = rig.todayWindow
        #expect(rig.sleeper.requested == [.seconds(window.end.timeIntervalSince(rig.clock.now))])
        #expect(rig.sleeper.requested == [.seconds(12 * 3600)], "sanity: noon to midnight")
    }

    @Test("a read that straddles midnight is followed at once by a read of the new day, and the next wait runs to the end of the new day")
    func readSpanningMidnightIsRepeatedForTheNewDay() async throws {
        let calendar = WorklogFixtures.calendar
        let lastSecond = calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 23, minute: 59, second: 59))!
        let rig = try TodayModelRig(.scripted, now: lastSecond)
        let oldWindow = rig.todayWindow
        rig.scripted.holdNextReads(1)
        rig.model.show()
        try #require(await eventually { rig.scripted.heldReadCount == 1 }, "the first read never started")

        // Midnight passes while the read is in flight. The test fires no sleeper wait.
        rig.clock.set(nextDay(hour: 0, minute: 0, second: 1))
        let newWindow = rig.todayWindow
        try #require(newWindow.start == nextDay(hour: 0, minute: 0), "sanity: the 18th")
        rig.scripted.releaseHeldRead()

        #expect(await eventually { rig.scripted.readIntervals.count >= 2 },
                "the read of yesterday's window was applied and nothing re-read the new day")
        let intervals = rig.scripted.readIntervals
        #expect(intervals.first?.start == oldWindow.start, "sanity: the first read used the 17th's window")
        #expect(intervals.first?.end == oldWindow.end)
        if intervals.count >= 2 {
            #expect(intervals[1].start == newWindow.start, "the second read must ask for the new day")
            #expect(intervals[1].end == newWindow.end)
        }
        #expect(await eventually { rig.model.state.loadedDay?.dayStart == newWindow.start },
                "the view stays on yesterday; state = \(rig.model.state)")

        #expect(await eventually { !rig.sleeper.requested.isEmpty }, "the model never waited for the next boundary")
        let expectedWait = Duration.seconds(newWindow.end.timeIntervalSince(rig.clock.now))
        #expect(rig.sleeper.requested.last == expectedWait, "the wait must run to the end of the new day")
        #expect(rig.sleeper.requested.allSatisfy { $0 > .zero }, "a wait computed for a day already over is not a wait")
        #expect(rig.sleeper.requested.allSatisfy { $0 == expectedWait })
        rig.model.hide()
    }

    @Test("past the boundary the sleeper's return re-reads the new day's window and waits for the next boundary")
    func boundaryReloadsWithAFreshWindow() async throws {
        let rig = try TodayModelRig(.scripted)
        try #require(await rig.showAndWaitForLoad())
        try #require(await eventually { rig.sleeper.pendingCount == 1 })
        let readsBefore = rig.scripted.readCalls
        rig.clock.set(nextDay(hour: 0, minute: 0, second: 5))

        rig.sleeper.fireNext()

        let newWindow = rig.todayWindow
        #expect(newWindow.start == nextDay(hour: 0, minute: 0), "sanity: the 18th")
        #expect(await eventually { rig.scripted.readCalls == readsBefore + 1 }, "no re-read after the boundary")
        let interval = try #require(rig.scripted.lastReadInterval)
        #expect(interval.start == newWindow.start)
        #expect(interval.end == newWindow.end)
        #expect(rig.model.state.loadedDay?.dayStart == newWindow.start)
        #expect(await eventually { rig.sleeper.requested.count == 2 }, "the next boundary was never waited for")
        #expect(rig.sleeper.requested.last == .seconds(newWindow.end.timeIntervalSince(rig.clock.now)))
        #expect(rig.sleeper.pendingCount == 1)
    }

    @Test("past the boundary yesterday's sessions are gone from the shown day")
    func boundaryDropsYesterdaysSessions() async throws {
        let rig = try TodayModelRig(.real)
        let container = try #require(rig.container)
        try seedFocusRow(in: container, title: "Yesterday work", completedAt: WorklogFixtures.at(hour: 10, minute: 25))
        try #require(await rig.showAndWaitForLoad())
        try #require(lineCount(rig) == 1, "sanity: yesterday's session is shown")
        try #require(await eventually { rig.sleeper.pendingCount == 1 })
        rig.clock.set(nextDay(hour: 0, minute: 0, second: 5))

        rig.sleeper.fireNext()

        #expect(await eventually { rig.model.state.loadedDay?.dayStart == nextDay(hour: 0, minute: 0) },
                "the new day never appeared; state = \(rig.model.state)")
        #expect(rig.model.state.loadedDay?.isEmpty == true)
    }

    @Test("a read that fails at the boundary shows failed for the new day")
    func boundaryReadFailureIsFailed() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        try #require(await rig.showAndWaitForLoad())
        try #require(await eventually { rig.sleeper.pendingCount == 1 })
        rig.scripted.readError = WorklogTestFailure()
        rig.clock.set(nextDay(hour: 0, minute: 0, second: 5))

        rig.sleeper.fireNext()

        #expect(await eventually { rig.model.state == .failed }, "state = \(rig.model.state)")
        #expect(rig.model.canCopy == false)
    }

    // MARK: The three system notices

    @Test(
        "each system notice causes exactly one re-read and re-arms the boundary wait",
        arguments: [Notification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange, .NSSystemClockDidChange])
    func noticeReloadsOnce(name: Notification.Name) async throws {
        let rig = try TodayModelRig(.scripted)
        try #require(await rig.showAndWaitForLoad())
        try #require(await eventually { rig.sleeper.pendingCount == 1 })
        let readsBefore = rig.scripted.readCalls

        rig.notifications.post(name: name, object: nil)

        #expect(await eventually { rig.scripted.readCalls == readsBefore + 1 }, "no re-read after \(name.rawValue)")
        await rig.settle()
        #expect(rig.scripted.readCalls == readsBefore + 1, "more than one re-read after \(name.rawValue)")
        #expect(await eventually { rig.sleeper.requested.count == 2 }, "the boundary wait was not re-armed")
        #expect(await eventually { rig.sleeper.pendingCount == 1 }, "the old boundary wait was left pending next to the new one")
    }

    @Test("a time-zone change re-reads the day in the new zone, reports the new zone, and re-arms to that zone's midnight")
    func timeZoneChangeUsesTheNewZone() async throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let rig = try TodayModelRig(.scripted)
        try #require(await rig.showAndWaitForLoad())
        try #require(await eventually { rig.sleeper.pendingCount == 1 })
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tokyo
        rig.calendar = calendar

        rig.notifications.post(name: .NSSystemTimeZoneDidChange, object: nil)

        let window = DayWindow(containing: rig.clock.now, calendar: calendar)
        #expect(window.start != WorklogFixtures.dayStart, "sanity: Tokyo's day is not Berlin's")
        #expect(await eventually { rig.scripted.lastReadInterval?.start == window.start }, "the old zone's window was read again")
        #expect(rig.scripted.lastReadInterval?.end == window.end)
        #expect(rig.model.timeZone == tokyo)
        #expect(await eventually { rig.sleeper.requested.count == 2 })
        #expect(rig.sleeper.requested.last == .seconds(window.end.timeIntervalSince(rig.clock.now)))
    }

    @Test("a clock change into another day re-reads that day's window")
    func clockChangeUsesTheNewDay() async throws {
        let rig = try TodayModelRig(.scripted)
        try #require(await rig.showAndWaitForLoad())
        rig.clock.set(nextDay(hour: 9, minute: 0))

        rig.notifications.post(name: .NSSystemClockDidChange, object: nil)

        let window = rig.todayWindow
        #expect(window.start == nextDay(hour: 0, minute: 0), "sanity: the 18th")
        #expect(await eventually { rig.scripted.lastReadInterval?.start == window.start }, "the old day was read again")
        #expect(rig.scripted.lastReadInterval?.end == window.end)
        #expect(rig.model.state.loadedDay?.dayStart == window.start)
    }
}
