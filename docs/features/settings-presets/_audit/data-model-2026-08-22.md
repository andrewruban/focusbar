# Data-model audit — settings-presets — 2026-08-22

## Convention source (step 2)

- `docs/architecture-map.md` §Migrations: "SwiftData `VersionedSchema` + `SchemaMigrationPlan` (there
  is no external migration tool)... future model changes add a `SchemaVN` + a migration stage."
- `docs/adr/0003-persistence-swiftdata.md` (Accepted, project-wide): `@Model` types in
  `Packages/FocusData`, behind `SessionStoring`/`SettingsStoring` ports — `SettingsStoring` was named
  explicitly there from day one.
- `sad.md` §4 (ADR-0001/0002/0003), §5, §8: one new port (`SettingsStoring`), one new adapter
  (`SettingsStore`), one new `@Model` in a `SchemaV2`, the coordinator extended rather than duplicated.
- `docs/features/settings-presets/adr/0003-typed-columns-for-stored-settings.md` (Accepted): typed
  columns over a JSON blob — the decision this data model implements directly.
- **Corroboration:** `Packages/FocusData/Sources/FocusData/Schema/{SchemaV1,StoredFocusSession,
  StoredLiveSnapshot}.swift` — read directly. This is genuinely the store's **first** schema change:
  `SchemaV1`'s `SessionSchemaMigrationPlan.stages` is `[]` today, confirming nothing has ever migrated
  in this repo before.

## Convention deviation — declared, not silent

Same deviation `session-persistence`'s data-model stage already declared, for the same reason: the
skill's protocol format is written for SQL migration tools (`.up.sql`/`.down.sql`); this repo's
detected convention is SwiftData's `VersionedSchema` + `SchemaMigrationPlan` — whole Swift types, not
textual DDL. Per the skill's own rule ("follow the repo's convention, never impose a house style"),
the staged pair is:

- `migrations/01_add_storedsettings.up.swift` — the `StoredSettings` `@Model`, `SettingsStoreIdentifiers`,
  `SchemaV2`, and the **replacement** `SessionSchemaMigrationPlan` (adding the `.lightweight`
  `SchemaV1` → `SchemaV2` stage), staged verbatim for `implement` to promote.
- `migrations/01_add_storedsettings.down.md` — SwiftData has no textual down-migration primitive.
  Unlike `session-persistence`'s `SchemaV1` (nothing upstream to revert to), this stage genuinely has
  an upstream version, so the note distinguishes "revert before any real store has run `SchemaV2`"
  (trivial — delete the new file, restore the old plan) from "revert after a shipped store has already
  migrated" (SwiftData cannot express this; the note explains why and what the practical fallback is).

**Promote-time hint.** There is no live sequence-number tree to collide with (SwiftData migrations are
`MigrationStage` entries in a code-declared plan array, not numbered files) — but promotion here is
narrower than `session-persistence`'s was: `implement` must (1) add a new
`Packages/FocusData/Sources/FocusData/Schema/SchemaV2.swift` carrying `StoredSettings` +
`SettingsStoreIdentifiers` + the `SchemaV2` enum, and (2) **replace** the `SessionSchemaMigrationPlan`
block currently declared in `Schema/SchemaV1.swift`, moving it (updated) into `SchemaV2.swift` so
there is exactly one `SchemaMigrationPlan` type in the app at any time — never two competing plans left
behind by an incomplete promotion.

## Aggregate roots + schema shape (steps 4–6, derived from Accepted ADR-0003, not re-asked)

- **`StoredSettings`** — a single free-standing root, typed columns (ADR-0003, chosen over a JSON
  blob specifically so AC-04b's per-field fallback is a direct column read). Six columns map 1:1 to
  `AppSettings`'s six fields (`public-api.md` §1.7); durations stored in **seconds** as `Double`,
  matching the conversion `StoredFocusSession` already established, not "minutes" as ADR-0003's option
  list named them illustratively — flagged here as a naming clarification, not a deviation from the
  ADR's actual decision (typed columns vs. blob), which this data model follows exactly.
- **Singleton identity** — a fixed-constant `UUID` (`SettingsStoreIdentifiers.settings`), mirroring
  `StoredLiveSnapshot`'s existing `SessionStoreIdentifiers.liveSnapshot` pattern exactly (same
  upsert-only enforcement, same "no DB-level singleton primitive exists" caveat).
- **No foreign key** to `StoredLiveSnapshot` or `StoredFocusSession` — no flow in `sad.md` §6 ever
  reads or writes more than one of the three entities in the same operation.
- **No stored preset marker / no `Presets` table** — resolves spec §8 OQ-3 (Tech Lead, due before this
  stage): presets are compile-time constants, "active preset" and "Custom" are purely derived by
  comparison at read time. Nothing extra is stored, so a stored label can never disagree with the
  numbers it would describe.
- **No seed row.** A first launch after upgrade (no `StoredSettings` row yet) is read the same way
  `StoredLiveSnapshot`'s "no row" case already is — falls back to the Deep Work preset's numbers in
  memory, the same recovery value AC-04b defines for a corrupted row, with no separate stored state to
  distinguish "never written" from "written and corrupted."
- **The consecutive-failure counter (ADR-0002)** is confirmed **not** a schema concern — it is an
  in-memory field on `SessionPersistenceCoordinator` (mirrors the existing session-write counter
  exactly), so no column, no table, no migration entry for it.

## Indexes (step 7)

**None added.** Every `sad.md` §6 persist note against `StoredSettings` (launch restore, commit-on-
close) is a fixed-PK read/write. No flow filters or sorts by any column. Adding an index against a
query that doesn't exist is the anti-pattern this skill forbids.

## Storage-size verification (step 6 / spec §6)

`StoredSettings`: id(16B) + 3×Double(24B) + Int(8B) + 2×Bool(2B) + row overhead(~50–100B) ≈
**100–150B**, a single row — negligible against the spec's ≤2KB-per-*completed-session* budget, which
this entity doesn't compete with. Full arithmetic in `data-model.md`.

## Drift detection (step 11)

Explore of the existing domain layer (`Packages/FocusData/Sources/FocusData/Schema/`) found exactly
the two models `session-persistence`'s own data model documents (`StoredLiveSnapshot`,
`StoredFocusSession`), matching that feature's data-model.md field-for-field — **no drift** on the
existing schema. `StoredSettings` is new; there is nothing in the domain layer yet to drift against for
it (no `SettingsController`/`SettingsStoring` code has been written — this stage is ahead of `tasks`,
as expected). No `_drift/` files generated.

## Self-check (step 12 — 4 mandatory)

| Check | Result |
|---|---|
| Naming matches repo convention | PASS — `SchemaV2`/`VersionedSchema`/`SchemaMigrationPlan`/`.lightweight` match SwiftData + `docs/adr/0003` verbatim; `UUID` fixed-constant PK matches `SessionStoreIdentifiers.liveSnapshot`'s existing pattern; `StoredSettings` naming mirrors `StoredFocusSession`/`StoredLiveSnapshot` |
| Down reversibility | PASS (adapted) — `.down.md` explains SwiftData's actual reversibility model for a *real* SchemaV1→V2 upgrade (not a first-schema no-op like session-persistence's), covering both the pre-ship and post-ship cases explicitly |
| FK indexes | N/A — zero foreign keys by design (no cross-entity operation exists in `sad.md` §6); nothing to index |
| Convention adherence | PASS — no `CHECK` constraints (repo doesn't use them anywhere), typed columns per Accepted ADR-0003, singleton-row pattern matches `StoredLiveSnapshot` exactly, port-behind-adapter shape matches `SessionStoring`/`SessionStore` |

## `<!-- TBD -->` items

None. Every field, the PK strategy, the migration stage shape, and the storage-size arithmetic were
either fixed by an already-Accepted ADR or computed directly.

## Staged files (this run)

- `docs/features/settings-presets/data-model.md`
- `docs/features/settings-presets/migrations/01_add_storedsettings.up.swift`
- `docs/features/settings-presets/migrations/01_add_storedsettings.down.md`

**Not yet in the live tree.** `implement` promotes `01_add_storedsettings.up.swift`'s content into a
new `Packages/FocusData/Sources/FocusData/Schema/SchemaV2.swift` (and replaces the migration-plan block
currently in `Schema/SchemaV1.swift`, per the promote-time hint above) when the T-task that adds
settings persistence runs — not before.

## Next stage

`api settings-presets` — likely **N/A** (no contract change: `target_surfaces: [desktop-app]`, no
network, no endpoint/event exposed — spec §6.1, sad.md §3). Confirm and auto-skip to
`tasks settings-presets` per the `standard` route (`.route`).
