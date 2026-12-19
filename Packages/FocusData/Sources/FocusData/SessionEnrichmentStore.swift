import Foundation
import SwiftData

/// The `SessionEnrichmentStoring` implementation (ADR-0002/0003). Actor-isolated like
/// `SessionStore`/`SettingsStore` — Swift's built-in write serialization stands in for a cache
/// tier. Writes into `StoredSessionNote`/`StoredRecentTask`/`StoredNotificationSoundPreference`
/// never touch `StoredFocusSession`, so a later `reconcile()` re-recording the same session can
/// never clobber an already-attached note (AC-13).
public actor SessionEnrichmentStore: SessionEnrichmentStoring {
    private let container: ModelContainer

    /// Recent-task history is capped at this many entries (spec AC-04); the 21st distinct name
    /// evicts the least-recently-used one.
    public static let recentTaskHistoryCap = 20

    public init(container: ModelContainer) {
        self.container = container
    }

    // MARK: Note

    public func attachNote(_ text: String?, to sessionID: UUID) async throws {
        let context = ModelContext(container)
        if let existing = try fetchNoteRow(for: sessionID, in: context) {
            existing.noteText = text
        } else {
            context.insert(StoredSessionNote(id: sessionID, noteText: text))
        }
        try context.save()
    }

    public func noteResolutionStatus(for sessionID: UUID) async throws -> Bool {
        let context = ModelContext(container)
        return try fetchNoteRow(for: sessionID, in: context) != nil
    }

    /// One fetch of the note rows for `sessionIDs`, whatever their number.
    public func resolvedSessionIDs(among sessionIDs: [UUID]) async throws -> Set<UUID> {
        guard !sessionIDs.isEmpty else { return [] }
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<StoredSessionNote>(predicate: #Predicate { sessionIDs.contains($0.id) })
        return Set(try context.fetch(descriptor).map(\.id))
    }

    // MARK: Recent-task history

    public func recentTaskNames() async throws -> [String] {
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<StoredRecentTask>()
        descriptor.sortBy = [SortDescriptor(\.lastUsedAt, order: .reverse)]
        return try context.fetch(descriptor).map(\.name)
    }

    public func recordTaskName(_ name: String) async throws {
        let context = ModelContext(container)
        let rows = try context.fetch(FetchDescriptor<StoredRecentTask>())
        let now = Date()

        if let existing = rows.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            existing.name = name
            existing.lastUsedAt = now
        } else {
            context.insert(StoredRecentTask(name: name, lastUsedAt: now))
            let remaining = rows.sorted { $0.lastUsedAt < $1.lastUsedAt }
            let overflow = (rows.count + 1) - Self.recentTaskHistoryCap
            if overflow > 0 {
                for stale in remaining.prefix(overflow) {
                    context.delete(stale)
                }
            }
        }
        try context.save()
    }

    public func removeTaskName(_ name: String) async throws {
        let context = ModelContext(container)
        let rows = try context.fetch(FetchDescriptor<StoredRecentTask>())
        for row in rows where row.name.caseInsensitiveCompare(name) == .orderedSame {
            context.delete(row)
        }
        try context.save()
    }

    // MARK: Sound mute

    public func loadSoundMuted() async throws -> Bool {
        let context = ModelContext(container)
        return try fetchSoundPreferenceRow(in: context)?.soundMuted ?? false
    }

    public func saveSoundMuted(_ muted: Bool) async throws {
        let context = ModelContext(container)
        if let existing = try fetchSoundPreferenceRow(in: context) {
            existing.soundMuted = muted
        } else {
            context.insert(StoredNotificationSoundPreference(soundMuted: muted))
        }
        try context.save()
    }

    // MARK: Private

    private func fetchNoteRow(for sessionID: UUID, in context: ModelContext) throws -> StoredSessionNote? {
        let descriptor = FetchDescriptor<StoredSessionNote>(predicate: #Predicate { $0.id == sessionID })
        return try context.fetch(descriptor).first
    }

    private func fetchSoundPreferenceRow(in context: ModelContext) throws -> StoredNotificationSoundPreference? {
        let id = SessionEnrichmentStoreIdentifiers.notificationSoundPreference
        let descriptor = FetchDescriptor<StoredNotificationSoundPreference>(predicate: #Predicate { $0.id == id })
        return try context.fetch(descriptor).first
    }
}
