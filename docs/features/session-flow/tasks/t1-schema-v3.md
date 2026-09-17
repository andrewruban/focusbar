---
id: T1
title: "Promote SchemaV3 (note, history, mute tables)"
layer: "migration"
deps: []
acs: []
files_hint: ["docs/features/session-flow/migrations/01_add_sessionenrichment.up.swift", "Packages/FocusData/Sources/FocusData/Schema/SchemaV3.swift", "Packages/FocusData/Sources/FocusData/Schema/SchemaV1.swift"]
owner: "Andrii R"
estimate: "S"
status: "todo"
---

# T1 — Promote SchemaV3 (note, history, mute tables)

## Why

Derives from [data-model.md](../data-model.md) and its staged migration
[01_add_sessionenrichment.up.swift](../migrations/01_add_sessionenrichment.up.swift) — the schema
foundation every other task in this feature depends on.

## What

Promote the staged migration's content into
`Packages/FocusData/Sources/FocusData/Schema/SchemaV3.swift` (three new `@Model` types +
`SessionEnrichmentStoreIdentifiers` + the `SchemaV3` enum) and replace the
`SessionSchemaMigrationPlan` currently declared in `Schema/SchemaV1.swift` with the version that
adds the `SchemaV2 → SchemaV3` `.lightweight` stage. Do not touch `StoredSettings`,
`StoredFocusSession`, or `StoredLiveSnapshot` in any way (sad.md §2's hard constraint).

## Definition of Done

- [ ] `SchemaV3.swift` exists with `StoredSessionNote`, `StoredRecentTask`,
      `StoredNotificationSoundPreference`, matching data-model.md's column list exactly
- [ ] `SessionSchemaMigrationPlan.schemas`/`.stages` in `SchemaV1.swift` list all three versions and
      both lightweight stages
- [ ] A store seeded at `SchemaV2` opens cleanly at `SchemaV3` after migration
- [ ] `make test-packages` stays green
- [ ] lint + vet clean

## Notes

This is the one `layer: migration` task in the feature — `implement` serializes it ahead of
everything that reads `SchemaV3.models` (T2 onward).
