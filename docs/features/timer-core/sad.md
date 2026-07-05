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
| Settings provider | System (internal) | Supplies the `AppSettings` value; the engine latches six parameters per segment |
| Session persistence | System (internal) | Stores emitted `FocusSession` records + the live snapshot; replays the snapshot on relaunch |
| Third-party / external | — | **None** (deliberate — offline v1, N4) |

**C4 Context (L1):**

```mermaid
C4Context
    title timer-core — System Context

    Person(engineer, "Engineer", "Runs deep-work sessions; issues start/pause/resume/finish/convert/cancel intent")

    System(engine, "TimerEngine (timer-core)", "Headless overtime-aware focus/break state machine; pure reducer over an injected Clock")

    System_Ext(host, "Host app loop", "Drives tick(now)/reconcile(snapshot, now) at a 1 s cadence; owns observable state")
    System_Ext(settings, "Settings provider", "Supplies the AppSettings value the engine latches per segment")
    System_Ext(persistence, "Session persistence", "Stores emitted FocusSession records + the live snapshot; replays it on relaunch")

    Rel(engineer, host, "Issues session commands via the app UI")
    Rel(host, engine, "Forwards commands + drives tick/reconcile", "Swift calls")
    Rel(engine, settings, "Reads six timer parameters, latched per segment", "value")
    Rel(engine, persistence, "Emits FocusSession + snapshot; restored from snapshot", "value")
```

The context shows the **Engineer** driving the **TimerEngine** *through* the host app loop — the human never touches the engine directly. The engine has exactly two in-process data dependencies: it **reads** the six timer parameters from the **Settings provider** (latched per segment) and **emits** `FocusSession` records plus a live snapshot to **Session persistence**, from which it is restored on relaunch. There are **no external / third-party systems** — the trust boundary is the app process itself.

## 2. Constraints

<!-- draft pending Socratic walk -->

## 3. Context and scope

<!-- draft pending Socratic walk -->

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
    Rel(engine, settings, "Reads six params, latched per segment", "value")
    Rel(engine, persistence, "Emits FocusSession + snapshot; restored from snapshot", "value")
```

The container view brackets the **FocusCore — timer-core** boundary around three logical containers: **TimerEngine** (the reducer), **Domain values** (`TimerState`, `FocusSession`, `Snapshot`, cycle/tally — `Snapshot` owned here per ADR-0004), and the **Clock port**. Outside the boundary the **Engineer** commands *through* the **Host app loop**, which drives tick/reconcile; the engine reads from the **Settings provider** and emits `FocusSession` + snapshot to **Session persistence**. Its only time dependency is the injected `Clock`.

## 6. Runtime view

<!-- draft pending Socratic walk -->

## 7. Deployment view

<!-- draft pending Socratic walk -->

## 8. Crosscutting concepts

<!-- draft pending Socratic walk -->

## 9. Architecture decisions

<!-- draft pending Socratic walk -->

## 10. Quality requirements

<!-- draft pending Socratic walk -->

## 11. Risks and technical debt

<!-- draft pending Socratic walk -->

## 12. Glossary

<!-- draft pending Socratic walk -->
