---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "global-hotkeys"
---

# 0003 — Mark shortcut commands with a third state-change origin

- **Status:** Accepted
- **Date:** 2026-12-20
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

`SessionController.StateChangeOrigin` tells observers who caused a state change: `.command` (the
Engineer, through the popover or a notification action) or `.timer` (the tick). Three observers read
it: `NotificationManager.observationPlan(for:origin:)` requests notification permission when a
`.command` brings the timer to a focus; `SoundPlayer` plays only for `.timer`; the persistence
coordinator bumps `userCommandGeneration` for `.command`, which decides restore races. Spec AC-13
requires that a shortcut press never raises the permission request, while every other Engineer
action keeps doing so; the restore arbitration must still treat a shortcut press as the Engineer's.

## Decision drivers

- Spec AC-13: no permission request from a shortcut press that leaves a focus running; the request
  waits for the next non-shortcut route.
- The coordinator's restore arbitration must count a shortcut press as an Engineer action.
- `CLAUDE.md`: prefer making a wrong value a compile error over describing why it would be bad.

## Considered options

1. **A third case, `.shortcut`.** The controller issues shortcut commands with that origin (a scoped
   helper sets the origin for the command it wraps). Every consumer switches over the enum
   exhaustively: the notification plan requests permission for `.command` only; sound plays for
   `.timer` only; the coordinator bumps the Engineer generation for `.command` and `.shortcut`.
2. **Keep `.command` and suppress the next permission request** with a one-shot flag on
   `NotificationManager`, set by the shortcut controller before it issues the command.

## Decision outcome

**Chosen:** Option 1. The flag of option 2 is ordering-sensitive — it must be set before the state
change reaches the manager's observer and cleared even when the command is refused by the latch or
changes nothing — and nothing makes forgetting it a compile error. With a new case, the coordinator's
`origin == .command` comparison is replaced by an exhaustive switch, so the next origin added cannot
be silently left out of the restore arbitration.

## Consequences

**Positive**
- AC-13 follows from the existing rule: the permission plan keys on `.command`, and a later
  popover start, Start Next, Resume or notification action (all `.command`) makes the deferred request.
- Each observer states what a shortcut means to it, in code.

**Negative**
- Touches four files outside the feature folder (`SessionController`, the coordinator,
  `NotificationManager`'s doc, `SoundPlayer`), each needing a test that names `.shortcut`.

**Neutral**
- The doc on `StateChangeOrigin` that says "only these two cases exist" is rewritten, and every
  file quoting it is swept (`CLAUDE.md` fix rule).

## Links

- Spec: [[../spec.md]] AC-13
- SAD: [[../sad.md]] §4, §8
- Related ADR: [[0002-interpret-presses-in-a-pure-interpreter-that-can-only-issue-popover-actions]]
