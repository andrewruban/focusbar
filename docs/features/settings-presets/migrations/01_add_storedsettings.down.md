# Rollback note for `01_add_storedsettings`

SwiftData has no textual down-migration — `SchemaMigrationPlan` stages move a store **forward**
between versioned schemas; there is no "undo a stage" primitive to write as a `.down.swift`. Unlike
`session-persistence`'s `SchemaV1` (which had nothing upstream to revert to), this stage genuinely
migrates an existing store (`SchemaV1` → `SchemaV2`), so reversibility has two distinct cases:

**Uninstalling the feature before it ships (no user has run a build with `SchemaV2` yet)** — delete
`Packages/FocusData/Sources/FocusData/Schema/SchemaV2.swift`, restore the `SessionSchemaMigrationPlan`
block currently in `Schema/SchemaV1.swift` (`schemas: [SchemaV1.self]`, `stages: []`), and remove the
new `SettingsStoring` port + `SettingsStore` adapter + app-target settings code. No user's on-disk
store was ever opened at `SchemaV2`, so there is nothing to reconcile on disk.

**Reverting after a build carrying `SchemaV2` has already run against a real store** — this is the
case a `.down.swift` would normally cover, and SwiftData genuinely cannot express it: once
`SchemaMigrationPlan` has applied the `.lightweight(fromVersion: SchemaV1, toVersion: SchemaV2)` stage
to a store on disk, that store's persistence metadata now records `SchemaV2` as its version. Shipping
a later build whose plan only knows `SchemaV1` does not "downgrade" the store — it fails to open it.
Concretely: if this ships and needs to be pulled back, the `StoredSettings` table itself can be left
in place (dead, unused code paths never read it) rather than attempting a real schema downgrade;
removing the *code* that reads/writes `StoredSettings` is safe, removing the *column set already
applied to a shipped user's store* is not something this feature needs to solve, since no other
migration in this store has ever needed to un-apply.

**A stored value that fails validation at read time** — this is not a rollback, it is the AC-04b path
already designed into the schema: a `StoredSettings` row with a non-positive, non-finite, or
sub-1 `focusesBeforeLongBreak` value falls back to Deep Work's number for just the invalid field(s) —
every other stored field and both behaviour toggles pass through unchanged (review round 3, H4/H11,
amended) — with a notice, and is never latched into a running segment. The stored row itself is left
as-is until the Engineer supplies a valid value that overwrites it — there is no self-correcting
rewrite of the corrupted row.

This file exists only to keep the staged pair's naming convention (`NN_*.up` / `NN_*.down`) visible
and honest — it documents the absence of a script, rather than a script.
