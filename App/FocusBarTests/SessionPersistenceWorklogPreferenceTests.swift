import Testing
import Foundation
import FocusCore
import FocusData
@testable import FocusBar

/// today-worklog T7 (AC-16, ADR-0004): the overtime-as-focus preference through the coordinator.
///
/// Every coordinator here is built WITHOUT an enrichment store. `performEnrichmentWrite` treats a
/// missing enrichment store as "nothing to write, report saved" (session-flow spec §8); ADR-0004
/// says the preference write must not inherit that guard, so a failing preference save has to be
/// counted even though no enrichment store exists.
@MainActor
@Suite("SessionPersistenceCoordinator — overtime-as-focus preference (AC-16)")
struct SessionPersistenceWorklogPreferenceTests {

    // MARK: Load

    @Test("load returns the stored value, from a real store")
    func loadReturnsTheStoredValue() async throws {
        let container = try makeWorklogTestContainer()
        let coordinator = SessionPersistenceCoordinator(
            store: SpySessionStoring(), worklogStore: WorklogStore(container: container), clock: TestClock())

        #expect(await coordinator.saveOvertimeCountsAsFocus(false) == true)

        #expect(await coordinator.loadOvertimeCountsAsFocus() == false)
    }

    @Test("a store that never saved the preference reads as true")
    func missingRowReadsAsTrue() async throws {
        let container = try makeWorklogTestContainer()
        let coordinator = SessionPersistenceCoordinator(
            store: SpySessionStoring(), worklogStore: WorklogStore(container: container), clock: TestClock())

        #expect(await coordinator.loadOvertimeCountsAsFocus() == true)
    }

    @Test("a failed read answers nil — not the default true — and counts nothing")
    func failedLoadAnswersNil() async {
        let worklog = ScriptedWorklogStore()
        worklog.preference = false
        worklog.loadError = WorklogTestFailure()
        let coordinator = SessionPersistenceCoordinator(
            store: SpySessionStoring(), worklogStore: worklog, clock: TestClock())

        #expect(await coordinator.loadOvertimeCountsAsFocus() == nil, "a failed read must not pass for the default")
        #expect(coordinator.consecutiveEnrichmentWriteFailures == 0, "a read failure is not a write failure")
        #expect(coordinator.pendingNotice == nil)
    }

    // MARK: Save

    @Test("a save returns true and a second store over the same container reads the value back")
    func saveIsReadBackByASecondStore() async throws {
        let container = try makeWorklogTestContainer()
        let coordinator = SessionPersistenceCoordinator(
            store: SpySessionStoring(), worklogStore: WorklogStore(container: container), clock: TestClock())

        let saved = await coordinator.saveOvertimeCountsAsFocus(false)

        #expect(saved == true)
        #expect(try await WorklogStore(container: container).loadOvertimeCountsAsFocus() == false)
    }

    @Test("a failed save returns false, is counted, raises the enrichment notice, and the stored value stays in effect")
    func failedSaveIsCountedAndTheStoredValueStays() async {
        let worklog = ScriptedWorklogStore()
        worklog.preference = true
        worklog.saveError = WorklogTestFailure()
        let coordinator = SessionPersistenceCoordinator(
            store: SpySessionStoring(), worklogStore: worklog, clock: TestClock())

        let saved = await coordinator.saveOvertimeCountsAsFocus(false)

        #expect(saved == false)
        #expect(worklog.saveCalls == 1, "sanity: the failure came from the store call")
        #expect(coordinator.consecutiveEnrichmentWriteFailures == 1)
        #expect(coordinator.pendingNotice == .enrichmentWriteFailure)
        #expect(await coordinator.loadOvertimeCountsAsFocus() == true, "the value that was stored before stays in effect")
    }

    @Test("a later successful save clears the failure counter")
    func laterSuccessfulSaveClearsTheCounter() async {
        let worklog = ScriptedWorklogStore()
        worklog.saveError = WorklogTestFailure()
        let coordinator = SessionPersistenceCoordinator(
            store: SpySessionStoring(), worklogStore: worklog, clock: TestClock())
        _ = await coordinator.saveOvertimeCountsAsFocus(false)
        #expect(coordinator.consecutiveEnrichmentWriteFailures == 1, "sanity: the first save failed")

        worklog.saveError = nil
        let saved = await coordinator.saveOvertimeCountsAsFocus(false)

        #expect(saved == true)
        #expect(coordinator.consecutiveEnrichmentWriteFailures == 0)
    }

    @Test("on a non-durable store a save returns false without writing, and is counted")
    func nonDurableStoreSaveDoesNotWrite() async {
        let worklog = ScriptedWorklogStore()
        let coordinator = SessionPersistenceCoordinator(
            store: SpySessionStoring(), worklogStore: worklog, clock: TestClock())
        coordinator.markStoreNotDurable()

        let saved = await coordinator.saveOvertimeCountsAsFocus(false)

        #expect(saved == false)
        #expect(worklog.saveCalls == 0, "a write into the in-memory fallback must not even be attempted")
        #expect(worklog.preference == true)
        #expect(coordinator.consecutiveEnrichmentWriteFailures == 1)
    }

    // MARK: No worklog store

    @Test("with no worklog store a save is a no-op success and a load answers nil: there is nothing to read")
    func nilStoreSaveSucceedsAndLoadAnswersNil() async {
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), clock: TestClock())

        #expect(await coordinator.saveOvertimeCountsAsFocus(false) == true)
        #expect(await coordinator.loadOvertimeCountsAsFocus() == nil)
        #expect(coordinator.consecutiveEnrichmentWriteFailures == 0)
        #expect(coordinator.pendingNotice == nil)
    }
}
