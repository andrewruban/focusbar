# Rollback note for `01_add_worklogpreference`

SwiftData has no textual down-migration: `SchemaMigrationPlan` stages move a store forward between
versioned schemas, and there is no "undo a stage" primitive to write as a `.down.swift`. The same
two cases as `session-flow`'s `01_add_sessionenrichment.down.md`.

**Before any build carrying `SchemaV4` has opened a real store** — delete
`Packages/FocusData/Sources/FocusData/Schema/SchemaV4.swift`, `WorklogPreferenceStoring.swift`,
`WorklogReading.swift` and `WorklogStore.swift`; restore the `SessionSchemaMigrationPlan` block in
`Schema/SchemaV1.swift` to `schemas: [SchemaV1.self, SchemaV2.self, SchemaV3.self]` with its two
stages; point the test container builders back at `SchemaV3`; remove the app's `Today/` folder, the
popover switch, the Worklog settings section and the coordinator's worklog additions. No on-disk
store was opened at `SchemaV4`, so nothing needs reconciling.

**After a build carrying `SchemaV4` has run against a real store** — SwiftData cannot express a
downgrade. Once the `SchemaV3 → SchemaV4` stage has applied, the store's metadata records
`SchemaV4`; a later build whose plan stops at `SchemaV3` fails to open the store rather than
downgrading it. If the feature has to be pulled back after shipping, keep `SchemaV4` and
`StoredWorklogPreference` in the plan and remove only the code that reads them. One unused row of
one `Bool` is the whole cost. No session, note or setting is touched either way: the stage adds a
table and changes none.

This file documents the absence of a script, to keep the staged pair's `NN_*.up` / `NN_*.down`
naming honest.
