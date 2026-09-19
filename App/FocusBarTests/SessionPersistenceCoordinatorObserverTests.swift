import Testing
import Foundation
import FocusCore
import FocusData
@testable import FocusBar

/// A call-recording double for `SessionEnrichmentStoring` — T7's fan-out target for recording a
/// manually-typed task name on focus completion (AC-04/AC-14).
actor SpySessionEnrichmentStoring: SessionEnrichmentStoring {
    private(set) var recordedNames: [String] = []
    /// Review round 3, R3-F7/T-F6: R2-F8 routed `recordTaskName` through the coordinator's failure
    /// counter, but nothing exercised the throwing-store case round 2's own resolution asked for.
    var shouldThrowOnRecordTaskName = false

    struct Failure: Error {}

    func attachNote(_ text: String?, to sessionID: UUID) async throws {}
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { false }
    func recentTaskNames() async throws -> [String] { [] }
    func recordTaskName(_ name: String) async throws {
        if shouldThrowOnRecordTaskName { throw Failure() }
        recordedNames.append(name)
    }
    /// Recorded (review round 4, R4-F12) so a test can assert a non-durable-store write never
    /// reaches the store at all, rather than reaching it and then being reported as failed.
    private(set) var removedNames: [String] = []
    func removeTaskName(_ name: String) async throws { removedNames.append(name) }
    func loadSoundMuted() async throws -> Bool { false }
    func saveSoundMuted(_ muted: Bool) async throws {}

    func setShouldThrowOnRecordTaskName(_ value: Bool) { shouldThrowOnRecordTaskName = value }
}

/// T7 (ADR-0001): `SessionPersistenceCoordinator` is the SOLE `onStateChange` owner — it persists
/// first, then fans the same transition out to every registered secondary observer (notifier,
/// sound), and separately records a manually-typed task name into `SessionEnrichmentStoring`.
@MainActor
@Suite("SessionPersistenceCoordinator — observer fan-out (T7)")
struct SessionPersistenceCoordinatorObserverTests {

    private final class ObserverSpy {
        private(set) var calls: [(TimerState, FocusSession?)] = []
        func record(_ state: TimerState, _ session: FocusSession?) { calls.append((state, session)) }
    }

    @Test("a registered observer fires only AFTER the persistence write actually lands, not merely after it's issued")
    func observerFiresAfterWriteCompletes() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        await store.setWriteDelay(.milliseconds(60))
        let coordinator = SessionPersistenceCoordinator(store: store)
        let spy = ObserverSpy()
        coordinator.addObserver { state, session, _ in spy.record(state, session) }
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil)

        try await Task.sleep(for: .milliseconds(15))
        #expect(await store.savedSnapshots.isEmpty, "sanity: the write is still in flight at this point")
        #expect(spy.calls.isEmpty, "the observer must not fire before the write it's supposed to follow has landed")

        try await Task.sleep(for: .milliseconds(80))
        #expect(await store.savedSnapshots.count == 1)
        #expect(spy.calls.count == 1, "the observer must fire once the write has landed")
    }

    @Test("registering a second observer never displaces the first — both fire on the same transition")
    func secondObserverNeverDisplacesFirst() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        let first = ObserverSpy()
        let second = ObserverSpy()
        coordinator.addObserver { state, session, _ in first.record(state, session) }
        coordinator.addObserver { state, session, _ in second.record(state, session) }
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(30))

        #expect(first.calls.count == 1, "the first-registered observer must still fire")
        #expect(second.calls.count == 1, "the second-registered observer must ALSO fire, not replace the first")
    }

    @Test("persistence still runs on every transition even with observers registered")
    func persistenceUnaffectedByObserverRegistration() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.addObserver { _, _, _ in }
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(20))
        controller.pause()
        try await Task.sleep(for: .milliseconds(20))

        #expect(await store.savedSnapshots.count == 2)
    }

    @Test("a manually-completed focus's typed name is recorded into recent-task history (AC-04)")
    func manualCompletionRecordsTaskName() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let enrichmentStore = SpySessionEnrichmentStoring()
        let coordinator = SessionPersistenceCoordinator(store: store, enrichmentStore: enrichmentStore)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1), title: "write the report")
        clock.advance(by: .seconds(1))
        controller.tick() // MVP defaults keep overtime on: crosses zero into .overtime, no session yet
        controller.finishOvertime() // the actual completion — emits the FocusSession
        try await Task.sleep(for: .milliseconds(30))

        #expect(await enrichmentStore.recordedNames == ["write the report"])
    }

    @Test("a chained (auto-started) focus's inherited name is never recorded again, even once THAT chained focus itself completes (AC-14)")
    func chainedCompletionNeverRecordsAgain() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(
            AppSettings(
                focusDuration: .seconds(1), shortBreakDuration: .seconds(1), longBreakDuration: .seconds(1),
                focusesBeforeLongBreak: 4, overtimeEnabled: false, autoStartEnabled: true
            ),
            isLaunchSeed: true
        )
        let store = SpySessionStoring()
        let enrichmentStore = SpySessionEnrichmentStoring()
        let coordinator = SessionPersistenceCoordinator(store: store, enrichmentStore: enrichmentStore)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1), title: "write the report")
        clock.advance(by: .seconds(1))
        controller.tick() // completes; auto-start chains straight into the break
        try await Task.sleep(for: .milliseconds(30))
        guard case .breakRunning = controller.state else {
            Issue.record("expected .breakRunning, got \(controller.state)"); return
        }

        clock.advance(by: .seconds(1))
        controller.tick() // break completes; auto-start chains into the next (inherited) focus
        try await Task.sleep(for: .milliseconds(30))
        guard case .focus = controller.state else {
            Issue.record("expected .focus, got \(controller.state)"); return
        }

        // review F12a: the ORIGINAL assertion here held vacuously — the chained focus had not
        // completed yet, so a regression leaving `currentFocusIsManualStart` true across the chain
        // would still have passed. Completing the chained focus too is what actually exercises
        // AC-14's "inheriting never bumps recency" claim.
        clock.advance(by: .seconds(1))
        controller.tick() // the CHAINED focus itself completes; auto-start chains into its break
        try await Task.sleep(for: .milliseconds(30))
        guard case .breakRunning = controller.state else {
            Issue.record("expected .breakRunning, got \(controller.state)"); return
        }

        #expect(await enrichmentStore.recordedNames == ["write the report"], "recorded exactly once, at the original manual completion — the chained focus's own completion must never record again")
    }

    @Test("a focus cancelled before completing leaves no trace in the recent-task history, even though a name was typed (AC-04)")
    func cancelledFocusLeavesNoTrace() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let enrichmentStore = SpySessionEnrichmentStoring()
        let coordinator = SessionPersistenceCoordinator(store: store, enrichmentStore: enrichmentStore)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: "write the report")
        controller.cancel()

        // Positive barrier before a negative assertion (review round 5, R5-F10). A fixed sleep
        // followed only by `isEmpty` passes VACUOUSLY if the coordinator's Task had not been
        // scheduled yet — "nothing happened" and "nothing happened YET" are indistinguishable, so a
        // real regression could ship green. Waiting for the transition write to land first proves
        // the window was actually long enough for a history write to have occurred had one been owed.
        _ = await eventually { await !store.writeLog.isEmpty }

        #expect(await enrichmentStore.recordedNames.isEmpty, "a cancelled focus must leave no trace in the history, regardless of what was typed into it")
    }

    @Test("a focus ended early leaves no trace in the recent-task history, even though a name was typed (AC-04, review F4)")
    func endedEarlyFocusLeavesNoTrace() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let enrichmentStore = SpySessionEnrichmentStoring()
        let coordinator = SessionPersistenceCoordinator(store: store, enrichmentStore: enrichmentStore)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: "write the report")
        controller.endEarly() // emits a PARTIAL FocusSession (actual < planned) — not a completion

        // Positive barrier before a negative assertion (review round 5, R5-F10) — see
        // `cancelledFocusLeavesNoTrace` for why a bare sleep + `isEmpty` can pass vacuously.
        _ = await eventually { await !store.writeLog.isEmpty }

        #expect(await enrichmentStore.recordedNames.isEmpty, "ending early must leave no trace in the history, regardless of what was typed into it — before this fix, the partial record's non-nil session still recorded the name")
    }

    @Test("a recordTaskName write that throws is counted on the enrichment failure counter and shown in the Settings window (review round 3, R3-F7/T-F6/T-F7)")
    func recordTaskNameFailureIsCountedAndSurfacedInSettings() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let enrichmentStore = SpySessionEnrichmentStoring()
        await enrichmentStore.setShouldThrowOnRecordTaskName(true)
        let coordinator = SessionPersistenceCoordinator(store: store, enrichmentStore: enrichmentStore)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: "write the report")
        clock.advance(by: .seconds(1600)) // past the deadline; overtime is on by MVP defaults
        controller.tick()
        controller.finishOvertime() // the actual completion — a manually-typed name is now eligible
        try await Task.sleep(for: .milliseconds(30))

        #expect(
            coordinator.consecutiveEnrichmentWriteFailures == 1,
            "R2-F8 routed recordTaskName through performEnrichmentWrite specifically so a throwing write here would be counted, exactly like the other three enrichment writes"
        )
        await coordinator.refreshPendingNotice()
        #expect(
            coordinator.pendingSettingsNotice == .enrichmentWriteFailure,
            "recordTaskName's failure must surface in the Settings-scoped seam too (R2-F10 added .enrichmentWriteFailure to settingsNoticePriority for exactly this)"
        )
    }

    @Test("a successful retry after a failed enrichment write clears the stale banner (review round 2 R2-F11, round 3 R3-F7/T-F8)")
    func successfulRetryClearsStaleEnrichmentBanner() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let enrichmentStore = SpySessionEnrichmentStoring()
        await enrichmentStore.setShouldThrowOnRecordTaskName(true)
        let coordinator = SessionPersistenceCoordinator(store: store, enrichmentStore: enrichmentStore)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: "write the report")
        clock.advance(by: .seconds(1600))
        controller.tick()
        controller.finishOvertime() // first completion — the write throws
        try await Task.sleep(for: .milliseconds(30))
        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingSettingsNotice == .enrichmentWriteFailure, "sanity: the failure banner is showing before the recovery below")

        await enrichmentStore.setShouldThrowOnRecordTaskName(false)
        controller.cancel() // TimerEngine.start only accepts .idle — finishOvertime left it at .awaitingNext
        controller.start(focusDuration: .seconds(1500), title: "review PRs")
        clock.advance(by: .seconds(1600))
        controller.tick()
        controller.finishOvertime() // second completion — the write now succeeds
        try await Task.sleep(for: .milliseconds(30))

        #expect(
            coordinator.consecutiveEnrichmentWriteFailures == 0,
            "a since-recovered write must reset the counter, mirroring commitSettings's own success branch"
        )
        #expect(
            coordinator.pendingSettingsNotice == nil,
            "the stale banner must clear on the successful retry, without an intervening manual refreshPendingNotice() call — R2-F11's own fix, now exercised by an enrichment write actually going through the fail-then-succeed sequence"
        )
    }
}
