import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// ADR-0005 chose the session store over UserDefaults for exactly one reason: the pending notice
/// must land in the SAME transaction as the state it announces, so a hard kill can never leave a
/// session restored while the banner announcing it is lost (AC-01 — the confirmation "is never
/// discarded unseen"). sad.md §6 flow 1 says so literally: "Record any completed focus, advance
/// the snapshot, and mark the restore banner pending — one transaction."
///
/// Before review 2026-08-05 (F07) the coordinator issued the write and then a separate
/// setNoticePending, reopening exactly that window.
@MainActor
@Suite("Restore banner rides in the restore transaction (ADR-0005, F07)")
struct SessionPersistenceAtomicNoticeTests {

    /// A snapshot of a focus that was running when the app went away — restoring it owes a banner.
    private func runningSnapshot(clock: TestClock) -> Snapshot {
        Snapshot(
            schemaVersion: TimerEngine.currentSchemaVersion,
            state: .focus(remaining: .seconds(900)),
            latched: LatchedSettings(
                focusDuration: .seconds(1500),
                shortBreakDuration: .seconds(300),
                longBreakDuration: .seconds(900),
                focusesBeforeLongBreak: 4,
                overtimeEnabled: true
            ),
            cycle: Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase),
            capturedAt: clock.now,
            title: nil
        )
    }

    @Test("restoring a live session issues ONE store write, and the banner rides inside it")
    func bannerRidesInsideTheRestoreWrite() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        await store.setStubbedSnapshot(runningSnapshot(clock: clock))

        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        await coordinator.restore()

        let log = await store.writeLog
        let standalone = log.filter { $0.hasPrefix("setNoticePending(restoreBanner") }
        #expect(standalone.isEmpty,
                "the banner must not be a second write — a kill between the two would lose it; log: \(log)")

        let carried = await store.noticesOnWrites
        #expect(carried == [.restoreBanner],
                "the restore write itself must carry the banner; log: \(log)")
    }

    @Test("the banner is still pending after the restore write")
    func bannerIsPending() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        await store.setStubbedSnapshot(runningSnapshot(clock: clock))

        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        await coordinator.restore()
        await coordinator.refreshPendingNotice()

        #expect(coordinator.pendingNotice == .restoreBanner)
    }

    @Test("restoring an idle snapshot owes no banner at all")
    func idleRestoreOwesNoBanner() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        var idle = runningSnapshot(clock: clock)
        idle = Snapshot(
            schemaVersion: idle.schemaVersion, state: .idle, latched: idle.latched,
            cycle: idle.cycle, capturedAt: idle.capturedAt, title: nil
        )
        await store.setStubbedSnapshot(idle)

        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        await coordinator.restore()

        #expect(await store.noticesOnWrites.isEmpty)
        #expect(await store.noticeChanges.filter { $0.0 == .restoreBanner }.isEmpty)
    }
}
