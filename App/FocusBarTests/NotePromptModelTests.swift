import Testing
import Foundation
import FocusCore
import FocusData
@testable import FocusBar

actor FakeNotePromptEnrichmentStoring: SessionEnrichmentStoring {
    private(set) var resolvedIDs: Set<UUID> = []
    private(set) var attachedNotes: [(UUID, String?)] = []

    func attachNote(_ text: String?, to sessionID: UUID) async throws {
        resolvedIDs.insert(sessionID)
        attachedNotes.append((sessionID, text))
    }
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { resolvedIDs.contains(sessionID) }
    func recentTaskNames() async throws -> [String] { [] }
    func recordTaskName(_ name: String) async throws {}
    func removeTaskName(_ name: String) async throws {}
    func loadSoundMuted() async throws -> Bool { false }
    func saveSoundMuted(_ muted: Bool) async throws {}
}

/// T10 (AC-12/AC-13): the passive, single-slot post-session note prompt.
@MainActor
@Suite struct NotePromptModelTests {

    @Test("no unnoted focus in history offers no prompt")
    func noUnnotedFocusOffersNoPrompt() async {
        let sessionStore = SpySessionStoring()
        let session = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: nil)
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [session], hadDamagedRecords: false))
        let enrichmentStore = FakeNotePromptEnrichmentStoring()
        try? await enrichmentStore.attachNote("already noted", to: session.id)

        let model = NotePromptModel(sessionStore: sessionStore, enrichmentStore: enrichmentStore)
        await model.refresh()

        #expect(model.pendingSession == nil)
    }

    @Test("one or more unnoted focuses offer exactly the OLDEST one (AC-12)")
    func offersExactlyTheOldestUnnoted() async {
        let sessionStore = SpySessionStoring()
        let older = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "older")
        let newer = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "newer")
        // loadHistory returns oldest-first (FocusData, T10).
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [older, newer], hadDamagedRecords: false))
        let enrichmentStore = FakeNotePromptEnrichmentStoring()

        let model = NotePromptModel(sessionStore: sessionStore, enrichmentStore: enrichmentStore)
        await model.refresh()

        #expect(model.pendingSession?.id == older.id)
    }

    @Test("submitting a note resolves it permanently and reveals the next-oldest unnoted focus")
    func submittingRevealsNextOldest() async {
        let sessionStore = SpySessionStoring()
        let older = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "older")
        let newer = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "newer")
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [older, newer], hadDamagedRecords: false))
        let enrichmentStore = FakeNotePromptEnrichmentStoring()

        let model = NotePromptModel(sessionStore: sessionStore, enrichmentStore: enrichmentStore)
        await model.refresh()
        await model.submit("wrote the report")

        #expect(await enrichmentStore.attachedNotes.first?.0 == older.id)
        #expect(await enrichmentStore.attachedNotes.first?.1 == "wrote the report")
        #expect(model.pendingSession?.id == newer.id)
    }

    @Test("skipping resolves the session with no note, permanently (AC-12)")
    func skippingResolvesWithNoNote() async throws {
        let sessionStore = SpySessionStoring()
        let session = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: nil)
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [session], hadDamagedRecords: false))
        let enrichmentStore = FakeNotePromptEnrichmentStoring()

        let model = NotePromptModel(sessionStore: sessionStore, enrichmentStore: enrichmentStore)
        await model.refresh()
        await model.skip()

        #expect(await enrichmentStore.attachedNotes.first?.1 == nil)
        #expect(model.pendingSession == nil)
        #expect(try await enrichmentStore.noteResolutionStatus(for: session.id) == true, "a skip is permanent — the prompt must never return for this session")
    }

    @Test("a note longer than 200 characters is capped on submit, matching FocusPickerModel's own input bound")
    func noteCappedAt200() async {
        let sessionStore = SpySessionStoring()
        let session = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: nil)
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [session], hadDamagedRecords: false))
        let enrichmentStore = FakeNotePromptEnrichmentStoring()

        let model = NotePromptModel(sessionStore: sessionStore, enrichmentStore: enrichmentStore)
        await model.refresh()
        await model.submit(String(repeating: "x", count: 250))

        #expect(await enrichmentStore.attachedNotes.first?.1?.count == 200)
    }
}
