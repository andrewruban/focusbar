---
status: Draft
owner: "Backend Lead"
reviewers: ["Tech Lead"]
updated_at: "2026-07-05"
feature_size: "M"
---

# Data model — timer-core

> **No datastore — no migrations.** `timer-core` persists nothing (spec §3; §1¶4 — "transient
> state in memory only"). The types below are **in-memory Swift value types** owned by `FocusCore`
> (the engine owns `Snapshot` per ADR-0004). There is **no database, no `migrations/` tree, and no
> `.up.sql`/`.down.sql`** for this feature. The separate future **session-persistence** feature maps
> these value types to a SwiftData `VersionedSchema` (`SchemaV1`) — that is where the actual store
> and any migration live (repo `docs/adr/0003`). This document exists to fix the **shape +
> invariants** of the emitted/serialized value types so `api` (the public-API contract) and the
> later persistence feature both build against a single source of truth.

## ER diagram

<!-- Value-type composition, not DB tables. "embeds" = value composition (a copy held inline),
     not a foreign-key reference — these types hold no ids into each other. -->

```mermaid
erDiagram
    APP_SETTINGS ||..o{ LATCHED_SETTINGS : "5 of 6 latched per segment"
    SNAPSHOT ||--|| LATCHED_SETTINGS : "embeds"
    SNAPSHOT ||--|| CYCLE : "embeds tally and position"

    FOCUS_SESSION {
        UUID id PK
        Duration planned
        Duration actual
        Duration overtime
        String title "optional opaque immutable"
    }
    SNAPSHOT {
        Int schemaVersion
        TimerState state
        Instant capturedAt
        String title "optional running-focus title"
    }
    LATCHED_SETTINGS {
        Duration focusDuration
        Duration shortBreakDuration
        Duration longBreakDuration
        Int focusesBeforeLongBreak
        Bool overtimeEnabled
    }
    CYCLE {
        SegmentKind currentSegment
        Int longBreakTally
        CyclePosition position
    }
    APP_SETTINGS {
        Duration focusDuration
        Duration shortBreakDuration
        Duration longBreakDuration
        Int focusesBeforeLongBreak
        Bool overtimeEnabled
        Bool autoStartEnabled
    }
```

`TimerState` is a value enum (`idle · focus · overtime · break(short|long) · paused · awaitingNext`) held inline in `SNAPSHOT.state`; it is not a separate entity. `Duration` is the Swift duration type (`Duration` / `TimeInterval`).

## Entities

<!-- These are Swift value types (struct/enum), not tables. "Constraints" are runtime invariants
     enforced in the engine, not DB constraints. No PK/FK machinery except FocusSession.id (UUID),
     which is the repo's ID convention (architecture-map §Conventions). -->

### `FocusSession` — emitted record (the only value that leaves the engine as a "record")

| Field | Type | Constraints / invariants | Notes |
|---|---|---|---|
| `id` | UUID | identity (repo convention — `FocusSession.id` is `UUID`) | app-generated at focus start |
| `planned` | Duration | ≥ 0 | the focus duration chosen at start |
| `actual` | Duration | ≥ 0; real focused wall-clock start→end **excluding paused spans** | overtime path → `actual = planned + overtime`; early-end → `actual < planned` |
| `overtime` | Duration | ≥ 0; only time accrued **strictly after** the zero-crossing | 0 when overtime disabled or ended before zero |
| `title` | String? | optional, opaque, **immutable** for the session's life (AC-19) | captured at focus start; never renamed |

**Owned by:** the engine, emitted per completed focus (convert / finish-overtime / complete-at-zero / early-end). **Break completion emits no `FocusSession`** (AC-12). **Invariant (AC-09 / §7 KPI):** the three durations are three separate values, all non-negative, never overlapping — target 0 defective records across the property/fuzz suite.

### `Snapshot` — serializable restore value (engine-owned, ADR-0004)

| Field | Type | Constraints / invariants | Notes |
|---|---|---|---|
| `schemaVersion` | Int | == current version (v1 — exactly one version, no migration yet — AC-14) | validity-gate field |
| `state` | TimerState | one of the defined states (AC-14) | `idle · focus · overtime · break(short\|long) · paused · awaitingNext` |
| `latched` | LatchedSettings | embedded (see below) | makes `reconcile` pure of `AppSettings` (ADR-0003) |
| `cycle` | Cycle | embedded (tally + position) | so restore sequences the next break correctly |
| `capturedAt` | Instant | the `Clock` port's **wall-clock** instant the snapshot was taken (must survive sleep/relaunch — a monotonic clock would not) | `reconcile` computes `elapsed = now − capturedAt` (clamped ≥ 0, AC-11); a `capturedAt` **later** than `now` ⇒ AC-11 clamp, **not** a reset (AC-14, N1 > future-timestamp reset) |
| `title` | String? | optional running-focus title, opaque + immutable (AC-19) | embedded so a focus completed by `reconcile` (overtime-off past deadline) emits a `FocusSession` carrying the title, and a restored running focus keeps it for its eventual record; `nil` for non-focus / untitled states |

**Owned by:** the engine (ADR-0004). **Input/output of `reconcile(snapshot, now)`** — a pure total function (ADR-0003). **Validity gate (AC-14):** `schemaVersion` recognised, `state` defined, durations non-negative and representable (within the value-type range, not overflowing); any failure → engine resets to `idle` without crashing. A **`capturedAt` later than `now`** (a future timestamp) is **not** a reset trigger — the backward-clock clamp (AC-11) applies and the session is preserved (N1 > future-timestamp reset).

### `LatchedSettings` — the five settings latched at segment entry (embedded in `Snapshot`)

| Field | Type | Constraints / invariants | Notes |
|---|---|---|---|
| `focusDuration` | Duration | > 0 guarded at the command boundary (AC-07) | the only guarded setting |
| `shortBreakDuration` | Duration | trusted upstream (no validation here) | §3 — settings validation is out of scope |
| `longBreakDuration` | Duration | trusted upstream | |
| `focusesBeforeLongBreak` | Int | trusted upstream | the long-break threshold |
| `overtimeEnabled` | Bool | — | read once at segment entry, held for the segment |

**Read once at segment entry, held for the whole segment** (a mid-segment `AppSettings` change takes effect only from the next segment). The **auto-start flag is deliberately absent** — it is *not* latched (read live at each terminal boundary, AC-10b/AC-15), so `reconcile` never consults it.

### `Cycle` — cycle position + long-break tally (embedded in `Snapshot`)

| Field | Type | Constraints / invariants | Notes |
|---|---|---|---|
| `currentSegment` | SegmentKind | `focus \| break(short) \| break(long)` | |
| `longBreakTally` | Int | ≥ 0; counts only focuses that **reached zero**; reset to 0 on long-break start or return to `idle` | not incremented by an early-ended focus (AC-17) or a break |
| `position` | CyclePosition | where in the `focus → break → focus …` sequence | dictates the next segment (long vs short break) |

### `AppSettings` — input value (consumed, **not owned**)

| Field | Type | Constraints / invariants | Notes |
|---|---|---|---|
| `focusDuration` | Duration | > 0 enforced at the engine's command boundary (AC-07) | latched |
| `shortBreakDuration` | Duration | trusted upstream | latched |
| `longBreakDuration` | Duration | trusted upstream | latched |
| `focusesBeforeLongBreak` | Int | trusted upstream | latched |
| `overtimeEnabled` | Bool | — | latched |
| `autoStartEnabled` | Bool | — | **not latched** — read live at each terminal boundary (AC-10b/AC-15) |

**Owned by:** a separate settings module (§3). The engine reads six fields and **latches five**; editing / validating / persisting `AppSettings` is out of scope.

## Access patterns (in-memory)

<!-- No datastore → no indexes. This section replaces the DB "Indexes" section. -->

- **No indexes** — there is no store to query. `reconcile(snapshot, now)` is **O(1)** over a single in-memory `Snapshot`; `tick(now)` is O(1) over the current state. The engine holds only the current session's state.
- The `FocusSession` records emitted here are handed to the host; **querying/aggregating them (today-view, worklog) is the downstream stats feature's job**, and any index it needs is that feature's `data-model`, not this one.

## Test fixtures

<!-- Swift Testing value builders (architecture-map §Conventions), NOT migrations. PII guard: none
     needed — no email/name/phone fields; title is opaque free text, seeded as a non-PII literal. -->

- `makeSettings(focus:shortBreak:longBreak:threshold:overtime:autoStart:)` — builds an `AppSettings` for a test (sensible defaults; overrides per case).
- `makeSnapshot(state:latched:cycle:schemaVersion:)` — builds a `Snapshot` for `reconcile` tests (including invalid variants for the AC-14 validity-gate cases and a future-timestamp case for AC-11).
- `makeFocusSession(planned:actual:overtime:title:)` — builds an expected `FocusSession` for emit-assertion tests; `title` seeded as `"deep-work block"` (opaque, non-PII).
- A **controllable `Clock`** stub (the injected time source) — advances/reverses time deterministically for the wall-clock-accuracy and backward-clock (AC-11) property tests.

## Handoff to the future session-persistence feature

- `Snapshot.schemaVersion` starts at **1**; the persistence feature maps `Snapshot` + `FocusSession` to a SwiftData `SchemaV1` and adds a `SchemaVN` + migration stage only when a v2 shape first appears (repo `docs/adr/0003`).
- The **validity gate** (AC-14) is the engine's responsibility on `reconcile`; the persistence feature is "dumb storage" (architecture-map §Conventions) — it serializes/stores the engine's value, it does not re-validate domain invariants.
