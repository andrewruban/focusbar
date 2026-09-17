---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-09-17"
feature_size: "M"
ticket: "session-flow"
---

# 0001 — Coordinator-owned state-change dispatcher

- **Status:** Accepted
- **Date:** 2026-09-17
- **Deciders:** Architect + Andrii R (Socratic walk)

## Context

`SessionController.onStateChange` is a single, optional closure — a single-assignment property, not
a multicast one. Today it is claimed exactly once, by `SessionPersistenceCoordinator.attach(to:)`,
which chains a write for every command/case-crossing tick. `session-flow` needs a *second* consumer
of the same transitions: a `NotificationManager` (to fire an actionable notification on a live
completion, spec AC-07) and a `SoundPlayer` (to play a calm sound on the same event, AC-11). A naive
second assignment to `onStateChange` in the composition root would silently overwrite the
coordinator's own assignment — with no compile error, no runtime error, and no test failure, since
the notification/sound tests would construct their own controller and never notice persistence had
stopped running on the real one. This is exactly the failure class CLAUDE.md names: "a write that
bypasses the coordinator is a failure nothing counts."

## Decision drivers

- Quality goal QG-1 (sad §1): live-only signalling must never come at the cost of AC-10's failure
  counting or notice queueing, which already depend on `onStateChange` firing reliably.
- CLAUDE.md: `SessionPersistenceCoordinator` is "the only path to the store... a write that bypasses
  it is a failure nothing counts" — any new consumer must not create a second path.
- spec §3 Non-goal: no `TimerEngine`/`SessionController` public-API change (ruling out an engine-level
  fix).

## Considered options

1. **Coordinator-owned dispatcher.** `SessionPersistenceCoordinator` keeps sole ownership of
   `onStateChange`; after its own persistence work, it fans out to a small array of registered
   secondary observers (`register(_:)`). `NotificationManager`/`SoundPlayer` register themselves in
   `wirePersistence()`.
2. **Observation-based, bypass the closure entirely.** `NotificationManager`/`SoundPlayer` become
   `@Observable`-style observers of `SessionController.state` directly (the same pattern SwiftUI
   views already use), never touching `onStateChange`.
3. **A second, differently-named closure property on `SessionController`** (e.g.
   `onSessionFlowEvent`), assigned independently of `onStateChange`.

## Decision outcome

**Chosen:** Option 1. The coordinator already owns the one seam that's *proven* reliable — every
existing failure-counting and notice-queueing test exercises it — so extending it with an explicit,
ordered fan-out is the smallest change that cannot silently regress persistence. The order is fixed
(persistence write first, secondary observers after), so notification/sound never race a write that
hasn't landed yet.

## Consequences

**Positive**
- A single, well-tested owner of the seam; no second silent-overwrite hazard to discover later.
- New observers register additively — no existing call site changes.
- Ordering (persistence before side effects) is explicit and testable.

**Negative**
- `SessionPersistenceCoordinator` grows a new responsibility (dispatch) beyond pure persistence —
  a modest widening of its role.
- Registered observers are held as a plain array with no unregister path in v1 (acceptable: the
  composition root creates exactly one of each for the app's lifetime — see sad §11 for the accepted
  debt this leaves for a hypothetical future dynamic-registration need).

**Neutral**
- Option 2 (Observation-based) remains available for a future purely-UI-facing consumer; it wasn't
  rejected on principle, only because the ordering guarantee it would need to give up (persistence
  must run first) isn't naturally expressible through plain Observation.

## Links

- Spec: [[../spec.md]]
- SAD: [[../sad.md]] §4
- Related ADR: [[0003-app-layer-protocols-for-notification-sound]] (the observers this dispatcher fans out to)
