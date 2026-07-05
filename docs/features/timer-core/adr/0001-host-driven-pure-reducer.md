---
status: Accepted
owner: "Architect"
reviewers: ["Tech Lead"]
updated_at: "2026-07-05"
feature_size: "M"
ticket: "timer-core"
---

# 0001 — Drive the engine as a host-driven pure reducer (no internal timer)

- **Status:** Accepted
- **Date:** 2026-07-05
- **Deciders:** Architect + author (Socratic walk)

## Context

`timer-core` is the trust-critical engine that drives the `focus → overtime → break → focus`
loop and must restore correctly across relaunch and sleep/wake (N1). How the engine advances
time — whether it owns a scheduler or is driven from outside — shapes its entire public API,
its testability, and its idle cost. This decision is taken at §4 before any other tactical choice.

## Decision drivers

- State-machine safety NFR (spec §6): every command in every state → valid state or no-op; never crash.
- Idle / paused cost NFR (spec §6): ≤ 1% CPU idle/paused; **0 scheduled tick wakeups when not counting**.
- Headless testability convention (`architecture-map.md`): the engine is tested with an injected `Clock`.
- Reconciliation determinism (spec §6): `reconcile` is a pure total function of snapshot + time.

## Considered options

1. **Host-driven pure reducer** — the engine holds no `Timer`, schedules no wakeups; exposes
   `tick(now)` / `reconcile(snapshot, now)` / command handlers; an external host loop drives it at 1 s.
2. **Self-driving engine** — the engine owns a `DispatchSourceTimer`/`Timer` and advances itself.

## Decision outcome

**Chosen:** Option 1 (host-driven pure reducer). A pure reducer is trivially testable by
feeding an injected `Clock`, cannot leak wakeups while idle (the host simply stops calling it),
and makes `reconcile` a pure function — directly satisfying the determinism and idle-cost NFRs.
A self-driving engine would couple scheduling into the core, defeat the 0-wakeup target, and be
far harder to test deterministically.

## Consequences

**Positive**
- Deterministic, fully headless-testable with a controllable clock.
- 0 scheduled wakeups when not counting — the idle-cost NFR is met by construction.
- The 1 s cadence + drive lifecycle become the host's responsibility, keeping core pure.

**Negative**
- The host loop must be built and correct (a driving responsibility outside this feature).
- The engine returns updated state on every `tick(now)`; throttling to ≤ 1 Hz is the host's job.

**Neutral**
- Switching to a self-driving model later is possible but would rewrite the public API and every consumer.

## Links

- Spec: [[../spec.md]] §1 ¶3, §6 (Display cadence / Idle cost / State-machine safety)
- SAD: [[../sad.md]] §4
- Related ADR: [[0003-embed-latched-settings-in-snapshot]]
