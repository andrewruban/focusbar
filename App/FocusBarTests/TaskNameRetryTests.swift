import Testing
import Foundation
import AppKit
import FocusCore
import FocusData
@testable import FocusBar

/// A task name that failed to save is tried again (session-flow AC-04, AC-10; fix record
/// `docs/features/session-flow/_fixes/2026-12-19-task-name-never-retried.md`). The name is recorded
/// automatically when a titled focus completes, and nothing ever tried it again. One failed write
/// left the name out of the recent-task list for good and kept the "couldn't be saved" banner up
/// until it was dismissed, the app relaunched, or another name happened to save.
@MainActor
@Suite("A task name that failed to save is retried", .timeLimit(.minutes(1)))
struct TaskNameRetryTests {

    private struct Rig {
        let clock: TestClock
        let controller: SessionController
        let menuBar: MenuBarController
        let enrichmentStore: SpySessionEnrichmentStoring
        let coordinator: SessionPersistenceCoordinator
    }

    /// The production wiring, with a titled focus completed while the store refuses task names.
    private func rigWithAFailedName(_ name: String) async throws -> Rig {
        let clock = TestClock()
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: clock, statusBar: NSStatusBar())
        let enrichmentStore = SpySessionEnrichmentStoring()
        await enrichmentStore.setShouldThrowOnRecordTaskName(true)
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar, store: SpySessionStoring(),
            enrichmentStore: enrichmentStore, storeIsDurable: true,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring())
        await wiring.restored.value

        controller.start(focusDuration: .seconds(1500), title: name)
        clock.advance(by: .seconds(1600))
        controller.tick()
        controller.finishOvertime()
        await wiring.coordinator.drainPendingOperations()
        try #require(wiring.coordinator.consecutiveEnrichmentWriteFailures == 1,
                     "sanity: the completion's task-name write must have failed")
        return Rig(clock: clock, controller: controller, menuBar: menuBar,
                   enrichmentStore: enrichmentStore, coordinator: wiring.coordinator)
    }

    @Test("the next popover open saves the name and takes the banner down")
    func nextPopoverOpenSavesTheName() async throws {
        let rig = try await rigWithAFailedName("write the report")
        await rig.enrichmentStore.setShouldThrowOnRecordTaskName(false)

        rig.menuBar.onWillShowPopover?()

        #expect(await eventually { await rig.enrichmentStore.recordedNames == ["write the report"] },
                "the name that failed to save was not tried again when the popover opened")
        #expect(await eventually { rig.coordinator.pendingNotice != .enrichmentWriteFailure },
                "the banner stayed up after the name it warned about had been saved")
    }

    @Test("a name that fails again keeps the banner up and is tried at the following open too")
    func nameThatFailsAgainIsKept() async throws {
        let rig = try await rigWithAFailedName("write the report")

        rig.menuBar.onWillShowPopover?()
        #expect(await eventually { rig.coordinator.consecutiveEnrichmentWriteFailures == 2 },
                "sanity: the open must have tried the name again")
        #expect(await eventually { rig.coordinator.pendingNotice == .enrichmentWriteFailure })

        await rig.enrichmentStore.setShouldThrowOnRecordTaskName(false)
        rig.menuBar.onWillShowPopover?()
        #expect(await eventually { await rig.enrichmentStore.recordedNames == ["write the report"] })
    }
}
