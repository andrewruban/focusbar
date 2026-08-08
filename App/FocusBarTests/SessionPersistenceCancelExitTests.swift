import Testing
import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

@MainActor
@Suite("SessionPersistenceCoordinator — cancellation and exit flush (flow 4)")
struct SessionPersistenceCancelExitTests {

    @Test("cancelling overwrites the single live-snapshot row to idle; a real relaunch reads it back with no resurrected timer (AC-07)")
    func cancelThenRelaunchReadsIdleBack() async throws {
        let container = try makeTestContainer()
        let store = SessionStore(container: container)

        // "Session 1": start a focus, then cancel it.
        let clock1 = TestClock()
        let controller1 = SessionController(clock: clock1)
        let coordinator1 = SessionPersistenceCoordinator(store: store)
        coordinator1.attach(to: controller1)
        controller1.start(focusDuration: .seconds(1500), title: nil)
        controller1.cancel()
        // Drain deterministically instead of sleeping: the cancel's write is issued by `attach`'s
        // chained Task, which nothing here awaits, so a bare sleep only *hopes* the idle row has
        // landed before the fetch and the relaunch below read it. Under the parallel suite run a
        // slow 20 ms would read the stale `.focus` row and report "a stale session resurrected" —
        // a false red against correct code (review round 19, F167). `flushBeforeExit()` is the
        // same drain this file already uses below, for the same reason.
        await coordinator1.flushBeforeExit()

        // Exactly one live-snapshot row must exist — never a second, whatever the state.
        let context = ModelContext(container)
        let rows = try context.fetch(FetchDescriptor<StoredLiveSnapshot>())
        #expect(rows.count == 1)

        // "Relaunch": a fresh controller + coordinator sharing the same real store.
        let clock2 = TestClock()
        let controller2 = SessionController(clock: clock2)
        let coordinator2 = SessionPersistenceCoordinator(store: store)
        coordinator2.attach(to: controller2)
        await coordinator2.restore()

        if case .idle = controller2.state {} else {
            Issue.record("expected idle after relaunch, got \(controller2.state) — a stale session resurrected")
        }
    }

    /// `DelayedSessionStoring` (`SessionPersistenceLifecycleRaceTests.swift`) replaces the
    /// dedicated `SlowSessionStoring` this used to build — a strict subset of it. The write-began
    /// handshake also replaces a 20 ms sleep that raced an 80 ms write: on a stalled host the
    /// write could complete first regardless of whether the flush actually awaited it, the same
    /// shape round-2's F31 fixed elsewhere (review 2026-08-05 round 4, F53).
    @Test("flushBeforeExit awaits the write's completion before returning")
    func flushBeforeExitAwaitsCompletion() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        // Only the transition write lingers; a possible follow-up write from the flush itself is
        // instant, so the flush cannot pass this test simply by being slow itself.
        let store = DelayedSessionStoring(writeDelay: .milliseconds(80), slowWrites: 1)
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        controller.start(focusDuration: .seconds(1500), title: nil)

        // Act once the transition write is genuinely in flight — no sleep-and-hope.
        await store.waitUntilWriteBegins()

        await coordinator.flushBeforeExit()

        // Two, not one: flush always issues its own follow-up write once the transition write's
        // `lastAttemptedSnapshot` clears its guard, and that second write is fast regardless of
        // whether the FIRST (the one this test is actually about) was awaited — so "at least one
        // write landed" is satisfied by flush's own write alone and proves nothing about ordering.
        // Requiring both is what a dropped `await pendingWrite?.value` fails.
        let completedWrites = await store.completedWrites
        #expect(completedWrites >= 2,
                "flushBeforeExit must not return until the PRIOR outstanding write has actually landed")
    }
}
