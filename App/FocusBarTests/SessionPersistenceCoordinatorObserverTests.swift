import Testing
import Foundation
import FocusCore
import FocusData
@testable import FocusBar

/// A call-recording double for `SessionEnrichmentStoring` — T7's fan-out target for recording a
/// manually-typed task name on focus completion (AC-04/AC-14).
actor SpySessionEnrichmentStoring: SessionEnrichmentStoring {
    private(set) var recordedNames: [String] = []

    func attachNote(_ text: String?, to sessionID: UUID) async throws {}
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { false }
    func recentTaskNames() async throws -> [String] { [] }
    func recordTaskName(_ name: String) async throws { recordedNames.append(name) }
    func removeTaskName(_ name: String) async throws {}
    func loadSoundMuted() async throws -> Bool { false }
    func saveSoundMuted(_ muted: Bool) async throws {}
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
        try await Task.sleep(for: .milliseconds(30))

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
        try await Task.sleep(for: .milliseconds(30))

        #expect(await enrichmentStore.recordedNames.isEmpty, "ending early must leave no trace in the history, regardless of what was typed into it — before this fix, the partial record's non-nil session still recorded the name")
    }
}
