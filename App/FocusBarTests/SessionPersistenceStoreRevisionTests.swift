import Testing
import Foundation
import Observation
import FocusCore
import FocusData
@testable import FocusBar

/// A flag an `onChange` closure (which is `@Sendable`) can set and the test can read.
private final class ChangeFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var _fired = false
    var fired: Bool { lock.lock(); defer { lock.unlock() }; return _fired }
    func fire() { lock.lock(); _fired = true; lock.unlock() }
}

/// today-worklog T8 (AC-04, AC-08, ADR-0003): `storeRevision` advances by exactly one after each
/// write a visible Today view can show, and by nothing else. A missed increment is a stale view, not
/// a crash, so each site has its own test and each exclusion its own.
@MainActor
@Suite("SessionPersistenceCoordinator — storeRevision (AC-04, AC-08)")
struct SessionPersistenceStoreRevisionTests {

    // MARK: Increment sites

    @Test("a completed-focus record that landed advances the revision by one")
    func completedRecordLandedAdvancesByOne() async {
        let rig = WorklogCoordinatorRig()
        await rig.startFocus()
        let before = rig.coordinator.storeRevision

        await rig.finishRunningPhase()

        #expect(rig.coordinator.consecutiveFailures == 0, "sanity: the record landed")
        #expect(await rig.sessionStore.recordedSessions.count == 1, "sanity: the store holds the record")
        #expect(rig.coordinator.storeRevision == before + 1)
    }

    @Test("a completed-focus record that FAILED advances the revision by one, so a visible view re-reads")
    func completedRecordFailedAdvancesByOne() async {
        let rig = WorklogCoordinatorRig()
        await rig.startFocus()
        await rig.sessionStore.setShouldThrowOnWrite(true)
        let before = rig.coordinator.storeRevision

        await rig.finishRunningPhase()

        #expect(rig.coordinator.consecutiveFailures == 1, "sanity: the record write failed")
        #expect(rig.coordinator.storeRevision == before + 1)
    }

    /// Drives focus 1 (titled) to completion, a break, and focus 2 (chained, inherits the intent)
    /// up to the point just before it completes; returns the revision at that point.
    private func chainToTheSecondFocusRunning(_ rig: WorklogCoordinatorRig) async -> Int {
        await rig.completeOneFocus(title: "write the report")
        await rig.startNext() // break
        await rig.finishRunningPhase()
        await rig.startNext() // chained focus, intent inherited
        return rig.coordinator.storeRevision
    }

    @Test("a title write that landed (the inherited intent of a chained focus) advances the revision, on top of the record's own increment")
    func titleWriteLandedAdvancesByOne() async {
        let rig = WorklogCoordinatorRig()
        let before = await chainToTheSecondFocusRunning(rig)

        await rig.finishRunningPhase() // record lands, then the inherited title is written

        #expect(await rig.sessionStore.updatedTitles.map(\.0) == ["write the report"], "sanity: the title write landed")
        #expect(rig.coordinator.storeRevision == before + 2, "one for the record, one for the title")
    }

    @Test("a title write that FAILED does not advance the revision; only the record does")
    func titleWriteFailedDoesNotAdvance() async {
        let rig = WorklogCoordinatorRig()
        let before = await chainToTheSecondFocusRunning(rig)
        await rig.sessionStore.setShouldThrowOnUpdateTitle(true)

        await rig.finishRunningPhase()

        #expect(await rig.sessionStore.updatedTitles.isEmpty, "sanity: the title write did not land")
        #expect(rig.coordinator.storeRevision == before + 1)
    }

    @Test("a note attach that saved advances the revision by one")
    func noteSavedAdvancesByOne() async {
        let rig = WorklogCoordinatorRig(enrichmentStore: FakeNotePromptEnrichmentStoring())
        let before = rig.coordinator.storeRevision

        let outcome = await rig.coordinator.attachNote("merged", to: UUID())

        #expect(outcome == .saved)
        #expect(rig.coordinator.storeRevision == before + 1)
    }

    @Test("an overtime preference save that saved advances the revision by one")
    func preferenceSavedAdvancesByOne() async {
        let rig = WorklogCoordinatorRig(worklogStore: ScriptedWorklogStore())
        let before = rig.coordinator.storeRevision

        let saved = await rig.coordinator.saveOvertimeCountsAsFocus(false)

        #expect(saved == true)
        #expect(rig.coordinator.storeRevision == before + 1)
    }

    // MARK: Exclusions

    @Test("a start, a pause and a resume (snapshot-only transition writes) do not advance the revision")
    func snapshotOnlyWritesDoNotAdvance() async {
        let rig = WorklogCoordinatorRig()
        let before = rig.coordinator.storeRevision

        await rig.startFocus()
        rig.controller.pause()
        await rig.coordinator.drainPendingOperations()
        rig.controller.resume()
        await rig.coordinator.drainPendingOperations()

        #expect(await rig.sessionStore.savedSnapshots.count >= 3, "sanity: three snapshot writes landed")
        #expect(await rig.sessionStore.recordedSessions.isEmpty, "sanity: no record was written")
        #expect(rig.coordinator.storeRevision == before)
    }

    @Test("a same-case tick does not advance the revision")
    func sameCaseTickDoesNotAdvance() async {
        let rig = WorklogCoordinatorRig()
        rig.controller.start(focusDuration: .seconds(1500), title: nil)
        await rig.coordinator.drainPendingOperations()
        let before = rig.coordinator.storeRevision
        let writesBefore = await rig.sessionStore.writeAttempts

        rig.clock.advance(by: .seconds(1))
        _ = rig.controller.tick()
        await rig.coordinator.drainPendingOperations()

        #expect(await rig.sessionStore.writeAttempts == writesBefore, "sanity: the tick owed no write")
        #expect(rig.coordinator.storeRevision == before)
    }

    @Test("a failed note attach does not advance the revision")
    func noteFailedDoesNotAdvance() async {
        let rig = WorklogCoordinatorRig(enrichmentStore: ThrowingNotePromptEnrichmentStoring())
        let before = rig.coordinator.storeRevision

        let outcome = await rig.coordinator.attachNote("lost", to: UUID())

        #expect(outcome == .failed)
        #expect(rig.coordinator.storeRevision == before)
    }

    @Test("a failed preference save does not advance the revision")
    func preferenceFailedDoesNotAdvance() async {
        let worklog = ScriptedWorklogStore()
        worklog.saveError = WorklogTestFailure()
        let rig = WorklogCoordinatorRig(worklogStore: worklog)
        let before = rig.coordinator.storeRevision

        let saved = await rig.coordinator.saveOvertimeCountsAsFocus(false)

        #expect(saved == false)
        #expect(rig.coordinator.storeRevision == before)
    }

    @Test("reads (the day and the preference) do not advance the revision")
    func readsDoNotAdvance() async {
        let rig = WorklogCoordinatorRig()
        let before = rig.coordinator.storeRevision

        _ = await rig.coordinator.readWorklogDay(from: rig.clock.now, before: rig.clock.now.addingTimeInterval(60))
        _ = await rig.coordinator.loadOvertimeCountsAsFocus()

        #expect(rig.coordinator.storeRevision == before)
    }

    @Test("the revision starts at zero")
    func startsAtZero() {
        let rig = WorklogCoordinatorRig()
        #expect(rig.coordinator.storeRevision == 0)
    }

    // MARK: Observability

    @Test("storeRevision is observable: tracking it fires when a note is saved")
    func storeRevisionIsObservable() async {
        let rig = WorklogCoordinatorRig(enrichmentStore: FakeNotePromptEnrichmentStoring())
        let flag = ChangeFlag()
        withObservationTracking {
            _ = rig.coordinator.storeRevision
        } onChange: {
            flag.fire()
        }
        #expect(flag.fired == false, "sanity: nothing has changed yet")

        await rig.coordinator.attachNote("merged", to: UUID())

        #expect(flag.fired, "a view reading storeRevision must be told when a note lands")
    }
}
