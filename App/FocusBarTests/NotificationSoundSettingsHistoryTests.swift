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
    /// Review round 3, T-F17 made this non-empty; round 4 (R4-F7) made it HONEST.
    ///
    /// Round 3's version always threw from `removeTaskName` AND always returned the same constant
    /// from `recentTaskNames()`. Because `NotificationSoundSettingsModel.removeTaskName` ends in an
    /// unconditional `refresh()`, the post-removal read was that constant either way — so "the
    /// entry was correctly kept" and "the entry was wrongly dropped, then re-read from the store"
    /// remained indistinguishable. The stub change moved the tautology rather than removing it, and
    /// round 4 measured it: replacing the model's whole `removeTaskName` body with a no-op turned
    /// three sibling tests red and left that one green.
    ///
    /// A store where a SUCCESSFUL removal actually shrinks the list is what makes the two branches
    /// observable, so `shouldThrow` is now switchable and success genuinely mutates state.
    var stubbedNames: [String] = []
    var shouldThrow = true
    private(set) var removalAttempts: [String] = []

    func attachNote(_ text: String?, to sessionID: UUID) async throws {}
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { false }
    func recentTaskNames() async throws -> [String] { stubbedNames }
    func recordTaskName(_ name: String) async throws {}
    func removeTaskName(_ name: String) async throws {
        removalAttempts.append(name)
        if shouldThrow { throw StubError() }
        stubbedNames.removeAll { $0.caseInsensitiveCompare(name) == .orderedSame }
    }
    func loadSoundMuted() async throws -> Bool { false }
    func saveSoundMuted(_ muted: Bool) async throws {}
    func setStubbedNames(_ names: [String]) { stubbedNames = names }
    func setShouldThrow(_ value: Bool) { shouldThrow = value }
}

/// T11 (AC-05): recent-task history management — per-item removal.
@MainActor
@Suite struct NotificationSoundSettingsHistoryTests {

    @Test("refresh loads the current recent-task history")
    func refreshLoadsHistory() async {
        let store = FakeHistoryEnrichmentStoring()
        await store.setStubbedNames(["alpha", "beta", "gamma"])
        let model = NotificationSoundSettingsModel.forTesting(enrichmentStore: store)

        await model.refresh()

        #expect(model.recentTaskNames == ["alpha", "beta", "gamma"])
    }

    @Test("removing one entry removes ONLY that entry — the rest of the list is unaffected (AC-05)")
    func removingOneEntryLeavesTheRestUntouched() async {
        let store = FakeHistoryEnrichmentStoring()
        await store.setStubbedNames(["alpha", "beta", "gamma"])
        let model = NotificationSoundSettingsModel.forTesting(enrichmentStore: store)
        await model.refresh()

        await model.removeTaskName("beta")

        #expect(model.recentTaskNames == ["alpha", "gamma"])
        #expect(await store.removedNames == ["beta"])
    }

    @Test("removeTaskName routes through the coordinator (review F7)")
    func removeTaskNameRoutesThroughTheCoordinator() async {
        let store = FakeHistoryEnrichmentStoring()
        await store.setStubbedNames(["alpha", "beta"])
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), enrichmentStore: store)
        let model = NotificationSoundSettingsModel(enrichmentStore: store, notificationCenter: FakeMuteNotificationCentering(), coordinator: coordinator)
        await model.refresh()

        await model.removeTaskName("beta")

        #expect(model.recentTaskNames == ["alpha"])
        #expect(coordinator.consecutiveEnrichmentWriteFailures == 0, "a successful write through the coordinator must not count as a failure")
    }

    @Test("removeTaskName routing is provable by a FAILING write, not just a passing one — a throwing store must be counted (review round 2, R2-F14)")
    func removeTaskNameRoutingIsProvenByAFailingWrite() async {
        let store = ThrowingHistoryEnrichmentStoring()
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), enrichmentStore: store)
        let model = NotificationSoundSettingsModel(enrichmentStore: store, notificationCenter: FakeMuteNotificationCentering(), coordinator: coordinator)

        await model.removeTaskName("beta")

        #expect(coordinator.consecutiveEnrichmentWriteFailures == 1, "a removeTaskName write that throws must be counted — an implementation bypassing the coordinator entirely would leave this at 0")
        #expect(coordinator.pendingNotice == .enrichmentWriteFailure)
    }

    @Test("a failed removal leaves the entry still visible — 'correctly kept' distinguished from 'wrongly dropped' (review round 3, T-F17)")
    func failedRemovalLeavesTheEntryVisible() async {
        let store = ThrowingHistoryEnrichmentStoring()
        await store.setStubbedNames(["alpha", "beta", "gamma"])
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), enrichmentStore: store)
        let model = NotificationSoundSettingsModel(enrichmentStore: store, notificationCenter: FakeMuteNotificationCentering(), coordinator: coordinator)
        await model.refresh()

        await model.removeTaskName("beta")

        #expect(
            model.recentTaskNames == ["alpha", "beta", "gamma"],
            "a FAILED removal must leave the list exactly as it was — asserting only `contains(\"beta\")` would also pass for a list that lost an unrelated entry"
        )
        #expect(
            await store.removalAttempts == ["beta"],
            "sanity: the removal was actually attempted — otherwise 'the entry survived' proves nothing"
        )

        // The other direction, through the SAME double, is what makes the assertion above mean
        // something (review round 4, R4-F7): when the write succeeds, the entry really does go.
        // Without this, a model that simply never removed anything would satisfy the failure case.
        await store.setShouldThrow(false)
        await model.removeTaskName("beta")

        #expect(
            model.recentTaskNames == ["alpha", "gamma"],
            "a SUCCESSFUL removal must drop exactly that entry — this is the branch that proves the failure case above is not vacuous"
        )
    }
}
