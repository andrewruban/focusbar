---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "global-hotkeys"
---

# 0004 — Queue presses behind the launch restore and the wake realignment

- **Status:** Accepted
- **Date:** 2026-12-20
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

At launch FocusBar restores a running session asynchronously (`AppComposition.makeLaunchRestoreTask`);
after a wake it realigns the timer with the time spent asleep (`realignAfterWake()`, `async`, chained
on `pendingWake`). A press applied before either finishes acts on a stale state — a finish could end
a focus that had in fact ended during sleep (spec AC-09), a start could compete with the restored
session. Presses can also arrive faster than an `async` step completes, and finish's two-second
window must be measured on the Engineer's presses, not on when FocusBar got round to them.

## Decision drivers

- Spec AC-09: combinations claimed only after the restore; after a wake a press is applied only once
  the timer has caught up.
- Spec AC-05: the two-second window is from key-down to key-down.
- Spec §6 "Press handled": ≤ 100 ms p95 from receipt to the new state shown — in the common case
  (no pending realignment) nothing may wait.

## Considered options

1. **Claim after the restore; queue presses in arrival order** on the main actor, each awaiting
   `SessionPersistenceCoordinator.awaitWakeSettled()` (returns at once when no realignment is
   pending) for at most 2 s before the interpreter sees it; a press still waiting then is refused
   with "FocusBar is catching up after sleep — press again". The press carries its key-down time.
2. **Claim after the restore; refuse presses during a pending realignment** with a "try again"
   confirmation instead of waiting.

## Decision outcome

**Chosen:** Option 1. AC-09 asks for the press to be applied once the timer has caught up, not
refused; a refusal right after opening the lid is the most common moment to press start/pause and
would read as broken. Queueing preserves order — a finish pair stays a pair — and, because the
window is measured on key-down times, waiting for the realignment cannot turn two quick presses into
two slow ones or the reverse.

## Consequences

**Positive**
- No press acts on a pre-restore or pre-wake state.
- Order and the finish window are independent of how long the realignment takes.

**Negative**
- A new coordinator method (`awaitWakeSettled()`), which must also return when a realignment is
  deferred by a reset (`isLocalDataResetWakeDeferred`) — otherwise presses would wait for the reset.
- `realignAfterWake()` has no time limit of its own, so the 2 s bound on each press's wait is what
  keeps a hung realignment from holding the queue; a press refused that way must be pressed again.

**Neutral**
- Presses during the launch never reach FocusBar at all: the combinations are not yet claimed, so
  they go wherever macOS sends them.

## Links

- Spec: [[../spec.md]] AC-05, AC-09
- SAD: [[../sad.md]] §4, §6
- Related ADR: [[0001-claim-the-two-combinations-from-the-system-hot-key-service-behind-a-registrar-port]]
