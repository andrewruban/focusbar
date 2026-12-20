import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// T8 — global-hotkeys ADR-0004 / AC-09: a shortcut press waits for a pending wake realignment
/// before it is applied, so it acts on the state the timer is in after catching up with sleep.
/// `awaitWakeSettled()` is what it waits on. AC-14: the history-unavailable fact the confirmation
/// reads is `canReachStoredData`.
@MainActor
@Suite("Coordinator: wake settled and history facts (AC-09, AC-14)", .timeLimit(.minutes(1)))
struct CoordinatorWakeSettledTests {

    @Test("returns at once when no realignment is pending")
    func returnsAtOnceWithNothingPending() async {
        let coordinator = SessionPersistenceCoordinator(store: DelayedSessionStoring())
        coordinator.attach(to: SessionController(clock: TestClock()))
        await coordinator.restore()
        let start = ContinuousClock.now
        await coordinator.awaitWakeSettled()
        #expect(ContinuousClock.now - start < .milliseconds(50))
    }

    @Test("returns only after a pending realignment has finished")
    func waitsForAPendingRealignment() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock, tickInterval: .seconds(3600))
        let store = DelayedSessionStoring(loadDelay: .milliseconds(150))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        await coordinator.restore()

        let waking = Task { @MainActor in await coordinator.realignAfterWake() }
        // `atLeast: 2` — the launch restore was read #1; this is the wake's own read, 150 ms long.
        try #require(await store.waitUntilLoadBegins(atLeast: 2), "the wake's read never began")

        let start = ContinuousClock.now
        await coordinator.awaitWakeSettled()
        // The read had at most a few ms of its 150 ms behind it when the wait began.
        #expect(ContinuousClock.now - start >= .milliseconds(100),
                "awaitWakeSettled returned while the realignment's read was still in flight")
        await waking.value
    }

    @Test("returns at once when a reset defers the realignment")
    func returnsAtOnceWhenAResetDefersTheWake() async {
        let coordinator = SessionPersistenceCoordinator(store: DelayedSessionStoring())
        coordinator.attach(to: SessionController(clock: TestClock()))
        await coordinator.restore()
        coordinator.beginLocalDataReset()
        await coordinator.realignAfterWake()
        #expect(coordinator.isLocalDataResetWakeDeferred)

        let start = ContinuousClock.now
        await coordinator.awaitWakeSettled()
        #expect(ContinuousClock.now - start < .milliseconds(50))
        await coordinator.endLocalDataReset(removed: true)
    }

    @Test("the history is unavailable exactly when the store was marked not durable")
    func historyFact() {
        let durable = SessionPersistenceCoordinator(store: DelayedSessionStoring())
        #expect(durable.canReachStoredData)
        let fallback = SessionPersistenceCoordinator(store: DelayedSessionStoring())
        fallback.markStoreNotDurable()
        #expect(!fallback.canReachStoredData)
    }
}
