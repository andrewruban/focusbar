# Rollback note for `01_add_sessionenrichment`

SwiftData has no textual down-migration — `SchemaMigrationPlan` stages move a store **forward**
between versioned schemas; there is no "undo a stage" primitive to write as a `.down.swift`. Same
two-case shape `settings-presets`' `01_add_storedsettings.down.md` already established:

**Uninstalling the feature before it ships (no user has run a build with `SchemaV3` yet)** — delete
`Packages/FocusData/Sources/FocusData/Schema/SchemaV3.swift`,
`Packages/FocusData/Sources/FocusData/SessionEnrichmentStoring.swift`, and
`Packages/FocusData/Sources/FocusData/SessionEnrichmentStore.swift`; restore the
`SessionSchemaMigrationPlan` block currently in `Schema/SchemaV1.swift` (`schemas: [SchemaV1.self,
SchemaV2.self]`, `stages: [.lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)]`);
remove the app-target `NotificationManager`, `SoundPlayer`, and the coordinator's fan-out (ADR-0001)
along with the "Notifications & Sound" Settings section. No user's on-disk store was ever opened at
`SchemaV3`, so there is nothing to reconcile on disk.

**Reverting after a build carrying `SchemaV3` has already run against a real store** — SwiftData
genuinely cannot express this. Once the `.lightweight(fromVersion: SchemaV2, toVersion: SchemaV3)`
stage has applied to a store on disk, that store's persistence metadata records `SchemaV3` as its
version; a later build whose plan only knows up to `SchemaV2` does not "downgrade" the store, it
fails to open it. Concretely: if this ships and needs to be pulled back, `StoredSessionNote`,
`StoredRecentTask`, and `StoredNotificationSoundPreference` can be left in place (dead, unused code
paths never read them) rather than attempting a real schema downgrade — exactly
`settings-presets`' precedent for `StoredSettings`.

**A stored value with no meaningful "invalid" state to fall back from** — unlike `StoredSettings`'s
AC-04b numeric-floor fallback, none of the three new tables has a corrupt-on-read case to design for:
`StoredSessionNote.noteText` is an unconstrained optional string (no floor to violate);
`StoredRecentTask.name`/`lastUsedAt` and `StoredNotificationSoundPreference.soundMuted` are equally
unconstrained. There is no analogous "one field falls back to a default while its siblings survive"
path to document here.

This file exists only to keep the staged pair's naming convention (`NN_*.up` / `NN_*.down`) visible
and honest — it documents the absence of a script, rather than a script.
