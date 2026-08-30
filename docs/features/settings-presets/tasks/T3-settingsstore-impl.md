---
id: T3
title: "SettingsStore: SwiftData implementation of SettingsStoring"
layer: "infra"
deps: ["T1", "T2"]
acs: ["AC-04b"]
files_hint: ["Packages/FocusData/Sources/FocusData/SettingsStore.swift", "Packages/FocusData/Tests/FocusDataTests/SettingsStoreTests.swift"]
owner: "Tech Lead"
estimate: "M"
status: "todo"
---

# T3 — SettingsStore: SwiftData implementation of SettingsStoring

## Why

Derives from [data-model.md](../data-model.md) (singleton row, typed columns) and
[spec AC-04b](../spec.md) — a corrupted stored value must be detectable per-field so the caller can
fall back, never latch it.

## What

`Packages/FocusData/Sources/FocusData/SettingsStore.swift` — an `actor` implementing
`SettingsStoring`, mirroring `SessionStore`'s upsert-onto-fixed-id shape:

- `loadSettings()` — fetch by `SettingsStoreIdentifiers.settings`; `nil` if no row; if a row exists,
  validate each of the six fields against the same floor-only rule the settings window enforces
  (T4's validation) and throw a `SettingsStoreError`-shaped value naming which field(s) failed,
  rather than returning an invalid `AppSettings`.
- `saveSettings(_:)` — upsert onto the fixed id, never a second row.

## Definition of Done

- [ ] Unit test: a valid `StoredSettings` row round-trips to an equal `AppSettings`.
- [ ] Unit test: no row present returns `nil` (first-launch case — distinct from corrupted).
- [ ] Unit test: a row with `focusSeconds <= 0`, or `focusesBeforeLongBreak < 1`, or a non-finite
      duration, throws rather than silently returning the bad value (AC-04b).
- [ ] Unit test: `saveSettings` called twice never creates a second row.
- [ ] lint + vet clean.

## Notes

Runs off the main actor, like `SessionStore` — callers (`SessionPersistenceCoordinator`, T6/T7) are
already off-main when awaiting these calls. No `CHECK` constraint in the schema itself (repo
convention, `data-model.md`) — this is where the floor-only rule is actually enforced on the way out
of storage.
