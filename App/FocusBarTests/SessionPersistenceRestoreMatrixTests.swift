import Testing
import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// T13 — spec §7 KPIs: "100% of restore-matrix scenarios pass" and "0 duplicates and 0 losses
/// across the crash-injection test set". Drives the REAL SessionStore + coordinator + an injected
/// controllable Clock — the app-level plumbing, proving it doesn't diverge from what the engine's
/// own (already exhaustively tested, Packages/FocusCore/Tests) `reconcile` guarantees, per
/// test-plan.md's stated rationale for this suite.
@MainActor
@Suite("Restore matrix — every TimerState × expired/not × clock scenario")
struct SessionPersistenceRestoreMatrixTests {

    /// Builds a fresh in-memory store, restores `snapshot` against a clock reading `now`, and
    /// returns the resulting controller for assertions.
    private func restored(_ snapshot: Snapshot, now: Instant) async throws -> SessionController {
        let container = try makeTestContainer()
        let store = SessionStore(container: container)
        try await store.saveLiveSnapshot(snapshot)
        let controller = SessionController(clock: TestClock(now: now))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        await coordinator.restore()
        return controller
    }

    private static let capturedAt = Date(timeIntervalSince1970: 1_700_000_000)
    private static let latchedOvertimeOn = LatchedSettings(
        focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
        longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4, overtimeEnabled: true
    )
    private static let latchedOvertimeOff = LatchedSettings(
        focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
        longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4, overtimeEnabled: false
    )
    private static let cycle = Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase)

    // MARK: idle

    @Test("idle / clock forward") func idleForward() async throws {
        let s = Snapshot(schemaVersion: 1, state: .idle, latched: Self.latchedOvertimeOn, cycle: Self.cycle, capturedAt: Self.capturedAt)
        let c = try await restored(s, now: Self.capturedAt.addingTimeInterval(500))
        #expect(c.state == .idle)
    }

    @Test("idle / clock backward") func idleBackward() async throws {
        let s = Snapshot(schemaVersion: 1, state: .idle, latched: Self.latchedOvertimeOn, cycle: Self.cycle, capturedAt: Self.capturedAt)
        let c = try await restored(s, now: Self.capturedAt.addingTimeInterval(-500))
        #expect(c.state == .idle)
    }

    @Test("idle / long sleep") func idleLongSleep() async throws {
        let s = Snapshot(schemaVersion: 1, state: .idle, latched: Self.latchedOvertimeOn, cycle: Self.cycle, capturedAt: Self.capturedAt)
        let c = try await restored(s, now: Self.capturedAt.addingTimeInterval(3 * 86_400))
        #expect(c.state == .idle)
    }

    // MARK: focus — not expired

    @Test("focus not expired / clock forward") func focusNotExpiredForward() async throws {
        let s = Snapshot(schemaVersion: 1, state: .focus(remaining: .seconds(1500)), latched: Self.latchedOvertimeOn, cycle: Self.cycle, capturedAt: Self.capturedAt)
        let c = try await restored(s, now: Self.capturedAt.addingTimeInterval(500))
        #expect(c.state == .focus(remaining: .seconds(1000)))
    }

    @Test("focus not expired / clock backward — elapsed clamps to zero (AC-09b)") func focusNotExpiredBackward() async throws {
        let s = Snapshot(schemaVersion: 1, state: .focus(remaining: .seconds(900)), latched: Self.latchedOvertimeOn, cycle: Self.cycle, capturedAt: Self.capturedAt)
        let c = try await restored(s, now: Self.capturedAt.addingTimeInterval(-100))
        #expect(c.state == .focus(remaining: .seconds(900)))
    }

    // MARK: focus — expired

    @Test("focus expired, overtime on / clock forward — becomes overtime") func focusExpiredForwardOvertimeOn() async throws {
        let s = Snapshot(schemaVersion: 1, state: .focus(remaining: .seconds(100)), latched: Self.latchedOvertimeOn, cycle: Self.cycle, capturedAt: Self.capturedAt)
        let c = try await restored(s, now: Self.capturedAt.addingTimeInterval(150))
        #expect(c.state == .overtime(elapsed: .seconds(50)))
    }

    @Test("focus expired, overtime on / long sleep — large overtime") func focusExpiredLongSleepOvertimeOn() async throws {
        let s = Snapshot(schemaVersion: 1, state: .focus(remaining: .seconds(100)), latched: Self.latchedOvertimeOn, cycle: Self.cycle, capturedAt: Self.capturedAt)
        let c = try await restored(s, now: Self.capturedAt.addingTimeInterval(86_400))
        #expect(c.state == .overtime(elapsed: .seconds(86_300)))
    }

    @Test("focus expired, overtime off / clock forward — completes, records, rests") func focusExpiredForwardOvertimeOff() async throws {
        let s = Snapshot(schemaVersion: 1, state: .focus(remaining: .seconds(100)), latched: Self.latchedOvertimeOff, cycle: Self.cycle, capturedAt: Self.capturedAt, title: "deep-work block")
        let container = try makeTestContainer()
        let store = SessionStore(container: container)
        try await store.saveLiveSnapshot(s)
        let controller = SessionController(clock: TestClock(now: Self.capturedAt.addingTimeInterval(150)))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        await coordinator.restore()

        if case .awaitingNext(let next) = controller.state {
            #expect(next == .shortBreak)
        } else {
            Issue.record("expected .awaitingNext after an overtime-off completion, got \(controller.state)")
        }
        let history = try await store.loadHistory()
        #expect(history.sessions.count == 1)
        #expect(history.sessions.first?.title == "deep-work block")
    }

    // MARK: overtime

    @Test("overtime / clock forward — elapsed increases") func overtimeForward() async throws {
        let s = Snapshot(schemaVersion: 1, state: .overtime(elapsed: .seconds(60)), latched: Self.latchedOvertimeOn, cycle: Self.cycle, capturedAt: Self.capturedAt)
        let c = try await restored(s, now: Self.capturedAt.addingTimeInterval(40))
        #expect(c.state == .overtime(elapsed: .seconds(100)))
    }

    @Test("overtime / long sleep — elapsed grows a lot") func overtimeLongSleep() async throws {
        let s = Snapshot(schemaVersion: 1, state: .overtime(elapsed: .seconds(60)), latched: Self.latchedOvertimeOn, cycle: Self.cycle, capturedAt: Self.capturedAt)
        let c = try await restored(s, now: Self.capturedAt.addingTimeInterval(7200))
        #expect(c.state == .overtime(elapsed: .seconds(7260)))
    }

    // MARK: breakRunning

    @Test("break not expired / clock forward") func breakNotExpiredForward() async throws {
        let s = Snapshot(schemaVersion: 1, state: .breakRunning(.shortBreak, remaining: .seconds(300)), latched: Self.latchedOvertimeOn, cycle: Self.cycle, capturedAt: Self.capturedAt)
        let c = try await restored(s, now: Self.capturedAt.addingTimeInterval(100))
        #expect(c.state == .breakRunning(.shortBreak, remaining: .seconds(200)))
    }

    @Test("break expired / clock forward — rests awaiting next focus") func breakExpiredForward() async throws {
        let s = Snapshot(schemaVersion: 1, state: .breakRunning(.shortBreak, remaining: .seconds(60)), latched: Self.latchedOvertimeOn, cycle: Self.cycle, capturedAt: Self.capturedAt)
        let c = try await restored(s, now: Self.capturedAt.addingTimeInterval(120))
        #expect(c.state == .awaitingNext(next: .focus))
    }

    // MARK: paused — time-invariant

    @Test("paused / clock forward — unchanged (time-invariant)") func pausedForward() async throws {
        let paused = Paused(segment: .focus, remaining: .seconds(750))
        let s = Snapshot(schemaVersion: 1, state: .paused(paused), latched: Self.latchedOvertimeOn, cycle: Self.cycle, capturedAt: Self.capturedAt)
        let c = try await restored(s, now: Self.capturedAt.addingTimeInterval(500))
        #expect(c.state == .paused(paused))
    }

    @Test("paused / long sleep — still unchanged, no decay") func pausedLongSleep() async throws {
        let paused = Paused(segment: .shortBreak, remaining: .seconds(120))
        let s = Snapshot(schemaVersion: 1, state: .paused(paused), latched: Self.latchedOvertimeOn, cycle: Self.cycle, capturedAt: Self.capturedAt)
        let c = try await restored(s, now: Self.capturedAt.addingTimeInterval(5 * 86_400))
        #expect(c.state == .paused(paused))
    }

    // MARK: awaitingNext

    @Test("awaitingNext / clock forward — unchanged") func awaitingNextForward() async throws {
        let s = Snapshot(schemaVersion: 1, state: .awaitingNext(next: .shortBreak), latched: Self.latchedOvertimeOn, cycle: Self.cycle, capturedAt: Self.capturedAt)
        let c = try await restored(s, now: Self.capturedAt.addingTimeInterval(1000))
        #expect(c.state == .awaitingNext(next: .shortBreak))
    }
}

@MainActor
@Suite("Crash injection — 0 duplicates, 0 losses (spec §7 KPI)")
struct SessionPersistenceCrashInjectionTests {

    /// Both of spec §7's named windows ("crash before snapshot update", "crash before record
    /// write") collapse into the SAME atomic boundary under ADR-0002 — a single
    /// `ModelContext.save()` covers both the record and the snapshot advance.
    ///
    /// These used to stage rows on a throwaway ModelContext and never save it, then assert the
    /// rows were invisible. That asserts SwiftData's transaction semantics, not this feature's
    /// code, and stayed green even if recordCompletedFocus were split into two commits. The
    /// failure is now injected INSIDE the write — between the record insert and the commit — via
    /// a snapshot that cannot be JSON-encoded (review 2026-08-05, F10).

    private func makeStore() throws -> (SessionStore, ModelContainer) {
        let container = try makeTestContainer()
        return (SessionStore(container: container), container)
    }

    /// Non-finite capturedAt -> JSONEncoder throws inside the store's snapshot upsert, after the
    /// completed-focus record has already been inserted into the context.
    private func unencodableSnapshot() -> Snapshot {
        makeSnapshot(capturedAt: Date(timeIntervalSince1970: .infinity))
    }

    @Test("a crash mid-write leaves neither the record nor the snapshot advance visible")
    func crashMidWriteAppliesNeitherHalf() async throws {
        let (store, _) = try makeStore()
        let session = makeFocusSession()

        await #expect(throws: (any Error).self) {
            try await store.recordCompletedFocus(session, advancingTo: unencodableSnapshot())
        }

        #expect(try await store.loadHistory().sessions.isEmpty,
                "0 duplicates — a half-applied crash must leave no record behind")
        #expect(try await store.loadLiveSnapshot() == nil,
                "the two halves rise and fall together")
    }

    @Test("after the crash the real write still lands both halves — 0 losses")
    func recoveryAfterCrashLandsBothHalves() async throws {
        let (store, _) = try makeStore()
        let session = makeFocusSession()
        let advanced = makeSnapshot(state: .awaitingNext(next: .shortBreak))

        _ = try? await store.recordCompletedFocus(session, advancingTo: unencodableSnapshot())
        try await store.recordCompletedFocus(session, advancingTo: advanced)

        #expect(try await store.loadHistory().sessions.map(\.id) == [session.id],
                "0 losses — exactly one record once the write actually commits")
        #expect(try await store.loadLiveSnapshot() != nil)
    }

    /// AC-06's store-level backstop: `StoredFocusSession`'s `@Attribute(.unique) id` upserts, so a
    /// completed focus offered twice cannot become two rows. This is the mechanism only — it drives
    /// `SessionStore` directly and never calls `restore()`. The AC-06 property is pinned end-to-end
    /// through the **wake** path by `repeatedWakesDoNotDuplicate` (`SessionPersistenceHistoryAndSleepTests`)
    /// — its own `restore()` call is a fresh-install no-op that only sets `hasCompletedRestore`; the
    /// dedupe it proves happens across two `realignAfterWake()` calls, not through `restore()` itself.
    /// No test in this repo replays AC-06's *relaunch* scenario at the coordinator level; this test's
    /// earlier name claimed that coverage and did not carry it (review round 19, F166). The
    /// second-`restore()` case in `SessionPersistenceLifecycleRaceTests` was also cited as an
    /// end-to-end pin, wrongly — it drives a test double, completes no focus, and never reads
    /// history; it pins F148's second-call no-op guard, not AC-06 (review round 20, F170; the
    /// restore-vs-wake distinction corrected review round 21, F176).
    @Test("the same completed focus offered twice yields one row — the unique-id backstop")
    func duplicateRecordCollapsesOnUniqueID() async throws {
        let (store, _) = try makeStore()
        let session = makeFocusSession()

        try await store.recordCompletedFocus(session, advancingTo: makeSnapshot())
        try await store.recordCompletedFocus(session, advancingTo: makeSnapshot())

        #expect(try await store.loadHistory().sessions.count == 1,
                "a completed focus appears exactly once, however often it is offered to the store")
    }
}
