import Foundation
import SwiftData

/// The worklog's adapter over the shared `ModelContainer` (today-worklog ADR-0001). Actor-isolated
/// like the other stores. Every call opens a fresh `ModelContext`, so a read always sees what the
/// other stores have saved since the previous one — the Today view's live refresh depends on that
/// (`WorklogStoreDayReadTests.freshDataAfterEnrichment`).
public actor WorklogStore: WorklogReading {
    private let container: ModelContainer

    public init(container: ModelContainer) {
        self.container = container
    }

    // MARK: Day read

    public func entries(recordedFrom start: Date, before end: Date) async throws -> WorklogDayRead {
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<StoredFocusSession>(
            predicate: #Predicate { $0.completedAt >= start && $0.completedAt < end }
        )
        descriptor.sortBy = [SortDescriptor(\.completedAt, order: .forward)]
        let rows = try context.fetch(descriptor)

        // One fetch for the interval's notes rather than one per session. A note is joined by
        // equal id — the schema has no relationship between the two models.
        let ids = rows.map(\.id)
        let noteRows = try context.fetch(
            FetchDescriptor<StoredSessionNote>(predicate: #Predicate { ids.contains($0.id) })
        )
        var noteByID: [UUID: String] = [:]
        for row in noteRows {
            if let text = row.noteText { noteByID[row.id] = text }
        }

        var entries: [WorklogEntry] = []
        var damagedCount = 0
        for row in rows {
            // The same validation `SessionStore.loadHistory` applies. A row failing it is skipped
            // and counted — never an error that would hide the rest of the day.
            guard let session = row.asDomainRecord() else {
                damagedCount += 1
                continue
            }
            entries.append(WorklogEntry(
                id: session.id,
                recordedAt: row.completedAt,
                planned: session.planned,
                actual: session.actual,
                overtime: session.overtime,
                title: row.title,
                note: noteByID[row.id]
            ))
        }
        return WorklogDayRead(entries: entries, damagedCount: damagedCount)
    }
}
