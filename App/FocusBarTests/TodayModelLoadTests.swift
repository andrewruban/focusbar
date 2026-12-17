import Testing
import Foundation
import FocusCore
import FocusData
@testable import FocusBar

/// today-worklog T9 (AC-03, AC-03b, AC-12, AC-13): what `TodayModel` shows after `show()`.
///
/// Reads go through a real `SessionPersistenceCoordinator`; the store behind it is a
/// `ScriptedWorklogStore` here because these cases need a failing read, a counted read, or the exact
/// interval asked for. Which rows a real store returns for a day is `TodayModelRefreshTests`' and
/// `TodayModelCopyTests`' business (they use a real `WorklogStore`).
@MainActor
@Suite("TodayModel — load states (AC-03, AC-03b, AC-12, AC-13)", .timeLimit(.minutes(1)))
struct TodayModelLoadTests {

    private func day(
        _ entries: [WorklogEntry], overtimeCountsAsFocus: Bool = true, isIncomplete: Bool = false,
        dayStart: Date = WorklogFixtures.dayStart
    ) -> WorklogDay {
        WorklogAggregator.day(
            entries: entries, dayStart: dayStart,
            overtimeCountsAsFocus: overtimeCountsAsFocus, isIncomplete: isIncomplete)
    }

    // MARK: Before show

    @Test("before show() the model is not loaded, idle, cannot copy, and has read nothing")
    func nothingHappensBeforeShow() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)

        await rig.settle()

        #expect(rig.model.state == .notLoaded)
        #expect(rig.model.copyStatus == .idle)
        #expect(rig.model.canCopy == false)
        #expect(rig.scripted.readCalls == 0, "a model that was never shown must not read")
        #expect(rig.sleeper.requested.isEmpty, "nor wait for a day boundary")
        #expect(rig.pasteboard.strings.isEmpty)
    }

    // MARK: Loaded

    @Test("show() loads the day the aggregator makes of the stored entries")
    func showLoadsTheAggregatedDay() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)

        #expect(await rig.showAndWaitForLoad(), "the first load never landed")

        #expect(rig.model.state == .loaded(day(WorklogFixtures.mixedDay)))
        #expect(rig.model.canCopy == true)
        #expect(rig.model.copyStatus == .idle)
    }

    @Test("the stored overtime preference is honoured: off changes the focus figure and nothing else")
    func preferenceOffIsHonoured() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        rig.scripted.preference = false

        await rig.showAndWaitForLoad()

        let loaded = try #require(rig.model.state.loadedDay, "expected .loaded, got \(rig.model.state)")
        #expect(loaded.summary.overtimeCountsAsFocus == false)
        #expect(loaded.summary.focusMinutes == 112, "the fixture's setting-off focus figure (1h 52m)")
        #expect(loaded == day(WorklogFixtures.mixedDay, overtimeCountsAsFocus: false))
    }

    @Test("an empty store is a loaded, empty, complete day that cannot be copied")
    func emptyStoreIsLoadedAndEmpty() async throws {
        let rig = try TodayModelRig(.scripted)

        await rig.showAndWaitForLoad()

        let loaded = try #require(rig.model.state.loadedDay, "expected .loaded, got \(rig.model.state)")
        #expect(loaded.isEmpty)
        #expect(loaded.isIncomplete == false)
        #expect(rig.model.canCopy == false)
    }

    @Test("an empty day on a store that is not durable is loaded, empty and incomplete — not failed")
    func emptyAndNotDurableIsIncomplete() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.coordinator.markStoreNotDurable()

        await rig.showAndWaitForLoad()

        let loaded = try #require(rig.model.state.loadedDay, "expected .loaded, got \(rig.model.state)")
        #expect(loaded.isEmpty)
        #expect(loaded.isIncomplete == true)
        #expect(rig.model.canCopy == false)
    }

    @Test("an empty day with a damaged record is loaded, empty and incomplete — not failed")
    func emptyAndDamagedIsIncomplete() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: [], damagedCount: 1)

        await rig.showAndWaitForLoad()

        let loaded = try #require(rig.model.state.loadedDay, "expected .loaded, got \(rig.model.state)")
        #expect(loaded.isEmpty)
        #expect(loaded.isIncomplete == true)
    }

    @Test("a damaged record next to readable sessions: the lines are shown and the day is incomplete")
    func damagedRecordKeepsTheLines() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 1)

        await rig.showAndWaitForLoad()

        #expect(rig.model.state == .loaded(day(WorklogFixtures.mixedDay, isIncomplete: true)))
        #expect(rig.model.canCopy == true)
    }

    @Test("a store that is not durable: the lines are shown and the day is incomplete")
    func notDurableKeepsTheLines() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        rig.coordinator.markStoreNotDurable()

        await rig.showAndWaitForLoad()

        #expect(rig.model.state == .loaded(day(WorklogFixtures.mixedDay, isIncomplete: true)))
    }

    @Test("a completed focus whose record failed to save: the stored lines are shown and the day is incomplete")
    func unsavedCompletionKeepsTheLines() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        await rig.startFocus()
        await rig.spy.setShouldThrowOnWrite(true)
        await rig.finishRunningPhase()
        try #require(rig.coordinator.consecutiveFailures >= 1, "sanity: the record write failed")

        await rig.showAndWaitForLoad()

        #expect(rig.model.state == .loaded(day(WorklogFixtures.mixedDay, isIncomplete: true)))
    }

    // MARK: Failed

    @Test("a read that fails is .failed — never an empty day — and cannot be copied")
    func failedReadIsFailed() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.readError = WorklogTestFailure()

        await rig.showAndWaitForLoad()

        #expect(rig.model.state == .failed)
        #expect(rig.model.canCopy == false)
    }

    @Test("a failed preference read with a readable day is .failed — not the day under a guessed setting — and cannot be copied")
    func failedPreferenceReadIsFailed() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        rig.scripted.preference = false
        rig.scripted.loadError = WorklogTestFailure()

        await rig.showAndWaitForLoad()

        // The day itself is readable here (no `readError`); `recoveredPreferenceReadShowsTheDay`
        // shows it loading once the preference can be read. Whether the model reads the day at all
        // after the preference failed is not asserted: it need not.
        #expect(rig.model.state == .failed, "figures under a guessed overtime setting would be wrong")
        #expect(rig.model.canCopy == false)
        #expect(rig.pasteboard.strings.isEmpty)
    }

    @Test("when the preference read recovers, the next load shows the day under the stored setting")
    func recoveredPreferenceReadShowsTheDay() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        rig.scripted.preference = false
        rig.scripted.loadError = WorklogTestFailure()
        await rig.showAndWaitForLoad()
        try #require(rig.model.state == .failed, "sanity: the failing preference read did not fail the load")

        rig.scripted.loadError = nil
        rig.model.hide()
        rig.model.show()

        #expect(await eventually { rig.model.state != .failed && rig.model.state != .notLoaded })
        #expect(rig.model.state == .loaded(day(WorklogFixtures.mixedDay, overtimeCountsAsFocus: false)))
    }

    // MARK: The window

    @Test("the store is asked for exactly today's day window for the clock and calendar")
    func readsExactlyTodaysWindow() async throws {
        let rig = try TodayModelRig(.scripted)

        await rig.showAndWaitForLoad()

        let window = DayWindow(containing: rig.clock.now, calendar: WorklogFixtures.calendar)
        let interval = try #require(rig.scripted.lastReadInterval)
        #expect(interval.start == window.start)
        #expect(interval.end == window.end)
        #expect(interval.start == WorklogFixtures.dayStart, "sanity: the fixture's own day")
        #expect(rig.model.timeZone == WorklogFixtures.timeZone)
    }

    @Test("in another time zone the window and the reported zone follow that zone's calendar")
    func readsTheWindowOfAnotherZone() async throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let rig = try TodayModelRig(.scripted)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tokyo
        rig.calendar = calendar

        await rig.showAndWaitForLoad()

        let window = DayWindow(containing: rig.clock.now, calendar: calendar)
        let interval = try #require(rig.scripted.lastReadInterval)
        #expect(interval.start == window.start)
        #expect(interval.end == window.end)
        #expect(window.start != WorklogFixtures.dayStart, "sanity: Tokyo's day is not Berlin's")
        #expect(rig.model.timeZone == tokyo)
        #expect(rig.model.state.loadedDay?.dayStart == window.start)
    }

    // MARK: Hide

    @Test("hide() returns to not loaded and idle, and nothing reads afterwards")
    func hideResetsAndStopsReading() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        await rig.showAndWaitForLoad()
        try #require(rig.model.state.loadedDay != nil, "sanity: loaded before hide")
        let readsBeforeHide = rig.scripted.readCalls

        rig.model.hide()
        await rig.settle()

        #expect(rig.model.state == .notLoaded)
        #expect(rig.model.copyStatus == .idle)
        #expect(rig.model.canCopy == false)
        #expect(rig.scripted.readCalls == readsBeforeHide, "no reads while hidden")
        #expect(rig.pasteboard.strings.isEmpty)
    }

    @Test("show() after hide() loads again")
    func showAfterHideLoadsAgain() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        await rig.showAndWaitForLoad()
        rig.model.hide()
        let readsBeforeSecondShow = rig.scripted.readCalls

        await rig.showAndWaitForLoad()

        #expect(rig.scripted.readCalls > readsBeforeSecondShow, "the second show must read again")
        #expect(rig.model.state == .loaded(day(WorklogFixtures.mixedDay)))
    }

    // MARK: Pasteboard

    @Test("loading, failing, hiding and showing never touch the pasteboard")
    func loadingNeverWritesToThePasteboard() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        await rig.showAndWaitForLoad()
        rig.scripted.readError = WorklogTestFailure()
        rig.model.hide()
        await rig.showAndWaitForLoad()
        rig.model.hide()

        #expect(rig.pasteboard.strings.isEmpty)
    }
}
