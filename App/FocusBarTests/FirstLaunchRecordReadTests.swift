import Testing
import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// first-run-onboarding T1 (ADR-0001; spec AC-06, AC-13): the coordinator is the only path to the
/// store's "holds any record" read, and a launch whose store is not durable must not be read as
/// empty — "nothing stored" and "could not tell" must not look alike, or every such launch would
/// show the welcome (AC-06, the unreachable-store bullet).
@MainActor
@Suite("Coordinator — whether any record is held (first-run-onboarding T1)", .serialized)
struct FirstLaunchRecordReadTests {

    @MainActor
    struct Rig {
        let container: ModelContainer
        let resetter: ScriptedLocalDataResetter
        let coordinator: SessionPersistenceCoordinator

        init(withResetPort: Bool = true) throws {
            container = try makeWorklogTestContainer()
            resetter = ScriptedLocalDataResetter(container: container)
            coordinator = SessionPersistenceCoordinator(
                store: SessionStore(container: container), settingsStore: SettingsStore(container: container),
                enrichmentStore: SessionEnrichmentStore(container: container),
                worklogStore: WorklogStore(container: container),
                localDataResetter: withResetPort ? resetter : nil, clock: TestClock()
            )
        }
    }

    @Test("a fresh store holds no record; a saved rhythm, even the default one, is a record")
    func readsThroughThePort() async throws {
        let rig = try Rig()
        #expect(try await rig.coordinator.holdsAnyRecord() == false)

        // The default rhythm, saved back: spec AC-06 counts a value saved at its default too.
        _ = await rig.coordinator.commitSettings(.mvpDefaults(focusDuration: RhythmPreset.deepWork.focusDuration))
        #expect(try await rig.coordinator.holdsAnyRecord())
        #expect(await rig.resetter.recordReadCalls == 2)
    }

    @Test("a store that is not durable this launch throws instead of answering, without asking the port")
    func notDurableThrows() async throws {
        let rig = try Rig()
        rig.coordinator.markStoreNotDurable()
        await #expect(throws: (any Error).self) { try await rig.coordinator.holdsAnyRecord() }
        #expect(await rig.resetter.recordReadCalls == 0,
                "the in-memory fallback is empty by construction; reading it would answer 'first launch'")
    }

    @Test("with no reset port the read throws rather than answering no")
    func noPortThrows() async throws {
        let rig = try Rig(withResetPort: false)
        await #expect(throws: (any Error).self) { try await rig.coordinator.holdsAnyRecord() }
    }
}
