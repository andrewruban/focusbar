# Data-model audit — session-persistence — 2026-08-05

## Convention source (step 2)

- `docs/architecture-map.md` §Migrations: "SwiftData `VersionedSchema` + `SchemaMigrationPlan` (there
  is no external migration tool). The initial schema is `SchemaV1`."
- `docs/adr/0003-persistence-swiftdata.md` (Accepted, project-wide): `@Model` types in
  `Packages/FocusData`, behind `SessionStoring`/`SettingsStoring` ports.
- `sad.md` §4 (ADR-0002, ADR-0003), §5, §8: one transactional store, one new port, one new package,
  the exact write-owning component (`SessionPersistenceCoordinator`).
- **Corroboration:** `find . -iname migrations` and `grep -rl 'import SwiftData'` both returned
  nothing — there is no live migrations tree and no existing SwiftData usage anywhere in the repo.
  This is genuinely the first schema; `SchemaV1` is not a name reused from elsewhere.

## Convention deviation — declared, not silent

The skill's protocol format is written for SQL migration tools (`.up.sql` / `.down.sql`). This repo's
detected convention is **not SQL** — it's SwiftData's `VersionedSchema` + `SchemaMigrationPlan`, whole
Swift types, not textual DDL statements. Per the skill's own rule ("follow the repo's convention,
never impose a house style the architecture doesn't use"), the staged migration pair is:

- `migrations/01_create_schemav1.up.swift` — the `@Model` type definitions + `SchemaV1` +
  `SessionSchemaMigrationPlan`, staged verbatim for `implement` to drop into `Packages/FocusData/`.
- `migrations/01_create_schemav1.down.md` — SwiftData has no textual down-migration primitive
  (`SchemaMigrationPlan` stages move a store forward between versions; there is no "undo a stage").
  This file documents what reversibility actually means for this stack instead of pretending a
  script exists. See that file for the three concrete cases it covers.

The feature-local ordinal naming (`01_...`) is kept for consistency with how this skill orders
intra-feature changes, even though there is no live `migrations/` sequence number to avoid colliding
with — SwiftData migrations aren't numbered files, they're `MigrationStage` entries in a plan array
declared in code. `implement`'s promotion step for this feature is therefore: move
`01_create_schemav1.up.swift`'s content into `Packages/FocusData/Sources/FocusData/Schema/` (split
across `StoredSnapshot.swift` / `StoredFocusSession.swift` / `SchemaV1.swift` per the `sad.md` §5
file layout) — there is no "real sequence number" to assign at promotion time, since SwiftData schema
identity is the `Schema.Version` triple already fixed in the staged file (`1.0.0`), not a filename.

## Aggregate roots + schema shape (steps 4–6, user-confirmed)

- **`StoredLiveSnapshot`** — singleton row at a fixed constant `UUID`, holding the whole `Snapshot`
  as a JSON `Data` blob (leverages the existing tested `Codable` round-trip; avoids modeling
  `TimerState`'s associated-value enum as a relational schema) plus four `Bool` pending-notice flags
  (ADR-0005 — co-located so each notice sets in the same transaction as the event it describes).
- **`StoredFocusSession`** — append-only, one row per completed focus, flat typed columns (not a
  blob) because Month 5's Today view will aggregate by field. Carries one field the frozen engine
  does not provide: `completedAt: Date`, app-stamped at write time. Confirmed with the user as a
  deliberate now-vs-later tradeoff — free today, a migration later if omitted.
- **No foreign key** between the two entities — ADR-0002's exactly-once guarantee is transactional
  (one `save()`), not relational (no join is ever needed to prove it).

## Indexes (step 7)

**None added.** Every sequence-diagram persist note (`sad.md` §6, flows 1–6) is a fixed-PK read/write
or a full-table scan (flow 5's history check, at ~6–12 rows/day). No flow filters or sorts by any
column. Adding an index against a query that doesn't exist yet is the anti-pattern this skill
forbids; `completedAt` is present but deliberately unindexed until Month 5 adds the query that needs
it.

## Storage-size verification (step 6 / spec §6)

`StoredFocusSession` at the 200-char title bound: id(16B) + 3×Double(24B) + title(≤800B worst-case
UTF-8) + completedAt(8B) + row overhead(~50–100B) ≈ 900B–1KB, inside the spec's ≤2KB budget. Full
arithmetic in `data-model.md`.

## Drift detection (step 11)

No existing `@Model` types or schema anywhere in the repo (confirmed by both the design-stage
explorer scan and this stage's own `grep -rl 'import SwiftData'`, both empty). **No drift is
possible** — this is a from-scratch schema, not an evolution of an existing one. No `_drift/` files
generated.

## Self-check (step 12 — 4 mandatory)

| Check | Result |
|---|---|
| Naming matches repo convention | PASS — `SchemaV1`/`VersionedSchema`/`SchemaMigrationPlan` names match `docs/adr/0003` verbatim; `UUID` PKs match the repo's `FocusSession.id` convention |
| Down reversibility | PASS (adapted) — every `@Model` addition has a `.down.md` explaining SwiftData's actual reversibility model, since no `.down.swift` script exists in this paradigm |
| FK indexes | N/A — zero foreign keys by design (see "No foreign key" above); nothing to index |
| Convention adherence | PASS — no `CHECK` constraints (repo doesn't use them anywhere), `Codable`-blob storage matches the existing tested `Snapshot` round-trip, port-behind-adapter shape matches `Clock`/`SystemClock` |

## `<!-- TBD -->` items

None. Every field, PK, and the storage-size arithmetic were confirmed or computed, not left open.

## Staged files (this run)

- `docs/features/session-persistence/data-model.md`
- `docs/features/session-persistence/migrations/01_create_schemav1.up.swift`
- `docs/features/session-persistence/migrations/01_create_schemav1.down.md`

**Not yet in the live tree.** `implement` promotes `01_create_schemav1.up.swift`'s content into
`Packages/FocusData/Sources/FocusData/Schema/` (split per `sad.md` §5's file layout) when the T-task
that builds the `FocusData` package runs — not before.

## Next stage

`api session-persistence` — likely **N/A** (no contract change: this feature has no
`backend-service`/`web-frontend` surface exposing an endpoint; `target_surfaces: [desktop-app]` with
no network per spec N4). Confirm and auto-skip to `tasks session-persistence` per the `standard`
route.
