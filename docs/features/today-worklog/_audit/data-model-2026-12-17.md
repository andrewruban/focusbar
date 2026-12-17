# Data-model audit — today-worklog — 2026-12-17

## Staged migration files (not yet in the live tree)

- `docs/features/today-worklog/migrations/01_add_worklogpreference.up.swift`
- `docs/features/today-worklog/migrations/01_add_worklogpreference.down.md`

Migrations are staged — nothing has been written into `Packages/FocusData/`. `implement` promotes
the `.up.swift` content into `Packages/FocusData/Sources/FocusData/Schema/SchemaV4.swift` and
replaces the `SessionSchemaMigrationPlan` block in `Schema/SchemaV1.swift`.

**Promote-time hint:** the live schema's next version is `SchemaV4` (`main` at `b9ed59d` has
`SchemaV1`–`SchemaV3`), and the next free fixed id is …0004. `implement` confirms that no other
in-flight work has claimed either before promoting.

## Convention source

| Topic | Decision | Derived from |
|---|---|---|
| Migration tool | SwiftData `VersionedSchema` + `SchemaMigrationPlan` | `Schema/SchemaV1.swift`–`SchemaV3.swift`; `adr/0004` |
| PK strategy | UUID, fixed constant for the singleton | `SettingsStoreIdentifiers`, `SessionEnrichmentStoreIdentifiers` |
| Audit columns | none | no existing model has any |
| Constraints | `@Attribute(.unique)` only | every existing model |
| Stage shape | one `.lightweight` stage | purely additive, as V1→V2 and V2→V3 |
| Staged-pair naming | `NN_<verb>_<entity>.up.swift` / `.down.md` | `session-flow/migrations/`, `settings-presets/migrations/` |

No deviation from the repo's conventions.

## Schema summary

1 new `@Model` (`StoredWorklogPreference`), 0 modified. 2 existing models read
(`StoredFocusSession`, `StoredSessionNote`). 0 indexes added.

## Open question closed

"Does the day fetch need an index on the recording time?" — **no.** Measured 0.98 ms p95 (p50
0.71 ms, slowest 1.35 ms) for the day fetch plus the note fetch on an on-disk store of 1 500
sessions, 50 in the day, 25 with notes; 100 iterations, fresh `ModelContext` each; Apple M4 Pro,
macOS 27.2.1, debug build; against spec §6's 100 ms. Separately, `#Index` requires macOS 15 and the
app targets macOS 14.0. The measurement covers the fetch only, was run once as a throwaway test,
and is not in the tree; the permanent budget test is `implement`'s.

Resolved by the author on that measurement, under the owner's standing instruction to take the
default — not an owner decision.

## Self-check (4 mandatory)

1. **Naming matches the repo's convention.** Pass — `Stored<Entity>`, `<Feature>StoreIdentifiers`,
   `SchemaV<N>`.
2. **Down reversibility.** Documented, not scripted — SwiftData has no reverse stage; both cases are
   in the `.down.md`, as in the two earlier features.
3. **FK indexes.** N/A — no foreign-key column in the schema; a note is joined to its session by
   equal `id`, each uniquely indexed.
4. **Convention adherence.** Pass — nothing to flag.

The staged `.up.swift` has not been compiled; it is compiled when `implement` promotes it.

## Drift detection

`StoredWorklogPreference` is new — nothing to diff. For the two models this feature reads, the
fields `adr/0001` gives `WorklogEntry` were checked against the live classes: `id`, `completedAt`
(as `recordedAt`), `plannedSeconds`, `actualSeconds`, `overtimeSeconds`, `title` on
`StoredFocusSession`, and `noteText` on `StoredSessionNote` all exist with the expected types and
optionality. No drift.

## Seeds

None. The preference row is created on first save; a missing row reads as `true`.

## Outstanding `<!-- TBD -->`

None.
