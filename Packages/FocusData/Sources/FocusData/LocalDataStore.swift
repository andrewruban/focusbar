import Foundation
import SwiftData

/// The reset adapter over the shared `ModelContainer` (app-chrome-settings ADR-0002). Actor-isolated
/// like the other four stores, and the only one that touches kinds another adapter owns — which is
/// why only the coordinator holds it (see `LocalDataResetting`).
public actor LocalDataStore: LocalDataResetting {
    private let container: ModelContainer
    /// Test seam: stage every deletion, then throw instead of saving. It is how
    /// `LocalDataStoreTests.failedSaveRemovesNothing` proves the deletions are staged in the
    /// context and reach the file only through the single save — the property ADR-0002 rests on.
    private let failBeforeSave: Bool

    public init(container: ModelContainer) {
        self.init(container: container, failBeforeSave: false)
    }

    init(container: ModelContainer, failBeforeSave: Bool) {
        self.container = container
        self.failBeforeSave = failBeforeSave
    }

    /// The kinds a reset removes: the current schema's own list, never a hand-written one, so a
    /// kind added by a later schema stage is removed without this file changing — and the
    /// completeness test, which enumerates the same list, proves it.
    static var currentModels: [any PersistentModel.Type] {
        SessionSchemaMigrationPlan.schemas.last!.models
    }

    public func localDataCounts() async throws -> LocalDataCounts {
        let context = ModelContext(container)
        return LocalDataCounts(
            sessions: try context.fetchCount(FetchDescriptor<StoredFocusSession>()),
            notes: try context.fetchCount(FetchDescriptor<StoredSessionNote>()),
            recentTaskNames: try context.fetchCount(FetchDescriptor<StoredRecentTask>())
        )
    }

    /// The reset's own kind list less the live snapshot, so a kind added by a later schema stage is
    /// counted without this file changing (`LocalDataRecordReadTests.everyOtherKindCounts` enumerates
    /// the same list). A count capped at one row per kind, stopping at the first kind that has one:
    /// at a launch that is not a first launch this answers on its first non-empty kind, which keeps
    /// the read inside spec §6's 20 ms budget on a store holding data.
    public func holdsAnyRecord() async throws -> Bool {
        let context = ModelContext(container)
        for type in Self.currentModels where type != StoredLiveSnapshot.self {
            if try Self.holdsARow(of: type, in: context) { return true }
        }
        return false
    }

    private static func holdsARow<T: PersistentModel>(of type: T.Type, in context: ModelContext) throws -> Bool {
        var descriptor = FetchDescriptor<T>()
        descriptor.fetchLimit = 1
        return try context.fetchCount(descriptor) > 0
    }

    public func removeAllLocalData() async throws {
        let context = ModelContext(container)
        // Never saved behind our back: the one save below is the only write.
        context.autosaveEnabled = false
        for type in Self.currentModels {
            try Self.stageDeletion(of: type, in: context)
        }
        if failBeforeSave {
            // No rollback: the context is simply abandoned unsaved, which is exactly what a throwing
            // `save()` leaves behind. A rollback here could mask nothing — an immediate delete would
            // already be on disk — but it would make the test's claim less direct.
            throw InducedSaveFailure()
        }
        // ONE save, so SQLite commits every kind's deletion or none of them (spec AC-13).
        try context.save()
    }

    /// Opens the existential, fetches every row of the kind and deletes each one in `context`, so the
    /// deletion is staged in memory and reaches the file only through the caller's single save.
    ///
    /// **Not `context.delete(model:)`.** The platform documents that per-type delete as applied
    /// "during the next save operation", but on this platform it wrote to the file at once:
    /// `LocalDataStoreTests.failedSaveRemovesNothing` found every kind empty after a removal whose
    /// save never ran (2026-12-19). A reset built on it would be all-or-nothing only per kind, and
    /// a failure between two kinds would leave a partial reset — exactly what spec AC-13 forbids.
    /// Fetching and deleting row by row costs time instead; spec §6's ≤ 2 s on 20 500 rows is
    /// measured by `LocalDataRemovalBenchmarkTests`.
    private static func stageDeletion<T: PersistentModel>(of type: T.Type, in context: ModelContext) throws {
        for row in try context.fetch(FetchDescriptor<T>()) {
            context.delete(row)
        }
    }

    struct InducedSaveFailure: Error {}
}
