import Foundation
import SwiftData

// MARK: - Fixed identity for the settings singleton row (data-model.md: "exactly one row per
// device", mirroring SessionStoreIdentifiers.liveSnapshot)

public enum SettingsStoreIdentifiers {
    /// The one and only StoredSettings row. Never generated, never a second value — every write
    /// is an upsert onto this id. Distinct constant from `SessionStoreIdentifiers.liveSnapshot`
    /// (…0001) so the two singleton rows can never collide across `@Model` types even though
    /// SwiftData scopes uniqueness per-type already.
    public static let settings = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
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
public final class StoredSettings {
    @Attribute(.unique) public var id: UUID
    /// > 0, validated on read-back (AC-04b) exactly as on input (AC-03).
    public var focusSeconds: Double
    /// > 0, validated on read-back (AC-04b) exactly as on input (AC-03).
    public var shortBreakSeconds: Double
    /// > 0, validated on read-back (AC-04b) exactly as on input (AC-03).
    public var longBreakSeconds: Double
    /// >= 1, no upper bound (AC-04), validated on read-back (AC-04b).
    public var focusesBeforeLongBreak: Int
    /// Independent of any preset; survives a preset switch untouched (US-08).
    public var overtimeEnabled: Bool
    /// Independent of any preset; survives a preset switch untouched (US-08). Not latched by the
    /// engine (public-api.md §1.7) — this column's persistence timing is unaffected by that; it is
    /// still committed on the same commit-on-close boundary as the other five.
    public var autoStartEnabled: Bool

    public init(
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
public enum SchemaV2: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }
    public static var models: [any PersistentModel.Type] {
        [StoredLiveSnapshot.self, StoredFocusSession.self, StoredSettings.self]
    }
}
