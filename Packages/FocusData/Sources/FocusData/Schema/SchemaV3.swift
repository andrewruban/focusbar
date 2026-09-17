import Foundation
import SwiftData

// MARK: - Fixed identity for the sound-preference singleton row (mirrors SettingsStoreIdentifiers)

public enum SessionEnrichmentStoreIdentifiers {
    /// The one and only `StoredNotificationSoundPreference` row. Never generated, never a second
    /// value — every write is an upsert onto this id. Distinct from `SessionStoreIdentifiers`'s
    /// (…0001) and `SettingsStoreIdentifiers`'s (…0002) constants.
    public static let notificationSoundPreference = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
}

// MARK: - StoredSessionNote (one row per resolved focus — noted or explicitly skipped)

/// The row's mere *existence* means "resolved" — `noteText == nil` with a row present means
/// "skipped"; no row at all means "not yet asked" (spec AC-12/AC-13). `id` equals the
/// `FocusSession.id` this note belongs to — borrowed identity, the same "shared id, no
/// `@Relationship`" pattern every existing table in this schema already uses.
@Model
public final class StoredSessionNote {
    @Attribute(.unique) public var id: UUID
    public var noteText: String?

    public init(id: UUID, noteText: String? = nil) {
        self.id = id
        self.noteText = noteText
    }
}

// MARK: - StoredRecentTask (≤20 rows — the capped, deduped autocomplete history)

/// Capped at 20 entries and case-insensitively deduped at the app boundary before any write
/// reaches this table (spec AC-04) — there is no DB-level uniqueness or count constraint.
/// `lastUsedAt` drives both most-recent-first ordering (AC-03) and least-recently-used eviction
/// (AC-04).
@Model
public final class StoredRecentTask {
    @Attribute(.unique) public var id: UUID
    public var name: String
    public var lastUsedAt: Date

    public init(id: UUID = UUID(), name: String, lastUsedAt: Date) {
        self.id = id
        self.name = name
        self.lastUsedAt = lastUsedAt
    }
}

// MARK: - StoredNotificationSoundPreference (exactly one row — the mute toggle)

/// Mirrors `StoredSettings`'s singleton shape, but lives in its own table rather than as a new
/// column on `StoredSettings`: `soundMuted` is never consulted by `TimerEngine` (sad.md ADR-0002).
@Model
public final class StoredNotificationSoundPreference {
    @Attribute(.unique) public var id: UUID
    public var soundMuted: Bool

    public init(id: UUID = SessionEnrichmentStoreIdentifiers.notificationSoundPreference, soundMuted: Bool = false) {
        self.id = id
        self.soundMuted = soundMuted
    }
}

// MARK: - SchemaV3

/// Purely additive — three wholly new `@Model` types, zero property changes to `StoredSettings`,
/// `StoredFocusSession`, or `StoredLiveSnapshot` — so the migration stage below is a `.lightweight`
/// stage, exactly like `SchemaV1 → SchemaV2`.
public enum SchemaV3: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(3, 0, 0) }
    public static var models: [any PersistentModel.Type] {
        [
            StoredLiveSnapshot.self, StoredFocusSession.self, StoredSettings.self,
            StoredSessionNote.self, StoredRecentTask.self, StoredNotificationSoundPreference.self,
        ]
    }
}
