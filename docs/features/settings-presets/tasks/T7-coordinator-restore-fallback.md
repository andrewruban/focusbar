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
a stored value that fails validation must fall back to Deep Work's numbers with a distinct notice,
never be latched into a running segment.

## What

`SessionPersistenceCoordinator.swift` gains a settings launch-read path:

- Calls `SettingsStoring.loadSettings()` (T3) at launch.
- `nil` (no row) → Deep Work defaults, no notice (first-launch case, not corruption).
- A validation throw from T3 → Deep Work defaults **plus** a distinct notice naming that part of the
  saved rhythm could not be used (AC-04b) — never the corrupted value.
- A clean, valid row → offered unchanged (AC-02).

## Definition of Done

- [ ] Integration test (real `SettingsStore`, in-memory container): no row present loads Deep Work
      silently.
- [ ] Integration test: a corrupted row (T4's validation fails one field) loads Deep Work's numbers
      and queues a notice distinct from every other notice kind, and the corrupted value never reaches
      `SessionController`/the engine.
- [ ] Integration test: a valid stored rhythm loads back exactly as stored, no re-entry required
      (AC-02).
- [ ] lint + vet clean.

## Notes

Shares the coordinator file with T6/T8 — serialized via `files_hint` overlap. Depends on T4 for the
Deep Work constant and the validation rule shape (must match exactly what the settings window
enforces on input, AC-04b's own requirement).
