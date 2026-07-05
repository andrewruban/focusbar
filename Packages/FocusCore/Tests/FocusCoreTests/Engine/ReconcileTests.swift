import Foundation
import Testing

@testable import FocusCore

/// T11 — `reconcile`: validity gate, restore-by-state, backward clamp, emit-on-restore
/// (AC-10/10b/11/14).
@Suite("reconcile")
struct ReconcileTests {

    private let d0 = Date(timeIntervalSince1970: 1000)

    private func reconciling(_ snapshot: Snapshot, at now: Instant) -> (TimerEngine, FocusSession?) {
        var engine = TimerEngine(clock: TestClock(now: now))
        let emitted = engine.reconcile(snapshot)
        return (engine, emitted)
    }

    // MARK: Validity gate (AC-14)

    @Test("an unrecognised schema version resets to idle without throwing")
    func invalidSchemaResets() {
        let snap = makeSnapshot(schemaVersion: 999, state: .focus(remaining: .seconds(100)), capturedAt: d0)
        let (engine, emitted) = reconciling(snap, at: d0)
        #expect(engine.state == .idle)
        #expect(emitted == nil)
    }

    @Test("a negative duration in the snapshot resets to idle")
    func negativeDurationResets() {
        let snap = makeSnapshot(state: .focus(remaining: .seconds(-5)), capturedAt: d0)
        let (engine, _) = reconciling(snap, at: d0)
        #expect(engine.state == .idle)
    }

    // MARK: Restore-by-state (AC-10 / AC-10b)

    @Test("focus with time left restores focus minus elapsed")
    func restoreFocusRunning() {
        let snap = makeSnapshot(state: .focus(remaining: .seconds(100)), capturedAt: d0)
        let (engine, emitted) = reconciling(snap, at: d0.addingTimeInterval(30))
        #expect(engine.state == .focus(remaining: .seconds(70)))
        #expect(emitted == nil)
    }

    @Test("focus past zero with overtime on restores overtime counting up")
    func restoreFocusIntoOvertime() {
        let snap = makeSnapshot(state: .focus(remaining: .seconds(100)), latched: makeLatched(overtime: true), capturedAt: d0)
        let (engine, emitted) = reconciling(snap, at: d0.addingTimeInterval(120))
        #expect(engine.state == .overtime(elapsed: .seconds(20)))
        #expect(emitted == nil)
    }

    @Test("focus past zero with overtime off emits the session, tally++, awaits break")
    func restoreFocusOvertimeOffEmits() throws {
        let snap = makeSnapshot(
            state: .focus(remaining: .seconds(100)),
            latched: makeLatched(focus: .seconds(100), overtime: false),
            cycle: makeCycle(tally: 0),
            capturedAt: d0
        )
        let (engine, emitted) = reconciling(snap, at: d0.addingTimeInterval(150))
        let session = try #require(emitted)
        #expect(session.planned == .seconds(100))
        #expect(session.actual == .seconds(100))
        #expect(session.overtime == .zero)
        #expect(engine.cycle.longBreakTally == 1)
        #expect(engine.state == .awaitingNext(next: .shortBreak))
    }

    @Test("focus past zero with overtime off emits the session carrying the snapshot's title (AC-19 across restore)")
    func restoreFocusOvertimeOffKeepsTitle() throws {
        let snap = makeSnapshot(
            state: .focus(remaining: .seconds(100)),
            latched: makeLatched(focus: .seconds(100), overtime: false),
            capturedAt: d0,
            title: "deep-work block"
        )
        let (_, emitted) = reconciling(snap, at: d0.addingTimeInterval(150))
        let session = try #require(emitted)
        #expect(session.title == "deep-work block")
    }

    @Test("reconcile emits a snapshot-deterministic session id — re-reconciling the same snapshot yields the same id")
    func reconcileEmitsDeterministicID() throws {
        let snap = makeSnapshot(
            state: .focus(remaining: .seconds(100)),
            latched: makeLatched(focus: .seconds(100), overtime: false),
            capturedAt: d0,
            title: "deep-work block"
        )
        let (_, first) = reconciling(snap, at: d0.addingTimeInterval(150))
        let (_, second) = reconciling(snap, at: d0.addingTimeInterval(150))
        #expect(try #require(first).id == (try #require(second)).id)
    }

    @Test("overtime restores with the accrued elapsed extended")
    func restoreOvertime() {
        let snap = makeSnapshot(state: .overtime(elapsed: .seconds(20)), latched: makeLatched(overtime: true), capturedAt: d0)
        let (engine, emitted) = reconciling(snap, at: d0.addingTimeInterval(10))
        #expect(engine.state == .overtime(elapsed: .seconds(30)))
        #expect(emitted == nil)
    }

    @Test("break with time left restores break minus elapsed")
    func restoreBreakRunning() {
        let snap = makeSnapshot(state: .breakRunning(.shortBreak, remaining: .seconds(300)), capturedAt: d0)
        let (engine, _) = reconciling(snap, at: d0.addingTimeInterval(100))
        #expect(engine.state == .breakRunning(.shortBreak, remaining: .seconds(200)))
    }

    @Test("break past its deadline completes without emit, awaiting a focus")
    func restoreBreakCompleted() {
        let snap = makeSnapshot(state: .breakRunning(.shortBreak, remaining: .seconds(300)), capturedAt: d0)
        let (engine, emitted) = reconciling(snap, at: d0.addingTimeInterval(400))
        #expect(engine.state == .awaitingNext(next: .focus))
        #expect(emitted == nil)
    }

    @Test("paused restores unchanged — time-invariant, elapsed ignored")
    func restorePausedInvariant() {
        let snap = makeSnapshot(state: .paused(Paused(segment: .focus, remaining: .seconds(50))), capturedAt: d0)
        let (engine, _) = reconciling(snap, at: d0.addingTimeInterval(1000))
        #expect(engine.state == .paused(Paused(segment: .focus, remaining: .seconds(50))))
    }

    @Test("awaitingNext and idle restore unchanged")
    func restoreRestingStates() {
        let (e1, _) = reconciling(makeSnapshot(state: .awaitingNext(next: .longBreak), capturedAt: d0), at: d0.addingTimeInterval(1000))
        #expect(e1.state == .awaitingNext(next: .longBreak))

        let (e2, _) = reconciling(makeSnapshot(state: .idle, capturedAt: d0), at: d0.addingTimeInterval(1000))
        #expect(e2.state == .idle)
    }

    // MARK: Backward clock (AC-11) — future capturedAt is a clamp, NOT a reset

    @Test("a future capturedAt clamps elapsed to zero and preserves the session (no reset)")
    func futureTimestampClampsNotReset() {
        let snap = makeSnapshot(state: .focus(remaining: .seconds(100)), capturedAt: d0.addingTimeInterval(50))
        let (engine, emitted) = reconciling(snap, at: d0)   // now is BEFORE capturedAt
        #expect(engine.state == .focus(remaining: .seconds(100)))   // unchanged, not reset, not negative
        #expect(emitted == nil)
    }

    @Test("a reconciled running focus keeps ticking from the restored remaining")
    func restoredFocusResumesTicking() {
        let clock = TestClock(now: d0)
        var engine = TimerEngine(clock: clock)
        _ = engine.reconcile(makeSnapshot(state: .focus(remaining: .seconds(100)), capturedAt: d0))
        clock.advance(by: .seconds(40))
        _ = engine.tick()
        #expect(engine.state == .focus(remaining: .seconds(60)))
    }
}
