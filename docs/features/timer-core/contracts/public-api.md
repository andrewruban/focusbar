---
status: Draft
owner: "Lib owner (FocusCore)"
reviewers: ["Tech Lead", "PM"]
updated_at: "2026-08-08"
feature_size: "M"
surface: library-sdk
derived_from:
  - data-model.md            # value types + invariants
  - sad.md §6                # 8 sequence flows (command list, error branches)
  - spec.md §4/§5            # 7 user stories, 20 acceptance criteria
  - sad.md ADR-0001..0005    # reducer shape, overtime state, reconcile purity, snapshot ownership, error model
---

# Public API contract — timer-core

> **Surface: `library-sdk`** (`sad.md` frontmatter `target_surfaces: [library-sdk]`). `timer-core` has
> **no HTTP / gRPC / CLI surface** — its contract is the **public Swift signatures + value types** the
> `FocusCore` module exposes. This document is **derived**, not hand-typed: every type traces to a
> `data-model.md` entity, every command to a `sad.md` §6 flow, every guard to a `spec.md` §5 AC.
> Drift against those sources is tracked in [`api-sync-report.md`](./api-sync-report.md).
>
> **No `events.md`** — the engine is a synchronous in-process reducer with no message bus, webhook, or
> async actor (`sad.md` §6 note). There are no async flows to contract.

Module: **`FocusCore`** · Path: `Packages/FocusCore/Sources/FocusCore/` · Swift 6, macOS 14.0+.

---

## 0. API-shape decisions (locked during derivation)

Three public-API ergonomics the upstream artifacts left open, resolved with the owner:

| # | Decision | Chosen | Rationale |
|---|---|---|---|
| D1 | How a command surfaces state + an emitted record | **Mutating `struct`; `private(set) var state`; commands return `FocusSession?`** (the only value that leaves) | Compact; "host owns the observable state" (SAD §1). `tick`/`reconcile` can also emit (AC-03/AC-10). |
| D2 | How the host reads remaining/elapsed for the ≤1 s cadence | **Timing payloads on `TimerState`** (`.focus(remaining:)`, `.overtime(elapsed:)`, …) | ADR-0002 "observers switch on the state"; recomputed each `tick`. |
| D3 | How the engine obtains "now" | **Constructor-injected `Clock`** (`init(clock:)`); reads `clock.now` internally | architecture-map §68/§84 ("injected Clock", "tests inject a controllable one") + SAD §2/§5. Resolves the spec's `tick(now)` notation (the `now` is the logical input, read from the injected clock). |

---

## 1. Public value types

All types below are **`Sendable` + `Equatable`**. Types the persistence feature serializes
(`Snapshot`, `FocusSession`, and everything they embed) are additionally **`Codable`**. `Duration` is
Swift's `Duration`; identity is `UUID` (repo convention). Ownership per ADR-0004.

### 1.1 `TimerState` — the observable state (payloads carry live timing · D2, ADR-0002)

```swift
public enum TimerState: Sendable, Equatable, Codable {
    case idle
    case focus(remaining: Duration)                     // counting down
    case overtime(elapsed: Duration)                    // counting UP from the zero-crossing
    case breakRunning(SegmentKind, remaining: Duration) // short or long break, counting down
    case paused(Paused)                                 // frozen; time-invariant
    case awaitingNext(next: SegmentKind)                // resting; startNext opens `next`
}

public struct Paused: Sendable, Equatable, Codable {
    public let segment: SegmentKind   // what was paused — focus / shortBreak / longBreak
    public let remaining: Duration    // frozen remaining at the pause instant (never decays)
}
```

- `overtime` carries **`elapsed`** (time strictly after zero, counting up), not `remaining` — overtime
  has no deadline (ADR-0002; AC-02).
- `paused` is reachable **only from `focus` / `breakRunning`** — never from `overtime` (spec §8 OQ1
  resolved: no pause in overtime). `Paused.segment` lets `resume` restore the exact prior case (AC-06 /
  AC-20), and lets a paused snapshot restore time-invariantly (AC-10b).
- `awaitingNext(next:)` remembers the cycle-dictated next segment so `startNext` opens the right one
  and a restored `awaitingNext` preserves it (AC-05 / AC-10b).

### 1.2 `SegmentKind` — the unit of latching

```swift
public enum SegmentKind: Sendable, Equatable, Codable {
    case focus
    case shortBreak
    case longBreak
}
```

`data-model.md` writes this `focus | break(short) | break(long)`; flattened here to three cases (a break's
long/short-ness is intrinsic to the segment, so it is one enum, not `break(BreakKind)`).

### 1.3 `FocusSession` — the emitted record (the only value that leaves as a "record")

```swift
public struct FocusSession: Sendable, Equatable, Codable, Identifiable {
    public let id: UUID           // app-generated at focus start (repo ID convention)
    public let planned: Duration  // ≥ 0 — the focus duration chosen at start
    public let actual: Duration   // ≥ 0 — real focused wall-clock, EXCLUDING paused spans
    public let overtime: Duration // ≥ 0 — only time accrued STRICTLY after the zero-crossing
    public let title: String?     // optional, opaque, immutable for the session's life (AC-19)
}
```

**Invariant (AC-09 / §7 KPI):** the three durations are three separate, non-negative, non-overlapping
values — `actual = planned + overtime` on the overtime path; `actual < planned, overtime = 0` on an
early end. Emitted per completed **focus** only; **break completion emits nothing** (AC-12).

### 1.4 `Snapshot` — the serializable restore value (engine-owned · ADR-0004)

```swift
public struct Snapshot: Sendable, Equatable, Codable {
    public let schemaVersion: Int        // == TimerEngine.currentSchemaVersion (1) — validity gate (AC-14)
    public let state: TimerState
    public let latched: LatchedSettings  // the 5 settings latched at segment entry (ADR-0003)
    public let cycle: Cycle              // tally + position, so restore sequences the next break
    public let capturedAt: Instant       // wall-clock instant the snapshot was taken
    public let title: String?            // running-focus title, so a focus completed by reconcile keeps it (AC-19)
}
```

> **`capturedAt`** traces to `data-model.md` §Snapshot (added during `--reconcile`, closing finding F1).
> `reconcile` computes `elapsed = clock.now − capturedAt` (clamped ≥ 0, AC-11); AC-14's "`capturedAt`
> later than the current time ⇒ backward clock" gate reads exactly this field (a future value is an
> AC-11 clamp, **not** a reset — N1 > future-timestamp reset).
>
> **`title`** traces to `data-model.md` §Snapshot (added during `review`, closing the title-on-restore
> finding). The running focus's title is embedded so a focus that `reconcile` completes on the
> overtime-off past-deadline path emits a `FocusSession` carrying the title, and a restored running
> focus keeps it for its eventual record — AC-19's "attached to the recorded session" survives a
> relaunch boundary. `nil` for non-focus / untitled states.

`Instant` is the `Clock` port's **wall-clock** instant (must survive sleep/relaunch — a monotonic clock
would not). Concrete type fixed by `Ports/Clock.swift`; wall-clock `Date` is the expected choice.

### 1.5 `LatchedSettings` — the five settings latched at segment entry (embedded in `Snapshot`)

```swift
public struct LatchedSettings: Sendable, Equatable, Codable {
    public let focusDuration: Duration        // > 0 (guarded at the command boundary — AC-07)
    public let shortBreakDuration: Duration   // trusted upstream (no validation here)
    public let longBreakDuration: Duration    // trusted upstream
    public let focusesBeforeLongBreak: Int    // the long-break threshold; trusted upstream
    public let overtimeEnabled: Bool          // read once at segment entry, held for the segment
}
```

**The `autoStartEnabled` flag is deliberately absent** — it is *not* latched (read live at each terminal
boundary, AC-10b/AC-15), so `reconcile` never consults it.

### 1.6 `Cycle` — cycle position + long-break tally (embedded in `Snapshot`)

```swift
public struct Cycle: Sendable, Equatable, Codable {
    public let currentSegment: SegmentKind
    public let longBreakTally: Int          // ≥ 0 — counts only focuses that reached zero;
                                            //   reset to 0 on long-break start or return to idle
    public let position: CyclePosition
}

public enum CyclePosition: Sendable, Equatable, Codable {
    case focusPhase   // current/last segment is a focus → next is a break
    case breakPhase   // current/last segment is a break → next is a focus
}
```

> `CyclePosition`'s concrete shape is under-specified in `data-model.md` (listed as a field type with no
> members). Modelled minimally here as the two-phase sequence marker; `position` + `longBreakTally` +
> the latched `focusesBeforeLongBreak` together dictate whether the next break is long or short. Tracked
> as **finding F2** (owner: `data-model`, low).

### 1.7 `AppSettings` — input value (consumed, **not owned**)

```swift
public struct AppSettings: Sendable, Equatable, Codable {
    public let focusDuration: Duration        // > 0 enforced at the engine's command boundary (AC-07)
    public let shortBreakDuration: Duration   // trusted upstream
    public let longBreakDuration: Duration    // trusted upstream
    public let focusesBeforeLongBreak: Int    // trusted upstream
    public let overtimeEnabled: Bool          // latched
    public let autoStartEnabled: Bool         // NOT latched — read live at each terminal boundary
}
```

The engine reads six fields and **latches five**; editing / validating / persisting `AppSettings` is out
of scope (a separate settings module owns it).

### 1.8 `TimerError` — the only typed error (ADR-0005)

```swift
public enum TimerError: Error, Sendable, Equatable {
    case nonPositiveFocusDuration   // a focus was opened with duration ≤ 0 (AC-07)
}
```

**ADR-0005:** illegal transitions are **silent no-ops** (no error); the **only** typed error is invalid
input — a non-positive focus duration at any focus entry (`start` or `startNext`). Neutral-name
convention: the case `nonPositiveFocusDuration` is the `module.error_name` analogue for a Swift library.

### 1.9 `Clock` — the injected time port (owned by `Ports/`, shown for completeness)

```swift
public protocol Clock: Sendable {
    var now: Instant { get }   // wall-clock; the app injects a real clock, tests a controllable one
}
```

Referenced by `TimerEngine.init(clock:)`. Not authored by this contract — it is an existing port
(architecture-map §69). The engine **never calls `Date()`** directly; it reads `clock.now`.

---

## 2. `TimerEngine` — the public API

```swift
public struct TimerEngine {

    /// Current observable state. Reflects the last advancing call's `clock.now`. Starts `.idle`.
    public private(set) var state: TimerState

    /// The snapshot schema version this engine reads/writes (v1 — exactly one version, no migration).
    public static let currentSchemaVersion: Int   // == 1

    /// Constructor injection (D3, repo convention). Engine begins `.idle`.
    public init(clock: any Clock)

    // ── Settings lifecycle ──────────────────────────────────────────────
    /// Deliver a live `AppSettings` change. Latched-5 take effect from the NEXT segment entry; the
    /// live `autoStartEnabled` takes effect at the NEXT terminal boundary (spec §1¶3; AC-15/AC-10b).
    /// ⚠ Not shown in any §6 flow — see finding F5.
    public mutating func updateSettings(_ settings: AppSettings)

    // ── Commands ────────────────────────────────────────────────────────
    public mutating func start(settings: AppSettings, title: String?) throws  // → focus  (AC-01/07/19)
    public mutating func tick() -> FocusSession?                              // advance  (AC-02/03/11/12/15)
    public mutating func pause()                                              // → paused (AC-06/20)
    public mutating func resume()                                             // paused → (AC-06/20)
    public mutating func endFocus() -> FocusSession?                         // early end (AC-17)
    public mutating func finishOvertime() -> FocusSession?                   // (AC-16)
    public mutating func convertToBreak() -> FocusSession?                   // (AC-13)
    public mutating func startNext() throws                                  // awaitingNext → (AC-04/05/07)
    public mutating func cancel()                                            // → idle    (AC-18)
    public mutating func reconcile(_ snapshot: Snapshot) -> FocusSession?    // restore   (AC-10/10b/11/14)

    /// Non-mutating preview of `reconcile(_:)` — runs it against a scratch value-copy (`var scratch =
    /// self`) and returns whatever it would have emitted, without applying it to `self`. Added by
    /// `session-persistence` (review round 12, F140) so `restore()` can discover a completed focus in
    /// a snapshot it must not apply live (the Engineer's own concurrent command already won the live
    /// session) — adds no new engine behaviour, since it only re-runs the existing `reconcile`.
    public func previewReconcile(_ snapshot: Snapshot) -> FocusSession?

    // ── Serialization out ───────────────────────────────────────────────
    /// Produce a serializable snapshot of the current state (stamps `capturedAt = clock.now`).
    public func snapshot() -> Snapshot
}
```

### 2.1 Per-command contract

Legend — **Emits**: returns a `FocusSession?` (non-nil only in the noted case). **Throws**: only
`TimerError.nonPositiveFocusDuration`. Any command issued from a state not in **Valid from** is a
**silent no-op** — state unchanged, nothing emitted (ADR-0005; QG-2 state-machine safety).

| Command | Valid from | Effect | Emits | Throws | Trace |
|---|---|---|---|---|---|
| `start(settings:title:)` | `idle` | Latch 5 settings; capture optional `title`; → `.focus(remaining: focusDuration)`. Seeds the engine's live settings. | — | `focusDuration ≤ 0` | AC-01/07/19 · Flow 1/7 |
| `updateSettings(_:)` | any | Replace live settings. No transition, no emit. Latched-5 apply next segment; `autoStart` applies next boundary. | — | — | AC-15/10b (derived) · F5 |
| `tick()` | `focus`, `overtime`, `breakRunning` | Advance by `clock.now`. Focus→zero: `overtimeEnabled` ⇒ `.overtime(0)`; else complete (see below). Break→zero: complete break (AC-12). Backward clock: elapsed clamped ≥ 0 (AC-11). No-op in `idle`/`paused`/`awaitingNext`. | **focus completion only** (overtime-off, AC-03; `actual=planned, overtime=0`, tally++). Break completion emits nothing. | — | AC-02/03/11/12/15 · Flow 1/4 |
| `pause()` | `focus`, `breakRunning` | Freeze remaining → `.paused`. | — | — | AC-06/20 · Flow 3 |
| `resume()` | `paused` | Restore `.focus`/`.breakRunning` from the frozen remaining. | — | — | AC-06/20 · Flow 3 |
| `endFocus()` | `focus` | Record partial (`actual < planned, overtime = 0`), **does NOT** count tally → `.awaitingNext(next: break)`. Not an auto-start boundary (rests even if auto-start on). | **yes** | — | AC-17 · Flow 5 |
| `finishOvertime()` | `overtime` | Record (`actual = planned + overtime`), **tally++** → `.awaitingNext(next: break)`; or chain if auto-start on (AC-15). | **yes** | — | AC-16 · Flow 4 |
| `convertToBreak()` | `overtime` | Record (as finish), **tally++**, open the break **immediately** (bypass `awaitingNext` even if auto-start off) → `.breakRunning(kind)`. | **yes** | — | AC-13 · Flow 1 |
| `startNext()` | `awaitingNext` | Open the cycle-dictated next segment, latching 5 from live settings. Focus-open guards duration → throws & stays `awaitingNext` (AC-07). Long vs short break from tally vs threshold (AC-04). | — | focus-open with `focusDuration ≤ 0` | AC-04/05/07 · Flow 6/7 |
| `cancel()` | `focus`, `overtime`, `breakRunning`, `paused`, `awaitingNext` | → `.idle`, reset tally to 0, **discard the current segment without recording** (distinct from `endFocus`). | — | — | AC-18 · Flow 5 |
| `reconcile(_:)` | any (replaces state) | Restore the correct state from `snapshot` + `clock.now` (§3). **Never throws** — an invalid snapshot resets to `.idle` (AC-14). | **overtime-off restore completion only** (AC-10) | — | AC-10/10b/11/14 · Flow 2/8 |
| `snapshot()` | any | Produce a `Snapshot` (`capturedAt = clock.now`). Non-mutating. | — | — | §3 persistence handoff · Flow 2 |

### 2.2 Auto-start chaining (AC-15)

At a **terminal boundary** reached by `tick` (focus completes overtime-off), by `finishOvertime`, or by a
break completing under `tick`, the engine reads the **live** `autoStartEnabled` (from the last
`start`/`updateSettings`, never latched, never from a snapshot):

- **off** → settle into `.awaitingNext(next:)` (the Engineer issues `startNext`).
- **on** → skip `awaitingNext`, immediately open the next cycle segment counting (re-applying the AC-07
  positive-duration guard on a focus-open; a non-positive resolved focus duration refuses and rests in
  `awaitingNext` — no auto-start livelock).

`endFocus` and `convertToBreak` are **not** auto-start boundaries (early end rests in `awaitingNext`;
convert opens a break immediately regardless). `reconcile` **never** applies chaining — it settles only
the snapshot's own segment (AC-10b).

---

## 3. `reconcile(_:)` — the trust-critical restore contract (N1)

`reconcile` is a **pure total function** of `(snapshot, clock.now)` — identical inputs → identical state,
100% of runs (QG-1; ADR-0003). It **never re-reads `AppSettings`** (uses `snapshot.latched`) and **never
consults `autoStartEnabled`**.

**Validity gate (AC-14)** — the snapshot is honoured only if **all** hold; otherwise → `.idle` (no crash,
no corrupt restore):
1. `schemaVersion == currentSchemaVersion` (v1 — exactly one version, no migration).
2. `state` is one of the defined `TimerState` cases.
3. Durations are non-negative and representable (not overflowing).
- A `capturedAt` **later than** `clock.now` is **NOT** a reset trigger — the AC-11 backward-skew clamp
  applies and the session is preserved (N1 > future-timestamp reset).

**Restore by source state** (`elapsed = max(0, clock.now − capturedAt)`, AC-11):

| Snapshot state | Condition | Result |
|---|---|---|
| `focus` | end time not passed | `.focus(remaining − elapsed)` (AC-10) |
| `focus` | end passed, `overtimeEnabled` | `.overtime(elapsed past zero-crossing)` (AC-10) |
| `focus` | end passed, `!overtimeEnabled` | clamp to zero, **emit** `FocusSession` (`actual=planned, overtime=0`, tally++), `.awaitingNext(next: break)` (AC-10) |
| `overtime` | — | `.overtime(original elapsed + elapsed)` — still counting up from the zero-crossing (AC-10b) |
| `breakRunning` | deadline not passed | `.breakRunning(kind, remaining − elapsed)` (AC-10b) |
| `breakRunning` | deadline passed | complete the break (breaks never enter overtime) → `.awaitingNext(next: focus)` (AC-10b) |
| `paused` | — | restored **unchanged** — time-invariant, elapsed ignored (AC-10b) |
| `awaitingNext` / `idle` | — | restored **unchanged** — no running countdown (AC-10b) |

The overtime-off `focus` row is the **only** path where `reconcile` returns a non-nil `FocusSession`
(mirrors the live AC-03 path so a session is never lost on restore — N1).

---

## 4. Concurrency, cadence & usage

- **Non-concurrent reducer** (SAD §8): the host confines all `start`/`tick`/command/`reconcile`/`snapshot`
  calls to **one actor** — no internal locking. The engine is a value `struct`; the host holds it (e.g.
  behind an `@Observable` wrapper) and re-reads `state` after each call.
- **Cadence** (spec §6): the host drives `tick()` at a ≤ 1 s cadence and schedules **0 wakeups when not
  counting** (idle/paused). The engine holds **no `Timer`**, no last-emitted-second state — it returns
  updated `state` on every `tick`. The ≤ 1 emitted-tick/second bound is a host-drive precondition, not
  enforced inside the engine.
- **Typical loop:**
  ```swift
  var engine = TimerEngine(clock: SystemClock())
  try engine.start(settings: settings, title: "deep-work block")   // → .focus(remaining:)
  // every ≤1s while counting:
  if let done = engine.tick() { store.record(done) }               // persist emitted FocusSession
  store.save(engine.snapshot())                                    // persist live snapshot
  // on relaunch:
  if let done = engine.reconcile(store.lastSnapshot()) { store.record(done) }
  ```

---

## 5. Not in this API (scope guard — spec §3)

No persistence/storage, no UI/notifications/sounds/hotkeys, no stats/worklog/export, no settings
editing/validation, no mode/preset selection, and **no command to rename a running focus** (the title is
immutable for the session's life — AC-19). These are separate features that *consume* this SDK.

---

## 6. Traceability — every §5 AC → an API element

| AC | API element(s) |
|---|---|
| AC-01 start happy | `start` → `.focus` |
| AC-02 overtime | `tick` zero-crossing → `.overtime(elapsed:)` |
| AC-03 overtime-off complete | `tick` → emit `FocusSession` (`actual=planned`), tally++, `.awaitingNext` / chain |
| AC-04 long-break tally | `startNext` long-vs-short from `Cycle.longBreakTally` vs `focusesBeforeLongBreak` |
| AC-05 manual awaitingNext | `.awaitingNext` after a segment; `startNext` to advance |
| AC-06 pause/resume focus | `pause` → `.paused`; `resume` → `.focus` |
| AC-07 invalid duration | `start` / `startNext` throw `TimerError.nonPositiveFocusDuration` |
| AC-08 illegal transition | no-op contract (§2.1 "Valid from"); `resume`/`start` from wrong state |
| AC-09 three durations | `FocusSession.{planned,actual,overtime}` invariant |
| AC-10 restore focus | `reconcile` focus rows (§3) |
| AC-10b restore paused/overtime/break/awaitingNext/idle | `reconcile` rows (§3) |
| AC-11 backward clock | elapsed clamped ≥ 0 in `tick` + `reconcile` |
| AC-12 break completion | `tick` completes break, no emit, `.awaitingNext` |
| AC-13 convert to break | `convertToBreak` |
| AC-14 validity gate | `reconcile` validity gate (§3) + `Snapshot.schemaVersion` |
| AC-15 auto-start chaining | §2.2 (live `autoStartEnabled`) |
| AC-16 finish overtime | `finishOvertime` |
| AC-17 end early | `endFocus` |
| AC-18 cancel | `cancel` |
| AC-19 optional title | `start(title:)` → `FocusSession.title` (immutable) |
| AC-20 pause during break | `pause`/`resume` on `.breakRunning`; `Paused.segment` |

Every command also maps to a §4 user story (US-01→start; US-02→tick/overtime/finishOvertime;
US-03→pause/resume/endFocus/cancel; US-04→FocusSession; US-05→reconcile/snapshot; US-06→startNext/tick/
convertToBreak; US-07→tick overtime-off).
