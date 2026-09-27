import Foundation
import Testing
import SwiftData
import FocusCore
@testable import FocusData

/// T3 (AC-13): a note attached to a completed focus survives a later `reconcile()` that
/// re-records the SAME `FocusSession` — the note lives in a distinct table (`StoredSessionNote`),
/// written by a distinct path from `SessionStore.recordCompletedFocus`'s own upsert, so re-recording
/// the session row can never clobber an already-attached note.
@Suite("SessionEnrichmentStore + SessionStore — note survives re-reconcile")
struct SessionEnrichmentReconcileTests {

    @Test("a note attached after completion survives the same session being recorded again")
    func noteSurvivesReReconcile() async throws {
        let container = try makeTestStoreContainer()
        let sessionStore = SessionStore(container: container)
        let enrichmentStore = SessionEnrichmentStore(container: container)

        let session = makeFocusSession()
        let snapshot = makeSnapshot()
        try await sessionStore.recordCompletedFocus(session, advancingTo: snapshot, markingPending: nil)

        try await enrichmentStore.attachNote("wrote the report", to: session.id)

        // Reconcile re-records the identical FocusSession (e.g. a crash replay).
        try await sessionStore.recordCompletedFocus(session, advancingTo: snapshot, markingPending: nil)

        #expect(try await enrichmentStore.noteResolutionStatus(for: session.id) == true)
        let context = ModelContext(container)
        let id = session.id
        let notes = try context.fetch(FetchDescriptor<StoredSessionNote>(predicate: #Predicate { $0.id == id }))
        #expect(notes.count == 1)
        #expect(notes.first?.noteText == "wrote the report")
    }
}
