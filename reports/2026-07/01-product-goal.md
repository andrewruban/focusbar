# Product Goal — 2026-07

> Milestone: v0.0.1 — "Timer Core & Project Foundation"

## Business goal

Reach a **de-risked, buildable foundation** for FocusBar — a macOS focus timer for engineers whose differentiator is **overtime** (keep counting past zero) and **truthful time tracking** (planned vs. actual vs. overtime recorded separately). Prove the hardest, most trust-sensitive part (the engine + session reconciliation) correct *before* investing in UI, so the rest of the 12-month roadmap builds on solid ground.

## User problem

The launch-target **Engineer** loses flow to timers that hard-stop at zero, and can't trust a timer that silently loses an in-progress session across a quit or a sleep. Both problems live or die in the **engine**, not the UI — so the engine is where trust is won or lost.

## Expected result

- A headless, deterministic timer engine that models the full `focus → overtime → break → focus` loop with pause/resume and cycle sequencing.
- Trustworthy restore: from a snapshot + the current time, land in the correct state across relaunch and sleep/wake (never lose a session — N1).
- A repeatable engineering process (SDD) and a reporting cadence that makes every future month's work provable.

## Definition of done (this month)

- Engine compiles and all tests pass headlessly (`swift test`).
- Every one of the 20 acceptance criteria in `timer-core/spec.md` is exercised by a test.
- 100% of defined state transitions covered; 0 duration-integrity defects across the fuzz suite; ≥12 reconcile scenarios pass (KPIs in `07-testing-qa.md`).
- The next increment (menu-bar app) is spec'd to a design-ready state.

## In scope

- The `timer-core` engine: value types, state machine, tick/advance, overtime, pause/resume, cycle sequencing, reconcile, snapshot.
- Its SDD artifacts (spec, SAD, sequences, data-model, ADRs, contracts, test-plan, tasks).
- Project foundation: stack ADRs, architecture map, SPM package scaffold.
- Roadmap + monthly-report system.
- The `menu-bar-mvp` spec (planning only).

## Out of scope (deliberately deferred)

- **The runnable app / any UI** — menu bar, popover, formatting (that is `v0.1.0`, next month).
- **Persistence** — the engine emits a snapshot but writes nothing to disk (Month 2).
- Notifications, sounds, hotkeys, settings, worklog, floating widget — all later.

## Why these tasks this month

The v1 plan (§14) and the architecture map both name **the engine + wall-clock reconciliation** as the highest-risk core and the gate for the whole app's trust story. Building it first, in isolation, headlessly testable, means the riskiest thing is proven before anything expensive (UI) is built on top — the cheapest possible place to be wrong.
