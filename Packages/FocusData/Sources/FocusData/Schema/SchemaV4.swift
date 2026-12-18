// Promoted from docs/features/today-worklog/migrations/01_add_worklogpreference.up.swift (T1).
// The migration plan that lists this schema lives in Schema/SchemaV1.swift.

import Foundation
import SwiftData

// MARK: - Fixed identity for the worklog-preference singleton row

public enum WorklogStoreIdentifiers {
    /// The one and only `StoredWorklogPreference` row. Never generated, never a second value —
    /// every write is an upsert onto this id. Distinct from `SessionStoreIdentifiers`'s (…0001),
    /// `SettingsStoreIdentifiers`'s (…0002) and `SessionEnrichmentStoreIdentifiers`'s (…0003).
    public static let worklogPreference = UUID(uuidString: "00000000-0000-0000-0000-000000000004")!
}

// MARK: - StoredWorklogPreference (exactly one row — does overtime count as focus time)

/// Singleton, like `StoredNotificationSoundPreference`, and in its own table for the same reason
/// that one is: the value is never consulted by `TimerEngine`. A missing row reads as `true` at
/// the adapter (spec AC-14) — the default below only covers a row created without a value.
@Model
public final class StoredWorklogPreference {
    @Attribute(.unique) public var id: UUID
    public var overtimeCountsAsFocus: Bool

    public init(id: UUID = WorklogStoreIdentifiers.worklogPreference, overtimeCountsAsFocus: Bool = true) {
        self.id = id
        self.overtimeCountsAsFocus = overtimeCountsAsFocus
    }
}

// MARK: - SchemaV4

/// Purely additive — one wholly new `@Model` type, zero property changes to any existing model —
/// so the stage below is `.lightweight`, like the two before it.
public enum SchemaV4: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(4, 0, 0) }
    public static var models: [any PersistentModel.Type] {
        [
            StoredLiveSnapshot.self, StoredFocusSession.self, StoredSettings.self,
            StoredSessionNote.self, StoredRecentTask.self, StoredNotificationSoundPreference.self,
            StoredWorklogPreference.self,
        ]
    }
}
