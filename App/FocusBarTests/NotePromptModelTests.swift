import Testing
import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

actor FakeNotePromptEnrichmentStoring: SessionEnrichmentStoring {
    private(set) var resolvedIDs: Set<UUID> = []
    private(set) var attachedNotes: [(UUID, String?)] = []
    /// When set, `noteResolutionStatus` throws — so a test can drive the read's failure branch
    /// (review round 19, R19-T1: no fake's status read ever failed).
    private(set) var failsStatusReads = false

    func setFailsStatusReads(_ fails: Bool) { failsStatusReads = fails }

    /// Every read of note status, single or batched — what `refreshReadsNoteStatusOnceWhateverTheHistory`
    /// counts.
    private(set) var statusReads = 0

    func attachNote(_ text: String?, to sessionID: UUID) async throws {
        resolvedIDs.insert(sessionID)
        attachedNotes.append((sessionID, text))
    }
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool {
        statusReads += 1
        if failsStatusReads { throw StubError() }
        return resolvedIDs.contains(sessionID)
    }
    func resolvedSessionIDs(among sessionIDs: [UUID]) async throws -> Set<UUID> {
        statusReads += 1
        if failsStatusReads { throw StubError() }
        return resolvedIDs.intersection(sessionIDs)
    }
    func markResolved(_ ids: some Sequence<UUID>) { resolvedIDs.formUnion(ids) }
    func recentTaskNames() async throws -> [String] { [] }
    func recordTaskName(_ name: String) async throws {}
    func removeTaskName(_ name: String) async throws {}
    func loadSoundMuted() async throws -> Bool { false }
    func saveSoundMuted(_ muted: Bool) async throws {}
}

/// A controllable `NotePromptBoundaryStoring` double — NEVER the real `UserDefaults.standard`,
/// which would leak state across test runs and pollute the developer's actual machine (review
/// round 2, R2-F2's boundary marker is real, persistent `UserDefaults` state in production).
/// Defaults to "already established, no boundary" — i.e. every session in history is eligible,
/// matching this suite's pre-existing (un-bounded) expectations — so every test that is NOT
/// specifically about the upgrade-flood boundary needs no change to keep passing.
final class FakeNotePromptBoundaryStoring: NotePromptBoundaryStoring {
    var notePromptBoundaryEstablished: Bool
    var notePromptBoundarySessionID: UUID?

    init(established: Bool = true, boundarySessionID: UUID? = nil) {
        self.notePromptBoundaryEstablished = established
        self.notePromptBoundarySessionID = boundarySessionID
    }
}

private struct StubError: Error {}

/// Always throws on `attachNote` — the coordinator-routing failure-counting test (review F7).
actor ThrowingNotePromptEnrichmentStoring: SessionEnrichmentStoring {
    func attachNote(_ text: String?, to sessionID: UUID) async throws { throw StubError() }
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { false }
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

        let model = NotePromptModel.forTesting(sessionStore: sessionStore, enrichmentStore: enrichmentStore, boundaryStore: FakeNotePromptBoundaryStoring())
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

        let model = NotePromptModel.forTesting(sessionStore: sessionStore, enrichmentStore: enrichmentStore, boundaryStore: FakeNotePromptBoundaryStoring())
        await model.refresh()

        #expect(model.pendingSession?.id == older.id)
    }

    /// The test above proves `NotePromptModel` picks `sessions.first` correctly; it does NOT prove
    /// the array it receives is actually oldest-first, because `SpySessionStoring` returns exactly
    /// the array it is handed. This drives the model over a REAL `FocusData.SessionStore` instead —
    /// the adapter `loadHistoryReturnsOldestFirst` (`Packages/FocusData/Tests/FocusDataTests/SessionStoreTests.swift`)
    /// pins at its own layer — so the two rows meet and reverting either one is caught by something
    /// (review round 6, R6-F1).
    ///
    /// Genuinely on-disk, and on the SHIPPED schema, since review round 7 (R7-F8): round 6's version
    /// was named "on-disk" but built `makeTestContainer()` — `isStoredInMemoryOnly: true`, and
    /// `SchemaV2` where production opens `SchemaV3`. It now opens the store through
    /// `AppComposition.makeStoreContainer(url:)`, the same constructor the app launches with, at a
    /// scratch file URL. (The ordering itself discriminated either way — reversing the adapter's
    /// sort turned the old version red too; this corrects the claim, not a coverage hole.)
    /// The prompt is looked for on every popover open. It read each eligible session's note status
    /// with a store call of its own, so the cost of opening the popover grew with the history —
    /// about 92 ms per open at 1000 noted sessions on the development machine (fix record
    /// `docs/features/session-flow/_fixes/2026-12-19-note-prompt-refresh-unbounded.md`).
    @Test("refresh() reads note status in one store call, however long the history")
    func refreshReadsNoteStatusOnceWhateverTheHistory() async {
        let sessions = (0..<40).map { _ in
            FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: nil)
        }
        let sessionStore = SpySessionStoring()
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: sessions, hadDamagedRecords: false))
        let enrichmentStore = FakeNotePromptEnrichmentStoring()
        await enrichmentStore.markResolved(sessions.dropLast().map(\.id))

        let model = NotePromptModel.forTesting(sessionStore: sessionStore, enrichmentStore: enrichmentStore, boundaryStore: FakeNotePromptBoundaryStoring())
        await model.refresh()

        #expect(model.pendingSession?.id == sessions.last?.id)
        #expect(await enrichmentStore.statusReads == 1,
                "refresh() made one note-status store call per session instead of one in all")
    }

    @Test("over a real on-disk SessionStore, refresh() offers the oldest unnoted focus first (AC-12)")
    func realSessionStoreOffersTheOldestUnnotedFirst() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-noteprompt-ordering-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let resolved = try AppComposition.makeStoreContainer(url: dir.appendingPathComponent("store.sqlite"))
        try #require(resolved.isDurable, "sanity: a writable scratch URL must open on disk, not fall back to memory — otherwise this is not the test its name says")
        let container = resolved.container
        let context = ModelContext(container)
        let older = UUID()
        let newer = UUID()
        // Inserted newest-first, so an accidental insertion-order read would fail too.
        context.insert(StoredFocusSession(
            id: newer, plannedSeconds: 1500, actualSeconds: 1500, overtimeSeconds: 0,
            title: "newer", completedAt: Date(timeIntervalSince1970: 1_700_000_100)
        ))
        context.insert(StoredFocusSession(
            id: older, plannedSeconds: 1500, actualSeconds: 1500, overtimeSeconds: 0,
            title: "older", completedAt: Date(timeIntervalSince1970: 1_700_000_000)
        ))
        try context.save()

        let sessionStore = SessionStore(container: container)
        let enrichmentStore = FakeNotePromptEnrichmentStoring()
        let model = NotePromptModel.forTesting(sessionStore: sessionStore, enrichmentStore: enrichmentStore, boundaryStore: FakeNotePromptBoundaryStoring())
        await model.refresh()

        #expect(model.pendingSession?.id == older)
    }

    @Test("submitting a note resolves it permanently and clears the slot WITHOUT revealing the next-oldest unnoted focus in the same popover session (AC-12: 'the following time the popover opens')")
    func submittingClearsTheSlotWithoutRevealingTheNextOldest() async {
        let sessionStore = SpySessionStoring()
        let older = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "older")
        let newer = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "newer")
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [older, newer], hadDamagedRecords: false))
        let enrichmentStore = FakeNotePromptEnrichmentStoring()

        let model = NotePromptModel.forTesting(sessionStore: sessionStore, enrichmentStore: enrichmentStore, boundaryStore: FakeNotePromptBoundaryStoring())
        await model.refresh()
        await model.submit("wrote the report")

        #expect(await enrichmentStore.attachedNotes.first?.0 == older.id)
        #expect(await enrichmentStore.attachedNotes.first?.1 == "wrote the report")
        #expect(model.pendingSession == nil, "AC-12: the next-oldest prompt must not appear until the popover is opened again")

        await model.refresh()
        #expect(model.pendingSession?.id == newer.id, "the next-oldest unnoted focus becomes available once refresh() actually runs again — the next popover open")
    }

    @Test("skipping resolves the session with no note, permanently, and clears the slot without revealing the next-oldest one (AC-12)")
    func skippingResolvesWithNoNote() async throws {
        let sessionStore = SpySessionStoring()
        let session = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: nil)
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [session], hadDamagedRecords: false))
        let enrichmentStore = FakeNotePromptEnrichmentStoring()

        let model = NotePromptModel.forTesting(sessionStore: sessionStore, enrichmentStore: enrichmentStore, boundaryStore: FakeNotePromptBoundaryStoring())
        await model.refresh()
        await model.skip()

        #expect(await enrichmentStore.attachedNotes.first?.1 == nil)
        #expect(model.pendingSession == nil)
        #expect(try await enrichmentStore.noteResolutionStatus(for: session.id) == true, "a skip is permanent — the prompt must never return for this session")
    }

    /// `refresh()` treats a note-status read that fails as RESOLVED (review round 19, R19-T1). The
    /// other answer would re-offer a session that may already carry a note, and a Skip on it then
    /// writes `attachNote(nil)`, which replaces the saved note with none — AC-13's "never lose" and
    /// §7's zero note loss. No fake's status read ever failed, so flipping the fallback (mutation
    /// NP-resolveReadFailOffers) left the full bundle green.
    @Test("a failed note-status read offers no prompt, so a saved note can never be skipped over (AC-12/AC-13, R19-T1)")
    func failedStatusReadOffersNoPromptAndKeepsTheNote() async throws {
        let sessionStore = SpySessionStoring()
        let session = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: nil)
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [session], hadDamagedRecords: false))
        let enrichmentStore = FakeNotePromptEnrichmentStoring()
        try await enrichmentStore.attachNote("kept", to: session.id) // the session already has its note
        await enrichmentStore.setFailsStatusReads(true)

        let model = NotePromptModel.forTesting(sessionStore: sessionStore, enrichmentStore: enrichmentStore, boundaryStore: FakeNotePromptBoundaryStoring())
        await model.refresh()
        #expect(model.pendingSession == nil, "a session whose note status cannot be read must not be offered — it may already carry a note")

        await model.skip() // what the Engineer could do next if it had been offered
        let notes = await enrichmentStore.attachedNotes
        #expect(notes.count == 1 && notes.first?.1 == "kept", "the saved note must survive — got \(notes.map(\.1))")
    }

    @Test("submit routes the write through the coordinator, and a failed write is counted (review F7)")
    func submitRoutesThroughTheCoordinatorAndCountsAFailure() async {
        let sessionStore = SpySessionStoring()
        let session = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: nil)
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [session], hadDamagedRecords: false))
        let enrichmentStore = ThrowingNotePromptEnrichmentStoring()
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), enrichmentStore: enrichmentStore)

        let model = NotePromptModel(sessionStore: sessionStore, enrichmentStore: enrichmentStore, coordinator: coordinator, boundaryStore: FakeNotePromptBoundaryStoring())
        await model.refresh()
        await model.submit("wrote the report")

        #expect(coordinator.consecutiveEnrichmentWriteFailures == 1, "a note-attach write that throws must be counted, not silently swallowed by a bare try?")
        #expect(coordinator.pendingNotice == .enrichmentWriteFailure)
    }

    @Test("a FAILED submit leaves the prompt open — the typed text is not silently discarded (review round 2, R2-F9)")
    func failedSubmitLeavesThePromptOpen() async {
        let sessionStore = SpySessionStoring()
        let session = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: nil)
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [session], hadDamagedRecords: false))
        let enrichmentStore = ThrowingNotePromptEnrichmentStoring()
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), enrichmentStore: enrichmentStore)

        let model = NotePromptModel(sessionStore: sessionStore, enrichmentStore: enrichmentStore, coordinator: coordinator, boundaryStore: FakeNotePromptBoundaryStoring())
        await model.refresh()
        await model.submit("wrote the report")

        #expect(model.pendingSession?.id == session.id, "a failed write must not silently dismiss the prompt — the Engineer needs the chance to retry")
    }

    @Test("a FAILED skip also leaves the prompt open, for the same reason a failed submit does (review round 2, R2-F9)")
    func failedSkipLeavesThePromptOpen() async {
        let sessionStore = SpySessionStoring()
        let session = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: nil)
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [session], hadDamagedRecords: false))
        let enrichmentStore = ThrowingNotePromptEnrichmentStoring()
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), enrichmentStore: enrichmentStore)

        let model = NotePromptModel(sessionStore: sessionStore, enrichmentStore: enrichmentStore, coordinator: coordinator, boundaryStore: FakeNotePromptBoundaryStoring())
        await model.refresh()
        await model.skip()

        #expect(model.pendingSession?.id == session.id, "a failed skip is retryable too, not silently treated as if it had gone through")
    }

    @Test("on the VERY FIRST refresh ever, pre-existing history is excluded — an upgrader with N historical sessions is not flooded with N backlogged prompts (review round 2, R2-F2)")
    func firstRefreshEstablishesTheUpgradeBoundaryAndExcludesPreExistingHistory() async {
        let sessionStore = SpySessionStoring()
        let preExisting = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "before the upgrade")
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [preExisting], hadDamagedRecords: false))
        let enrichmentStore = FakeNotePromptEnrichmentStoring()
        let boundaryStore = FakeNotePromptBoundaryStoring(established: false)

        let model = NotePromptModel.forTesting(sessionStore: sessionStore, enrichmentStore: enrichmentStore, boundaryStore: boundaryStore)
        await model.refresh()

        #expect(model.pendingSession == nil, "the pre-existing session must be excluded on the very first refresh after upgrade")
        #expect(boundaryStore.notePromptBoundaryEstablished, "the boundary must be established so it is never re-derived on a later refresh")
        #expect(boundaryStore.notePromptBoundarySessionID == preExisting.id)
    }

    @Test("once the boundary is established, a NEW session completed after it IS eligible (review round 2, R2-F2)")
    func sessionsAfterTheBoundaryAreEligible() async {
        let sessionStore = SpySessionStoring()
        let preExisting = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "before the upgrade")
        let afterUpgrade = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "after the upgrade")
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [preExisting, afterUpgrade], hadDamagedRecords: false))
        let enrichmentStore = FakeNotePromptEnrichmentStoring()
        // Boundary already established at `preExisting` — simulates a SECOND popover-open after
        // the upgrade, once a new session has since completed.
        let boundaryStore = FakeNotePromptBoundaryStoring(established: true, boundarySessionID: preExisting.id)

        let model = NotePromptModel.forTesting(sessionStore: sessionStore, enrichmentStore: enrichmentStore, boundaryStore: boundaryStore)
        await model.refresh()

        #expect(model.pendingSession?.id == afterUpgrade.id, "a session completed after the boundary must still be offered normally")
    }

    @Test("a fresh install (no pre-existing history) establishes an EMPTY boundary — every session from day one stays eligible (review round 2, R2-F2)")
    func freshInstallEstablishesAnEmptyBoundary() async {
        let sessionStore = SpySessionStoring()
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [], hadDamagedRecords: false))
        let boundaryStore = FakeNotePromptBoundaryStoring(established: false)

        let model = NotePromptModel.forTesting(sessionStore: sessionStore, enrichmentStore: FakeNotePromptEnrichmentStoring(), boundaryStore: boundaryStore)
        await model.refresh()

        #expect(boundaryStore.notePromptBoundaryEstablished)
        #expect(boundaryStore.notePromptBoundarySessionID == nil, "a fresh install has nothing to exclude — the boundary is established as \"none\"")
    }

    @Test("establishBoundaryIfNeeded() called BEFORE a new session lands must never swallow that new session into the boundary (review round 3, R3-F3/S2-F9)")
    func boundaryEstablishedEarlyDoesNotSwallowASessionAddedAfterward() async throws {
        let sessionStore = SpySessionStoring()
        let preExisting = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "before this run")
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [preExisting], hadDamagedRecords: false))
        let enrichmentStore = FakeNotePromptEnrichmentStoring()
        let boundaryStore = FakeNotePromptBoundaryStoring(established: false)
        let model = NotePromptModel.forTesting(sessionStore: sessionStore, enrichmentStore: enrichmentStore, boundaryStore: boundaryStore)

        // Models `FocusBarApp.wirePersistence`'s ordering: the boundary is established against
        // whatever history exists BEFORE `restore()` (here: a reconciled focus landing in history)
        // has a chance to add anything new.
        await model.establishBoundaryIfNeeded()
        #expect(boundaryStore.notePromptBoundarySessionID == preExisting.id, "sanity: the boundary is fixed at the pre-existing session")

        // A focus reconciles DURING restore() (AC-08's own scenario) and lands in history — this
        // must remain eligible, not get retroactively swallowed the way a lazily-established
        // boundary (set on the FIRST refresh() call, which could run after this) used to.
        let reconciledDuringRestore = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "reconciled this run")
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [preExisting, reconciledDuringRestore], hadDamagedRecords: false))

        await model.refresh()

        #expect(
            model.pendingSession?.id == reconciledDuringRestore.id,
            "a session that lands in history AFTER the boundary was established must stay eligible — AC-08's 'still becomes eligible for the post-session note prompt the next time the Engineer opens the popover'"
        )
    }

    @Test("with the NoOp enrichment store (no real store supplied), nothing is ever offered as pending — there is nothing to prompt for (review F10)")
    func noOpEnrichmentStoreNeverOffersAPrompt() async {
        let sessionStore = SpySessionStoring()
        let session = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: nil)
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [session], hadDamagedRecords: false))

        let model = NotePromptModel.forTesting(sessionStore: sessionStore, enrichmentStore: NoOpSessionEnrichmentStoring(), boundaryStore: FakeNotePromptBoundaryStoring())
        await model.refresh()

        #expect(model.pendingSession == nil, "a NoOp store can never store a note, so nothing should ever be offered as pending")
    }

    @Test("a note longer than 200 characters is capped on submit, matching FocusPickerModel's own input bound")
    func noteCappedAt200() async {
        let sessionStore = SpySessionStoring()
        let session = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: nil)
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [session], hadDamagedRecords: false))
        let enrichmentStore = FakeNotePromptEnrichmentStoring()

        let model = NotePromptModel.forTesting(sessionStore: sessionStore, enrichmentStore: enrichmentStore, boundaryStore: FakeNotePromptBoundaryStoring())
        await model.refresh()
        await model.submit(String(repeating: "x", count: 250))

        #expect(await enrichmentStore.attachedNotes.first?.1?.count == 200)
    }
}

/// Review round 3, T-F13: every other test in this file deliberately uses
/// `FakeNotePromptBoundaryStoring`, never the real `UserDefaults` conformance
/// (`NotePromptBoundaryStoring`'s extension in `NotePromptModel.swift`) — correctly, since touching
/// `UserDefaults.standard` would pollute the developer's own machine and leak state across test
/// runs. The consequence is that the real conformance itself — the key strings, the `UUID`
/// encode/decode round-trip — was executed by NOTHING: a typo in either key, or a broken
/// `UUID(uuidString:)` round-trip, would ship green. This test uses an isolated, uniquely-named
/// suite (never `.standard`) so it stays hermetic.
@Suite("UserDefaults + NotePromptBoundaryStoring (review round 3, T-F13)")
struct NotePromptBoundaryStoringUserDefaultsTests {

    @Test("the real UserDefaults conformance round-trips both the established flag and the session id")
    func realUserDefaultsConformanceRoundTrips() throws {
        let suiteName = "session-flow.T-F13.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(defaults.notePromptBoundaryEstablished == false, "sanity: an untouched suite starts unestablished")
        #expect(defaults.notePromptBoundarySessionID == nil, "sanity: an untouched suite starts with no boundary id")

        let sessionID = UUID()
        defaults.notePromptBoundarySessionID = sessionID
        defaults.notePromptBoundaryEstablished = true

        #expect(defaults.notePromptBoundaryEstablished == true)
        #expect(defaults.notePromptBoundarySessionID == sessionID, "the UUID must round-trip through the string-backed storage exactly")
    }

    @Test("clearing the session id back to nil is reflected on read")
    func clearingTheSessionIDRoundTrips() throws {
        let suiteName = "session-flow.T-F13.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.notePromptBoundarySessionID = UUID()
        defaults.notePromptBoundarySessionID = nil

        #expect(defaults.notePromptBoundarySessionID == nil)
    }
}

/// Review round 4, R4-F2. Round 3's S2-F2 fix made `attachNote` report failure for EVERY write once
/// the store is non-durable — correct in itself, but `submit`/`skip` clear the slot only on success,
/// so the prompt for the same focus re-rendered on every popover open with no way out, each attempt
/// bumping the failure counter. AC-12 promises the Engineer can "skip it in one action" and that
/// "skipping is permanent for that session"; on a degraded store neither held.
@MainActor
@Suite("NotePromptModel — a non-durable store must not wedge the prompt open (AC-12, review round 4 R4-F2)")
struct NotePromptModelNonDurableStoreTests {
    private func makeWiring() async -> (NotePromptModel, SpySessionStoring, FocusSession) {
        let session = FocusSession(
            id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero,
            title: "deep-work block"
        )
        let sessionStore = SpySessionStoring()
        await sessionStore.setStubbedHistory(
            HistoryLoadResult(sessions: [session], hadDamagedRecords: false)
        )
        let enrichmentStore = SpySessionEnrichmentStoring()
        let coordinator = SessionPersistenceCoordinator(store: sessionStore, enrichmentStore: enrichmentStore)
        coordinator.markStoreNotDurable()
        let model = NotePromptModel(
            sessionStore: sessionStore, enrichmentStore: enrichmentStore, coordinator: coordinator,
            boundaryStore: FakeNotePromptBoundaryStoring()
        )
        return (model, sessionStore, session)
    }

    @Test("skipping on a non-durable store closes the prompt and never re-offers that focus this launch")
    func skipOnNonDurableStoreIsPermanentForTheLaunch() async {
        let (model, _, session) = await makeWiring()
        await model.refresh()
        #expect(model.pendingSession?.id == session.id, "sanity: the prompt is owed before we skip it")

        await model.skip()

        #expect(
            model.pendingSession == nil,
            "skip must close the prompt even when the store cannot persist the skip — otherwise AC-12's 'skippable in one action' is unsatisfiable on a degraded store"
        )

        // The store still reports the session unresolved (nothing durable was written), so only the
        // in-memory resolution can keep it closed on the next popover open.
        await model.refresh()
        #expect(
            model.pendingSession == nil,
            "the skipped focus must not come back on the next popover open — it re-rendered forever before this fix, each attempt bumping the failure counter"
        )
    }

    @Test("submitting a note on a non-durable store also closes the prompt rather than re-offering it")
    func submitOnNonDurableStoreClosesThePrompt() async {
        let (model, _, session) = await makeWiring()
        await model.refresh()
        #expect(model.pendingSession?.id == session.id, "sanity")

        await model.submit("shipped the review fixes")

        #expect(model.pendingSession == nil, "submit must close the prompt on a non-durable store")
        await model.refresh()
        #expect(model.pendingSession == nil, "and must not re-offer the same focus this launch")
    }

    /// The other half of the guard: a GENUINE write failure (durable store, throwing adapter) must
    /// still keep the prompt open and retryable. Without this, "resolve locally on failure" would
    /// silently discard notes on an ordinary transient error — the exact loss spec §7 sets a
    /// zero-tolerance KPI against.
    @Test("a genuine write failure against a DURABLE store still keeps the prompt open for a retry")
    func genuineFailureOnDurableStoreKeepsThePromptOpen() async {
        let session = FocusSession(
            id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "x"
        )
        let sessionStore = SpySessionStoring()
        await sessionStore.setStubbedHistory(
            HistoryLoadResult(sessions: [session], hadDamagedRecords: false)
        )
        let enrichmentStore = ThrowingNotePromptEnrichmentStoring()
        let coordinator = SessionPersistenceCoordinator(store: sessionStore, enrichmentStore: enrichmentStore)
        let model = NotePromptModel(
            sessionStore: sessionStore, enrichmentStore: enrichmentStore, coordinator: coordinator,
            boundaryStore: FakeNotePromptBoundaryStoring()
        )
        await model.refresh()
        #expect(model.pendingSession?.id == session.id, "sanity")

        await model.skip()

        #expect(
            model.pendingSession?.id == session.id,
            "a retryable failure must NOT be resolved in memory — only a non-durable store, where every retry is guaranteed to fail, may close the prompt"
        )
    }
}

