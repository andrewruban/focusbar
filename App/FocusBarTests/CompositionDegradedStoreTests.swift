import Testing
import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// AC-10 closes with "FocusBar never silently presents an unsaved session as a protected one".
/// makeStoreContainer swallowed an on-disk container failure and returned an in-memory container,
/// so every later write SUCCEEDED: consecutiveFailures stayed 0, no notice could ever fire, and the
/// Engineer ran a whole day believing sessions were being saved while everything was discarded at
/// quit. sad.md §11's own mitigation for that risk row is the AC-10 notice — which the code never
/// delivered (review 2026-08-05, F02).
@MainActor
@Suite("A non-durable store announces itself (AC-10, F02)")
struct CompositionDegradedStoreTests {

    @Test("the composition reports whether the store it built is durable")
    func containerReportsDurability() throws {
        let resolved = try AppComposition.makeStoreContainer()
        // On a healthy test host the on-disk container builds fine.
        #expect(resolved.isDurable)
    }

    @Test("a coordinator told its store is not durable warns at the next popover open")
    func degradedStoreQueuesWriteFailureNotice() async throws {
        let config = ModelConfiguration(schema: Schema(versionedSchema: SchemaV1.self), isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV1.self),
            migrationPlan: SessionSchemaMigrationPlan.self,
            configurations: config
        )
        let controller = SessionController(clock: TestClock())
        let coordinator = AppComposition.makePersistence(
            controller: controller,
            store: SessionStore(container: container),
            storeIsDurable: false
        )

        // Nothing has failed — an in-memory store accepts every write happily. That is exactly the
        // trap: without this signal the Engineer is never warned.
        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(30))
        #expect(coordinator.consecutiveFailures == 0, "the in-memory store does not fail writes")

        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice == .writeFailure,
                "a session that will not survive quit must not be presented as protected")
        withExtendedLifetime(controller) {}
    }

    @Test("a durable store raises no such warning")
    func durableStoreIsSilent() async throws {
        let config = ModelConfiguration(schema: Schema(versionedSchema: SchemaV1.self), isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV1.self),
            migrationPlan: SessionSchemaMigrationPlan.self,
            configurations: config
        )
        let controller = SessionController(clock: TestClock())
        let coordinator = AppComposition.makePersistence(
            controller: controller,
            store: SessionStore(container: container),
            storeIsDurable: true
        )

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(30))
        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice == nil)
        withExtendedLifetime(controller) {}
    }
}
