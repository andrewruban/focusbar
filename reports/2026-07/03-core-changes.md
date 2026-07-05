# Core (FocusCore) Changes — 2026-07

> Milestone: v0.0.1 · Module: `Packages/FocusCore` · 703 source LOC / 11 files · Swift 6, macOS 14+

The engine was built in **TDD slices**, one behaviour per commit (see `diffs/commits.txt`). This section summarises the public surface and logic; the full diff is `diffs/engine-source.diff` (763 lines).

## Value types (the domain model)

| Type | File | Role |
|---|---|---|
| `TimerState` | `Model/TimerState.swift` | Observable state enum; payloads carry live timing (`.focus(remaining:)`, `.overtime(elapsed:)`, `.breakRunning(_, remaining:)`, `.paused`, `.awaitingNext(next:)`) |
| `SegmentKind` | `Model/TimerState.swift` | `focus / shortBreak / longBreak` — the unit of latching |
| `FocusSession` | `Model/FocusSession.swift` | Emitted record: `planned / actual / overtime` (all ≥ 0), optional opaque `title` |
| `AppSettings` | `Model/AppSettings.swift` | Consumed input; 6 fields, 5 latched at segment entry, `autoStartEnabled` read live |
| `Cycle` | `Model/Cycle.swift` | Cycle position + long-break tally |
| `Snapshot` | `Model/Snapshot.swift` | Engine-owned serializable restore value (embeds latched settings + `capturedAt` + `title`) |
| `TimerError` | `Model/TimerError.swift` | The one typed error: `nonPositiveFocusDuration` |
| `Clock` | `Ports/Clock.swift` | Injected time port (`var now: Instant`) — engine never calls `Date()` |

## Business logic (`Engine/`)

- **`TimerEngine.swift` + `Transitions.swift`** — the state machine. A value `struct` with `private(set) var state`, constructor-injected `Clock`, and the command set.
- **`tick()`** — advances by `clock.now`: focus→zero enters `.overtime(0)` (if enabled) or completes (emit `FocusSession`, tally++); break→zero completes; backward-clock elapsed clamped ≥ 0.
- **Overtime terminals** — `finishOvertime` / `convertToBreak` record the session and tally++, differing only in whether they rest in `awaitingNext` or open the break immediately.
- **`endFocus`** — early end: records a partial session (`actual < planned`), does *not* count toward the tally, not an auto-start boundary.
- **`startNext`** — opens the cycle-dictated segment, re-applying the positive-duration guard on a focus open (no auto-start livelock).
- **`cancel`** — → `idle`, resets tally, discards the segment without recording.
- **`reconcile()`** — see `10-technical-decisions.md` / F-6; the trust-critical restore path.

## Validation & error handling

- **Input guard (AC-07):** a focus opened (via `start` or `startNext`) with duration ≤ 0 throws `TimerError.nonPositiveFocusDuration`; the engine stays put. Break durations + the tally threshold are trusted upstream (validation is out of scope by design).
- **Illegal transitions (AC-08, ADR-0005):** any command not valid in the current state is a **silent no-op** — no crash, no error. This is exhaustively tested (transition-safety suite).
- **Backward clock (AC-11):** elapsed clamped to ≥ 0 in both `tick` and `reconcile` — remaining never grows, overtime never shrinks.

## New / changed / removed API

- **New:** the entire `FocusCore` public surface (see `docs/features/timer-core/contracts/public-api.md`). This is the module's first release.
- **Changed / removed:** none — first release.
- **Breaking changes:** none — first release. The engine is now **frozen**; downstream features consume it without modifying it.

## Integration points

- **Consumes:** an injected `Clock` (real in the app, controllable `TestClock` in tests) and an `AppSettings` value supplied by a future settings module.
- **Emits:** `FocusSession` records + a serializable `Snapshot` for a future persistence feature to store and reload.
- No AppKit / SwiftData / network imports in core (architecture-map convention upheld).
