// STAGED — not yet in Packages/FocusData/Sources/FocusData/. `implement` promotes this file's
// content when the T-task that adds settings persistence runs: `StoredSettings` +
// `SettingsStoreIdentifiers` + `SchemaV2` move into a new `Packages/FocusData/Sources/FocusData/
// Schema/SchemaV2.swift` (sad.md §5); the `SessionSchemaMigrationPlan` block below REPLACES the
// one currently declared in `Schema/SchemaV1.swift` — `SchemaV1`'s own enum and its two existing
// `@Model` types are not touched (docs/adr/0003, sad.md §8: "SchemaV1 is never edited in place").
// See docs/features/settings-presets/data-model.md for the rationale behind every field, and the
// _audit/ report for why this is a .swift pair, not .up.sql/.down.sql.

import Foundation
import SwiftData

// MARK: - Fixed identity for the settings singleton row (data-model.md: "exactly one row per
// device", mirroring SessionStoreIdentifiers.liveSnapshot)

enum SettingsStoreIdentifiers {
    /// The one and only StoredSettings row. Never generated, never a second value — every write
    /// is an upsert onto this id. Distinct constant from `SessionStoreIdentifiers.liveSnapshot`
    /// (…0001) so the two singleton rows can never collide across `@Model` types even though
    /// SwiftData scopes uniqueness per-type already.
    static let settings = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
}

// MARK: - StoredSettings (exactly one row — the durable rhythm, spec AC-02/AC-12)

/// Typed columns, one per `AppSettings` field (ADR-0003, Option 1) — chosen over a JSON blob so
/// AC-04b's per-field fallback ("part of the saved rhythm could not be used") is a direct column
/// read, not a decode-then-patch-then-reencode of a whole blob. Durations are stored in **seconds**
/// as `Double`, matching the conversion `StoredFocusSession` already established
/// (`Duration.asSeconds` in `SessionStore.swift`) — not "minutes" as ADR-0003's option list named
/// them illustratively; fractional minutes (spec AC-03) round-trip fine as fractional seconds.
///
/// No `CHECK` constraint and no audit columns (`created_at`/`updated_at`): the repo's other stored
/// rows don't use either (`StoredFocusSession`, `StoredLiveSnapshot`), and validation of these six
/// values — on the way in from the Engineer's typing (AC-03/AC-04) and on the way back out of
/// storage (AC-04b) — is enforced at the app/domain boundary, the same convention `FocusCore`
/// already follows for every other value it consumes. A `StoredSettings` row is written only by
/// `SettingsStore`'s upsert path (mirrors `SessionStore.upsertSnapshotRow`) — never a second row.
@Model
final class StoredSettings {
    @Attribute(.unique) var id: UUID
    /// > 0, validated on read-back (AC-04b) exactly as on input (AC-03).
    var focusSeconds: Double
    /// > 0, validated on read-back (AC-04b) exactly as on input (AC-03).
    var shortBreakSeconds: Double
    /// > 0, validated on read-back (AC-04b) exactly as on input (AC-03).
    var longBreakSeconds: Double
    /// >= 1, no upper bound (AC-04), validated on read-back (AC-04b).
    var focusesBeforeLongBreak: Int
    /// Independent of any preset; survives a preset switch untouched (US-08).
    var overtimeEnabled: Bool
    /// Independent of any preset; survives a preset switch untouched (US-08). Not latched by the
    /// engine (public-api.md §1.7) — this column's persistence timing is unaffected by that; it is
    /// still committed on the same commit-on-close boundary as the other five.
    var autoStartEnabled: Bool

    init(
        id: UUID = SettingsStoreIdentifiers.settings,
        focusSeconds: Double,
        shortBreakSeconds: Double,
        longBreakSeconds: Double,
        focusesBeforeLongBreak: Int,
        overtimeEnabled: Bool,
        autoStartEnabled: Bool
    ) {
        self.id = id
        self.focusSeconds = focusSeconds
        self.shortBreakSeconds = shortBreakSeconds
        self.longBreakSeconds = longBreakSeconds
        self.focusesBeforeLongBreak = focusesBeforeLongBreak
        self.overtimeEnabled = overtimeEnabled
        self.autoStartEnabled = autoStartEnabled
    }
}

// MARK: - SchemaV2

/// The store's first-ever schema change (spec §1 Traceability). Purely additive — one new `@Model`,
/// zero property changes to either existing model — so the migration stage below is a `.lightweight`
/// stage, not a custom one; nothing in `StoredLiveSnapshot` or `StoredFocusSession` moves versions.
enum SchemaV2: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }
    static var models: [any PersistentModel.Type] {
        [StoredLiveSnapshot.self, StoredFocusSession.self, StoredSettings.self]
    }
}

/// REPLACES the `SessionSchemaMigrationPlan` currently in `Schema/SchemaV1.swift` (that copy's
/// `stages` is `[]` because SchemaV1 had nothing to migrate from). `implement` promotes this
/// version of the plan in its place — there is exactly one `SchemaMigrationPlan` in the app, never
/// two competing plans.
enum SessionSchemaMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self] }
    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)
        ]
    }
}
