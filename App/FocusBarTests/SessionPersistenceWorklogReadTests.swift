import Testing
import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// today-worklog T7 (AC-12, AC-13): `SessionPersistenceCoordinator.readWorklogDay` and the three
/// reasons it can call a loaded day incomplete (ADR-0002).
///
/// Damage is judged against a REAL `WorklogStore` — a double cannot prove which rows the adapter
/// counts. The two reasons only the coordinator knows (a non-durable store, a completion whose
/// record failed to save) are driven through the coordinator's real entry points, so what is proved
/// is that those entry points feed the read, not that a flag can be set.
@MainActor
@Suite("SessionPersistenceCoordinator — worklog day read (AC-12, AC-13)")
struct SessionPersistenceWorklogReadTests {

    private let base = Date(timeIntervalSince1970: 1_700_000_000)
    private var windowStart: Date { base.addingTimeInterval(-3600) }
    private var windowEnd: Date { base.addingTimeInterval(3600) }

    // MARK: Loaded, nothing wrong

    @Test("a day with nothing wrong loads its entries with no incompleteness reason, from a real store")
    func loadedWithNoReasons() async throws {
        let container = try makeWorklogTestContainer()
        let first = try seedFocusRow(in: container, title: "first", completedAt: base)
        let second = try seedFocusRow(
            in: container, plannedSeconds: 1500, actualSeconds: 1800, overtimeSeconds: 300,
            title: "second", completedAt: base.addingTimeInterval(600))
        let coordinator = SessionPersistenceCoordinator(
            store: SpySessionStoring(), worklogStore: WorklogStore(container: container), clock: TestClock())

        let outcome = await coordinator.readWorklogDay(from: windowStart, before: windowEnd)

        let read = try #require(outcome.loadedRead, "expected .loaded, got \(outcome)")
        #expect(read.entries.map(\.id) == [first, second])
        #expect(read.entries.map(\.title) == ["first", "second"])
        #expect(read.entries[1].overtime == .seconds(300))
        #expect(read.damagedCount == 0)
        #expect(outcome.incompleteness == [], "nothing is wrong, so no reason may be raised")
    }

    // MARK: damagedRecord

    @Test("a damaged row inside the interval raises .damagedRecord and the readable rows are still returned")
    func damagedRowInsideRaisesTheReason() async throws {
        let container = try makeWorklogTestContainer()
        let good = try seedFocusRow(in: container, title: "good", completedAt: base)
        try seedFocusRow(in: container, plannedSeconds: -1, completedAt: base.addingTimeInterval(60))
        let coordinator = SessionPersistenceCoordinator(
            store: SpySessionStoring(), worklogStore: WorklogStore(container: container), clock: TestClock())

        let outcome = await coordinator.readWorklogDay(from: windowStart, before: windowEnd)

        #expect(outcome.incompleteness == [.damagedRecord])
        #expect(outcome.loadedRead?.entries.map(\.id) == [good])
    }

    @Test("a damaged row outside the interval does not raise .damagedRecord")
    func damagedRowOutsideDoesNotRaiseTheReason() async throws {
        let container = try makeWorklogTestContainer()
        try seedFocusRow(in: container, title: "good", completedAt: base)
        try seedFocusRow(in: container, plannedSeconds: -1, completedAt: base.addingTimeInterval(-86_400))
        let coordinator = SessionPersistenceCoordinator(
            store: SpySessionStoring(), worklogStore: WorklogStore(container: container), clock: TestClock())

        let outcome = await coordinator.readWorklogDay(from: windowStart, before: windowEnd)

        #expect(outcome.incompleteness == [])
    }

    // MARK: storeNotDurable

    @Test("after markStoreNotDurable every read carries .storeNotDurable")
    func storeNotDurableOnEveryRead() async {
        let worklog = ScriptedWorklogStore()
        let coordinator = SessionPersistenceCoordinator(
            store: SpySessionStoring(), worklogStore: worklog, clock: TestClock())
        let before = await coordinator.readWorklogDay(from: windowStart, before: windowEnd)
        #expect(before.incompleteness == [], "sanity: a durable store raises nothing")

        coordinator.markStoreNotDurable()

        let first = await coordinator.readWorklogDay(from: windowStart, before: windowEnd)
        let second = await coordinator.readWorklogDay(from: windowStart.addingTimeInterval(-86_400), before: windowStart)
        #expect(first.incompleteness == [.storeNotDurable])
        #expect(second.incompleteness == [.storeNotDurable], "the reason does not depend on the requested interval")
    }

    // MARK: unsavedCompletion

    @Test("before any failure a completed focus raises nothing")
    func noUnsavedCompletionBeforeAnyFailure() async {
        let rig = WorklogCoordinatorRig()
        await rig.completeOneFocus()

        let outcome = await rig.coordinator.readWorklogDay(
            from: rig.clock.now.addingTimeInterval(-60), before: rig.clock.now.addingTimeInterval(60))

        #expect(outcome.incompleteness == [])
    }

    @Test("a completed focus whose record failed raises .unsavedCompletion for a window containing the failure time")
    func unsavedCompletionInsideWindow() async {
        let rig = WorklogCoordinatorRig()
        await rig.startFocus()
        await rig.sessionStore.setShouldThrowOnWrite(true)
        await rig.finishRunningPhase()
        #expect(rig.coordinator.consecutiveFailures == 1, "sanity: the completion record write failed")
        let failedAt = rig.clock.now

        let outcome = await rig.coordinator.readWorklogDay(
            from: failedAt.addingTimeInterval(-60), before: failedAt.addingTimeInterval(60))

        #expect(outcome.incompleteness == [.unsavedCompletion])
    }

    @Test("the window is half-open: the failure time is inside at start and outside at end")
    func unsavedCompletionWindowIsHalfOpen() async {
        let rig = WorklogCoordinatorRig()
        await rig.startFocus()
        await rig.sessionStore.setShouldThrowOnWrite(true)
        await rig.finishRunningPhase()
        let failedAt = rig.clock.now

        let startsAtFailure = await rig.coordinator.readWorklogDay(
            from: failedAt, before: failedAt.addingTimeInterval(60))
        let endsAtFailure = await rig.coordinator.readWorklogDay(
            from: failedAt.addingTimeInterval(-60), before: failedAt)

        #expect(startsAtFailure.incompleteness == [.unsavedCompletion])
        #expect(endsAtFailure.incompleteness == [], "start <= t < end: a window ending at t does not contain t")
    }

    @Test("a window that does not contain the failure time (the next day) does not raise it")
    func unsavedCompletionOutsideWindow() async {
        let rig = WorklogCoordinatorRig()
        await rig.startFocus()
        await rig.sessionStore.setShouldThrowOnWrite(true)
        await rig.finishRunningPhase()
        let failedAt = rig.clock.now

        let nextDay = await rig.coordinator.readWorklogDay(
            from: failedAt.addingTimeInterval(86_400), before: failedAt.addingTimeInterval(2 * 86_400))

        #expect(nextDay.incompleteness == [])
    }

    @Test("a failed snapshot-only write, with no session being recorded, does not raise .unsavedCompletion")
    func failedSnapshotWriteRaisesNothing() async {
        let rig = WorklogCoordinatorRig()
        await rig.sessionStore.setShouldThrowOnWrite(true)
        await rig.startFocus() // snapshot-only write, fails
        rig.controller.pause() // snapshot-only write, fails
        await rig.coordinator.drainPendingOperations()
        #expect(rig.coordinator.consecutiveFailures == 2, "sanity: both snapshot writes failed")

        let outcome = await rig.coordinator.readWorklogDay(
            from: rig.clock.now.addingTimeInterval(-60), before: rig.clock.now.addingTimeInterval(60))

        #expect(outcome.incompleteness == [])
    }

    @Test("only the most recent failed completion is remembered")
    func onlyTheMostRecentFailureIsRemembered() async {
        let rig = WorklogCoordinatorRig()
        await rig.startFocus()
        await rig.sessionStore.setShouldThrowOnWrite(true)
        await rig.finishRunningPhase() // first completion fails
        let firstFailure = rig.clock.now
        await rig.startNext() // break
        await rig.finishRunningPhase()
        await rig.startNext() // second focus
        await rig.finishRunningPhase() // second completion fails
        let secondFailure = rig.clock.now
        #expect(secondFailure > firstFailure, "sanity: the failures are at distinct times")

        let aroundFirst = await rig.coordinator.readWorklogDay(
            from: firstFailure.addingTimeInterval(-0.5), before: firstFailure.addingTimeInterval(0.5))
        let aroundSecond = await rig.coordinator.readWorklogDay(
            from: secondFailure.addingTimeInterval(-0.5), before: secondFailure.addingTimeInterval(0.5))

        #expect(aroundFirst.incompleteness == [], "the earlier failure is superseded by the later one")
        #expect(aroundSecond.incompleteness == [.unsavedCompletion])
    }

    // MARK: All together

    @Test("all three reasons can be present together")
    func allReasonsTogether() async throws {
        let container = try makeWorklogTestContainer()
        try seedFocusRow(in: container, plannedSeconds: -1, completedAt: base)
        let rig = WorklogCoordinatorRig(worklogStore: WorklogStore(container: container))
        rig.coordinator.markStoreNotDurable()
        await rig.startFocus()
        await rig.sessionStore.setShouldThrowOnWrite(true)
        await rig.finishRunningPhase()
        let failedAt = rig.clock.now

        let outcome = await rig.coordinator.readWorklogDay(
            from: min(base, failedAt).addingTimeInterval(-60), before: max(base, failedAt).addingTimeInterval(60))

        #expect(outcome.incompleteness == [.damagedRecord, .storeNotDurable, .unsavedCompletion])
    }

    // MARK: Incompleteness does not depend on the banner (AC-13)

    @Test("dismissing the write-failure notice does not make an unsaved completion's day read as complete")
    func dismissingTheWriteFailureNoticeKeepsTheDayIncomplete() async throws {
        let rig = WorklogCoordinatorRig()
        await rig.sessionStore.setShouldThrowOnWrite(true)
        await rig.startFocus()               // snapshot write fails: first consecutive failure
        await rig.finishRunningPhase()       // completion record fails: second, which raises the notice
        try #require(rig.coordinator.pendingNotice == .writeFailure, "sanity: the write-failure notice is raised")
        let now = rig.clock.now

        await rig.coordinator.dismissNotice()

        #expect(rig.coordinator.pendingNotice == nil)
        let outcome = await rig.coordinator.readWorklogDay(
            from: now.addingTimeInterval(-60), before: now.addingTimeInterval(60))
        #expect(outcome.incompleteness == [.unsavedCompletion], "the banner and the statement are independent")
    }

    @Test("dismissing the history-unavailable notice that markStoreNotDurable raises does not make a day read as complete")
    func dismissingTheNotDurableNoticeKeepsTheDayIncomplete() async throws {
        let coordinator = SessionPersistenceCoordinator(
            store: SpySessionStoring(), worklogStore: ScriptedWorklogStore(), clock: TestClock())
        coordinator.markStoreNotDurable()
        try #require(coordinator.pendingNotice == .historyUnavailable, "sanity: markStoreNotDurable raises its notice")

        await coordinator.dismissNotice()

        #expect(coordinator.pendingNotice == nil)
        let outcome = await coordinator.readWorklogDay(from: windowStart, before: windowEnd)
        #expect(outcome.incompleteness == [.storeNotDurable])
    }

    // MARK: Known limitation: the unsaved completion lives in memory only

    /// Pins a KNOWN LIMITATION, not desired behaviour (today-worklog ADR-0002 "Negative", sad §11):
    /// after a relaunch the day reads as complete although a session is missing from it. This test
    /// exists so that changing that is a deliberate decision that updates it, not an accident.
    @Test("a relaunch forgets the unsaved completion: a second coordinator over the same stores reads the day as complete (known limitation)")
    func relaunchForgetsTheUnsavedCompletion() async throws {
        let worklog = ScriptedWorklogStore()
        let rig = WorklogCoordinatorRig(worklogStore: worklog)
        await rig.startFocus()
        await rig.sessionStore.setShouldThrowOnWrite(true)
        await rig.finishRunningPhase()
        let failedAt = rig.clock.now
        let from = failedAt.addingTimeInterval(-60), before = failedAt.addingTimeInterval(60)
        let first = await rig.coordinator.readWorklogDay(from: from, before: before)
        try #require(first.incompleteness == [.unsavedCompletion], "sanity: the first launch knows")

        let relaunched = SessionPersistenceCoordinator(
            store: rig.sessionStore, worklogStore: worklog, clock: rig.clock)
        let second = await relaunched.readWorklogDay(from: from, before: before)

        #expect(second.loadedRead != nil, "expected .loaded, got \(second)")
        #expect(second.incompleteness == [], "the fact lives in memory only (ADR-0002, sad §11)")
    }

    // MARK: Failure is not an empty day

    @Test("a throwing read is .failed, never an empty loaded day")
    func throwingReadIsFailed() async {
        let worklog = ScriptedWorklogStore()
        worklog.readError = WorklogTestFailure()
        let coordinator = SessionPersistenceCoordinator(
            store: SpySessionStoring(), worklogStore: worklog, clock: TestClock())

        let outcome = await coordinator.readWorklogDay(from: windowStart, before: windowEnd)

        #expect(outcome == .failed)
        #expect(worklog.readCalls == 1, "sanity: the failure came from the store call")
    }

    @Test("a nil worklog store is .failed, never an empty loaded day")
    func nilStoreIsFailed() async {
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), clock: TestClock())

        let outcome = await coordinator.readWorklogDay(from: windowStart, before: windowEnd)

        #expect(outcome == .failed)
    }

    @Test("a failed read is not a write failure: no counter moves and no notice is raised")
    func failedReadIsNotAWriteFailure() async {
        let worklog = ScriptedWorklogStore()
        worklog.readError = WorklogTestFailure()
        let coordinator = SessionPersistenceCoordinator(
            store: SpySessionStoring(), enrichmentStore: FakeNotePromptEnrichmentStoring(),
            worklogStore: worklog, clock: TestClock())

        _ = await coordinator.readWorklogDay(from: windowStart, before: windowEnd)

        #expect(coordinator.consecutiveFailures == 0)
        #expect(coordinator.consecutiveEnrichmentWriteFailures == 0)
        #expect(coordinator.pendingNotice == nil)
    }

    // MARK: Interval

    @Test("the interval handed to the store is exactly the one requested")
    func intervalIsPassedThroughUnchanged() async {
        let worklog = ScriptedWorklogStore()
        let coordinator = SessionPersistenceCoordinator(
            store: SpySessionStoring(), worklogStore: worklog, clock: TestClock())

        let outcome = await coordinator.readWorklogDay(from: windowStart, before: windowEnd)

        #expect(worklog.lastReadInterval?.start == windowStart)
        #expect(worklog.lastReadInterval?.end == windowEnd)
        #expect(outcome == .loaded(worklog.dayRead, incomplete: []))
    }
}
