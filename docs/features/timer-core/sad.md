---
status: Draft
owner: "Tech Lead"
reviewers: ["Tech Lead", "PM"]
updated_at: "2026-07-05"
feature_size: "M"
target_surfaces: [library-sdk]  # Read (never re-derived) by api/sequences/tasks/plan-tests/review → _shared/surfaces.md
---

# Software Architecture Document — timer-core

<!-- 12 Arc42 sections. Empty section → N/A with a one-line reason. -->
<!-- C4 Context (L1) lives inline in §3. C4 Container (L2) lives inline in §5. -->
<!-- Numbers in §10 come VERBATIM from spec.md §6 NFR — no inventing, no rounding. -->

## 1. Introduction and goals

**Intent.** `timer-core` is the headless, deterministic state machine at the heart of FocusBar — the single source of truth for "what is the timer doing right now." It drives the full `focus → overtime → break → focus` pomodoro loop (plus pause/resume) over an injected `Clock`, treats time worked past zero (**overtime**) as a first-class state that is never conflated with planned time, and reconciles the correct state from a **snapshot** + the current time so an in-progress session survives relaunch and sleep/wake (N1 — never lose a session). It is built for the **Engineer** (software / platform / DevOps engineer, tech lead) running deep-work blocks. UI, persistence, notifications, sounds, hotkeys and stats are out of scope — they *consume* this engine.

**Top-3 quality goals (1-liners; full scenarios in §10):**

1. **Session continuity / reconciliation determinism** — from a snapshot + the current time the engine deterministically restores the correct state across relaunch and sleep/wake; an in-progress session is never silently lost (N1).
2. **State-machine safety** — every command in every state yields either a valid new state or a no-op; the engine never crashes on any command in any state.
3. **Wall-clock & overtime integrity** — reported remaining / elapsed within ≤ 1 s of true wall-clock; planned / actual / overtime captured as three separate values, never conflated.

**Stakeholders.**

| Role | Interest | Sign-off owner? |
|---|---|---|
| Engineer | Runs sessions; issues start / pause / resume / finish / convert / cancel commands | No |
| Host app loop / downstream features (menu bar, session-persistence, stats) | Observe & command the engine; consume its emitted values + snapshot | No |
| Tech Lead | SAD approval | Yes |
| PM | Consulted on §10 quality goals + §11 risk severities | No |

<!-- Decision overrides (¶4) — none. -->

## 2. Constraints

**Technical.**
- Swift 6 (Swift 6 language mode); macOS **14.0+** minimum pin.
- Lives in the local SPM package **`FocusCore`** at `Packages/FocusCore/Sources/FocusCore/Engine/`; **core imports no AppKit and no SwiftData**.
- Depends on the **`Clock` port** (protocol) for all time — never calls `Date()` directly.
- Hexagonal / ports-and-adapters style: ports (protocols) in `FocusCore`, concrete adapters composed by the app at `@main` (constructor injection).

**Organisational.**
- Effort budget: `TBD by Tech Lead` — the spec quotes no person-weeks or deadline (tracked in §11).
- First feature after the greenfield scaffold (commit `a2588bf`); named the highest-risk core and the whole app's trust gate (v1 plan §14).
- Team: solo/small; author-as-Tech-Lead drives, PM consulted on §10/§11.

**Conventions.**
- `docs/architecture-map.md` §Conventions is the rule set: constructor injection; typed `throws` with a per-package `enum …Error`; `UUID` for `FocusSession.id`; **Swift Testing** (`@Test` / `#expect`); the engine is tested headlessly with an injected clock.
- Repo-level foundation already fixed by `docs/adr/0001–0004` (Swift/SwiftUI/SwiftData stack, SPM-core + thin app, SwiftData persistence, XcodeGen).

**Regulatory / external.**
- N/A beyond privacy posture — sandboxed, offline, single local user, no accounts, no PII, no network (spec §6.1; v1 plan §9, N4). No compliance controls apply.

## 3. Context and scope

`timer-core` is the in-process engine every FocusBar surface observes. The Engineer issues intent commands (start / pause / resume / finish / convert / cancel) *through the app UI*; the **host app loop** forwards them and drives `tick(now)` / `reconcile(snapshot, now)` at a 1 s cadence; the engine reads six parameters from an **`AppSettings`** value supplied by the settings module and emits **`FocusSession`** records plus a serializable **snapshot** that the later **session-persistence** feature stores and replays. No data leaves the process (N4).

<!-- brownfield: N/A — greenfield repo; context drawn from docs/architecture-map.md target baseline -->

**External systems (in / out):**

| Actor or system | Type | Interaction |
|---|---|---|
| Engineer | Person | Issues session commands via the app UI |
| Host app loop | System (internal) | Forwards commands; drives `tick(now)` / `reconcile(snapshot, now)`; owns the observable state |
| Settings provider | System (internal) | Supplies the `AppSettings` value; the engine reads six parameters and latches five per segment (the auto-start flag is read live at each boundary) |
| Session persistence | System (internal) | Stores emitted `FocusSession` records + the live snapshot; replays the snapshot on relaunch |
| Third-party / external | — | **None** (deliberate — offline v1, N4) |

**C4 Context (L1):**

```mermaid
C4Context
    title timer-core — System Context

    Person(engineer, "Engineer", "Runs deep-work sessions; issues start/pause/resume/finish/convert/cancel intent")

    System(engine, "TimerEngine (timer-core)", "Headless overtime-aware focus/break state machine; pure reducer over an injected Clock")

    System_Ext(host, "Host app loop", "Drives tick(now)/reconcile(snapshot, now) at a 1 s cadence; owns observable state")
    System_Ext(settings, "Settings provider", "Supplies AppSettings; engine latches 5 of 6 params per segment")
    System_Ext(persistence, "Session persistence", "Stores emitted FocusSession records + the live snapshot; replays it on relaunch")

    Rel(engineer, host, "Issues session commands via the app UI")
    Rel(host, engine, "Forwards commands + drives tick/reconcile", "Swift calls")
    Rel(engine, settings, "Reads six params, latches five per segment", "value")
    Rel(engine, persistence, "Emits FocusSession + snapshot; restored from snapshot", "value")
```

The context shows the **Engineer** driving the **TimerEngine** *through* the host app loop — the human never touches the engine directly. The engine has exactly two in-process data dependencies: it **reads** six timer parameters from the **Settings provider** (latches five per segment — the auto-start flag is read live at each boundary) and **emits** `FocusSession` records plus a live snapshot to **Session persistence**, from which it is restored on relaunch. There are **no external / third-party systems** — the trust boundary is the app process itself.

## 4. Solution strategy

**Target surface: `library-sdk`.** `timer-core` is a headless Swift module in `FocusCore`; its **public command signatures + emitted value types (`FocusSession`, `Snapshot`) are the contract** — there is no server, UI, or CLI of its own. Single surface, so downstream stages gate to: `api` → `contracts/public-api.md` (public signatures, not OpenAPI); `sequences` → usage flows; `tasks` → `domain`·`app` layers; `plan-tests` → `unit`·`contract` tiers. The menu bar, notifications, hotkeys and stats are separate features that *consume* this SDK.

**Top strategic choices (the ADR seeds):**

1. **Host-driven pure reducer (ADR-0001).** The engine holds no `Timer` and schedules no wakeups; it exposes `tick(now)` / `reconcile(snapshot, now)` / command handlers and is advanced by an external host loop at a 1 s cadence. This serves state-machine safety, the ≤ 1% idle / 0-wakeup NFR, and headless testability with an injected `Clock`. The rejected alternative — the engine owning a `DispatchSourceTimer` and self-driving — is harder to test and not pure.
2. **Overtime as a distinct first-class state (ADR-0002).** A dedicated `overtime` state counts up from the zero-crossing, rather than `focus` with a negative `remaining`. This gives a clean observation contract (observers switch on the state) and overtime integrity (time past zero never conflated with planned). The rejected alternative is a negative `remaining` inside `focus`.
3. **Deterministic reconcile with settings embedded in the snapshot (ADR-0003).** The snapshot carries the five latched settings, so `reconcile(snapshot, now)` is a pure total function of snapshot + time and never re-reads `AppSettings`. This is the trust core (quality goal #1, N1). The rejected alternative — reconcile re-reads live `AppSettings` — makes restore non-deterministic across a between-session settings change.
4. **The engine owns the serializable snapshot value type (ADR-0004).** `Snapshot` (and its schema version) is a value type in `FocusCore`; the later session-persistence feature only serializes/stores it. This keeps the core dependency-free (it never imports the persistence layer) and closes spec §8 OQ3. The rejected alternative is the persistence feature defining the type, which would invert the layering.

**Settings-latching detail (mechanism behind choice #3).** Five parameters — focus duration, both break durations, the focus-count threshold, and the overtime flag — are **latched at segment entry** (read once when a segment starts, held for that segment) and embedded in the snapshot. The **auto-start flag is not latched** — it is read **live at each terminal boundary** (auto-start is a live-operation behaviour, AC-10b/AC-15); `reconcile` therefore never consults it. Described inline in §8 (Crosscutting).

Each tactical decision in later sections traces to one of these seeds; any that contradicts one is surfaced in §11.

## 5. Building block view

**Style: hexagonal / ports-and-adapters** — the repo convention (`docs/architecture-map.md` §Conventions), no divergence. `timer-core` is a pure value-reducer inside `FocusCore`; the app composes the real `Clock` adapter and the host loop around it. Core imports no AppKit and no SwiftData.

**Internal decomposition** (`Packages/FocusCore/Sources/FocusCore/`):

```
Engine/
├── TimerEngine.swift      reducer: command handlers, tick(now), reconcile(snapshot, now)
├── TimerState.swift       enum: idle · focus · overtime · break(short|long) · paused · awaitingNext
└── Transitions.swift      per-state transition + zero-boundary + backward-clock clamp logic
Model/
├── FocusSession.swift     emitted record: planned · actual · overtime · optional title · UUID
├── Snapshot.swift         serializable: state + 5 latched settings + tally + cycle position + schema version (owned here — ADR-0004)
├── AppSettings.swift      read-only input value (six params) — consumed, not owned
└── Cycle.swift            SegmentKind + long-break tally + cycle position value types
Ports/
└── Clock.swift            injected time source (existing port; core never calls Date())
```

**C4 Container (L2):**

```mermaid
C4Container
    title timer-core — Containers

    Person(engineer, "Engineer")

    System_Ext(host, "Host app loop", "Owns observable state; drives tick/reconcile at 1 s")
    System_Ext(settings, "Settings provider", "Supplies AppSettings")
    System_Ext(persistence, "Session persistence", "Stores/replays snapshot + FocusSession")

    Container_Boundary(core, "FocusCore — timer-core") {
        Container(engine, "TimerEngine", "Swift / FocusCore", "Pure reducer: command handlers, tick(now), reconcile(snapshot, now), overtime, cycle sequencing")
        Container(model, "Domain values", "Swift / FocusCore", "TimerState, FocusSession, Snapshot (owned here), SegmentKind, cycle position + long-break tally")
        Container(clock, "Clock port", "Swift protocol", "Injected time source; core never calls Date()")
    }

    Rel(engineer, host, "Commands via UI")
    Rel(host, engine, "Forwards commands + drives tick/reconcile", "Swift calls")
    Rel(engine, clock, "Reads current time", "port")
    Rel(engine, model, "Produces/consumes values")
    Rel(engine, settings, "Reads six params, latches five per segment", "value")
    Rel(engine, persistence, "Emits FocusSession + snapshot; restored from snapshot", "value")
```

The container view brackets the **FocusCore — timer-core** boundary around three logical containers: **TimerEngine** (the reducer), **Domain values** (`TimerState`, `FocusSession`, `Snapshot`, cycle/tally — `Snapshot` owned here per ADR-0004), and the **Clock port**. Outside the boundary the **Engineer** commands *through* the **Host app loop**, which drives tick/reconcile; the engine reads from the **Settings provider** and emits `FocusSession` + snapshot to **Session persistence**. Its only time dependency is the injected `Clock`.

## 6. Runtime view

design seeds the two primary flows; the `sequences` stage covers every remaining §5 AC (pause/resume, cancel, early-end, auto-start ON chaining, long-break tally, backward-clock clamp) with no cap.

**Critical flow 1: focus → overtime → break → next (happy path)**

```mermaid
sequenceDiagram
    actor Engineer
    participant Host as Host app loop
    participant Engine as TimerEngine
    participant Clock
    Engineer->>Host: Start focus (optional title)
    Host->>Engine: start(now, settings, title)
    Engine->>Clock: read now
    Engine-->>Host: state = focus, counting down
    loop every 1 s while counting
        Host->>Engine: tick(now)
        Engine->>Clock: read now
        Engine-->>Host: updated remaining
    end
    Note over Engine: remaining reaches zero, overtime enabled
    Engine-->>Host: state = overtime, counting up
    Engineer->>Host: Convert to break
    Host->>Engine: convertToBreak(now)
    Engine-->>Host: emits FocusSession (planned, actual, overtime) and state = break
    Note over Engine: break reaches zero, auto-start off
    Engine-->>Host: state = awaitingNext, break complete
    Engineer->>Host: Start next
    Host->>Engine: startNext(now)
    Engine-->>Host: state = focus, next cycle segment
```

**Critical flow 2: restore via `reconcile` (trust-critical, N1)**

```mermaid
sequenceDiagram
    actor Engineer
    participant Host as Host app loop
    participant Engine as TimerEngine
    participant Store as Session persistence
    Engineer->>Host: Reopen app after quit or sleep
    Host->>Store: load last snapshot
    Store-->>Host: snapshot (state, latched settings, tally, cycle)
    Host->>Engine: reconcile(snapshot, now)
    alt end time passed, overtime enabled (from snapshot)
        Engine-->>Host: state = overtime, counting up from zero-crossing
    else end time passed, overtime disabled
        Engine-->>Host: clamps to zero, emits FocusSession, state = awaitingNext
    else end time not passed
        Engine-->>Host: state = focus, remaining reduced by elapsed
    else paused / awaitingNext / idle snapshot
        Engine-->>Host: restored unchanged (time-invariant)
    end
```

### Flow 3: pause and resume (focus or break)

```mermaid
sequenceDiagram
    actor Engineer
    participant Host as Host app loop
    participant Engine as TimerEngine
    participant Clock
    Note over Engine: precondition — an active focus or break is running
    Engineer->>Host: Pause
    Host->>Engine: pause(now)
    Engine->>Clock: read now
    Engine-->>Host: state = paused, remaining frozen
    Note over Engine: paused is time-invariant — elapsed wall-clock is ignored
    Engineer->>Host: Resume
    Host->>Engine: resume(now)
    Engine->>Clock: read now
    alt was a focus (AC-06)
        Engine-->>Host: state = focus, resumes from exact frozen remaining
    else was a break (AC-20)
        Engine-->>Host: state = break, resumes from exact frozen remaining
    end
    Note over Engine: postcondition — no time lost or skipped
```

### Flow 4: focus reaches zero — overtime-off completion and finish overtime

```mermaid
sequenceDiagram
    actor Engineer
    participant Host as Host app loop
    participant Engine as TimerEngine
    participant Clock
    participant Store as Session persistence
    Note over Engine: precondition — an active focus is counting down
    Host->>Engine: tick(now)
    Engine->>Clock: read now
    Note over Engine: remaining reaches zero
    alt overtime disabled (AC-03)
        Engine-->>Host: completes at zero, state = awaitingNext (auto-start off)
        Note over Engine,Store: persists FocusSession (actual = planned, overtime = 0), counts toward long-break tally
    else overtime enabled, Engineer finishes overtime (AC-16)
        Engine-->>Host: state = overtime, counting up
        Engineer->>Host: Finish overtime
        Host->>Engine: finishOvertime(now)
        Engine-->>Host: state = awaitingNext, break is the next segment
        Note over Engine,Store: persists FocusSession (planned, actual, overtime), counts toward long-break tally
    end
    Note over Engine: postcondition — three durations recorded separately (AC-09), with auto-start on this chains per Flow 6
```

### Flow 5: end focus early and cancel/stop

```mermaid
sequenceDiagram
    actor Engineer
    participant Host as Host app loop
    participant Engine as TimerEngine
    participant Store as Session persistence
    Note over Engine: precondition — an active or paused session (or awaitingNext, for cancel)
    alt end focus early (AC-17)
        Engineer->>Host: End focus early
        Host->>Engine: endFocus(now)
        Engine-->>Host: state = awaitingNext, break is the next segment
        Note over Engine,Store: persists FocusSession (actual < planned, overtime = 0), does NOT count toward tally
        Note over Engine: not an auto-start boundary — rests in awaitingNext even if auto-start is on
    else cancel / stop (AC-18)
        Engineer->>Host: Cancel
        Host->>Engine: cancel()
        Engine-->>Host: state = idle, long-break tally reset to zero
        Note over Engine: current segment discarded WITHOUT recording (no FocusSession emitted)
    end
```

### Flow 6: cycle progression — long-break tally and manual vs auto-start chaining

```mermaid
sequenceDiagram
    actor Engineer
    participant Host as Host app loop
    participant Engine as TimerEngine
    Note over Engine: precondition — a focus that reached zero has just been recorded
    Note over Engine: tally counts only focuses that reached zero, reset on long-break start or idle
    alt auto-start off (AC-05)
        Engine-->>Host: state = awaitingNext, next segment remembered
        Engineer->>Host: Start next
        Host->>Engine: startNext(now)
        alt tally reached the configured threshold (AC-04)
            Engine-->>Host: state = break(long), tally reset to zero
        else below threshold
            Engine-->>Host: state = break(short)
        end
    else auto-start on (AC-15)
        Engine-->>Host: skips awaitingNext, immediately begins the next cycle segment counting
    end
    Note over Engine: postcondition — a long break is offered after the configured number of zero-reaching focuses
```

### Flow 7: command guards — invalid duration and illegal transition

```mermaid
sequenceDiagram
    actor Engineer
    participant Host as Host app loop
    participant Engine as TimerEngine
    alt invalid focus duration (AC-07)
        Engineer->>Host: Start focus with a non-positive duration
        Host->>Engine: start(now, settings, title)
        Engine-->>Host: refuses, stays idle, signals a positive duration is required (typed error)
        Note over Engine: the same guard applies to every focus entry — startNext and auto-start chaining also refuse a non-positive duration
    else illegal transition (AC-08)
        Engineer->>Host: Resume while idle, or start while already running
        Host->>Engine: resume() or start()
        Engine-->>Host: ignored, no-op, state unchanged
        Note over Engine: only startNext advances the cycle from awaitingNext
    end
```

### Flow 8: defensive restore — invalid snapshot, backward clock, break snapshot

```mermaid
sequenceDiagram
    actor Engineer
    participant Host as Host app loop
    participant Engine as TimerEngine
    participant Store as Session persistence
    Engineer->>Host: Reopen app after quit or sleep
    Host->>Store: load last snapshot
    Store-->>Host: snapshot
    Host->>Engine: reconcile(snapshot, now)
    alt snapshot fails the validity gate (AC-14)
        Engine-->>Host: resets to idle without crashing, corrupt session not restored
    else backward clock, now earlier than the snapshot timestamp (AC-11)
        Engine-->>Host: elapsed clamped to zero, session preserved, no negative remaining or overtime
    else break snapshot, deadline passed during the absence (AC-10b)
        Engine-->>Host: completes the break, state = awaitingNext (breaks never enter overtime)
    else break snapshot, deadline not passed (AC-10b)
        Engine-->>Host: state = break, remaining reduced by elapsed
    end
    Note over Engine: reconcile settles only its own segment — it never re-applies auto-start chaining across crossed boundaries
```

> **§6 flow notes.** No new participants beyond §5 (Engineer, Host app loop, TimerEngine, Clock, Session persistence) — nothing to flag for `design`. No new ADR-worthy runtime decisions surfaced (idempotency / retry / sync-vs-async are N/A — this is a synchronous in-process engine with no external calls, message bus, or webhooks). Persist notes on Flows 1, 4, 5 mark every `FocusSession` write for `data-model`.

**Coverage (both passes — every §4 user story and §5 AC accounted for; no non-runtime N/A needed):**

| §5 AC | Shown in |
|---|---|
| AC-01, AC-02, AC-12, AC-13 | Flow 1 |
| AC-19 (title captured at start) | Flow 1 |
| AC-09 (three durations recorded) | Persist notes on Flows 1, 4, 5 |
| AC-10 | Flow 2 |
| AC-10b | Flow 2 (paused / overtime / awaitingNext / idle) + Flow 8 (break snapshot) |
| AC-06, AC-20 | Flow 3 |
| AC-03, AC-16 | Flow 4 |
| AC-17, AC-18 | Flow 5 |
| AC-04, AC-05, AC-15 | Flow 6 |
| AC-07, AC-08 | Flow 7 |
| AC-11, AC-14 | Flow 8 |

**§4 user story → flow:** US-01 → 1, 7 · US-02 → 1, 4 · US-03 → 3, 5 · US-04 → 1, 4, 5 · US-05 → 2, 8 · US-06 → 1, 4, 6 · US-07 → 4. Every user story maps to ≥ 1 flow.

## 7. Deployment view

`timer-core` ships as source in the `FocusCore` SPM package, compiled into the single sandboxed **FocusBar.app** and run **in-process** on the Engineer's Mac (macOS 14.0+). There is no server, no replica set, and no network path (N4) — a single local user, one process. "Deployment" is the app bundle; the engine has no independent lifecycle.

**Monitoring:**
- None external — no telemetry (N4). Diagnostics ride the app's structured logging (`os_log`); the engine returns state-transition and reconcile outcomes to the host for logging.
- No alerts, no distributed tracing (offline, single process).

**Scaling thresholds:**
- N/A — one user, one active session. The engine is O(1) per tick and holds only the current session's state in memory.

## 8. Crosscutting concepts

| Concept | Convention | Where defined |
|---|---|---|
| Logging | Structured `os_log`, no telemetry (N4); the engine returns transition / reconcile outcomes for the host to log | architecture-map §Conventions |
| Authentication / Authorization | N/A — single local user, no accounts, no permission model | spec §6.1 |
| Error handling | **Illegal transitions = silent no-op (AC-08); invalid input (non-positive focus duration) = typed error** via a per-package `enum …Error` (AC-07) | ADR-0005 |
| ID strategy | `UUID` for `FocusSession.id` | architecture-map §Conventions |
| Time | `Clock` port injected; core never calls `Date()`; elapsed clamped ≥ 0 on a backward clock (AC-11), evaluated identically in `tick` and `reconcile` | architecture-map §Conventions |
| Concurrency | Non-concurrent reducer; the host confines all command / `tick` / `reconcile` calls to one actor — no internal locking | here |
| Settings latching | Five settings latched at segment entry + embedded in the snapshot (ADR-0003); the auto-start flag is read live at each terminal boundary and never consulted by `reconcile` | ADR-0003 / §4 |
| Internationalisation | N/A — the engine has no user-facing strings; the optional task title is an opaque pass-through (AC-19) | here |
| Observability / events | No event bus — direct Swift calls via ports; the host exposes `@Observable` state to the UI | architecture-map §Conventions |

## 9. Architecture decisions

| # | Title | Status | Section |
|---|---|---|---|
| 0001 | Drive the engine as a host-driven pure reducer (no internal timer) | Accepted | §4 |
| 0002 | Model overtime as a distinct first-class state | Accepted | §4 |
| 0003 | Embed the latched settings in the snapshot; reconcile is pure of AppSettings | Accepted | §4 |
| 0004 | The engine owns the serializable snapshot value type | Accepted | §4 |
| 0005 | Illegal transitions are silent no-ops; invalid input is a typed error | Accepted | §8 |

ADR files live under `docs/features/timer-core/adr/NNNN-<title>.md`.

## 10. Quality requirements

Each top-3 goal from §1, expanded. Numbers are verbatim from spec §6 NFR + §7 KPI.

**QG-1. Session continuity / reconciliation determinism**
- **When:** the app relaunches or the Mac sleeps/wakes with a persisted snapshot.
- **Then:** `reconcile(snapshot, now)` is a pure total function — identical inputs → identical state, **100% of runs** — and an in-progress session is never silently lost (N1).
- **How verify:** unit + property tests for reconcile purity; restore-correctness KPI — **≥ 12** relaunch + sleep/wake scenarios (incl. clock-backward and long-sleep) pass **100%** before the feature is marked done (spec §7).

**QG-2. State-machine safety**
- **When:** any command is issued in any state (including duplicate or mis-timed commands).
- **Then:** the engine yields a valid new state or a no-op and never crashes.
- **How verify:** exhaustive transition tests covering **100%** of defined state transitions (spec §7 KPI) + a fuzz / property command-sequence suite.

**QG-3. Wall-clock & overtime integrity**
- **When:** the engine advances over a full session (including into overtime and across sleep).
- **Then:** reported remaining / elapsed is within **≤ 1 s** of true wall-clock; planned / actual / overtime are captured as three separate values, with overtime equal to only the time accrued strictly after zero.
- **How verify:** property test with an injected controllable `Clock`; session-integrity KPI = **0** recorded sessions with negative or overlapping durations across the property/fuzz suite, held at 0 through v1 (spec §7).

*Idle ≤ 1% CPU / 0 scheduled wakeups when not counting (spec §6) is met by construction — see ADR-0001 (host-driven pure reducer) and §6.*

## 11. Risks and technical debt

| Risk / debt | Severity | Mitigation | Owner |
|---|---|---|---|
| Effort budget undefined (§2 — spec quotes none) | Low | Tech Lead sets a budget before sprint planning | Tech Lead |
| Open question: cap/flag overtime after an extreme sleep? (spec §8 OQ2) | Open question | Resolve after beta (V3 retention signal); default = no cap in v1 — engine lands in a valid overtime state without overflow (AC-11, §6.1) | PM |
| Open question: ship overtime on by default? (spec §8 OQ4) | Open question | Resolve before `/sdd:tasks`; default = yes (signature behaviour, v1 plan OQ4) | PM |
| SwiftData snapshot-persistence edge behaviour (downstream) | Low | Engine emits a pure value + schema version; the persistence feature owns SwiftData migration/atomicity (repo `docs/adr/0003`) | Backend |

> Spec §8 OQ1 (pause during overtime) is **resolved**: `paused` is reachable only from `focus` / `break` (§5) — overtime is endable only via finish / convert-to-break, so there is no pause-in-overtime. Spec §8 OQ3 (ownership of the snapshot value type) is **closed by ADR-0004** (the engine owns it). Neither is carried as an open question.

**Accepted debt (acceptable in v1, plan to fix later):**
- The snapshot is v1-only — exactly one schema version, no migration path yet (AC-14). OK for v1; the session-persistence feature adds `VersionedSchema` when a v2 shape first appears.
- The engine sees only elapsed time and cannot distinguish sleep from active work (AC-09) — accepted; the extreme-sleep cap is OQ2 above.

## 12. Glossary

| Term | Meaning |
|---|---|
| Engineer | The launch-target end-user (software / platform / DevOps engineer, tech lead); the sole human actor issuing commands. |
| Host app loop | The software that drives `tick(now)` / `reconcile` at a 1 s cadence and owns the observable state — **not** the Engineer. |
| `FocusSession` | The recorded value a completed focus emits: planned, actual, and overtime durations (three separate values) plus an optional opaque title. |
| `AppSettings` | The value the engine reads its six timer parameters from; consumed, not owned or edited by the engine. |
| overtime | The first-class state a focus enters at zero when overtime is enabled, counting **up**; its duration is only the time accrued strictly after zero. |
| `awaitingNext` | The resting state after a segment ends while auto-start is off; the single `startNext` command begins the next segment the cycle dictates. |
| segment | One focus or one break instance — the unit at whose entry the five latched settings are read and held. |
| cycle position | Where the Engineer is in the `focus → break → focus …` sequence, together with the long-break tally. |
| long-break tally | The running count of focuses that each reached zero; decides when the next break is long; reset on long-break start or return to `idle`. |
| snapshot | The serializable value: state + the five latched settings + tally + cycle position + schema version; the input/output of `reconcile`. |
| latched settings | The five settings read once at segment entry and held for that segment (the auto-start flag is **not** latched). |
| reconcile | The pure total function `(snapshot, now) → correct current state`; restores across relaunch and sleep/wake. |
| zero-crossing | The moment `remaining ≤ 0`; overtime counts up from it. |
