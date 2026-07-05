# Epic — timer-core

> **Spec:** [spec.md](../spec.md) · **Design:** [sad.md](../sad.md) · **Data model:** [data-model.md](../data-model.md) · **API:** [public-api.md](../contracts/public-api.md) · **ADRs:** [adr/](../adr/)

## Goal

Build the headless, deterministic `TimerEngine` — the single source of truth for "what is the timer doing right now" — as a pure reducer over an injected `Clock` (spec §2). It drives the full `focus → overtime → break → focus` loop with overtime as a first-class state, and reconciles the correct state from a snapshot + the current time so an in-progress session survives relaunch and sleep/wake (N1). Shipping this epic unblocks every downstream surface (menu bar, persistence, notifications, stats) that *consumes* the engine.

## Scope

- **In:** the `library-sdk` surface only — `domain` value types (`TimerState`, `FocusSession`, `Snapshot` + embedded values) and the `app`-layer reducer (`TimerEngine` command handlers, `tick`, `reconcile`), plus the test support + KPI suites. All in `Packages/FocusCore` (`FocusCore` imports no AppKit/SwiftData).
- **Out (spec §3):** no persistence/storage, no UI/notifications/sounds/hotkeys, no stats/worklog/export, no settings editing/validation, no mode/preset selection. `Snapshot`/`FocusSession` are emitted values a downstream feature stores.

> **Precondition (not a task here):** the `FocusCore` SPM package skeleton + the `Clock` port are materialized by the greenfield foundation scaffold (`docs/features/_scaffold/tasks.json`, architecture-map §Module inventory). T4 confirms/authors `Ports/Clock.swift` if the scaffold left it a stub.

## Task map

```mermaid
flowchart LR
    T1[T1 domain: state types] --> T3[T3 domain: Snapshot]
    T2[T2 domain: record/input/error types] --> T3
    T3 --> T4[T4 tests: Clock stub + builders]
    T4 --> T5[T5 app: engine skeleton + latching]
    T5 --> T6[T6 app: start + cancel]
    T5 --> T7[T7 app: tick advance + overtime]
    T5 --> T8[T8 app: pause/resume]
    T7 --> T9[T9 app: overtime terminals + early end]
    T7 --> T10[T10 app: cycle + startNext + auto-start]
    T9 --> T10
    T3 --> T11[T11 app: reconcile]
    T7 --> T11
    T10 --> T12[T12 tests: KPI suites]
    T11 --> T12
```

Parallel branches: **T1 ∥ T2** (domain roots) start together; after T5, **T6 ∥ T7 ∥ T8** are logically independent (they share `TimerEngine.swift`, so `implement` serializes them into one file-overlap lane); **T11** branches off T7 alongside the T9→T10 chain.

## Tasks

See [tracker.md](./tracker.md) for status. Machine contract: [tasks.json](../tasks.json).

| # | Task | Layer | Blocked by | DoD (short) |
|---|---|---|---|---|
| T1 | Observable state value types (`TimerState`, `SegmentKind`, `Paused`) | domain | — | Codable round-trip passes for every state case + payloads |
| T2 | Record/input/error types (`FocusSession`, `AppSettings`, `LatchedSettings`, `Cycle`, `TimerError`) | domain | — | Types compile with contract conformances; three-duration shape asserted |
| T3 | Engine-owned `Snapshot` + `currentSchemaVersion` | domain | T1, T2 | Snapshot serialize→deserialize round-trip returns an equal value |
| T4 | Controllable test `Clock` stub + value builders | tests | T3 | Stub advances/reverses deterministically; builders compile |
| T5 | `TimerEngine` skeleton: `init(clock:)`, state, latching, `snapshot()`, `updateSettings`, elapsed clamp | app | T4 | Starts `.idle`; snapshot stamps `capturedAt`; latch + clamp helpers unit-tested |
| T6 | `start` + `cancel` with input & illegal-transition guards | app | T5 | `start` latches/guards/throws; `cancel` → `.idle`, resets tally, no emit |
| T7 | `tick` advance: countdown, zero→overtime, overtime-off completion, break completion, backward clamp | app | T5 | Each zero-boundary path + backward-clock clamp unit-tested |
| T8 | `pause` + `resume` (focus & break) | app | T5 | Frozen remaining restores exactly; time-invariant; no-op from `.idle` |
| T9 | Overtime terminals + early end: `finishOvertime`, `convertToBreak`, `endFocus` | app | T7 | Recording + tally rules per AC asserted |
| T10 | Cycle sequencing: `startNext`, long-vs-short selection, auto-start ON chaining | app | T7, T9 | Long/short from tally; chaining skips `awaitingNext`; guard re-applied |
| T11 | `reconcile`: validity gate + restore-by-state + backward clamp + emit-on-restore | app | T3, T7 | Each §3 restore row + reset-on-invalid + emit path unit-tested |
| T12 | KPI suites: exhaustive transitions, duration-integrity property/fuzz, reconcile scenarios | tests | T10, T11 | 100% transitions, 0 defective durations, ≥ 12 restore scenarios pass |

## Risks / Hard rules

- **`FocusCore` imports no AppKit and no SwiftData** (sad §2; architecture-map §Conventions) — pure value reducer only.
- **Never call `Date()` in core** — all time via the injected `Clock` port; elapsed clamped ≥ 0 identically in `tick` and `reconcile` (sad §8; AC-11).
- **`reconcile` is a pure total function of `(snapshot, clock.now)`** — never re-reads `AppSettings`, never consults `autoStartEnabled` (ADR-0003; QG-1). It settles only the snapshot's own segment and never re-applies auto-start chaining across crossed boundaries (AC-10b).
- **Error model (ADR-0005):** illegal transitions are silent no-ops; the only typed error is `TimerError.nonPositiveFocusDuration` at any focus entry (AC-07/AC-08).
- **N1 — never lose a session:** a future `capturedAt` is an AC-11 clamp, not a reset (AC-14); the overtime-off focus-expiry restore path must emit its `FocusSession`.
