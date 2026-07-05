# Feature Overview — 2026-07

> Milestone: v0.0.1 — "Timer Core & Project Foundation"

## Delivered features

### F-1 · Headless timer engine (`timer-core`)
A pure, host-driven reducer modelling the full session loop. States: `idle`, `focus(remaining)`, `overtime(elapsed)`, `breakRunning(kind, remaining)`, `paused`, `awaitingNext(next)`. Commands: `start`, `tick`, `pause`, `resume`, `endFocus`, `finishOvertime`, `convertToBreak`, `startNext`, `cancel`, `reconcile`, `snapshot`.

### F-2 · Overtime as a first-class state
When a focus reaches zero and overtime is enabled, the engine enters a distinct `overtime` state and counts **up** from the zero-crossing until the Engineer finishes it or converts it to a break. Time past zero is captured separately, never conflated with planned time.

### F-3 · Truthful session records
Each completed focus emits a `FocusSession` with **planned / actual / overtime** as three separate, non-negative, non-overlapping durations (`actual = planned + overtime` on the overtime path; `actual < planned, overtime = 0` on an early end).

### F-4 · Pause / resume without losing time
Pause freezes the exact remaining time; resume continues from it. A paused snapshot is time-invariant on restore (elapsed wall-clock, including sleep, is ignored).

### F-5 · Cycle sequencing
The engine dictates focus → break → focus, offering a **long break** after the configured number of focuses that reached zero, and supports auto-start chaining (on) or resting in `awaitingNext` (off).

### F-6 · Deterministic reconciliation (the trust core — N1)
`reconcile(snapshot, now)` is a pure total function that restores the correct state across relaunch and sleep/wake: resumes a running focus/break with reduced remaining, lands in overtime past a passed deadline, completes+emits an overtime-off focus, and applies a validity gate (reset-to-idle on a corrupt snapshot) with a backward-clock clamp.

### F-7 · Project foundation & process
The SPM package + Swift Testing wiring, 4 global stack ADRs, the architecture map, the 12-month roadmap, and the monthly-report system.

## User stories served (from `timer-core/spec.md`)

US-01 start focus · US-02 keep working past zero · US-03 pause/resume · US-04 truthful record · US-05 recover after quit/sleep · US-06 progress the cycle · US-07 turn overtime off. All seven are covered by the 20 acceptance criteria and their tests.

## Acceptance criteria

20 ACs (AC-01…AC-20) in `docs/features/timer-core/spec.md`, each traced to a test. Coverage spans happy paths, the invalid-duration guard (AC-07), illegal-transition no-ops (AC-08), the three-duration invariant (AC-09), and the full restore matrix (AC-10/10b/11/14).

## Before / after behaviour

| | Before (start of July) | After (v0.0.1) |
|---|---|---|
| Timer logic | none | complete, tested state machine |
| Overtime | concept only | first-class state, counts up |
| Restore across quit/sleep | none | deterministic `reconcile`, ≥12 scenarios green |
| Engineering process | none | full SDD pipeline + ADRs |
| App | none | spec'd (`menu-bar-mvp`), not yet built |

## Limitations (honest scope)

The engine has **no UI and no persistence** — it is a library consumed by future features. You interact with it this month only through its tests. See `11-known-issues.md`.

## Usage example (the intended host loop)

```swift
var engine = TimerEngine(clock: SystemClock())
try engine.start(settings: settings, title: "deep-work block")   // → .focus(remaining:)
if let done = engine.tick() { store.record(done) }               // advance ≤1s while counting
store.save(engine.snapshot())                                    // persist live snapshot
if let done = engine.reconcile(store.lastSnapshot()) { store.record(done) }  // on relaunch
```
