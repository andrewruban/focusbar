import Testing
import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// app-chrome-settings T9 — the coordinator's part of the local-data reset (ADR-0002, ADR-0003):
/// what it reports, how it removes, and what it does with writes that arrive while the reset holds
/// it. Every store here is real and shares one container, so "replayed" and "discarded" are read
/// back from the store, not from a double's log.
@MainActor
@Suite(.serialized) struct SessionPersistenceResetTests {

    /// One container, the five real stores over it, a coordinator attached to a controller.
    @MainActor
    struct Rig {
        let container: ModelContainer
        let clock = TestClock()
        let controller: SessionController
        let session: SessionStore
        let settings: SettingsStore
        let enrichment: GatedEnrichmentStore
        let worklog: WorklogStore
        let resetter: ScriptedLocalDataResetter
        let coordinator: SessionPersistenceCoordinator

        init() throws {
            container = try makeWorklogTestContainer()
            controller = SessionController(clock: clock)
            session = SessionStore(container: container)
            settings = SettingsStore(container: container)
            enrichment = GatedEnrichmentStore(container: container)
            worklog = WorklogStore(container: container)
            resetter = ScriptedLocalDataResetter(container: container)
            coordinator = SessionPersistenceCoordinator(
                store: session, settingsStore: settings, enrichmentStore: enrichment,
                worklogStore: worklog, localDataResetter: resetter, clock: clock
            )
            coordinator.attach(to: controller)
        }

        /// A completed, manually titled focus: one session row, and the controller resting.
        func completeOneFocus(title: String = "alpha") async {
            controller.start(focusDuration: .seconds(1), title: title)
            clock.advance(by: .seconds(2))
            _ = controller.tick()
            _ = controller.finishOvertime()
            await coordinator.drainPendingOperations()
        }

        func counts() async throws -> LocalDataCounts { try await resetter.localDataCounts() }
    }

    static let edited = AppSettings(
        focusDuration: .seconds(50 * 60), shortBreakDuration: .seconds(10 * 60),
        longBreakDuration: .seconds(30 * 60), focusesBeforeLongBreak: 3,
        overtimeEnabled: false, autoStartEnabled: true
    )

    @Test("it reports reachability, restore completion and the counts it would remove (AC-09, AC-14)")
    func reportsWhatTheResetChecks() async throws {
        let rig = try Rig()
        #expect(rig.coordinator.canReachStoredData)
        #expect(!rig.coordinator.hasFinishedLaunchRestore)
        await rig.coordinator.restore()
        #expect(rig.coordinator.hasFinishedLaunchRestore)

        await rig.completeOneFocus()
        let counts = try await rig.coordinator.localDataCounts()
        #expect(counts == LocalDataCounts(sessions: 1, notes: 0, recentTaskNames: 1))

        rig.coordinator.markStoreNotDurable()
        #expect(!rig.coordinator.canReachStoredData)
    }

    @Test("removal empties the store; with no reset port it fails rather than claim success")
    func removalEmptiesTheStore() async throws {
        let rig = try Rig()
        await rig.completeOneFocus()
        rig.coordinator.beginLocalDataReset()
        try await rig.coordinator.removeAllLocalData()
        await rig.coordinator.endLocalDataReset(removed: true)
        #expect(try await rig.counts() == LocalDataCounts(sessions: 0, notes: 0, recentTaskNames: 0))

        let bare = SessionPersistenceCoordinator(store: rig.session)
        bare.beginLocalDataReset()
        await #expect(throws: (any Error).self) { try await bare.removeAllLocalData() }
        await #expect(throws: (any Error).self) { _ = try await bare.localDataCounts() }
        await bare.endLocalDataReset(removed: false)
    }

    @Test("a note save, a task-name retry, a settings commit and a mute write issued while held are replayed, in order, after a failed removal")
    func heldWritesReplayedAfterFailure() async throws {
        let rig = try Rig()
        await rig.enrichment.failNextRecords(1)
        await rig.completeOneFocus(title: "alpha")      // the name's record fails and is kept
        let sessionID = try #require(try await rig.session.loadHistory().sessions.first?.id)
        #expect(try await rig.enrichment.recentTaskNames().isEmpty, "precondition: the name is unsaved")

        rig.coordinator.beginLocalDataReset()
        var outcomes: [String] = []
        let note = Task { @MainActor in
            let o = await rig.coordinator.attachNote("kept", to: sessionID); outcomes.append("note"); return o
        }
        let retry = Task { @MainActor in await rig.coordinator.retryUnsavedTaskNames(); outcomes.append("retry") }
        let commit = Task { @MainActor in
            let ok = await rig.coordinator.commitSettings(Self.edited); outcomes.append("commit"); return ok
        }
        let muteOn = Task { @MainActor in await rig.coordinator.saveSoundMuted(true) }
        #expect(await eventually { rig.coordinator.heldLocalDataResetWriteCount == 4 })
        let muteOff = Task { @MainActor in await rig.coordinator.saveSoundMuted(false) }
        #expect(await eventually { rig.coordinator.heldLocalDataResetWriteCount == 5 }, "every write must be held")

        // Held: nothing has reached the store while the reset holds the coordinator.
        #expect(try await rig.enrichment.noteResolutionStatus(for: sessionID) == false)
        #expect(try await rig.settings.loadSettings() == nil)
        #expect(outcomes.isEmpty)

        await rig.resetter.setFailsRemoval(true)
        await #expect(throws: LocalDataRemovalFailure.self) { try await rig.coordinator.removeAllLocalData() }
        await rig.coordinator.endLocalDataReset(removed: false)

        #expect(await note.value == .saved)
        await retry.value
        #expect(await commit.value == true)
        #expect(await muteOn.value == true)
        #expect(await muteOff.value == true)
        #expect(try await rig.enrichment.noteResolutionStatus(for: sessionID) == true)
        #expect(try await rig.enrichment.recentTaskNames() == ["alpha"])
        #expect(try await rig.settings.loadSettings() == Self.edited)
        #expect(try await rig.enrichment.loadSoundMuted() == false, "the later mute write must land last")
        #expect(outcomes == ["note", "retry", "commit"], "replayed in arrival order")
        #expect(try await rig.counts().sessions == 1, "a failed removal changed nothing")
    }

    @Test("the same writes are discarded after a successful removal, and their callers are released")
    func heldWritesDiscardedAfterSuccess() async throws {
        let rig = try Rig()
        await rig.completeOneFocus()
        let sessionID = try #require(try await rig.session.loadHistory().sessions.first?.id)

        rig.coordinator.beginLocalDataReset()
        let note = Task { @MainActor in await rig.coordinator.attachNote("gone", to: sessionID) }
        let commit = Task { @MainActor in await rig.coordinator.commitSettings(Self.edited) }
        let mute = Task { @MainActor in await rig.coordinator.saveSoundMuted(true) }
        let preference = Task { @MainActor in await rig.coordinator.saveOvertimeCountsAsFocus(false) }
        #expect(await eventually { rig.coordinator.heldLocalDataResetWriteCount == 4 }, "every write must be held")

        try await rig.coordinator.removeAllLocalData()
        await rig.coordinator.endLocalDataReset(removed: true)

        // Released without a failure: the reset superseded them, so no banner is owed.
        #expect(await note.value == .saved)
        #expect(await commit.value == true)
        #expect(await mute.value == true)
        #expect(await preference.value == true)
        #expect(rig.coordinator.consecutiveEnrichmentWriteFailures == 0)
        #expect(rig.coordinator.consecutiveSettingsWriteFailures == 0)
        // Discarded: the store holds nothing any of them would have written.
        #expect(try await rig.counts() == LocalDataCounts(sessions: 0, notes: 0, recentTaskNames: 0))
        #expect(try await rig.settings.loadSettings() == nil)
        #expect(try await rig.enrichment.loadSoundMuted() == false)
        #expect(try await rig.worklog.loadOvertimeCountsAsFocus() == true)

        // After the hold, writes go straight through again.
        #expect(await rig.coordinator.saveSoundMuted(true))
        #expect(try await rig.enrichment.loadSoundMuted() == true)
    }

    @Test("an enrichment write already in flight is drained before the removal runs")
    func inFlightWriteDrainedBeforeRemoval() async throws {
        let rig = try Rig()
        await rig.completeOneFocus()
        let sessionID = try #require(try await rig.session.loadHistory().sessions.first?.id)

        await rig.enrichment.armNoteGate()
        let note = Task { @MainActor in await rig.coordinator.attachNote("in flight", to: sessionID) }
        #expect(await eventually { await rig.enrichment.attachNoteStarted == 1 }, "the note write must be in flight")

        rig.coordinator.beginLocalDataReset()
        let removal = Task { @MainActor in try await rig.coordinator.removeAllLocalData() }
        // The removal waits for the in-flight write: give it every chance to run early.
        for _ in 0..<20 { await Task.yield() }
        #expect(await rig.resetter.removalCalls == 0, "removal ran while a note write was still in flight")

        await rig.enrichment.release()
        #expect(await note.value == .saved)
        try await removal.value
        await rig.coordinator.endLocalDataReset(removed: true)
        #expect(await rig.resetter.removalCalls == 1)
        #expect(try await rig.counts() == LocalDataCounts(sessions: 0, notes: 0, recentTaskNames: 0),
                "the drained note must not survive the removal")
    }

    @Test("a state change while held writes nothing; after a failed removal the owed snapshot is written")
    func stateChangeSuppressedWhileHeld() async throws {
        let rig = try Rig()
        rig.coordinator.beginLocalDataReset()
        rig.controller.start(focusDuration: .seconds(1500), title: nil)
        await rig.coordinator.drainPendingOperations()
        #expect(try await rig.session.loadLiveSnapshot() == nil, "a state change while held must not write")

        rig.controller.cancel()
        try await rig.coordinator.removeAllLocalData()
        await rig.coordinator.endLocalDataReset(removed: true)
        await rig.coordinator.drainPendingOperations()
        #expect(try await rig.session.loadLiveSnapshot() == nil, "after a reset the engine's idle is not written either")

        let failing = try Rig()
        failing.coordinator.beginLocalDataReset()
        failing.controller.start(focusDuration: .seconds(1500), title: nil)
        await failing.resetter.setFailsRemoval(true)
        _ = try? await failing.coordinator.removeAllLocalData()
        await failing.coordinator.endLocalDataReset(removed: false)
        await failing.coordinator.drainPendingOperations()
        let snapshot = try #require(try await failing.session.loadLiveSnapshot())
        #expect(TimerStateCase(snapshot.state) == .focus, "the suppressed change is written once the reset gives up")
    }

    @Test("a settings commit already in flight when the reset begins lands before the removal, not after it (review 2026-12-19 round 2, R2-3)")
    func inFlightSettingsCommitIsDrainedBeforeTheRemoval() async throws {
        let container = try makeWorklogTestContainer()
        let settings = GatedSettingsStore(container: container)
        let coordinator = SessionPersistenceCoordinator(
            store: SessionStore(container: container), settingsStore: settings,
            enrichmentStore: SessionEnrichmentStore(container: container),
            worklogStore: WorklogStore(container: container),
            localDataResetter: ScriptedLocalDataResetter(container: container), clock: TestClock()
        )
        await settings.armSaveGate()
        let committing = Task { @MainActor in await coordinator.commitSettings(Self.edited) }
        #expect(await eventually { await settings.isSaveHeld }, "the commit is in flight, not held")

        coordinator.beginLocalDataReset()
        let removing = Task { @MainActor in try await coordinator.removeAllLocalData() }
        try await Task.sleep(for: .milliseconds(100))
        await settings.release()
        try await removing.value
        #expect(await committing.value)
        await coordinator.endLocalDataReset(removed: true)

        #expect(try await settings.loadSettings() == nil, "the edit the reset replaced is not left in the store")
    }

    @Test("a wake while held is deferred, and realigned after a failed removal")
    func wakeDeferredWhileHeld() async throws {
        let rig = try Rig()
        await rig.coordinator.restore()
        rig.controller.start(focusDuration: .seconds(60), title: nil)
        await rig.coordinator.drainPendingOperations()

        let startedAt = rig.clock.now
        #expect(try await rig.session.loadLiveSnapshot()?.capturedAt == startedAt, "sanity: the start's write")

        rig.coordinator.beginLocalDataReset()
        rig.clock.advance(by: .seconds(30))
        await rig.coordinator.realignAfterWake()
        #expect(rig.coordinator.isLocalDataResetWakeDeferred, "a wake during the reset must wait")
        #expect(try await rig.session.loadLiveSnapshot()?.capturedAt == startedAt, "the deferred wake wrote nothing")

        await rig.resetter.setFailsRemoval(true)
        _ = try? await rig.coordinator.removeAllLocalData()
        await rig.coordinator.endLocalDataReset(removed: false)
        #expect(!rig.coordinator.isLocalDataResetWakeDeferred)
        // What the realignment itself produces, not only the flag it clears (review 2026-12-19,
        // finding 8): the snapshot is rewritten at the wake's instant, 30 s into the focus.
        await rig.coordinator.drainPendingOperations()
        #expect(try await rig.session.loadLiveSnapshot()?.capturedAt == rig.clock.now,
                "the deferred wake ran after release and rewrote the snapshot")
        #expect(TimerStateCase(rig.controller.state) == .focus)

        // After a successful removal the deferred wake is dropped: there is nothing left to realign.
        let other = try Rig()
        await other.coordinator.restore()
        other.coordinator.beginLocalDataReset()
        await other.coordinator.realignAfterWake()
        #expect(other.coordinator.isLocalDataResetWakeDeferred)
        try await other.coordinator.removeAllLocalData()
        await other.coordinator.endLocalDataReset(removed: true)
        #expect(!other.coordinator.isLocalDataResetWakeDeferred)
    }

    @Test("its own first-launch reset clears notices, counters and unsaved names, and advances the store revision")
    func resetToFirstLaunchClearsInMemoryState() async throws {
        let rig = try Rig()
        await rig.enrichment.failNextRecords(1)
        await rig.completeOneFocus(title: "beta")       // an unsaved name and an enrichment failure
        #expect(rig.coordinator.consecutiveEnrichmentWriteFailures == 1)
        await rig.coordinator.refreshPendingNotice()
        #expect(rig.coordinator.pendingNotice != nil)
        let revision = rig.coordinator.storeRevision

        rig.coordinator.resetToFirstLaunch()

        #expect(rig.coordinator.pendingNotice == nil)
        #expect(rig.coordinator.pendingSettingsNotice == nil)
        #expect(rig.coordinator.consecutiveFailures == 0)
        #expect(rig.coordinator.consecutiveEnrichmentWriteFailures == 0)
        #expect(rig.coordinator.consecutiveSettingsWriteFailures == 0)
        #expect(rig.coordinator.storeRevision == revision + 1)
        // The unsaved name is forgotten: a retry now writes nothing.
        await rig.coordinator.retryUnsavedTaskNames()
        #expect(try await rig.enrichment.recentTaskNames().isEmpty)
    }
}
