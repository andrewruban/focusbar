---
status: Draft
owner: "Tech Lead"
reviewers: ["Tech Lead", "PM"]
updated_at: "2026-07-05"
feature_size: "M"
target_surfaces: []  # filled in §4 — subset of: backend-service | web-frontend | mobile-app | desktop-app | cli | worker | library-sdk. Read (never re-derived) by api/sequences/tasks/plan-tests/review → _shared/surfaces.md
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

<!-- draft pending Socratic walk -->

## 5. Building block view

<!-- draft pending Socratic walk -->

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
