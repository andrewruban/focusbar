# Rollback note for `01_create_schemav1`

SwiftData has no textual down-migration — `SchemaMigrationPlan` stages move a store **forward**
between versioned schemas; there is no "undo a stage" primitive to write as a `.down.swift`, and
`SchemaV1` is the first version, so there is nothing upstream to revert to.

**What reversibility means here, concretely:**

- **Uninstalling the feature before it ships** — delete `Packages/FocusData` and its `project.yml`
  entry; the app reverts to the in-memory-only behavior of `menu-bar-mvp`. No store file was ever
  created for a user who never ran the new build, so there is nothing to clean up.
- **A corrupt or version-mismatched store at runtime** — this is not a rollback, it is the AC-05
  path already designed into the schema: a `StoredLiveSnapshot` row that fails to decode resets the
  live session to idle. The completed-focus history is unaffected (row-level isolation, AC-05b).
- **A future schema change (SchemaV2)** — per `docs/adr/0003` and `sad.md` §8, `SchemaV1` is never
  edited in place. A new `SchemaVN` + a `MigrationStage` is added to `SessionSchemaMigrationPlan`;
  that stage (not this file) is where a real backward path, if one is ever needed, would be defined
  by whichever feature introduces `SchemaV2`.

This file exists only to keep the staged pair's naming convention (`NN_*.up` / `NN_*.down`) visible
and honest — it documents the absence of a script, rather than a script.
