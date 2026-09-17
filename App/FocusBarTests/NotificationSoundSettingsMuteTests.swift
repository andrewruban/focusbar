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

@MainActor
final class FakeMuteNotificationCentering: UserNotificationCentering {
    var stubbedStatus: UNAuthorizationStatus = .authorized
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool { true }
    func currentAuthorizationStatus() async -> UNAuthorizationStatus { stubbedStatus }
    func add(_ request: UNNotificationRequest) async throws {}
    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {}
}

/// T12 (AC-10/AC-11): the mute toggle round-trip, and the declined-permission notice.
@MainActor
@Suite struct NotificationSoundSettingsMuteTests {

    @Test("refresh loads the current mute state")
    func refreshLoadsMuteState() async {
        let enrichmentStore = FakeMuteEnrichmentStoring()
        await enrichmentStore.setStubbedMuted(true)
        let model = NotificationSoundSettingsModel(enrichmentStore: enrichmentStore)

        await model.refresh()

        #expect(model.soundMuted == true)
    }

    @Test("setSoundMuted round-trips through SessionEnrichmentStoring")
    func setSoundMutedRoundTrips() async {
        let enrichmentStore = FakeMuteEnrichmentStoring()
        let model = NotificationSoundSettingsModel(enrichmentStore: enrichmentStore)
        await model.refresh()
        #expect(model.soundMuted == false)

        await model.setSoundMuted(true)
        #expect(model.soundMuted == true)
        #expect(await enrichmentStore.savedMuted == [true])

        await model.setSoundMuted(false)
        #expect(model.soundMuted == false)
        #expect(await enrichmentStore.savedMuted == [true, false])
    }

    @Test("an authorized notification center reports no declined-permission notice")
    func authorizedReportsNoDeclinedNotice() async {
        let enrichmentStore = FakeMuteEnrichmentStoring()
        let center = FakeMuteNotificationCentering()
        center.stubbedStatus = .authorized
        let model = NotificationSoundSettingsModel(enrichmentStore: enrichmentStore, notificationCenter: center)

        await model.refresh()

        #expect(model.isNotificationPermissionDeclined == false)
    }

    @Test("a denied notification center is visibly stated with guidance (AC-10)")
    func deniedIsVisiblyStated() async {
        let enrichmentStore = FakeMuteEnrichmentStoring()
        let center = FakeMuteNotificationCentering()
        center.stubbedStatus = .denied
        let model = NotificationSoundSettingsModel(enrichmentStore: enrichmentStore, notificationCenter: center)

        await model.refresh()

        #expect(model.isNotificationPermissionDeclined == true)
        #expect(NotificationSoundSettingsModel.declinedPermissionGuidance.lowercased().contains("system settings"))
    }

    @Test("no notification center supplied (a view built without it) never claims declined")
    func noNotificationCenterNeverClaimsDeclined() async {
        let enrichmentStore = FakeMuteEnrichmentStoring()
        let model = NotificationSoundSettingsModel(enrichmentStore: enrichmentStore)

        await model.refresh()

        #expect(model.isNotificationPermissionDeclined == false)
    }
}
