// STAGED — not yet in Packages/FocusData/Sources/FocusData/. `implement` splits this file's
// content across THREE real files when the task that adds note/history/mute persistence runs
// (sad.md §5's decomposition): `StoredSessionNote`, `StoredRecentTask`,
// `StoredNotificationSoundPreference`, `SessionEnrichmentStoreIdentifiers`, and `SchemaV3` move
// into a new `Packages/FocusData/Sources/FocusData/Schema/SchemaV3.swift`; the
// `SessionEnrichmentStoring` protocol sketched below moves into its own
// `Packages/FocusData/Sources/FocusData/SessionEnrichmentStoring.swift` (not `FocusCore/Ports/` —
// sad.md ADR-0002/ADR-0003); its concrete adapter (`SessionEnrichmentStore`, not sketched here —
// an implementation detail for `implement`, not a schema concern) goes in
// `SessionEnrichmentStore.swift` alongside it. The `SessionSchemaMigrationPlan` block below
// REPLACES the one currently declared in `Schema/SchemaV1.swift` — `SchemaV1` and `SchemaV2`'s own
// enums, and every existing `@Model` type they list, are not touched (sad.md §2's hard constraint:
// the SchemaV1/V2 live-class-aliasing hazard is safe only for as long as no version ever edits an
// existing model in place).
// See docs/features/session-flow/data-model.md for the rationale behind every field, and
// docs/features/settings-presets/migrations/01_add_storedsettings.down.md for why this pairs with
// a .down.md, not a .down.swift.

import Foundation
import SwiftData

// MARK: - Fixed identity for the sound-preference singleton row (mirrors SettingsStoreIdentifiers)

enum SessionEnrichmentStoreIdentifiers {
    /// The one and only `StoredNotificationSoundPreference` row. Never generated, never a second
    /// value — every write is an upsert onto this id. Distinct from `SessionStoreIdentifiers`'s
    /// (…0001) and `SettingsStoreIdentifiers`'s (…0002) constants.
    static let notificationSoundPreference = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
}

/// The protocol this migration's adapter implements — declared in `FocusData`, not
/// `FocusCore/Ports/`, because `TimerEngine` never consults note/history/mute (sad.md ADR-0002,
/// ADR-0003's same reasoning). `SessionEnrichmentStore` (the adapter) implements this against the
/// three `@Model` types below, sharing the existing single physical `ModelContainer`.
protocol SessionEnrichmentStoring: Sendable {
    func attachNote(_ text: String?, to sessionID: UUID) async throws
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool // true once resolved (noted or skipped)
    func recentTaskNames() async throws -> [String] // most-recent-first, ≤20
    func recordTaskName(_ name: String) async throws // dedupes case-insensitively, evicts LRU past 20
    func removeTaskName(_ name: String) async throws
    func loadSoundMuted() async throws -> Bool
    func saveSoundMuted(_ muted: Bool) async throws
}

// MARK: - StoredSessionNote (one row per resolved focus — noted or explicitly skipped)

/// The row's mere *existence* means "resolved" — `noteText == nil` with a row present means
/// "skipped"; no row at all means "not yet asked" (spec AC-12/AC-13, sad.md data-model.md's own
/// domain-invariant note). `id` equals the `FocusSession.id` this note belongs to — borrowed
/// identity, not app-generated independently, the same "shared id, no `@Relationship`" pattern
/// every existing table in this schema already uses (there is no formal FK to
/// `StoredFocusSession`, matching the repo's convention of independent rows joined by matching id).
///
/// No `CHECK` constraint and no audit columns, matching `StoredSettings`/`StoredFocusSession`:
/// the ≤200-char bound on `noteText` is enforced at the UI input boundary (spec AC-12), never here.
/// A row is written by a **distinct** write path from `SessionStore.recordCompletedFocus`'s own
/// atomic upsert — attaching a note is a separate write into a separate table, so a later
/// `reconcile()` re-recording the same `FocusSession` can never clobber an already-attached note
/// (AC-13; this is precisely the failure mode a shared-row design would have reopened).
@Model
final class StoredSessionNote {
    @Attribute(.unique) var id: UUID
    var noteText: String?

    init(id: UUID, noteText: String? = nil) {
        self.id = id
        self.noteText = noteText
    }
}

// MARK: - StoredRecentTask (≤20 rows — the capped, deduped autocomplete history)

/// Capped at 20 entries and case-insensitively deduped at the app boundary before any write
/// reaches this table (spec AC-04) — there is no DB-level uniqueness or count constraint, matching
/// the repo's convention of enforcing domain rules above the persistence layer, not in it.
/// `lastUsedAt` drives both most-recent-first ordering (AC-03) and least-recently-used eviction
/// (AC-04); it is a domain-meaningful timestamp the query needs, not a generic audit column.
@Model
final class StoredRecentTask {
    @Attribute(.unique) var id: UUID
    var name: String
    var lastUsedAt: Date

    init(id: UUID = UUID(), name: String, lastUsedAt: Date) {
        self.id = id
        self.name = name
        self.lastUsedAt = lastUsedAt
    }
}

// MARK: - StoredNotificationSoundPreference (exactly one row — the mute toggle)

/// Mirrors `StoredSettings`'s singleton shape exactly, but deliberately lives in its own table
/// rather than as a new column on `StoredSettings`: `AppSettings`/`StoredSettings` are scoped to
/// the six engine-consumed rhythm fields (public-api.md §1.7); `soundMuted` is never consulted by
/// `TimerEngine` and would widen that scope past what its name describes (sad.md ADR-0002).
@Model
final class StoredNotificationSoundPreference {
    @Attribute(.unique) var id: UUID
    var soundMuted: Bool

    init(id: UUID = SessionEnrichmentStoreIdentifiers.notificationSoundPreference, soundMuted: Bool = false) {
        self.id = id
        self.soundMuted = soundMuted
    }
}

// MARK: - SchemaV3

/// Purely additive — three wholly new `@Model` types, zero property changes to `StoredSettings`,
/// `StoredFocusSession`, or `StoredLiveSnapshot` — so the migration stage below is a `.lightweight`
/// stage, exactly like `SchemaV1 → SchemaV2`. This is not a stylistic choice: sad.md §2 verified
/// that `SchemaV1`/`SchemaV2` reference the *same live* pre-existing model classes rather than
/// frozen per-version snapshots, which is safe only because no version has ever edited an existing
/// model's structure. Adding a column to any of the three existing types here would reopen that
/// hazard for every already-installed database.
enum SchemaV3: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(3, 0, 0) }
    static var models: [any PersistentModel.Type] {
        [
            StoredLiveSnapshot.self, StoredFocusSession.self, StoredSettings.self,
            StoredSessionNote.self, StoredRecentTask.self, StoredNotificationSoundPreference.self,
        ]
    }
}

/// REPLACES the `SessionSchemaMigrationPlan` currently in `Schema/SchemaV1.swift` (the copy at
/// `settings-presets`' promotion added the `SchemaV1 → SchemaV2` stage; this one adds
/// `SchemaV2 → SchemaV3` on top of it). `implement` promotes this version of the plan in its
/// place — there is exactly one `SchemaMigrationPlan` in the app, never two competing plans.
enum SessionSchemaMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self, SchemaV3.self] }
    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
        ]
    }
}
