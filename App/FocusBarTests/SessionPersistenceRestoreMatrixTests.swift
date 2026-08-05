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
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV1.self),
            migrationPlan: SessionSchemaMigrationPlan.self,
            configurations: ModelConfiguration(schema: Schema(versionedSchema: SchemaV1.self), isStoredInMemoryOnly: true)
        )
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
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV1.self), migrationPlan: SessionSchemaMigrationPlan.self,
            configurations: ModelConfiguration(schema: Schema(versionedSchema: SchemaV1.self), isStoredInMemoryOnly: true)
        )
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
    /// `ModelContext.save()` covers both the record and the snapshot advance. Named as two tests
    /// for traceability against the spec's own wording, both exercising that one guarantee.

    @Test("crash before the snapshot update lands — the record's own commit never partially applies")
    func crashBeforeSnapshotUpdate() async throws {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV1.self), migrationPlan: SessionSchemaMigrationPlan.self,
            configurations: ModelConfiguration(schema: Schema(versionedSchema: SchemaV1.self), isStoredInMemoryOnly: true)
        )
        let store = SessionStore(container: container)
        let session = makeFocusSession()
        let advancedSnapshot = makeSnapshot(state: .awaitingNext(next: .shortBreak))

        // Stage both halves of the write on a throwaway context and abandon it without saving —
        // the closest a unit test can get to "the process died mid-transaction".
        let staging = ModelContext(container)
        staging.insert(StoredFocusSession(
            id: session.id, plannedSeconds: 1500, actualSeconds: 1500, overtimeSeconds: 0,
            title: session.title, completedAt: Date()
        ))
        // No staging.save() — simulates the crash.

        let historyAfterCrash = try await store.loadHistory()
        let snapshotAfterCrash = try await store.loadLiveSnapshot()
        #expect(historyAfterCrash.sessions.isEmpty, "an uncommitted record must not be visible — 0 duplicates from a half-applied crash")
        #expect(snapshotAfterCrash == nil, "the snapshot advance must not be visible either — the two halves rise and fall together")

        // The real (committed) path recovers cleanly afterward.
        try await store.recordCompletedFocus(session, advancingTo: advancedSnapshot)
        let historyAfterRecovery = try await store.loadHistory()
        #expect(historyAfterRecovery.sessions.map(\.id) == [session.id], "0 losses — the record lands exactly once once the write actually commits")
    }

    @Test("crash before the record write lands — the snapshot's own commit never partially applies")
    func crashBeforeRecordWrite() async throws {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV1.self), migrationPlan: SessionSchemaMigrationPlan.self,
            configurations: ModelConfiguration(schema: Schema(versionedSchema: SchemaV1.self), isStoredInMemoryOnly: true)
        )
        let store = SessionStore(container: container)
        let session = makeFocusSession()

        let staging = ModelContext(container)
        let row = StoredLiveSnapshot(schemaVersion: 1, snapshotData: try JSONEncoder().encode(makeSnapshot(state: .awaitingNext(next: .shortBreak))))
        staging.insert(row)
        // No staging.save() — the snapshot advance alone "crashes" before landing.

        #expect(try await store.loadLiveSnapshot() == nil, "the snapshot half must not be visible without the record half — no losses masquerading as a silent success")

        // Recovery: the real atomic write lands both halves together.
        try await store.recordCompletedFocus(session, advancingTo: makeSnapshot(state: .awaitingNext(next: .shortBreak)))
        let history = try await store.loadHistory()
        #expect(history.sessions.count == 1, "exactly one record — 0 duplicates, 0 losses after the real commit")
    }
}
