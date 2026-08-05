---
id: T2
title: "Scaffold Packages/FocusData and promote staged SchemaV1"
layer: "migration"
deps: []
acs: []
files_hint: ["Packages/FocusData/Package.swift", "Packages/FocusData/Sources/FocusData/Schema/", "docs/features/session-persistence/migrations/01_create_schemav1.up.swift", "project.yml"]
owner: "Tech Lead"
estimate: "M"
status: "todo"
---

# T2 — Scaffold Packages/FocusData and promote staged SchemaV1

## Why

Derives from [ADR-0003](../adr/0003-put-the-swiftdata-adapter-in-a-new-focusdata-package.md) (a new
local SPM package, mirroring `Packages/FocusCore`'s shape) and
[data-model.md](../data-model.md) (the entity fields, PK strategy, and the rationale for each
column). The schema content itself is **staged, not invented here** — this task promotes
`docs/features/session-persistence/migrations/01_create_schemav1.up.swift` verbatim into the live
package tree.

## What

1. `Packages/FocusData/Package.swift` — a new local SPM package (macOS 14+, depends on `FocusCore`),
   mirroring `Packages/FocusCore/Package.swift`'s shape.
2. Split the staged file's content into `Sources/FocusData/Schema/StoredLiveSnapshot.swift`,
   `StoredFocusSession.swift`, and `SchemaV1.swift` (the `VersionedSchema` + `SchemaMigrationPlan`),
   per the file layout in [sad.md §5](../sad.md).
3. Add the package to `project.yml` (`packages.FocusData`) and link it as a dependency of the
   `FocusBar` app target (the store implementation and its wiring are later tasks — this task only
   makes the schema types exist and compile).

## Definition of Done

- [ ] `swift build --package-path Packages/FocusData` succeeds.
- [ ] `swift test --package-path Packages/FocusData` runs (even with zero tests yet — the test
      target exists and is wired, ready for T3/T5).
- [ ] Every field in `StoredLiveSnapshot`/`StoredFocusSession` matches
      [data-model.md](../data-model.md)'s entity tables exactly — no drift between the two.
- [ ] `xcodegen generate` + `xcodebuild build` (not yet `test`) succeed with the new package linked.
- [ ] lint + vet clean.

## Notes

This is a **migration** task (schema definition) but produces no `.sql` — see the data-model audit
report ([`_audit/data-model-2026-08-05.md`](../_audit/data-model-2026-08-05.md)) for why: the repo's
convention is SwiftData `VersionedSchema`, not an external SQL tool. Do not add `SessionStore.swift`
or any store logic here — that's T5, gated on T3's latency spike.
