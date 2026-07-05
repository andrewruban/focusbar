---
status: Accepted
owner: "Architect"
reviewers: ["Tech Lead"]
updated_at: "2026-07-05"
feature_size: "M"
ticket: "timer-core"
---

# 0002 — Model overtime as a distinct first-class state

- **Status:** Accepted
- **Date:** 2026-07-05
- **Deciders:** Architect + author (Socratic walk)

## Context

FocusBar's signature behaviour is keeping the timer counting past zero (overtime) and recording
the real end time. The engine's state set is the contract every observer (menu bar, notifications,
widget) switches on. How overtime is represented — a dedicated state vs a sign flip inside `focus`
— determines both that observation contract and how overtime duration is isolated from planned time.

## Decision drivers

- Overtime integrity (spec §6 / quality goal #3): time past zero captured as a separate value, never conflated with planned.
- State-machine safety: a small, explicit state set is exhaustively testable (spec §7 — 100% transition coverage).
- Clean observation contract for downstream UI features (menu bar / notifications).

## Considered options

1. **Distinct `overtime` state** — on the zero-crossing (overtime enabled) the engine enters a
   dedicated `overtime` state counting up from zero.
2. **Negative `remaining` inside `focus`** — stay in `focus` and let `remaining` go negative past zero.

## Decision outcome

**Chosen:** Option 1 (distinct state). A dedicated state makes overtime observable without
sign-checking, keeps the overtime duration (time strictly after zero) trivially separable from
planned, and yields an exhaustively enumerable state set. A negative-`remaining` model overloads
one state with two meanings and forces every observer to special-case the sign.

## Consequences

**Positive**
- Overtime is directly observable; planned/actual/overtime stay cleanly separable (AC-09).
- The finite state set (`idle · focus · overtime · break · paused · awaitingNext`) is exhaustively testable.

**Negative**
- One more state and its transitions to specify and cover (finish, convert-to-break, restore-into-overtime).

**Neutral**
- Breaks deliberately never enter overtime — overtime is a focus-only behaviour (AC-12).

## Links

- Spec: [[../spec.md]] §1 ¶3, AC-02, AC-09, AC-13, AC-16
- SAD: [[../sad.md]] §4, §5
- Related ADR: [[0003-embed-latched-settings-in-snapshot]]
