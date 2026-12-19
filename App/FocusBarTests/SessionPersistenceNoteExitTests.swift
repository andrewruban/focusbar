import Testing
import Foundation
import FocusCore
import FocusData
@testable import FocusBar

/// Holds every `attachNote` until `release()` — so a test can quit while a note is being saved.
/// Records a note only once released, the way a real store has it only once the write returns.
actor HeldNoteEnrichmentStoring: SessionEnrichmentStoring {
    private(set) var landedNotes: [(UUID, String?)] = []
    private var began: CheckedContinuation<Void, Never>?
    private var hasBegun = false
    private var held: CheckedContinuation<Void, Never>?

    func attachNote(_ text: String?, to sessionID: UUID) async throws {
        hasBegun = true
        began?.resume()
        began = nil
        await withCheckedContinuation { held = $0 }
        landedNotes.append((sessionID, text))
    }

    /// Returns once an `attachNote` is in flight.
    func waitUntilAttachBegins() async {
        if hasBegun { return }
        await withCheckedContinuation { began = $0 }
    }

    func release() {
        held?.resume()
        held = nil
    }

    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { false }
    func recentTaskNames() async throws -> [String] { [] }
    func recordTaskName(_ name: String) async throws {}
    func removeTaskName(_ name: String) async throws {}
    func loadSoundMuted() async throws -> Bool { false }
    func saveSoundMuted(_ muted: Bool) async throws {}
}

private struct NoteWriteFailed: Error {}

/// Fails every `attachNote` — a failed save must not keep the exit flush waiting.
actor FailingNoteEnrichmentStoring: SessionEnrichmentStoring {
    func attachNote(_ text: String?, to sessionID: UUID) async throws { throw NoteWriteFailed() }
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { false }
    func recentTaskNames() async throws -> [String] { [] }
    func recordTaskName(_ name: String) async throws {}
    func removeTaskName(_ name: String) async throws {}
    func loadSoundMuted() async throws -> Bool { false }
    func saveSoundMuted(_ muted: Bool) async throws {}
}

/// ⌘Q while a note is being saved (session-flow AC-12, spec §7's zero note-loss KPI; fix record
/// `docs/features/session-flow/_fixes/2026-12-19-note-lost-on-quit.md`). The note write is not on
/// the session write chain, and the exit flush used to drain only that chain — so quitting while a
/// note was being saved ended the process without waiting for it.
@MainActor
@Suite("SessionPersistenceCoordinator — a note being saved at quit", .timeLimit(.minutes(1)))
struct SessionPersistenceNoteExitTests {

    @Test("the exit flush waits for a note save already in flight")
    func exitFlushWaitsForAnInFlightNote() async throws {
        let enrichment = HeldNoteEnrichmentStoring()
        let controller = SessionController(clock: TestClock())
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), enrichmentStore: enrichment)
        coordinator.attach(to: controller)
        let sessionID = UUID()

        let save = Task { @MainActor in await coordinator.attachNote("wrote it", to: sessionID) }
        await enrichment.waitUntilAttachBegins()

        // What the store holds at the moment the flush returns — which is the moment the process
        // would end.
        let notesWhenFlushReturned = Task { @MainActor in
            await coordinator.flushBeforeExit()
            return await enrichment.landedNotes.count
        }
        // A flush that does not wait returns within a few main-actor hops; give it ample room to do
        // so before the note is let through. A flush that waits cannot be passed by this either
        // way, so the sleep can only make the test pass on broken code, never fail on correct code.
        try await Task.sleep(for: .milliseconds(100))
        await enrichment.release()

        #expect(await notesWhenFlushReturned.value == 1,
                "the exit flush returned before the note being saved had reached the store")
        #expect(await save.value == .saved)
    }

    @Test("a note save that fails does not keep the exit flush waiting")
    func failedNoteSaveDoesNotHoldTheFlush() async {
        let controller = SessionController(clock: TestClock())
        let coordinator = SessionPersistenceCoordinator(
            store: SpySessionStoring(), enrichmentStore: FailingNoteEnrichmentStoring()
        )
        coordinator.attach(to: controller)

        #expect(await coordinator.attachNote("lost", to: UUID()) == .failed)
        // Returns at all — the suite's time limit is what fails a flush left waiting forever.
        await coordinator.flushBeforeExit()
    }
}
