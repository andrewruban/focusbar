import Testing
import Foundation
import FocusData
@testable import FocusBar

actor FakeHistoryEnrichmentStoring: SessionEnrichmentStoring {
    var stubbedNames: [String] = []
    private(set) var removedNames: [String] = []

    func attachNote(_ text: String?, to sessionID: UUID) async throws {}
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { false }
    func recentTaskNames() async throws -> [String] { stubbedNames }
    func recordTaskName(_ name: String) async throws {}
    func removeTaskName(_ name: String) async throws {
        removedNames.append(name)
        stubbedNames.removeAll { $0 == name }
    }
    func loadSoundMuted() async throws -> Bool { false }
    func saveSoundMuted(_ muted: Bool) async throws {}
    func setStubbedNames(_ names: [String]) { stubbedNames = names }
}

private struct StubError: Error {}

/// Always throws on `removeTaskName` — the coordinator-routing failure-counting regression test
/// (review round 2, R2-F14): the previous version of this test used `FakeHistoryEnrichmentStoring`,
/// whose successful `removeTaskName` made `consecutiveEnrichmentWriteFailures == 0` hold whether or
/// not the coordinator was actually consulted at all — an implementation that bypassed the
/// coordinator entirely was equally "passing".
actor ThrowingHistoryEnrichmentStoring: SessionEnrichmentStoring {
    func attachNote(_ text: String?, to sessionID: UUID) async throws {}
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { false }
    func recentTaskNames() async throws -> [String] { [] }
    func recordTaskName(_ name: String) async throws {}
    func removeTaskName(_ name: String) async throws { throw StubError() }
    func loadSoundMuted() async throws -> Bool { false }
    func saveSoundMuted(_ muted: Bool) async throws {}
}

/// T11 (AC-05): recent-task history management — per-item removal.
@MainActor
@Suite struct NotificationSoundSettingsHistoryTests {

    @Test("refresh loads the current recent-task history")
    func refreshLoadsHistory() async {
        let store = FakeHistoryEnrichmentStoring()
        await store.setStubbedNames(["alpha", "beta", "gamma"])
        let model = NotificationSoundSettingsModel(enrichmentStore: store)

        await model.refresh()

        #expect(model.recentTaskNames == ["alpha", "beta", "gamma"])
    }

    @Test("removing one entry removes ONLY that entry — the rest of the list is unaffected (AC-05)")
    func removingOneEntryLeavesTheRestUntouched() async {
        let store = FakeHistoryEnrichmentStoring()
        await store.setStubbedNames(["alpha", "beta", "gamma"])
        let model = NotificationSoundSettingsModel(enrichmentStore: store)
        await model.refresh()

        await model.removeTaskName("beta")

        #expect(model.recentTaskNames == ["alpha", "gamma"])
        #expect(await store.removedNames == ["beta"])
    }

    @Test("removeTaskName routes through the coordinator when one is supplied (review F7)")
    func removeTaskNameRoutesThroughTheCoordinator() async {
        let store = FakeHistoryEnrichmentStoring()
        await store.setStubbedNames(["alpha", "beta"])
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), enrichmentStore: store)
        let model = NotificationSoundSettingsModel(enrichmentStore: store, coordinator: coordinator)
        await model.refresh()

        await model.removeTaskName("beta")

        #expect(model.recentTaskNames == ["alpha"])
        #expect(coordinator.consecutiveEnrichmentWriteFailures == 0, "a successful write through the coordinator must not count as a failure")
    }

    @Test("removeTaskName routing is provable by a FAILING write, not just a passing one — a throwing store must be counted (review round 2, R2-F14)")
    func removeTaskNameRoutingIsProvenByAFailingWrite() async {
        let store = ThrowingHistoryEnrichmentStoring()
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), enrichmentStore: store)
        let model = NotificationSoundSettingsModel(enrichmentStore: store, coordinator: coordinator)

        await model.removeTaskName("beta")

        #expect(coordinator.consecutiveEnrichmentWriteFailures == 1, "a removeTaskName write that throws must be counted — an implementation bypassing the coordinator entirely would leave this at 0")
        #expect(coordinator.pendingNotice == .enrichmentWriteFailure)
    }
}
