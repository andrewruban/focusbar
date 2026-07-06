---
status: Accepted
owner: "Tech Lead"
reviewers: ["Tech Lead"]
updated_at: "2026-07-06"
feature_size: "S"
ticket: "menu-bar-mvp (Month 1 / v0.1.0)"
---

# 0002 — Drive the tick with an async Task loop gated on counting states

- **Status:** Accepted
- **Date:** 2026-07-06
- **Deciders:** Tech Lead (with the user during the design Socratic walk)

## Context

The engine holds no `Timer` and self-schedules nothing (`timer-core` ADR-0001, host-driven pure
reducer); the host must advance it by calling `tick()` at a ≤ 1 s cadence **only while a segment is
counting**. Spec §6 sets a hard NFR: **0 scheduled host advances** (no wakeups) while `idle` / `paused`
/ `awaitingNext`, and ≤ 1 % CPU when not counting. So the cadence mechanism must both drive the tick and
verifiably stop when the state is not counting.

## Decision drivers

- Spec §6 NFR "Idle / paused cost: **0** scheduled host advances while idle / paused / awaiting-next" — a top-3 quality goal.
- Spec §6 NFR "Display cadence: reflects an engine state change within ≤ 1 s (N2)".
- Swift 6 / macOS 14 — structured concurrency (`Task`, `Task.sleep`, cancellation) is first-class and MainActor-aware.
- Testability: the host-drive must be assertable with an injected `Clock` (contract §4).

## Considered options

1. **Async `Task` loop** — start a `Task { while !Task.isCancelled { try await Task.sleep(~1 s); engine.tick() } }` on entering a counting state; cancel it on leaving. No object retained when not counting.
2. **Foundation `Timer.scheduledTimer(1 s)`** — invalidate it on every transition out of a counting state.
3. **`DispatchSourceTimer`** — GCD timer with manual suspend/resume/cancel.

## Decision outcome

**Chosen:** Option 1 — an async `Task` loop owned by the `SessionController` (ADR-0001), started when the
state becomes counting and cancelled when it stops. Because a cancelled/absent `Task` retains no run-loop
source, "0 wakeups when not counting" is a structural property, not a discipline the code must remember.
Cancellation is explicit and MainActor-friendly, and the loop is directly testable by advancing an
injected `Clock` and asserting no `tick()` fires in non-counting states.

## Consequences

**Positive**
- The 0-wakeup NFR falls out of the design: no live `Task` ⇒ no wakeup, by construction.
- Clean cancellation on state change; no invalidate-on-every-branch bookkeeping.
- MainActor affinity matches ADR-0001's single-actor confinement.

**Negative**
- `Task.sleep` cadence drifts slightly vs a coalesced timer; irrelevant at 1 Hz for a `mm:ss` display (the engine self-corrects from `clock.now` on each `tick`).

**Neutral**
- The controller must start/cancel the loop on exactly the counting↔non-counting transitions; centralised in one place, covered by a unit test.

## Links

- Spec: [[../spec.md]] §6
- SAD: [[../sad.md]] §4, §5, §6
- Related ADR: [[0001-observable-session-controller]]
