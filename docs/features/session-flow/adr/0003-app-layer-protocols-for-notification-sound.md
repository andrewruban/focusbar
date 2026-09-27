---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-09-17"
feature_size: "M"
ticket: "session-flow"
---

# 0003 — App-layer protocols for notification and sound, not FocusCore ports

- **Status:** Accepted
- **Date:** 2026-09-17
- **Deciders:** Architect + Andrii R (Socratic walk)

## Context

`FocusCore/Ports/` holds exactly the abstractions `TimerEngine` itself consults: `Clock` (`tick()`
reads `clock.now` every call) and the persistence ports (the app feeds/reads engine state through
them). This feature adds a `NotificationManager` and a `SoundPlayer`, both of which only ever *react*
to a state change after the fact — `TimerEngine` never calls into either, and never will, since
notifications/sound are not part of its state machine (spec §3 Non-goal). The question is whether to
keep the existing one-pattern-fits-all convention (every external capability is a `FocusCore` port +
an app adapter) or to recognize this as a genuinely different kind of abstraction.

## Decision drivers

- `Clock`'s own doc comment: "the app injects a real clock, tests a controllable one" — framed
  entirely around what the *engine* needs to function deterministically. Notification/sound have no
  such need.
- spec §3 Non-goal: no engine API changes — keeping notification/sound out of `FocusCore` avoids even
  an *indirect* widening of what the engine's module exposes.
- Testability still matters (both need fakes in tests) — the chosen option must not sacrifice that.

## Considered options

1. **App-layer protocols**, defined and consumed entirely inside `App/FocusBar/Notifications/` and
   `App/FocusBar/Sound/` — dependency-injected at the composition root exactly like `SystemClock` is,
   but never touching `FocusCore`.
2. **`FocusCore` ports**, matching `Clock`'s shape exactly, for naming consistency with the existing
   convention.

## Decision outcome

**Chosen:** Option 1. `FocusCore`'s ports exist to let the *engine* depend on an abstraction rather
than a concretion (dependency inversion around the engine's own needs); notification and sound have
no engine-side need to invert. Placing them in `FocusCore` would be consistency for its own sake,
widening the one module the project has kept deliberately free of I/O for the four features shipped
so far.

## Consequences

**Positive**
- `FocusCore` stays exactly as narrow as its own doc ("no AppKit, no SwiftUI, no SwiftData") already
  promises — notification/sound are AppKit/UserNotifications-adjacent by nature and belong nowhere
  near it.
- Testability is unaffected: an app-layer protocol is exactly as fake-able as a `FocusCore` one.

**Negative**
- The project now has two *locations* for "port-like" abstractions (`FocusCore/Ports/` for
  engine-consumed ones, app-layer protocols for side-effect-only ones) — a future contributor must
  learn the distinction rather than finding one rule ("always FocusCore").

**Neutral**
- If a future feature ever needs the engine itself to consult a notification/sound-like capability
  (not the case today), that capability would move to `FocusCore` at that point — this decision does
  not preclude it, it just doesn't pre-emptively build for it.

## Links

- Spec: [[../spec.md]]
- SAD: [[../sad.md]] §4, §5
- Related ADR: [[0001-coordinator-owned-state-change-dispatcher]] (these protocols are exactly what
  registers as the dispatcher's secondary observers)
