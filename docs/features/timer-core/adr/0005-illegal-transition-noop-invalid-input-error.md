---
status: Accepted
owner: "Architect"
reviewers: ["Tech Lead"]
updated_at: "2026-07-05"
feature_size: "M"
ticket: "timer-core"
---

# 0005 — Illegal transitions are silent no-ops; invalid input is a typed error

- **Status:** Accepted
- **Date:** 2026-07-05
- **Deciders:** Architect + author (Socratic walk)

## Context

The engine exposes a command API (`start`, `pause`, `resume`, `finish`, `convertToBreak`, `cancel`,
`startNext`) consumed by the host loop, menu bar, and hotkeys. Two distinct failure kinds arise:
a command that is not valid in the current state (e.g. `resume` while idle), and structurally
invalid input (a non-positive focus duration). How each is signalled is a contract seen by ≥ 2
consuming modules.

## Decision drivers

- State-machine safety (spec §6): every command in every state → valid new state or a no-op; never crash.
- AC-08: illegal transitions (`resume` from idle, `start` from a non-idle state) are ignored.
- AC-07: a non-positive focus duration is refused and signals that a positive duration is required.
- Repo convention (`architecture-map.md`): typed `throws` with a per-package `enum …Error`.

## Considered options

1. **No-op for illegal transitions + typed error for invalid input** — structural illegality is
   ignored (the engine stays in its current state); bad input throws a typed error.
2. **Throw on everything** — both illegal transitions and invalid input raise typed errors.
3. **Return a `Result` / command-outcome value** for every command instead of throwing.

## Decision outcome

**Chosen:** Option 1. Treating an illegal transition as a no-op directly realises the
state-machine-safety NFR (a mis-timed command from a hotkey or a double-tap can never crash or
corrupt the session) and matches AC-08's "ignored" wording, while reserving a typed error for the
one case a caller must handle — a non-positive duration (AC-07). Throwing on every illegal
transition (Option 2) would force every call site to wrap benign, expected no-ops in error
handling; a `Result` for every command (Option 3) is heavier than the single real error case warrants.

## Consequences

**Positive**
- Callers issue commands without defensive guards; the engine is crash-proof under any command in any state.
- Exactly one error path (invalid duration) to handle, matching the repo's typed-`throws` convention.

**Negative**
- A silent no-op gives the caller no signal that a command was rejected — the UI must read state to confirm.

**Neutral**
- The same positive-duration guard applies to every focus entry (`start`, `startNext`, auto-start chaining — AC-07).

## Links

- Spec: [[../spec.md]] AC-07, AC-08, §6 (State-machine safety)
- SAD: [[../sad.md]] §8
- Related ADR: [[0001-host-driven-pure-reducer]]
