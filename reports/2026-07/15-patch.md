# Code Patch — 2026-07

> Milestone: **v0.0.1** — the month's code changes as one patch.
> Totals: **92 files, +6,545 lines, 23 commits** (`04fb57c..HEAD`, 2026-07-03 → 07-05).

## Commits

```
7c3e5d4 2026-07-05 design: timer-core bootstrap sad.md
fee0cd1 2026-07-05 design: timer-core sad §1-§3 — intro/goals, constraints, context (C4 Context)
c751084 2026-07-05 design: timer-core sad §4-§5 — solution strategy (surface=library-sdk) + building blocks (C4 Container) + ADR-0001..0004
08828ad 2026-07-05 design: timer-core sad §6-§12 — runtime, deployment, crosscutting, ADR index, quality, risks, glossary + ADR-0005
5128677 2026-07-05 design: timer-core finalization (critic pass) — fix §3 six/five latching, resolve spec §8 OQ1, remove duplicate section stubs
ea1c901 2026-07-05 sequences: timer-core runtime flows — 6 flows (pause/resume, zero-completion, early-end/cancel, cycle, guards, defensive restore) covering all 20 ACs
34f58af 2026-07-05 data-model: timer-core (value-type model — no datastore, no migrations)
d94bd85 2026-07-05 chore(timer-core): scaffold FocusCore SwiftPM package + Swift Testing wiring
6243796 2026-07-05 feat(timer-core): observable state value types (TimerState, SegmentKind, Paused)
3a9fa2c 2026-07-05 feat(timer-core): record/input/error value types (FocusSession, AppSettings, Cycle, TimerError)
4fe2354 2026-07-05 feat(timer-core): engine-owned Snapshot value type + Instant alias
c484530 2026-07-05 feat(timer-core): Clock port + controllable TestClock + value builders
2a9fb65 2026-07-05 feat(timer-core): TimerEngine skeleton — init/state/snapshot/updateSettings + helpers
92eb3ad 2026-07-05 feat(timer-core): start + cancel commands with input & transition guards
d6d4820 2026-07-05 feat(timer-core): tick advance — countdown, overtime, completion, break, backward clamp
9b61f29 2026-07-05 feat(timer-core): pause + resume for focus and break
db520eb 2026-07-05 feat(timer-core): overtime terminals + early end (finishOvertime, convertToBreak, endFocus)
2dcbfde 2026-07-05 feat(timer-core): cycle sequencing — startNext, long/short selection, auto-start chaining
c624eda 2026-07-05 feat(timer-core): reconcile — validity gate, restore-by-state, backward clamp, emit-on-restore
253800f 2026-07-05 test(timer-core): KPI suites — transition safety, duration-integrity fuzz, reconcile scenarios
60eb5cf 2026-07-05 feat(timer-core): review fixes (title-on-restore, deterministic reconcile id) + SDD artifacts
b517590 2026-07-05 docs(reports): add 12-month roadmap + monthly report system
2ab669b 2026-07-05 docs(menu-bar-mvp): add spec + size (Month 1 / v0.1.0)
```

## Diffstat

```
 .github/PULL_REQUEST_TEMPLATE.md                   |  26 ++
 .gitignore                                         |   4 +
 CHANGELOG.md                                       |  23 +
 Makefile                                           |  27 ++
 Packages/FocusCore/Package.swift                   |  17 +
 .../Sources/FocusCore/Engine/TimerEngine.swift     | 287 +++++++++++++
 .../Sources/FocusCore/Engine/Transitions.swift     | 195 +++++++++
 .../FocusCore/Sources/FocusCore/FocusCore.swift    |   5 +
 .../Sources/FocusCore/Model/AppSettings.swift      |  66 +++
 .../FocusCore/Sources/FocusCore/Model/Cycle.swift  |  27 ++
 .../Sources/FocusCore/Model/FocusSession.swift     |  29 ++
 .../Sources/FocusCore/Model/Snapshot.swift         |  41 ++
 .../Sources/FocusCore/Model/TimerError.swift       |   6 +
 .../Sources/FocusCore/Model/TimerState.swift       |  39 ++
 .../FocusCore/Sources/FocusCore/Ports/Clock.swift  |   8 +
 .../FocusCoreTests/DurationIntegrityTests.swift    |  88 ++++
 .../Engine/CycleSequencingTests.swift              | 146 +++++++
 .../Engine/EngineSkeletonTests.swift               |  61 +++
 .../Engine/OvertimeTerminalsTests.swift            | 100 +++++
 .../FocusCoreTests/Engine/PauseResumeTests.swift   | 117 ++++++
 .../FocusCoreTests/Engine/ReconcileTests.swift     | 155 +++++++
 .../FocusCoreTests/Engine/StartCancelTests.swift   |  64 +++
 .../Tests/FocusCoreTests/Engine/TickTests.swift    | 195 +++++++++
 .../Tests/FocusCoreTests/Model/SnapshotTests.swift |  33 ++
 .../FocusCoreTests/Model/TimerStateTests.swift     |  45 ++
 .../FocusCoreTests/Model/ValueTypesTests.swift     |  94 +++++
 .../FocusCoreTests/ReconcileScenariosTests.swift   |  91 ++++
 .../Tests/FocusCoreTests/Support/Builders.swift    |  69 +++
 .../Tests/FocusCoreTests/Support/TestClock.swift   |  36 ++
 .../FocusCoreTests/Support/TestSupportTests.swift  |  56 +++
 .../FocusCoreTests/TransitionSafetyTests.swift     | 110 +++++
 ROADMAP.md                                         | 300 +++++++++++++
 docs/adr/0001-stack-swift-swiftui-swiftdata.md     |  31 ++
 .../adr/0002-module-structure-spm-core-thin-app.md |  36 ++
 docs/adr/0003-persistence-swiftdata.md             |  34 ++
 docs/adr/0004-project-generation-xcodegen.md       |  29 ++
 docs/architecture-map.md                           | 157 +++++++
 docs/deployment/README.md                          |  55 +++
 docs/features/_scaffold/tasks.json                 |  91 ++++
 docs/features/menu-bar-mvp/.size                   |   1 +
 docs/features/menu-bar-mvp/spec.md                 | 142 +++++++
 docs/features/timer-core/.size                     |   1 +
 docs/features/timer-core/CONTEXT.md                |  28 ++
 .../timer-core/_audit/data-model-2026-07-05.md     |  48 +++
 docs/features/timer-core/_review/pr-body.md        |  65 +++
 .../timer-core/_review/review-2026-07-05.md        |  84 ++++
 .../adr/0001-host-driven-pure-reducer.md           |  62 +++
 .../adr/0002-overtime-as-distinct-state.md         |  58 +++
 .../adr/0003-embed-latched-settings-in-snapshot.md |  57 +++
 .../adr/0004-engine-owns-snapshot-type.md          |  57 +++
 ...-illegal-transition-noop-invalid-input-error.md |  63 +++
 docs/features/timer-core/changelog.md              |  48 +++
 .../timer-core/contracts/api-sync-report.md        | 103 +++++
 docs/features/timer-core/contracts/public-api.md   | 373 +++++++++++++++++
 docs/features/timer-core/data-model.md             | 152 +++++++
 docs/features/timer-core/sad.md                    | 465 +++++++++++++++++++++
 docs/features/timer-core/spec.md                   | 226 ++++++++++
 docs/features/timer-core/tasks.json                | 129 ++++++
 .../timer-core/tasks/T1-state-value-types.md       |  38 ++
 .../tasks/T10-cycle-startnext-autostart.md         |  41 ++
 docs/features/timer-core/tasks/T11-reconcile.md    |  38 ++
 .../timer-core/tasks/T12-kpi-test-suites.md        |  38 ++
 .../tasks/T2-record-input-error-types.md           |  44 ++
 docs/features/timer-core/tasks/T3-snapshot-type.md |  37 ++
 .../timer-core/tasks/T4-test-clock-and-builders.md |  37 ++
 .../timer-core/tasks/T5-engine-skeleton.md         |  43 ++
 docs/features/timer-core/tasks/T6-start-cancel.md  |  36 ++
 docs/features/timer-core/tasks/T7-tick-advance.md  |  39 ++
 docs/features/timer-core/tasks/T8-pause-resume.md  |  37 ++
 .../tasks/T9-overtime-terminals-early-end.md       |  37 ++
 docs/features/timer-core/tasks/_epic.md            |  63 +++
 docs/features/timer-core/tasks/tracker.md          |  21 +
 docs/features/timer-core/test-plan.md              | 108 +++++
 focusbar_v1_plan.md                                | 268 ++++++++++++
 reports/2026-07/00-executive-summary.md            |  17 +
 reports/2026-07/01-product-goal.md                 |  17 +
 reports/2026-07/02-feature-overview.md             |  17 +
 reports/2026-07/03-core-changes.md                 |  16 +
 reports/2026-07/04-app-changes.md                  |  16 +
 reports/2026-07/05-persistence-changes.md          |  18 +
 reports/2026-07/06-devops-infrastructure.md        |  18 +
 reports/2026-07/07-testing-qa.md                   |  18 +
 reports/2026-07/08-security-reliability.md         |  17 +
 reports/2026-07/09-code-changes.md                 |  14 +
 reports/2026-07/10-technical-decisions.md          |  15 +
 reports/2026-07/11-known-issues.md                 |  16 +
 reports/2026-07/12-next-month-roadmap.md           |  18 +
 reports/2026-07/13-release-notes.md                |  19 +
 reports/2026-07/14-evidence-index.md               |  20 +
 reports/2026-07/15-patch.md                        |  28 ++
 reports/2026-07/work-log.md                        |  14 +
 scripts/reports/create-monthly-report.sh           | 167 ++++++++
 92 files changed, 6545 insertions(+)
```

## Engine source patch (production code)

The `FocusCore` engine source (`Packages/FocusCore/Sources`). Tests are in
`diffs/engine-tests.diff`; the complete patch incl. docs is `diffs/full.diff`.

```diff
diff --git a/Packages/FocusCore/Sources/FocusCore/Engine/TimerEngine.swift b/Packages/FocusCore/Sources/FocusCore/Engine/TimerEngine.swift
new file mode 100644
index 0000000..feafcc9
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/Engine/TimerEngine.swift
@@ -0,0 +1,287 @@
+import Foundation
+
+/// The timer reducer (contract §2). A value `struct`: the host owns it, calls the `mutating`
+/// commands, and re-reads `state` after each. Time comes only from the injected `Clock` — the
+/// engine never calls `Date()`. Non-concurrent: the host confines all calls to one actor
+/// (contract §4), so there is no internal locking.
+public struct TimerEngine {
+
+    /// Current observable state. Reflects the last advancing call's `clock.now`. Starts `.idle`.
+    /// Public read; module-internal write (the transition helpers in `Transitions.swift` set it).
+    public internal(set) var state: TimerState
+
+    /// The snapshot schema version this engine reads/writes (v1 — exactly one version, no migration).
+    public static let currentSchemaVersion: Int = 1
+
+    /// The injected time source. Internal (not private) so the transition helpers in
+    /// `Transitions.swift` can read it.
+    let clock: any Clock
+
+    /// Live settings, seeded by `start` and replaced by `updateSettings`. `nil` until first set.
+    /// The latched-5 apply from the next segment; the live `autoStartEnabled` applies at the next
+    /// terminal boundary.
+    private(set) var liveSettings: AppSettings?
+
+    /// The current segment's latched settings (embedded into every `snapshot()`). Module-internal
+    /// write (re-latched at segment entry by the transition helpers).
+    var latched: LatchedSettings
+
+    /// Cycle position + long-break tally. Module-internal write (set by the transition helpers).
+    var cycle: Cycle
+
+    /// The current focus title, captured at focus start; immutable for the session (AC-19).
+    /// Module-internal write (released by `settleAfterFocus`).
+    var title: String?
+
+    /// The wall-clock instant the current state's timing (`remaining`/`elapsed`) was computed.
+    /// `tick` advances by `clock.now − anchoredAt`; segment entry re-anchors to `clock.now`. Moves
+    /// only forward (`max`), so a backward clock cannot manufacture elapsed time (AC-11).
+    /// Module-internal write (advanced by `tick` and re-set at segment entry).
+    var anchoredAt: Instant
+
+    public init(clock: any Clock) {
+        self.clock = clock
+        self.state = .idle
+        self.liveSettings = nil
+        self.latched = LatchedSettings(
+            focusDuration: .zero,
+            shortBreakDuration: .zero,
+            longBreakDuration: .zero,
+            focusesBeforeLongBreak: 0,
+            overtimeEnabled: false
+        )
+        self.cycle = Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase)
+        self.title = nil
+        self.anchoredAt = clock.now
+    }
+
+    /// State-construction initializer used by the restore path (`reconcile`, T11) and by tests to
+    /// place the engine in a specific running state. `liveSettings` starts `nil` — a restored engine
+    /// has no live `AppSettings` until the host calls `updateSettings` (ADR-0003: reconcile is pure
+    /// of `AppSettings`).
+    init(
+        clock: any Clock,
+        state: TimerState,
+        latched: LatchedSettings,
+        cycle: Cycle,
+        title: String?,
+        anchoredAt: Instant
+    ) {
+        self.clock = clock
+        self.state = state
+        self.liveSettings = nil
+        self.latched = latched
+        self.cycle = cycle
+        self.title = title
+        self.anchoredAt = anchoredAt
+    }
+
+    // MARK: Settings lifecycle
+
+    /// Deliver a live `AppSettings` change. No transition, no emit — the latched-5 take effect from
+    /// the next segment entry; the live `autoStartEnabled` at the next terminal boundary.
+    public mutating func updateSettings(_ settings: AppSettings) {
+        liveSettings = settings
+    }
+
+    // MARK: Commands
+
+    /// Begin a focus segment (AC-01/07/19). Latches the 5 settings, captures the optional title,
+    /// enters `.focus`. A silent no-op outside `.idle` (AC-08); throws on a non-positive focus
+    /// duration (AC-07).
+    public mutating func start(settings: AppSettings, title: String?) throws {
+        guard state == .idle else { return }
+        guard settings.focusDuration > .zero else { throw TimerError.nonPositiveFocusDuration }
+
+        liveSettings = settings
+        latched = makeLatched(from: settings)
+        self.title = title
+        cycle = Cycle(currentSegment: .focus, longBreakTally: cycle.longBreakTally, position: .focusPhase)
+        state = .focus(remaining: settings.focusDuration)
+        anchoredAt = clock.now
+    }
+
+    /// Advance the running segment by `clock.now` (AC-02/03/11/12). No-op in `.idle`/`.paused`/
+    /// `.awaitingNext`. Focus/break count down; overtime counts up. Emits a `FocusSession` only on
+    /// an overtime-off focus completion.
+    public mutating func tick() -> FocusSession? {
+        let elapsed = clampedElapsed(since: anchoredAt)
+        anchoredAt = max(anchoredAt, clock.now)   // forward-only: a backward clock cannot rewind it
+
+        switch state {
+        case .idle, .paused, .awaitingNext:
+            return nil
+
+        case .focus(let remaining):
+            let newRemaining = remaining - elapsed
+            if newRemaining > .zero {
+                state = .focus(remaining: newRemaining)
+                return nil
+            }
+            if latched.overtimeEnabled {
+                state = .overtime(elapsed: elapsed - remaining)   // excess past the zero-crossing (≥ 0)
+                return nil
+            }
+            return completeFocusAtZero()
+
+        case .overtime(let accrued):
+            state = .overtime(elapsed: accrued + elapsed)
+            return nil
+
+        case .breakRunning(let kind, let remaining):
+            let newRemaining = remaining - elapsed
+            if newRemaining > .zero {
+                state = .breakRunning(kind, remaining: newRemaining)
+                return nil
+            }
+            completeBreak()
+            return nil
+        }
+    }
+
+    /// Freeze the running focus/break into `.paused` (AC-06/20). Settles the un-ticked elapsed into
+    /// the frozen remaining first, so the freeze reflects the pause instant. A no-op elsewhere —
+    /// including overtime (no pause in overtime, spec §8 OQ1).
+    public mutating func pause() {
+        let elapsed = clampedElapsed(since: anchoredAt)
+        switch state {
+        case .focus(let remaining):
+            state = .paused(Paused(segment: .focus, remaining: max(.zero, remaining - elapsed)))
+        case .breakRunning(let kind, let remaining):
+            state = .paused(Paused(segment: kind, remaining: max(.zero, remaining - elapsed)))
+        default:
+            return
+        }
+        anchoredAt = max(anchoredAt, clock.now)
+    }
+
+    /// Restore the exact prior focus/break from `.paused` (AC-06/20) and re-anchor to `clock.now`,
+    /// so the paused span is excluded from the countdown. A no-op from any non-paused state (AC-08).
+    public mutating func resume() {
+        guard case .paused(let paused) = state else { return }
+        switch paused.segment {
+        case .focus:
+            state = .focus(remaining: paused.remaining)
+        case .shortBreak, .longBreak:
+            state = .breakRunning(paused.segment, remaining: paused.remaining)
+        }
+        anchoredAt = clock.now
+    }
+
+    /// End overtime and record the focus (`actual = planned + overtime`, tally++), resting in
+    /// `.awaitingNext` (AC-16). A no-op outside `.overtime`.
+    public mutating func finishOvertime() -> FocusSession? {
+        guard case .overtime(let accrued) = state else { return nil }
+        let session = recordOvertimeFocus(accrued: accrued)
+        settleFocusBoundary()
+        return session
+    }
+
+    /// End overtime, record the focus (as `finishOvertime`, tally++) and open the cycle-dictated
+    /// break **immediately**, bypassing `.awaitingNext` even with auto-start off (AC-13). A no-op
+    /// outside `.overtime`.
+    public mutating func convertToBreak() -> FocusSession? {
+        guard case .overtime(let accrued) = state else { return nil }
+        let session = recordOvertimeFocus(accrued: accrued)
+        openBreak(nextBreakKind())
+        return session
+    }
+
+    /// End a focus early (AC-17): record a partial (`actual < planned`, `overtime = 0`) **without**
+    /// counting the tally, and rest in `.awaitingNext`. Not an auto-start boundary. A no-op outside
+    /// `.focus`.
+    public mutating func endFocus() -> FocusSession? {
+        guard case .focus(let remaining) = state else { return nil }
+        let session = recordPartialFocus(remaining: remaining)
+        settleAfterFocus()
+        return session
+    }
+
+    /// Open the cycle-dictated next segment from `.awaitingNext` (AC-04/05/07). The break kind was
+    /// decided when the focus completed (stored in `awaitingNext.next`); a focus-open re-applies the
+    /// positive-duration guard and, on failure, throws and stays `.awaitingNext`. No-op elsewhere.
+    public mutating func startNext() throws {
+        guard case .awaitingNext(let next) = state else { return }
+        switch next {
+        case .focus:
+            try openFocus()
+        case .shortBreak, .longBreak:
+            openBreak(next)
+        }
+    }
+
+    /// Abandon the current segment (AC-18): back to `.idle`, reset the tally, discard without
+    /// recording (distinct from `endFocus`). A no-op when already `.idle`.
+    public mutating func cancel() {
+        guard state != .idle else { return }
+        state = .idle
+        cycle = Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase)
+        title = nil
+    }
+
+    /// Restore state from a snapshot + `clock.now` (AC-10/10b/11/14). A pure total function: it
+    /// **never throws**, never re-reads `AppSettings` (uses `snapshot.latched`), and never applies
+    /// auto-start chaining. An invalid snapshot resets to `.idle`; a future `capturedAt` is an AC-11
+    /// clamp, not a reset. Emits a `FocusSession` only on the overtime-off focus-expiry path.
+    public mutating func reconcile(_ snapshot: Snapshot) -> FocusSession? {
+        guard isValid(snapshot) else {
+            resetToIdle()
+            return nil
+        }
+
+        latched = snapshot.latched
+        cycle = snapshot.cycle
+        title = snapshot.title                                     // preserve the focus title across restore (AC-19)
+        let elapsed = clampedElapsed(since: snapshot.capturedAt)   // max(0, now − capturedAt), AC-11
+        anchoredAt = clock.now
+
+        switch snapshot.state {
+        case .idle, .awaitingNext, .paused:
+            state = snapshot.state                                 // resting states restore unchanged
+            return nil
+
+        case .focus(let remaining):
+            let newRemaining = remaining - elapsed
+            if newRemaining > .zero {
+                state = .focus(remaining: newRemaining)
+                return nil
+            }
+            if snapshot.latched.overtimeEnabled {
+                state = .overtime(elapsed: elapsed - remaining)
+                return nil
+            }
+            // Snapshot-deterministic id so re-reconciling the same snapshot emits an identical
+            // record — reconcile is a pure total function (§7 determinism, guards N1 duplicates).
+            let id = deterministicSessionID(capturedAt: snapshot.capturedAt, planned: snapshot.latched.focusDuration)
+            return completeFocusAtZero(id: id, boundary: false)    // emit + tally++, never chains
+
+        case .overtime(let accrued):
+            state = .overtime(elapsed: accrued + elapsed)
+            return nil
+
+        case .breakRunning(let kind, let remaining):
+            let newRemaining = remaining - elapsed
+            if newRemaining > .zero {
+                state = .breakRunning(kind, remaining: newRemaining)
+                return nil
+            }
+            cycle = Cycle(currentSegment: cycle.currentSegment, longBreakTally: cycle.longBreakTally, position: .breakPhase)
+            state = .awaitingNext(next: .focus)                    // break completes; reconcile never chains
+            return nil
+        }
+    }
+
+    // MARK: Serialization out
+
+    /// Produce a serializable snapshot of the current state, stamping `capturedAt = clock.now`.
+    public func snapshot() -> Snapshot {
+        Snapshot(
+            schemaVersion: Self.currentSchemaVersion,
+            state: state,
+            latched: latched,
+            cycle: cycle,
+            capturedAt: clock.now,
+            title: title
+        )
+    }
+}
diff --git a/Packages/FocusCore/Sources/FocusCore/Engine/Transitions.swift b/Packages/FocusCore/Sources/FocusCore/Engine/Transitions.swift
new file mode 100644
index 0000000..ed6c2ff
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/Engine/Transitions.swift
@@ -0,0 +1,195 @@
+import Foundation
+
+/// Pure transition helpers shared by the engine's commands. No I/O beyond reading the injected
+/// clock; every function is a deterministic function of its inputs (ADR-0003).
+extension TimerEngine {
+
+    /// Embed the **five** latched settings from a live `AppSettings` at segment entry. The
+    /// `autoStartEnabled` flag is deliberately excluded — it is read live at each terminal
+    /// boundary, never latched.
+    func makeLatched(from settings: AppSettings) -> LatchedSettings {
+        LatchedSettings(
+            focusDuration: settings.focusDuration,
+            shortBreakDuration: settings.shortBreakDuration,
+            longBreakDuration: settings.longBreakDuration,
+            focusesBeforeLongBreak: settings.focusesBeforeLongBreak,
+            overtimeEnabled: settings.overtimeEnabled
+        )
+    }
+
+    /// A snapshot-deterministic `FocusSession.id` for the emit-on-restore path: packing the
+    /// snapshot's `capturedAt` and latched `focusDuration` into 16 bytes yields the same id for the
+    /// same snapshot, so re-`reconcile`-ing an unsettled focus snapshot cannot fabricate a second,
+    /// differently-identified record (§7 determinism / N1).
+    func deterministicSessionID(capturedAt: Instant, planned: Duration) -> UUID {
+        let words = (capturedAt.timeIntervalSince1970.bitPattern,
+                     UInt64(bitPattern: planned.components.seconds))
+        return withUnsafeBytes(of: words) { raw in
+            UUID(uuid: (raw[0], raw[1], raw[2], raw[3], raw[4], raw[5], raw[6], raw[7],
+                        raw[8], raw[9], raw[10], raw[11], raw[12], raw[13], raw[14], raw[15]))
+        }
+    }
+
+    /// Wall-clock elapsed since `capturedAt`, clamped to zero on a backward clock (AC-11).
+    func clampedElapsed(since capturedAt: Instant) -> Duration {
+        let delta = clock.now.timeIntervalSince(capturedAt)
+        return delta > 0 ? .seconds(delta) : .zero
+    }
+
+    /// The cycle-dictated next break: long once the tally has reached the latched threshold,
+    /// short otherwise (AC-04). Reads the post-increment tally.
+    func nextBreakKind() -> SegmentKind {
+        cycle.longBreakTally >= latched.focusesBeforeLongBreak ? .longBreak : .shortBreak
+    }
+
+    /// Record a full focus completion at the zero-crossing (overtime off, AC-03/09): emit a
+    /// `FocusSession` with `actual = planned`, `overtime = 0`, count the tally, and settle at the
+    /// auto-start boundary. Shared by `tick` (T7) and `reconcile`'s overtime-off focus-expiry
+    /// restore (T11 passes `boundary: false` — reconcile never chains).
+    mutating func completeFocusAtZero(id: UUID = UUID(), boundary: Bool = true) -> FocusSession {
+        let session = FocusSession(
+            id: id,
+            planned: latched.focusDuration,
+            actual: latched.focusDuration,
+            overtime: .zero,
+            title: title
+        )
+        cycle = Cycle(currentSegment: .focus, longBreakTally: cycle.longBreakTally + 1, position: .focusPhase)
+        if boundary {
+            settleFocusBoundary()
+        } else {
+            settleAfterFocus()
+        }
+        return session
+    }
+
+    /// Whether auto-start is live-on (read live at each terminal boundary; never latched).
+    var autoStartOn: Bool { liveSettings?.autoStartEnabled ?? false }
+
+    /// Rest after a focus terminal (the auto-start-off / non-boundary path): `.awaitingNext` with
+    /// the cycle-dictated next break; the focus title is released. Used by `endFocus` and reconcile.
+    mutating func settleAfterFocus() {
+        state = .awaitingNext(next: nextBreakKind())
+        title = nil
+    }
+
+    /// Settle at a focus auto-start *boundary* (tick completion, `finishOvertime`): chain into the
+    /// next break if auto-start is live-on, else rest in `.awaitingNext` (AC-15).
+    mutating func settleFocusBoundary() {
+        if autoStartOn {
+            openBreak(nextBreakKind())
+        } else {
+            settleAfterFocus()
+        }
+    }
+
+    /// Complete a break (AC-12): no emit. At this auto-start boundary, chain into the next focus if
+    /// auto-start is live-on — a non-positive focus duration refuses and rests (no livelock, AC-15).
+    mutating func completeBreak() {
+        cycle = Cycle(currentSegment: cycle.currentSegment, longBreakTally: cycle.longBreakTally, position: .breakPhase)
+        if autoStartOn {
+            do {
+                try openFocus()
+            } catch {
+                state = .awaitingNext(next: .focus)
+            }
+        } else {
+            state = .awaitingNext(next: .focus)
+        }
+    }
+
+    /// The reconcile validity gate (AC-14): the snapshot is honoured only if the schema version is
+    /// recognised, every timing duration is non-negative, and the tally is non-negative. A future
+    /// `capturedAt` is **not** checked here — that is an AC-11 clamp, not a reset.
+    func isValid(_ snapshot: Snapshot) -> Bool {
+        guard snapshot.schemaVersion == Self.currentSchemaVersion else { return false }
+        guard snapshot.cycle.longBreakTally >= 0 else { return false }
+
+        let stateDurations: [Duration]
+        switch snapshot.state {
+        case .idle, .awaitingNext:
+            stateDurations = []
+        case .focus(let remaining), .breakRunning(_, let remaining):
+            stateDurations = [remaining]
+        case .overtime(let elapsed):
+            stateDurations = [elapsed]
+        case .paused(let paused):
+            stateDurations = [paused.remaining]
+        }
+        let latchedDurations = [
+            snapshot.latched.focusDuration,
+            snapshot.latched.shortBreakDuration,
+            snapshot.latched.longBreakDuration,
+        ]
+        return (stateDurations + latchedDurations).allSatisfy { $0 >= .zero }
+    }
+
+    /// Reset to `.idle` on an invalid snapshot (AC-14) — no crash, no corrupt restore.
+    mutating func resetToIdle() {
+        state = .idle
+        cycle = Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase)
+        title = nil
+        anchoredAt = clock.now
+    }
+
+    /// Open a focus segment (shared by `startNext` (T10) and the auto-start break→focus chain):
+    /// re-latch the 5 from live settings and begin counting. Throws (before any mutation) on a
+    /// non-positive — or absent — live focus duration, leaving the state untouched (AC-07).
+    mutating func openFocus() throws {
+        guard let live = liveSettings, live.focusDuration > .zero else {
+            throw TimerError.nonPositiveFocusDuration
+        }
+        latched = makeLatched(from: live)
+        title = nil
+        cycle = Cycle(currentSegment: .focus, longBreakTally: cycle.longBreakTally, position: .focusPhase)
+        state = .focus(remaining: live.focusDuration)
+        anchoredAt = clock.now
+    }
+
+    /// Record an overtime terminal (AC-16/13/09): `actual = planned + overtime`, tally++. Settles
+    /// the un-ticked overtime elapsed to `clock.now` first.
+    mutating func recordOvertimeFocus(accrued: Duration) -> FocusSession {
+        let overtime = accrued + clampedElapsed(since: anchoredAt)
+        anchoredAt = max(anchoredAt, clock.now)
+        let planned = latched.focusDuration
+        let session = FocusSession(
+            id: UUID(),
+            planned: planned,
+            actual: planned + overtime,
+            overtime: overtime,
+            title: title
+        )
+        cycle = Cycle(currentSegment: .focus, longBreakTally: cycle.longBreakTally + 1, position: .focusPhase)
+        return session
+    }
+
+    /// Record an early-ended focus (AC-17/09): `actual = planned − remaining` (settled to now),
+    /// `overtime = 0`, **no** tally increment.
+    mutating func recordPartialFocus(remaining: Duration) -> FocusSession {
+        let settledRemaining = max(.zero, remaining - clampedElapsed(since: anchoredAt))
+        anchoredAt = max(anchoredAt, clock.now)
+        let planned = latched.focusDuration
+        return FocusSession(
+            id: UUID(),
+            planned: planned,
+            actual: max(.zero, planned - settledRemaining),
+            overtime: .zero,
+            title: title
+        )
+    }
+
+    /// Open a break segment (shared by `convertToBreak` (T9) and `startNext` (T10)): re-latch the 5
+    /// from live settings, size the break from the latched duration, reset the tally when opening a
+    /// long break (data-model: reset on long-break start), and begin counting.
+    mutating func openBreak(_ kind: SegmentKind) {
+        if let live = liveSettings {
+            latched = makeLatched(from: live)
+        }
+        let duration = (kind == .longBreak) ? latched.longBreakDuration : latched.shortBreakDuration
+        let tally = (kind == .longBreak) ? 0 : cycle.longBreakTally
+        cycle = Cycle(currentSegment: kind, longBreakTally: tally, position: .breakPhase)
+        state = .breakRunning(kind, remaining: duration)
+        title = nil
+        anchoredAt = clock.now
+    }
+}
diff --git a/Packages/FocusCore/Sources/FocusCore/FocusCore.swift b/Packages/FocusCore/Sources/FocusCore/FocusCore.swift
new file mode 100644
index 0000000..09b8371
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/FocusCore.swift
@@ -0,0 +1,5 @@
+// FocusCore — the timer-core engine (SDD feature `timer-core`).
+//
+// A pure value-type reducer: `TimerEngine` plus the observable `TimerState`, the emitted
+// `FocusSession` record, and the serializable `Snapshot`. No persistence, UI, or I/O — the
+// host drives `tick()` and owns the observable state. See docs/features/timer-core/.
diff --git a/Packages/FocusCore/Sources/FocusCore/Model/AppSettings.swift b/Packages/FocusCore/Sources/FocusCore/Model/AppSettings.swift
new file mode 100644
index 0000000..9098926
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/Model/AppSettings.swift
@@ -0,0 +1,66 @@
+import Foundation
+
+/// Input value consumed (not owned) by the engine. The engine reads six fields and **latches
+/// five** at segment entry; editing / validating / persisting `AppSettings` is out of scope
+/// (a separate settings module owns it).
+public struct AppSettings: Sendable, Equatable, Codable {
+    /// > 0 enforced at the engine's command boundary (AC-07); latched.
+    public let focusDuration: Duration
+    /// Trusted upstream; latched.
+    public let shortBreakDuration: Duration
+    /// Trusted upstream; latched.
+    public let longBreakDuration: Duration
+    /// The long-break threshold; trusted upstream; latched.
+    public let focusesBeforeLongBreak: Int
+    /// Latched.
+    public let overtimeEnabled: Bool
+    /// **Not latched** — read live at each terminal boundary (AC-10b/AC-15).
+    public let autoStartEnabled: Bool
+
+    public init(
+        focusDuration: Duration,
+        shortBreakDuration: Duration,
+        longBreakDuration: Duration,
+        focusesBeforeLongBreak: Int,
+        overtimeEnabled: Bool,
+        autoStartEnabled: Bool
+    ) {
+        self.focusDuration = focusDuration
+        self.shortBreakDuration = shortBreakDuration
+        self.longBreakDuration = longBreakDuration
+        self.focusesBeforeLongBreak = focusesBeforeLongBreak
+        self.overtimeEnabled = overtimeEnabled
+        self.autoStartEnabled = autoStartEnabled
+    }
+}
+
+/// The five settings latched at segment entry (embedded in `Snapshot`). Read once at segment
+/// entry, held for the whole segment — a mid-segment `AppSettings` change takes effect only from
+/// the next segment. The `autoStartEnabled` flag is deliberately absent (read live, never
+/// latched), so `reconcile` never consults it.
+public struct LatchedSettings: Sendable, Equatable, Codable {
+    /// > 0 (guarded at the command boundary — AC-07).
+    public let focusDuration: Duration
+    /// Trusted upstream (no validation here).
+    public let shortBreakDuration: Duration
+    /// Trusted upstream.
+    public let longBreakDuration: Duration
+    /// The long-break threshold; trusted upstream.
+    public let focusesBeforeLongBreak: Int
+    /// Read once at segment entry, held for the segment.
+    public let overtimeEnabled: Bool
+
+    public init(
+        focusDuration: Duration,
+        shortBreakDuration: Duration,
+        longBreakDuration: Duration,
+        focusesBeforeLongBreak: Int,
+        overtimeEnabled: Bool
+    ) {
+        self.focusDuration = focusDuration
+        self.shortBreakDuration = shortBreakDuration
+        self.longBreakDuration = longBreakDuration
+        self.focusesBeforeLongBreak = focusesBeforeLongBreak
+        self.overtimeEnabled = overtimeEnabled
+    }
+}
diff --git a/Packages/FocusCore/Sources/FocusCore/Model/Cycle.swift b/Packages/FocusCore/Sources/FocusCore/Model/Cycle.swift
new file mode 100644
index 0000000..c3dbd6a
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/Model/Cycle.swift
@@ -0,0 +1,27 @@
+import Foundation
+
+/// Cycle position + long-break tally (embedded in `Snapshot`). Together with the latched
+/// `focusesBeforeLongBreak`, `position` + `longBreakTally` dictate whether the next break is
+/// long or short.
+public struct Cycle: Sendable, Equatable, Codable {
+    public let currentSegment: SegmentKind
+    /// ≥ 0 — counts only focuses that **reached zero**; reset to 0 on long-break start or return
+    /// to idle. Not incremented by an early-ended focus (AC-17) or a break.
+    public let longBreakTally: Int
+    public let position: CyclePosition
+
+    public init(currentSegment: SegmentKind, longBreakTally: Int, position: CyclePosition) {
+        self.currentSegment = currentSegment
+        self.longBreakTally = longBreakTally
+        self.position = position
+    }
+}
+
+/// Where in the `focus → break → focus …` sequence the cycle is (finding F2, minimal two-phase
+/// marker).
+public enum CyclePosition: Sendable, Equatable, Codable {
+    /// Current/last segment is a focus → next is a break.
+    case focusPhase
+    /// Current/last segment is a break → next is a focus.
+    case breakPhase
+}
diff --git a/Packages/FocusCore/Sources/FocusCore/Model/FocusSession.swift b/Packages/FocusCore/Sources/FocusCore/Model/FocusSession.swift
new file mode 100644
index 0000000..45114d2
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/Model/FocusSession.swift
@@ -0,0 +1,29 @@
+import Foundation
+
+/// The emitted record — the only value that leaves the engine as a "record". Emitted per
+/// completed **focus** only (convert / finish-overtime / complete-at-zero / early-end); break
+/// completion emits nothing (AC-12).
+///
+/// Invariant (AC-09 / §7 KPI): the three durations are three separate, non-negative,
+/// non-overlapping values — `actual == planned + overtime` on the overtime path;
+/// `actual < planned, overtime == 0` on an early end.
+public struct FocusSession: Sendable, Equatable, Codable, Identifiable {
+    /// App-generated at focus start (repo ID convention).
+    public let id: UUID
+    /// The focus duration chosen at start (≥ 0).
+    public let planned: Duration
+    /// Real focused wall-clock, excluding paused spans (≥ 0).
+    public let actual: Duration
+    /// Only time accrued strictly after the zero-crossing (≥ 0; 0 when overtime disabled).
+    public let overtime: Duration
+    /// Optional, opaque, immutable for the session's life (AC-19).
+    public let title: String?
+
+    public init(id: UUID, planned: Duration, actual: Duration, overtime: Duration, title: String?) {
+        self.id = id
+        self.planned = planned
+        self.actual = actual
+        self.overtime = overtime
+        self.title = title
+    }
+}
diff --git a/Packages/FocusCore/Sources/FocusCore/Model/Snapshot.swift b/Packages/FocusCore/Sources/FocusCore/Model/Snapshot.swift
new file mode 100644
index 0000000..8e69a4c
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/Model/Snapshot.swift
@@ -0,0 +1,41 @@
+import Foundation
+
+/// The `Clock` port's wall-clock instant — must survive sleep/relaunch, so it is a wall-clock
+/// `Date`, never a monotonic clock. Defined here because `Snapshot.capturedAt` (T3) needs it
+/// before `Ports/Clock.swift` (T4); the `Clock` protocol consumes this same alias.
+public typealias Instant = Date
+
+/// The serializable restore value, owned by the engine (ADR-0004). Input/output of
+/// `reconcile(snapshot, clock.now)` — a pure total function (ADR-0003). Embeds `latched` so
+/// `reconcile` is pure of `AppSettings`, and `cycle` so restore sequences the next break.
+public struct Snapshot: Sendable, Equatable, Codable {
+    /// == `TimerEngine.currentSchemaVersion` (1) — the validity-gate field (AC-14).
+    public let schemaVersion: Int
+    public let state: TimerState
+    public let latched: LatchedSettings
+    public let cycle: Cycle
+    /// The wall-clock instant the snapshot was taken. `reconcile` computes
+    /// `elapsed = clock.now − capturedAt` (clamped ≥ 0, AC-11); a `capturedAt` later than `now`
+    /// is an AC-11 clamp, **not** a reset (N1 > future-timestamp reset).
+    public let capturedAt: Instant
+    /// The running focus's title (AC-19). Embedded so a focus completed by `reconcile`
+    /// (overtime-off past its deadline) emits a `FocusSession` carrying the title, and a restored
+    /// running focus keeps it for its eventual record. `nil` for non-focus / untitled states.
+    public let title: String?
+
+    public init(
+        schemaVersion: Int,
+        state: TimerState,
+        latched: LatchedSettings,
+        cycle: Cycle,
+        capturedAt: Instant,
+        title: String? = nil
+    ) {
+        self.schemaVersion = schemaVersion
+        self.state = state
+        self.latched = latched
+        self.cycle = cycle
+        self.capturedAt = capturedAt
+        self.title = title
+    }
+}
diff --git a/Packages/FocusCore/Sources/FocusCore/Model/TimerError.swift b/Packages/FocusCore/Sources/FocusCore/Model/TimerError.swift
new file mode 100644
index 0000000..3d7c932
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/Model/TimerError.swift
@@ -0,0 +1,6 @@
+/// The only typed error (ADR-0005). Illegal transitions are **silent no-ops** (no error); the
+/// only typed error is invalid input — a non-positive focus duration at any focus entry
+/// (`start` or `startNext`).
+public enum TimerError: Error, Sendable, Equatable {
+    case nonPositiveFocusDuration
+}
diff --git a/Packages/FocusCore/Sources/FocusCore/Model/TimerState.swift b/Packages/FocusCore/Sources/FocusCore/Model/TimerState.swift
new file mode 100644
index 0000000..dce6a3b
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/Model/TimerState.swift
@@ -0,0 +1,39 @@
+import Foundation
+
+/// The observable timer state. Timing lives on the state itself (contract D2 / ADR-0002):
+/// the host switches on the case and reads the payload each `tick` — the engine holds no timer.
+public enum TimerState: Sendable, Equatable, Codable {
+    /// Nothing running.
+    case idle
+    /// A focus segment counting **down** toward zero.
+    case focus(remaining: Duration)
+    /// Past the zero-crossing, counting **up** — overtime has no deadline (ADR-0002), so it
+    /// carries `elapsed`, never `remaining`.
+    case overtime(elapsed: Duration)
+    /// A short or long break counting **down**.
+    case breakRunning(SegmentKind, remaining: Duration)
+    /// Frozen; the payload is time-invariant (never decays while paused).
+    case paused(Paused)
+    /// Resting between segments; `startNext` opens `next`.
+    case awaitingNext(next: SegmentKind)
+}
+
+/// The unit of latching — a break's long/short-ness is intrinsic to the segment.
+public enum SegmentKind: Sendable, Equatable, Codable {
+    case focus
+    case shortBreak
+    case longBreak
+}
+
+/// The frozen payload of a paused segment: what was paused, and the remaining time at the
+/// pause instant. `segment` lets `resume` restore the exact prior case (AC-06/AC-20) and lets a
+/// paused snapshot restore time-invariantly (AC-10b).
+public struct Paused: Sendable, Equatable, Codable {
+    public let segment: SegmentKind
+    public let remaining: Duration
+
+    public init(segment: SegmentKind, remaining: Duration) {
+        self.segment = segment
+        self.remaining = remaining
+    }
+}
diff --git a/Packages/FocusCore/Sources/FocusCore/Ports/Clock.swift b/Packages/FocusCore/Sources/FocusCore/Ports/Clock.swift
new file mode 100644
index 0000000..91ab3a6
--- /dev/null
+++ b/Packages/FocusCore/Sources/FocusCore/Ports/Clock.swift
@@ -0,0 +1,8 @@
+import Foundation
+
+/// The injected time port. The engine **never calls `Date()`** directly; it reads `clock.now`.
+/// The app injects a real wall-clock; tests inject a controllable one. `Instant` is wall-clock
+/// (must survive sleep/relaunch — a monotonic clock would not).
+public protocol Clock: Sendable {
+    var now: Instant { get }
+}

```

## Full patch

The complete unified diff (source + tests + SDD docs + roadmap, 7,099 lines) lives at
`reports/2026-07/diffs/full.diff`. Regenerate any slice:

```bash
command git diff 04fb57c..HEAD               # everything
command git diff 04fb57c..HEAD -- <path>      # one area
command git show <hash>                       # one commit
```
