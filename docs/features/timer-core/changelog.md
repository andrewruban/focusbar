# Changelog — timer-core

## timer-core — overtime-aware headless timer engine

**What:** FocusBar now has its core state machine — a pure, headless timer engine (`FocusCore`)
that drives the full `focus → overtime → break → focus` pomodoro loop with pause/resume, keeps
counting *past zero* into a first-class overtime state instead of hard-stopping, and records every
completed focus as three separate values (planned / actual / overtime). It reconciles the correct
state from a snapshot + the current time, so an in-progress session survives quit and sleep/wake
and is never silently lost.

**Why:** Engineers doing deep work get broken out of flow by timers that hard-stop at zero and log
the *planned* 25/50 minutes instead of the *real* time worked ([spec](./spec.md) §1–§2, v1 pains
#1–#2). This is the first feature after the greenfield scaffold and the trust gate for the whole
app (N1 — never lose a session): nothing else (menu bar, notifications, worklog, stats) can be
built until the engine's state model and reconciliation exist. Key decisions:
[ADR-0001](./adr/0001-host-driven-pure-reducer.md) (host-driven pure reducer — the engine holds no
`Timer`, schedules no wakeups), [ADR-0002](./adr/0002-overtime-as-distinct-state.md) (overtime as a
distinct up-counting state), [ADR-0003](./adr/0003-embed-latched-settings-in-snapshot.md) (embed the
latched settings in the snapshot so `reconcile` is pure of `AppSettings`),
[ADR-0004](./adr/0004-engine-owns-snapshot-type.md) (the engine owns the snapshot value type),
[ADR-0005](./adr/0005-illegal-transition-noop-invalid-input-error.md) (illegal transitions are
silent no-ops; only a non-positive focus duration throws).

**How to use:** Consume the `FocusCore` SwiftPM library (`Packages/FocusCore`). The host owns a
`TimerEngine` value, injects a `Clock`, drives it at a 1 s cadence, and re-reads `state` after each
call. Public surface is in [`contracts/public-api.md`](./contracts/public-api.md). Example:

```swift
var engine = TimerEngine(clock: wallClock)
try engine.start(settings: appSettings, title: "write the RFC")   // → .focus(remaining:)
let record = engine.tick()                                        // drive each second
// on relaunch:
let restored = engine.reconcile(savedSnapshot)                    // pure of AppSettings; emits if a focus expired while closed
```

**Operational notes:**
- Migration: <!-- none — no persistence in this feature; the engine only *emits* a serializable `Snapshot`, a later session-persistence feature stores it (spec §3). -->
- Feature flag / config: <!-- none. --> Behaviour defaults: overtime **on**, auto-start **off**
  (spec §1 assumption ledger).
- Rollback: pure library addition under `Packages/FocusCore`; no wired consumers yet — revert the
  branch to back out.

**Acceptance criteria delivered:** AC-01…AC-20 (incl. AC-10b) — start/countdown, overtime,
overtime-off completion, long-break tally, manual `awaitingNext`, pause/resume (focus + break),
positive-duration guard, illegal-transition no-ops, three-value recording, relaunch + sleep/wake
reconciliation (incl. backward-clock clamp and snapshot validity gate), auto-start chaining,
finish/convert overtime, early end, cancel, and the optional immutable task title.
