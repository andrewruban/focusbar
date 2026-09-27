import Testing
import Foundation
import UserNotifications
import FocusData
@testable import FocusBar

actor FakeMuteEnrichmentStoring: SessionEnrichmentStoring {
    var stubbedMuted = false
    private(set) var savedMuted: [Bool] = []

    func attachNote(_ text: String?, to sessionID: UUID) async throws {}
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { false }
    func recentTaskNames() async throws -> [String] { [] }
    func recordTaskName(_ name: String) async throws {}
    func removeTaskName(_ name: String) async throws {}
    func loadSoundMuted() async throws -> Bool { stubbedMuted }
    func saveSoundMuted(_ muted: Bool) async throws {
        stubbedMuted = muted
        savedMuted.append(muted)
    }
    func setStubbedMuted(_ value: Bool) { stubbedMuted = value }
}

private struct StubError: Error {}

/// Always throws on `saveSoundMuted` — the silent-fail regression test (review F9).
actor ThrowingMuteEnrichmentStoring: SessionEnrichmentStoring {
    func attachNote(_ text: String?, to sessionID: UUID) async throws {}
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { false }
    func recentTaskNames() async throws -> [String] { [] }
    func recordTaskName(_ name: String) async throws {}
    func removeTaskName(_ name: String) async throws {}
    func loadSoundMuted() async throws -> Bool { false }
    func saveSoundMuted(_ muted: Bool) async throws { throw StubError() }
}

/// Always throws on `loadSoundMuted` — pins the chosen fail-open default (review round 2, R2-F14):
/// before this test existed, nothing asserted what `refresh()` reports when the mute READ itself
/// fails (as opposed to the write, which `ThrowingMuteEnrichmentStoring` above already covers).
actor ThrowingMuteReadEnrichmentStoring: SessionEnrichmentStoring {
    func attachNote(_ text: String?, to sessionID: UUID) async throws {}
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { false }
    func recentTaskNames() async throws -> [String] { [] }
    func recordTaskName(_ name: String) async throws {}
    func removeTaskName(_ name: String) async throws {}
    func loadSoundMuted() async throws -> Bool { throw StubError() }
    func saveSoundMuted(_ muted: Bool) async throws {}
}

@MainActor
final class FakeMuteNotificationCentering: UserNotificationCentering {
    var stubbedStatus: UNAuthorizationStatus = .authorized
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool { true }
    func currentAuthorizationStatus() async -> UNAuthorizationStatus { stubbedStatus }
    func add(_ request: UNNotificationRequest) async throws {}
    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {}
    func setDelegate(_ delegate: (any UNUserNotificationCenterDelegate)?) {}
}

/// T12 (AC-10/AC-11): the mute toggle round-trip, and the declined-permission notice.
@MainActor
@Suite struct NotificationSoundSettingsMuteTests {

    @Test("refresh loads the current mute state")
    func refreshLoadsMuteState() async {
        let enrichmentStore = FakeMuteEnrichmentStoring()
        await enrichmentStore.setStubbedMuted(true)
        let model = NotificationSoundSettingsModel.forTesting(enrichmentStore: enrichmentStore)

        await model.refresh()

        #expect(model.soundMuted == true)
    }

    @Test("setSoundMuted round-trips through SessionEnrichmentStoring")
    func setSoundMutedRoundTrips() async {
        let enrichmentStore = FakeMuteEnrichmentStoring()
        let model = NotificationSoundSettingsModel.forTesting(enrichmentStore: enrichmentStore)
        await model.refresh()
        #expect(model.soundMuted == false)

        await model.setSoundMuted(true)
        #expect(model.soundMuted == true)
        #expect(await enrichmentStore.savedMuted == [true])

        await model.setSoundMuted(false)
        #expect(model.soundMuted == false)
        #expect(await enrichmentStore.savedMuted == [true, false])
    }

    /// Every status except `.denied` (review round 11, R11-F4). Only `.authorized` was checked, so
    /// widening `isNotificationPermissionDeclined` to `!= .authorized` (mutation
    /// NSSM-declinedNotAuth) passed: on a fresh
    /// install, before AC-10's first prompt (`.notDetermined`), Settings would have said
    /// "Notifications are off" and pointed at a System Settings entry that does not exist yet.
    @Test(
        "a notification center that has not denied permission reports no declined-permission notice — authorized, never asked, or provisional (AC-10, review round 11 R11-F4)",
        arguments: [UNAuthorizationStatus.authorized, .notDetermined, .provisional]
    )
    func undeniedStatusReportsNoDeclinedNotice(status: UNAuthorizationStatus) async {
        let enrichmentStore = FakeMuteEnrichmentStoring()
        let center = FakeMuteNotificationCentering()
        center.stubbedStatus = status
        let model = NotificationSoundSettingsModel.forTesting(enrichmentStore: enrichmentStore, notificationCenter: center)

        await model.refresh()

        #expect(model.isNotificationPermissionDeclined == false, "status \(status.rawValue) was never declined — only .denied is")
    }

    @Test("a denied notification center is visibly stated with guidance (AC-10)")
    func deniedIsVisiblyStated() async {
        let enrichmentStore = FakeMuteEnrichmentStoring()
        let center = FakeMuteNotificationCentering()
        center.stubbedStatus = .denied
        let model = NotificationSoundSettingsModel.forTesting(enrichmentStore: enrichmentStore, notificationCenter: center)

        await model.refresh()

        #expect(model.isNotificationPermissionDeclined == true)
        #expect(NotificationSoundSettingsModel.declinedPermissionGuidance.lowercased().contains("system settings"))
    }

    @Test("a failed write leaves the displayed mute state UNCHANGED — never falsely confirms a mute that didn't land (review F9)")
    func failedWriteLeavesDisplayedStateUnchanged() async {
        let enrichmentStore = ThrowingMuteEnrichmentStoring()
        let model = NotificationSoundSettingsModel.forTesting(enrichmentStore: enrichmentStore)

        await model.setSoundMuted(true)

        #expect(model.soundMuted == false, "a throwing write must not be reported as having landed")
    }

    @Test("setSoundMuted routes through the coordinator, and a failed write is counted (review F7)")
    func setSoundMutedRoutesThroughTheCoordinatorAndCountsAFailure() async {
        let enrichmentStore = ThrowingMuteEnrichmentStoring()
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), enrichmentStore: enrichmentStore)
        let model = NotificationSoundSettingsModel(enrichmentStore: enrichmentStore, notificationCenter: FakeMuteNotificationCentering(), coordinator: coordinator)

        await model.setSoundMuted(true)

        #expect(model.soundMuted == false)
        #expect(coordinator.consecutiveEnrichmentWriteFailures == 1)
        #expect(coordinator.pendingNotice == .enrichmentWriteFailure)
    }

    @Test("a failed mute READ fails open — refresh() reports unmuted rather than throwing or crashing (review round 2, R2-F14)")
    func failedMuteReadFailsOpen() async {
        let enrichmentStore = ThrowingMuteReadEnrichmentStoring()
        let model = NotificationSoundSettingsModel.forTesting(enrichmentStore: enrichmentStore)

        await model.refresh()

        #expect(model.soundMuted == false, "a throwing read must not crash refresh(), and the chosen default is fail-open (unmuted) rather than silently muting the Engineer's completion sound")
    }

    // `noNotificationCenterNeverClaimsDeclined` was deleted in review round 7 (R7-F2): it pinned the
    // `nil`-center branch of `refresh()`, and `notificationCenter` is no longer optional — the one
    // production construction always passed one, so that branch existed only to be switched onto by
    // an omitted argument. `undeniedStatusReportsNoDeclinedNotice(status:)` above covers "only
    // `.denied` claims declined" against a center stub.
}
