import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// AC-10: "after two consecutive failed saves the Engineer is told plainly that this session
/// currently cannot be saved — FocusBar never silently presents an unsaved session as a protected
/// one." Two defects made that undeliverable in the exact situation it exists for (F03), and a
/// third told the Engineer the wrong thing entirely (F08).
@MainActor
@Suite("AC-10 notice actually reaches the Engineer (F03, F08)")
struct SessionPersistenceWriteFailureDeliveryTests {

    private func startedCoordinator(_ store: SpySessionStoring)
        -> (SessionController, SessionPersistenceCoordinator, TestClock) {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        return (controller, coordinator, clock)
    }

    @Test("on a wholly unwritable store the notice is still shown, from memory")
    func noticeSurvivesAnUnwritableStore() async throws {
        let store = SpySessionStoring()
        // Disk full / read-only volume: the snapshot write fails AND so does the notice write.
        await store.setShouldThrowOnWrite(true)
        await store.setShouldThrowOnNoticeWrite(true)
        let (controller, coordinator, _) = startedCoordinator(store)

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(30))
        controller.pause()
        try await Task.sleep(for: .milliseconds(30))

        #expect(coordinator.consecutiveFailures >= 2)
        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice == .writeFailure,
                "the Engineer must be told even when the notice itself cannot be persisted")
        withExtendedLifetime(controller) {}
    }

    @Test("the durable notice write is retried past the second failure")
    func noticeWriteIsRetriedAfterTwo() async throws {
        let store = SpySessionStoring()
        await store.setShouldThrowOnWrite(true)
        await store.setShouldThrowOnNoticeWrite(true)
        let (controller, coordinator, _) = startedCoordinator(store)

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(25))
        controller.pause()
        try await Task.sleep(for: .milliseconds(25))
        let attemptsAtTwo = await store.noticeWriteAttempts

        controller.resume()
        try await Task.sleep(for: .milliseconds(25))
        controller.pause()
        try await Task.sleep(for: .milliseconds(25))

        #expect(coordinator.consecutiveFailures >= 4)
        #expect(await store.noticeWriteAttempts > attemptsAtTwo,
                "a store that recovers at failure 5 must still get the notice persisted")
        withExtendedLifetime(controller) {}
    }

    /// F03 taught the coordinator to degrade a notice to memory when the store refuses it — but
    /// only on the `.writeFailure` path. The restore paths kept a bare `try? setNoticePending`, so
    /// on an unwritable volume the notice they owed was written nowhere and remembered nowhere.
    /// AC-01 says a notice is "never discarded unseen"; AC-05 says the reset is reported
    /// (review 2026-08-05 round 2, F23).
    @Test("an unrestorable snapshot is still reported when the store refuses every write")
    func unrestorableNoticeSurvivesAnUnwritableStore() async throws {
        let store = SpySessionStoring()
        await store.setStubbedLoadError(SpySessionStoring.UnreadableSnapshot())
        await store.setShouldThrowOnWrite(true)
        await store.setShouldThrowOnNoticeWrite(true)
        let (controller, coordinator, _) = startedCoordinator(store)

        await coordinator.restore()
        await coordinator.refreshPendingNotice()

        #expect(coordinator.pendingNotice == .unrestorableState,
                "AC-05's notice must degrade to memory, not vanish, when the store cannot take it")
        withExtendedLifetime(controller) {}
    }

    /// The same hole on the other restore branch: the snapshot reads back fine and the session is
    /// resumed, but the write carrying the banner fails. AC-01's banner is "never discarded unseen".
    @Test("the restore banner is still shown when the write carrying it fails")
    func restoreBannerSurvivesAFailedCarryingWrite() async throws {
        let store = SpySessionStoring()
        let snapshot = Snapshot(
            schemaVersion: TimerEngine.currentSchemaVersion,
            state: .focus(remaining: .seconds(600)),
            latched: LatchedSettings(
                focusDuration: .seconds(1500),
                shortBreakDuration: .seconds(300),
                longBreakDuration: .seconds(900),
                focusesBeforeLongBreak: 4,
                overtimeEnabled: true
            ),
            cycle: Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase),
            capturedAt: Date(timeIntervalSince1970: 1_700_000_000),
            title: "deep-work block"
        )
        await store.setStubbedSnapshot(snapshot)
        await store.setShouldThrowOnWrite(true)
        await store.setShouldThrowOnNoticeWrite(true)
        let (controller, coordinator, _) = startedCoordinator(store)

        await coordinator.restore()
        await coordinator.refreshPendingNotice()

        #expect(coordinator.pendingNotice == .restoreBanner,
                "AC-01: the banner is never discarded unseen, even on a store that cannot record it")
        withExtendedLifetime(controller) {}
    }

    /// F08 confined the AC-10 counter to the write paths — for `checkHistoryForDamage`. The wake
    /// path kept the read inside the same `do` as its write, so an unreadable snapshot at wake
    /// still incremented the write counter. Worse, `freshestSnapshotForWake` branches on
    /// `consecutiveFailures > 0`, so one read failure permanently switched wake to the in-memory
    /// anchor and ignored a healthy stored row thereafter (review 2026-08-05 round 2, F24).
    @Test("a snapshot READ failure at wake is not counted as a write failure")
    func wakeReadFailureIsNotAWriteFailure() async throws {
        let store = SpySessionStoring()
        await store.setStubbedLoadError(SpySessionStoring.UnreadableSnapshot())
        let (controller, coordinator, _) = startedCoordinator(store)
        // A completed launch restore — sets `hasCompletedRestore`, the precondition
        // `realignAfterWake` now requires (F128). Also exercises restore()'s own unreadable-snapshot
        // path first, exactly as production would.
        await coordinator.restore()

        // Writes are healthy; only the read fails.
        await coordinator.realignAfterWake()
        await coordinator.realignAfterWake()

        #expect(coordinator.consecutiveFailures == 0,
                "a failed loadLiveSnapshot at wake must not feed the AC-10 write-failure counter")
        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice != .writeFailure,
                "AC-10's message claims writes are failing; here they are not")
        withExtendedLifetime(controller) {}
    }

    /// The consequence F24 warned about: after a read failure, a later wake must still trust the
    /// stored row. If the read failure poisoned the anchor, wake would silently ignore the store.
    @Test("wake trusts the stored snapshot again once the read recovers")
    func wakeUsesTheStoredRowAfterAReadFailureRecovers() async throws {
        let store = SpySessionStoring()
        await store.setStubbedLoadError(SpySessionStoring.UnreadableSnapshot())
        let (controller, coordinator, _) = startedCoordinator(store)
        // A completed launch restore — sets `hasCompletedRestore`, the precondition
        // `realignAfterWake` now requires (F128). The load error is already stubbed, so this
        // exercises restore()'s own unreadable-snapshot path exactly as production would hit it
        // first, before any wake.
        await coordinator.restore()

        await coordinator.realignAfterWake()

        // The store recovers and holds a real, resumable session.
        await store.setStubbedLoadError(nil)
        let stored = Snapshot(
            schemaVersion: TimerEngine.currentSchemaVersion,
            state: .focus(remaining: .seconds(600)),
            latched: LatchedSettings(
                focusDuration: .seconds(1500),
                shortBreakDuration: .seconds(300),
                longBreakDuration: .seconds(900),
                focusesBeforeLongBreak: 4,
                overtimeEnabled: true
            ),
            cycle: Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase),
            capturedAt: Date(timeIntervalSince1970: 1_700_000_000),
            title: "deep-work block"
        )
        await store.setStubbedSnapshot(stored)

        await coordinator.realignAfterWake()

        if case .focus = controller.state {} else {
            Issue.record("wake must reconcile the recovered stored snapshot, got \(controller.state)")
        }
        withExtendedLifetime(controller) {}
    }

    @Test("a history READ failure is never reported as a write failure")
    func historyReadFailureIsNotAWriteFailure() async throws {
        let store = SpySessionStoring()
        await store.setStubbedHistoryError(SpySessionStoring.Failure())
        let (controller, coordinator, _) = startedCoordinator(store)

        // Writes are perfectly healthy here — only the history read fails.
        await coordinator.restore()
        await coordinator.restore()

        #expect(coordinator.consecutiveFailures == 0,
                "a failed loadHistory must not feed the AC-10 write-failure counter")
        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice != .writeFailure,
                "telling the Engineer the session can't be SAVED when writes are fine is a lie")
        withExtendedLifetime(controller) {}
    }
}
