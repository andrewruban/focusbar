---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-20"
feature_size: "M"
ticket: "global-hotkeys"
---

# 0002 — Interpret presses in a pure interpreter that can only issue popover actions

- **Status:** Accepted
- **Date:** 2026-12-20
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

A press means different things in different states (spec AC-01, AC-02), must do nothing where the
popover offers no matching control (AC-04), and finish must follow a small set of lapse rules —
two seconds, the same running focus or overtime, no pause and no start/pause press in between
(AC-05). The engine is frozen and has no notion of a shortcut. These rules need a home that a table
test can cover exhaustively and that cannot drift into an action the popover never offers.

## Decision drivers

- Spec AC-04: a global shortcut never does anything the popover does not offer in that state.
- Spec §6 "Accidental finish": 0 finishes from a single press, a repeat, two presses > 2 s apart,
  across a pause, a start/pause press or the roll into overtime, or in different segments.
- `FocusCore` frozen (SAD §2); `SessionAction.validActions(for:)` already defines what the popover
  offers.

## Considered options

1. **A value-type `ShortcutPressInterpreter` in the app layer.** Input: the shortcut, the key-down
   time, the timer facts (state, whether the start latch is held, whether the history is unavailable
   this launch) and its own pending finish request. Output: perform a `SessionAction` (or a start for
   the stored length), arm a finish request, or refuse with a reason. Any perform it returns is
   checked against `SessionAction.validActions(for:)`; the pending request is dropped on its own
   lapse conditions and on any state-case change the controller reports.
2. **A `shortcutPress(_:)` method on `SessionController`** holding the finish request next to the
   engine, using its private segment bookkeeping (`segmentCase`).

## Decision outcome

**Chosen:** Option 1. It keeps `SessionController` — already the densest type in the app — free of
keyboard concerns, and makes AC-04 and AC-05 a pure table test over state × press sequence, with
no clock or main actor involved. Option 2 would put the rules where the segment bookkeeping lives,
but every test would need a live engine, and the refusal reasons (UI text) would enter the session
layer.

## Consequences

**Positive**
- AC-04 holds by construction: an outcome outside `validActions` is rejected before it reaches the
  controller, and the table test enumerates every state.
- The lapse rules of AC-05 are data-driven and testable without timing.

**Negative**
- The interpreter learns about segment changes from the controller's state-change events rather
  than from the engine's own segment identity, so "same segment" is defined as "no state-case change
  since the request was armed" — which is exactly AC-05's list, but is a second definition next to
  `SessionController.segmentCase`.

**Neutral**
- A future remap UI changes only `GlobalShortcut` and the registrar; the interpreter is keyed by
  the shortcut's role, not its keys.

## Links

- Spec: [[../spec.md]] AC-01, AC-02, AC-04, AC-05, AC-10
- SAD: [[../sad.md]] §4, §6
- Related ADR: [[0003-mark-shortcut-commands-with-a-third-state-change-origin]]
