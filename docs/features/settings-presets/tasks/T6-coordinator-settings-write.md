---
id: T6
title: "Coordinator: settings write path + its own failure counter (ADR-0002)"
layer: "app"
deps: ["T3"]
acs: ["AC-10"]
files_hint: ["App/FocusBar/Session/SessionPersistenceCoordinator.swift", "App/FocusBarTests/SessionPersistenceCoordinatorTests.swift"]
owner: "Tech Lead"
estimate: "M"
status: "todo"
---

# T6 — Coordinator: settings write path + its own failure counter

## Why

Derives from [ADR-0002](../adr/0002-extend-session-persistence-coordinator-for-settings.md): the
coordinator is the *only* path to the store (`CLAUDE.md`), so settings writes are added to it rather
than a second coordinator type — with a **separate** consecutive-failure counter so a failing
settings write can never reset or be masked by session-write accounting, and vice versa
([spec §8 OQ-1](../spec.md), now closed by this ADR).

## What

`SessionPersistenceCoordinator.swift` gains:

- A settings-write entry point that calls `SettingsStoring.saveSettings(_:)` (T3).
- A second `consecutiveSettingsFailures`-style counter, independent of the existing
  `consecutiveFailures` (session) — neither increments nor resets the other.
- On the settings counter crossing its threshold: a notice text distinguishable from the session
  write-failure text (AC-10) — "the rhythm was not saved," never confusable with "the session is
  unprotected."

## Definition of Done

- [ ] Unit test: a settings-store double that always throws increments only the settings counter,
      leaving the session counter untouched.
- [ ] Unit test: a session-store failure (existing path) leaves the settings counter untouched.
- [ ] Unit test: the settings failure notice text is asserted distinct from the existing
      `writeFailure` (session) text (AC-10).
- [ ] lint + vet clean.

## Notes

Shares the coordinator file with T1/session-persistence's existing tasks and with T7/T8 below —
`files_hint` overlap is deliberate so `implement` serializes this lane; do not split the counter
logic into a second type just to parallelize, per ADR-0002.
