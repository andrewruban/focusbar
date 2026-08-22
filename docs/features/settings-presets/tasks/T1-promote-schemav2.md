---
id: T1
title: "Promote staged SchemaV2 into FocusData (SchemaV1 -> SchemaV2)"
layer: "migration"
deps: []
acs: []
files_hint: ["Packages/FocusData/Sources/FocusData/Schema/", "docs/features/settings-presets/migrations/01_add_storedsettings.up.swift"]
owner: "Tech Lead"
estimate: "S"
status: "todo"
---

# T1 — Promote staged SchemaV2 into FocusData

## Why

Derives from [data-model.md](../data-model.md) and the staged pair under
[migrations/](../migrations/) — the store's first-ever schema change, additive-only, so the
migration stage is `.lightweight` per [ADR-0003](../adr/0003-typed-columns-for-stored-settings.md).

## What

- Create `Packages/FocusData/Sources/FocusData/Schema/SchemaV2.swift` from
  `docs/features/settings-presets/migrations/01_add_storedsettings.up.swift` verbatim:
  `SettingsStoreIdentifiers`, `StoredSettings`, `SchemaV2`.
- **Replace** the `SessionSchemaMigrationPlan` currently declared in `Schema/SchemaV1.swift` with
  the version from the staged file (`schemas: [SchemaV1.self, SchemaV2.self]`, one `.lightweight`
  stage) — moved into `SchemaV2.swift` so there is exactly one `SchemaMigrationPlan` type in the
  app. `SchemaV1`'s own enum and its two `@Model` types are untouched.
- Do not touch `StoredLiveSnapshot` or `StoredFocusSession` — this stage adds a model, it changes
  none.

## Definition of Done

- [ ] `swift build` succeeds for `Packages/FocusData`.
- [ ] `Schema/SchemaV2.swift` matches `data-model.md`'s `StoredSettings` entity table field-for-field.
- [ ] Exactly one `SchemaMigrationPlan` conformance exists in the package (grep confirms no leftover
      copy in `SchemaV1.swift`).
- [ ] lint + vet clean.

## Notes

Migration is `.lightweight(fromVersion:toVersion:)` — no custom closure, since nothing about
`StoredLiveSnapshot`/`StoredFocusSession` changes. See
[`01_add_storedsettings.down.md`](../migrations/01_add_storedsettings.down.md) for what reversibility
means here if this needs to be pulled before or after a build has shipped it.
