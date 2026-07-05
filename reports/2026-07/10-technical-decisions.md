# Technical Decisions (ADR-style) — 2026-07

> Milestone: v0.0.1. Nine ADRs were written this month — 4 global (stack) + 5 feature (engine). Full text: `docs/adr/` and `docs/features/timer-core/adr/`.

## Global stack ADRs (`docs/adr/`)

- **ADR-0001 — Swift + SwiftUI + SwiftData.** Native macOS, no web views (N3); SwiftData for on-device persistence.
- **ADR-0002 — SPM core packages + thin app.** Core logic in `Packages/FocusCore` (pure, testable, no AppKit/SwiftData); the app target wires it to UI. This is what let the engine be built and tested in complete isolation this month.
- **ADR-0003 — SwiftData persistence** with `VersionedSchema` migrations (convention fixed for Month 2).
- **ADR-0004 — XcodeGen** generates the `.xcodeproj` from `project.yml` (git-ignored).

## Feature ADRs (`docs/features/timer-core/adr/`)

### ADR-0001 — Host-driven pure reducer
The engine holds **no `Timer`** and schedules no wakeups; it is a pure reducer advanced by an external host loop calling `tick(now)`.
- **Why:** makes the whole engine a pure function of inputs → deterministically testable with an injected clock; the 1 s cadence + "0 wakeups when idle" become host properties.
- **Alternatives:** engine owns an internal timer (harder to test, non-deterministic).
- **Consequence:** every surface must drive the engine; the Month-1 app owns the host loop.

### ADR-0002 — Overtime as a distinct state
Overtime is its own `TimerState` case carrying `elapsed` (counting up), not a flag on `focus`.
- **Why:** overtime has no deadline and must be visibly distinct (the signature feature); a separate state makes "never conflate planned with overtime" structural, not conventional.
- **Consequence:** observers switch on the state; the menu-bar title renders overtime distinctly.

### ADR-0003 — Embed latched settings in the snapshot
The `Snapshot` embeds the 5 latched settings, so `reconcile` is a pure function of `(snapshot, now)` and never re-reads live `AppSettings`.
- **Why:** restore must be deterministic and independent of whatever settings happen to be live at relaunch.
- **Trade-off:** a slightly larger snapshot for a much simpler, purer restore contract.

### ADR-0004 — Engine owns the `Snapshot` type
The engine, not the future persistence feature, owns the serializable snapshot value type.
- **Why:** the snapshot's shape is dictated by the engine's state; ownership there prevents the persistence layer from leaking into engine semantics.
- **Consequence:** the Month-2 store serializes an engine-owned `Codable` value; no schema negotiation.

### ADR-0005 — Illegal transition = no-op; invalid input = typed error
Two distinct failure modes: a command invalid for the current state is a **silent no-op**; a non-positive focus duration is a **typed error** (`nonPositiveFocusDuration`).
- **Why:** illegal transitions are normal in a UI that only offers valid actions (no need to error); invalid *input* is a real user error that must surface.
- **Consequence:** the state-machine-safety KPI (never crash) is achievable and testable; the UI maps the one typed error to a message (Month 1, AC-07 surfacing).

## Process decision

- **Spec-driven development (SDD)** end-to-end for `timer-core` (spec → design → sequences → data-model → contracts → tasks → TDD implement → review). Chosen so the trust-critical engine had a reviewed design and a per-AC test trace before code. This month proves the process is worth its overhead for high-risk cores.
