---
id: T1
title: "Promote SchemaV4 with StoredWorklogPreference"
layer: "migration"
deps: []
acs: ["AC-16"]
files_hint: ["docs/features/today-worklog/migrations/01_add_worklogpreference.up.swift", "Packages/FocusData/Sources/FocusData/Schema/SchemaV4.swift", "Packages/FocusData/Sources/FocusData/Schema/SchemaV1.swift", "Packages/FocusData/Tests/FocusDataTests/Support/Builders.swift", "Packages/FocusData/Tests/FocusDataTests/SchemaV4Tests.swift"]
owner: "Andrii R"
estimate: "S"
status: "todo"
---

# T1 — Promote SchemaV4 with StoredWorklogPreference

## Why

The overtime-as-focus preference needs a home in the store ([adr/0004](../adr/0004-store-the-overtime-preference-as-a-schemav4-row.md), [data-model.md](../data-model.md)).

## What

Promote the staged `01_add_worklogpreference.up.swift` into `Schema/SchemaV4.swift`; replace the `SessionSchemaMigrationPlan` block in `Schema/SchemaV1.swift`; move the test container builders to `SchemaV4`; add `makeStoredWorklogPreference`.

## Definition of Done

- [ ] A test opens an on-disk SchemaV3 store at SchemaV4 and finds every pre-existing row unchanged
- [ ] No existing `@Model` type is edited
- [ ] `make vet && make test` green
- [ ] `make vet && make test` green

## Notes

Confirm `SchemaV4` and the fixed id …0004 are still unclaimed on `main` before promoting. Serialized: migration layer.
