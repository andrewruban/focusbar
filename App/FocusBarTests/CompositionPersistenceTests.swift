import Testing
import Foundation
import AppKit
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// T11 — proves the composition-root wiring end to end: a real (non-mock) SessionStore, a real
/// coordinator, restore before the UI renders, and the existing Observation-driven title sync
/// (MenuBarController.observeState) picking up the restored state with no extra glue.
@MainActor
@Suite("Composition — persistence wiring")
struct CompositionPersistenceTests {

    @Test("restoring a non-idle session updates both the controller and the menu-bar title, via the real store")
    func restoreFlowsThroughToTheMenuBarTitle() async throws {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV1.self),
            migrationPlan: SessionSchemaMigrationPlan.self,
            configurations: ModelConfiguration(schema: Schema(versionedSchema: SchemaV1.self), isStoredInMemoryOnly: true)
        )
        let store = SessionStore(container: container)
        // Seed a retained live session, as if a previous run quit mid-focus.
        try await store.saveLiveSnapshot(makeSnapshot(
            state: .focus(remaining: .seconds(1500)),
            capturedAt: Date()
        ))

        let (controller, menuBar) = AppComposition.makeMenuBar(clock: SystemClock())
        let coordinator = AppComposition.makePersistence(controller: controller, store: store)

        #expect(menuBar.statusItem.button?.attributedTitle.string.contains("Ready") == true, "starts idle before restore runs")

        await coordinator.restore()

        if case .focus = controller.state {} else {
            Issue.record("expected the real store's retained snapshot to have restored .focus")
        }
        // MenuBarController's existing withObservationTracking hook (menu-bar-mvp) must have
        // already re-synced the title with no code added here — proving restore integrates with
        // the pre-existing UI wiring rather than needing its own sync call.
        #expect(menuBar.statusItem.button?.attributedTitle.string.contains("Ready") == false)
    }

    @Test("makePersistence wires the coordinator to observe the given controller")
    func makePersistenceWiresObservation() async throws {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV1.self),
            migrationPlan: SessionSchemaMigrationPlan.self,
            configurations: ModelConfiguration(schema: Schema(versionedSchema: SchemaV1.self), isStoredInMemoryOnly: true)
        )
        let store = SessionStore(container: container)
        let (controller, _) = AppComposition.makeMenuBar(clock: TestClock())
        // Held for the duration of the test — the coordinator's onStateChange closure captures
        // it [weak self]; discarding the only strong reference deallocates it immediately and
        // silently no-ops every subsequent write, exactly as it would in production if
        // AppDelegate didn't retain it (this is why AppDelegate stores it in a property).
        let coordinator = AppComposition.makePersistence(controller: controller, store: store)
        _ = coordinator

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(100))

        let restored = try await store.loadLiveSnapshot()
        #expect(restored != nil, "starting a focus through the wired controller must persist via the real store")
    }
}
