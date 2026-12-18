import Foundation
import Testing
import SwiftData
@testable import FocusData

/// T2 (AC-02, AC-13): `WorklogStore.entries(recordedFrom:before:)` against REAL containers — the
/// interval, the field mapping, the note join and the damaged-row rule are all behaviour of the
/// store's own query, so a mocked store would prove nothing about them.
@Suite("WorklogStore day read")
struct WorklogStoreDayReadTests {

    // Fixed dates only — the machine clock never feeds a row.
    private let start = Date(timeIntervalSince1970: 1_700_000_000)
    private var end: Date { start.addingTimeInterval(86_400) }

    private func at(_ offset: TimeInterval) -> Date { start.addingTimeInterval(offset) }

    private func insert(_ rows: [StoredFocusSession], notes: [StoredSessionNote] = [], into container: ModelContainer) throws {
        let context = ModelContext(container)
        rows.forEach { context.insert($0) }
        notes.forEach { context.insert($0) }
        try context.save()
    }

    // MARK: interval

    @Test("returns only sessions inside the half-open interval, oldest first, however they were inserted")
    func intervalAndOrdering() async throws {
        let container = try makeTestStoreContainer()
        let before = makeStoredFocusSession(completedAt: at(-60))
        let late = makeStoredFocusSession(completedAt: at(7_200))
        let early = makeStoredFocusSession(completedAt: at(60))
        let mid = makeStoredFocusSession(completedAt: at(3_600))
        let after = makeStoredFocusSession(completedAt: at(86_400 + 60))
        try insert([late, after, mid, before, early], into: container)

        let read = try await WorklogStore(container: container).entries(recordedFrom: start, before: end)

        #expect(read.entries.map(\.id) == [early.id, mid.id, late.id], "only in-interval rows, ordered oldest first by recordedAt")
        #expect(read.damagedCount == 0)
    }

    @Test("a session at exactly start is returned; one at exactly end is not")
    func edges() async throws {
        let container = try makeTestStoreContainer()
        let atStart = makeStoredFocusSession(completedAt: start)
        let atEnd = makeStoredFocusSession(completedAt: end)
        try insert([atEnd, atStart], into: container)

        let read = try await WorklogStore(container: container).entries(recordedFrom: start, before: end)

        #expect(read.entries.map(\.id) == [atStart.id], "start is inclusive, end is exclusive")
    }

    @Test("an empty store reads as no entries and no damaged rows")
    func emptyStore() async throws {
        let read = try await WorklogStore(container: try makeTestStoreContainer()).entries(recordedFrom: start, before: end)
        #expect(read.entries.isEmpty)
        #expect(read.damagedCount == 0)
    }

    // MARK: field mapping

    @Test("stored fields map to the entry: id, recordedAt, durations, and the title exactly as stored")
    func fieldMapping() async throws {
        let container = try makeTestStoreContainer()
        let overtime = makeStoredFocusSession(planned: 1500, actual: 1620, overtime: 120, title: "  padded title \n", completedAt: at(100))
        let untitled = makeStoredFocusSession(planned: 600, actual: 300, overtime: 0, title: nil, completedAt: at(200))
        try insert([overtime, untitled], into: container)

        let read = try await WorklogStore(container: container).entries(recordedFrom: start, before: end)

        #expect(read.entries == [
            WorklogEntry(id: overtime.id, recordedAt: at(100), planned: .seconds(1500), actual: .seconds(1620),
                         overtime: .seconds(120), title: "  padded title \n", note: nil),
            WorklogEntry(id: untitled.id, recordedAt: at(200), planned: .seconds(600), actual: .seconds(300),
                         overtime: .seconds(0), title: nil, note: nil),
        ])
    }

    // MARK: notes

    @Test("a note with text is joined by id; a skipped note row and a missing note row both read as no note")
    func noteJoin() async throws {
        let container = try makeTestStoreContainer()
        let withNote = makeStoredFocusSession(completedAt: at(10))
        let skipped = makeStoredFocusSession(completedAt: at(20))
        let noRow = makeStoredFocusSession(completedAt: at(30))
        try insert(
            [withNote, skipped, noRow],
            notes: [StoredSessionNote(id: withNote.id, noteText: "shipped it"), StoredSessionNote(id: skipped.id, noteText: nil)],
            into: container
        )

        let read = try await WorklogStore(container: container).entries(recordedFrom: start, before: end)

        #expect(read.entries.map(\.note) == ["shipped it", nil, nil])
    }

    @Test("a note belonging to a session outside the interval does not leak into an entry")
    func noteOfOutsideSessionDoesNotLeak() async throws {
        let container = try makeTestStoreContainer()
        let inside = makeStoredFocusSession(completedAt: at(10))
        let outside = makeStoredFocusSession(completedAt: at(-10))
        try insert(
            [inside, outside],
            notes: [StoredSessionNote(id: outside.id, noteText: "yesterday's note")],
            into: container
        )

        let read = try await WorklogStore(container: container).entries(recordedFrom: start, before: end)

        #expect(read.entries.map(\.id) == [inside.id])
        #expect(read.entries.map(\.note) == [nil], "the only note belongs to a session outside the interval")
    }

    @Test("a note attached after a first read shows up on the next read (no stale cache)")
    func freshDataAfterEnrichment() async throws {
        let container = try makeTestStoreContainer()
        let row = makeStoredFocusSession(completedAt: at(10))
        try insert([row], into: container)
        let store = WorklogStore(container: container)

        let first = try await store.entries(recordedFrom: start, before: end)
        #expect(first.entries.map(\.note) == [nil])

        try await SessionEnrichmentStore(container: container).attachNote("added later", to: row.id)

        let second = try await store.entries(recordedFrom: start, before: end)
        #expect(second.entries.map(\.note) == ["added later"])
    }

    // MARK: damaged rows (AC-13)

    @Test("damaged rows inside the interval are left out and counted; damaged rows outside are neither; valid rows around them are returned")
    func damagedRows() async throws {
        let container = try makeTestStoreContainer()
        let validBefore = makeStoredFocusSession(completedAt: at(10))
        let negativeActual = makeStoredFocusSession(planned: 1500, actual: -5, completedAt: at(20))
        let badOvertime = makeStoredFocusSession(planned: 1500, actual: 1500, overtime: 60, completedAt: at(30))
        let validAfter = makeStoredFocusSession(completedAt: at(40))
        let damagedOutside = makeStoredFocusSession(planned: 1500, actual: -5, completedAt: at(-100))
        let damagedAtEnd = makeStoredFocusSession(planned: 1500, actual: -5, completedAt: end)
        try insert([validAfter, damagedOutside, badOvertime, validBefore, negativeActual, damagedAtEnd], into: container)

        let read = try await WorklogStore(container: container).entries(recordedFrom: start, before: end)

        #expect(read.entries.map(\.id) == [validBefore.id, validAfter.id])
        #expect(read.damagedCount == 2, "the two damaged rows inside the interval, not the ones before start or at end")
    }

    // MARK: read-only

    @Test("the read does not modify the store")
    func readIsReadOnly() async throws {
        let container = try makeTestStoreContainer()
        let row = makeStoredFocusSession(title: "keep me", completedAt: at(10))
        let damaged = makeStoredFocusSession(planned: 1500, actual: -5, completedAt: at(20))
        try insert([row, damaged], notes: [StoredSessionNote(id: row.id, noteText: "n")], into: container)

        func snapshot() throws -> (sessions: Int, notes: Int, title: String?) {
            let context = ModelContext(container)
            let sessions = try context.fetch(FetchDescriptor<StoredFocusSession>())
            let notes = try context.fetchCount(FetchDescriptor<StoredSessionNote>())
            return (sessions.count, notes, sessions.first { $0.id == row.id }?.title)
        }
        let before = try snapshot()

        _ = try await WorklogStore(container: container).entries(recordedFrom: start, before: end)

        let after = try snapshot()
        #expect(before.sessions == 2 && after.sessions == 2, "a damaged row is excluded from the read, never deleted by it")
        #expect(after.notes == before.notes)
        #expect(after.title == "keep me" && before.title == "keep me")
    }
}
