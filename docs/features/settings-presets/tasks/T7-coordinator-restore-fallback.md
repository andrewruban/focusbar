---
id: T7
title: "Coordinator: settings launch-restore + AC-04b fallback"
layer: "app"
deps: ["T6", "T4"]
acs: ["AC-02", "AC-04b"]
files_hint: ["App/FocusBar/Session/SessionPersistenceCoordinator.swift", "App/FocusBarTests/SessionPersistenceCoordinatorTests.swift"]
owner: "Tech Lead"
estimate: "M"
status: "todo"
---

# T7 — Coordinator: settings launch-restore + AC-04b fallback

## Why

Derives from [sad.md §6](../sad.md), "Launch — restore the rhythm, handle store and value failures":
a stored value that fails validation must fall back to Deep Work's number for **just the invalid
field(s)** — every other stored field, and both behaviour toggles, are offered back exactly as
stored — with a distinct notice, never be latched into a running segment (AC-04b amended, review
round 3, H4/H11: the code's per-field behaviour was correct from the start; this file's wording,
naming "Deep Work's numbers" as a whole-rhythm reset, was the stale part, brought in line here).

## What

`SessionPersistenceCoordinator.swift` gains a settings launch-read path:

- Calls `SettingsStoring.loadSettings()` (T3) at launch.
- `nil` (no row) → Deep Work defaults, no notice (first-launch case, not corruption).
- A per-field validation failure from T3 → Deep Work's number for **just that field** — every other
  stored field and both toggles pass through unchanged — plus a distinct notice naming that PART of
  the saved rhythm could not be used (AC-04b) — never the corrupted value.
- A total read failure (nothing could be read at all — a different fault from "some fields invalid")
  → a DIFFERENT, distinctly-worded notice, since nothing was preserved because nothing was read; never
  reuses the "part of" wording above.
- A clean, valid row → offered unchanged (AC-02).

## Definition of Done

- [ ] Integration test (real `SettingsStore`, in-memory container): no row present loads Deep Work
      silently.
- [ ] Integration test: a row with ONE invalid field loads Deep Work's number for just that field,
      every other field and both toggles unchanged, and queues the per-field notice distinct from
      every other notice kind, with the corrupted value never reaching `SessionController`/the engine.
- [ ] Integration test: a total read failure queues the distinct total-failure notice, never the
      per-field "part of" wording.
- [ ] Integration test: a valid stored rhythm loads back exactly as stored, no re-entry required
      (AC-02).
- [ ] lint + vet clean.

## Notes

Shares the coordinator file with T6/T8 — serialized via `files_hint` overlap. Depends on T4 for the
Deep Work constant and the validation rule shape (must match exactly what the settings window
enforces on input, AC-04b's own requirement).
