# Data-model audit — session-flow — 2026-09-17

## Staged migration files (NOT yet in the live tree)

- `docs/features/session-flow/migrations/01_add_sessionenrichment.up.swift`
- `docs/features/session-flow/migrations/01_add_sessionenrichment.down.md`

`implement` promotes the `.up.swift` content into
`Packages/FocusData/Sources/FocusData/Schema/SchemaV3.swift` (+ a separate
`SessionEnrichmentStoring.swift` for the sketched protocol, per sad.md §5's decomposition) when the
persistence task runs. **Nothing has been written into the live `Packages/FocusData/` tree.**

## Convention source and how each choice was derived

| Topic | Decision | Derived from |
|---|---|---|
| Migration tool | SwiftData `VersionedSchema` + `SchemaMigrationPlan` | `docs/architecture-map.md` §Migrations; corroborated directly against `Packages/FocusData/Sources/FocusData/Schema/SchemaV1.swift`/`SchemaV2.swift` |
| PK strategy | UUID | Matches every existing `@Model` (`StoredFocusSession.id`, `StoredSettings.id`, `StoredLiveSnapshot.id`) |
| Audit columns | None | No existing table has `created_at`/`updated_at`; not introduced here either |
| Constraints | `@Attribute(.unique)` only, no `CHECK` | Matches `StoredSettings`'s own doc comment: "No `CHECK` constraint... validation... enforced at the app/domain boundary" |
| Migration stage shape | One `.lightweight` stage | Purely additive change (3 new types, 0 existing-type edits) — same shape as `SchemaV1 → SchemaV2` |
| Staged-pair naming | `NN_<verb>_<entity>.up.swift` / `.down.md` | Direct match of `docs/features/settings-presets/migrations/01_add_storedsettings.{up.swift,down.md}` |

**Promote-time hint:** the next feature-local ordinal is `01` (this feature's first and only
migration); the live schema's next version is `SchemaV3` (current `HEAD` has `SchemaV1`,
`SchemaV2`) — `implement` should confirm no other in-flight feature has already claimed `SchemaV3`
before promoting, per the plugin's standard promotion discipline.

## Schema summary

3 new `@Model` types, 0 modified existing types (sad.md §2's hard constraint — verified, not
assumed, against the real `SchemaV1.models`/`SchemaV2.models` aliasing behavior):

- `StoredSessionNote` — post-session note, row-existence-means-resolved (spec AC-12/AC-13)
- `StoredRecentTask` — ≤20-row capped autocomplete history (spec AC-03/AC-04)
- `StoredNotificationSoundPreference` — singleton mute toggle (spec AC-11)

## Self-check (4 mandatory)

1. **Naming matches the repo's convention.** ✅ `Stored<Entity>` class names, `<Feature>StoreIdentifiers` enum for the one singleton, mirroring `SettingsStoreIdentifiers`/`SessionStoreIdentifiers` exactly.
2. **Down reversibility.** ✅ (documented, not scripted — SwiftData has no reverse-migration primitive, matching `settings-presets`' own precedent exactly). Both cases (pre-ship vs. post-ship) are covered in `01_add_sessionenrichment.down.md`.
3. **FK indexes.** N/A — no FK columns anywhere in this schema (every table's only indexed column is its own unique PK; `StoredSessionNote.id` borrows `FocusSession.id`'s *value* but is not a declared foreign key, matching how every existing table in this schema already relates to `FocusSession` — by matching id, not `@Relationship`).
4. **Convention adherence.** ✅ No deviation from the repo's detected conventions — see the table above. Nothing to flag.

## Drift detection

N/A — all three entities are new; there is no existing Swift domain type to diff against (the
`FocusData` schema currently has zero fields for note/history/mute). Drift detection applies to
entities that already exist in two places (domain code and schema) and might disagree; nothing here
does yet.

## Test fixtures

Builder functions only (`makeStoredSessionNote`, `makeStoredRecentTask`,
`makeStoredRecentTaskHistory`, `makeStoredNotificationSoundPreference`), following
`Packages/FocusData/Tests/FocusDataTests/Support/Builders.swift`'s existing pattern — not written
into `migrations/`. No real-looking PII in any fixture value.

## Outstanding `<!-- TBD -->`

None. Every field, constraint, and access pattern was resolved during this pass — no honestly
undecided items remain.

## Next stage

`api session-flow` — expected to auto-skip or note N/A: this feature adds no new external
contract (desktop-app only, spec §3 Non-goal: no engine API changes; sad.md §4: no new public
contract or library surface).
