import Foundation
import UserNotifications
import FocusData

/// The testable seam behind the "Notifications & Sound" settings section (T11/T12): recent-task
/// history removal (AC-05), the sound-mute toggle (AC-11), and the declined-permission notice
/// (AC-10). Mirrors `SettingsFormModel`'s role — a thin `@Observable` layer over
/// `SessionEnrichmentStoring` (+ `UserNotificationCentering` for the permission read), holding the
/// displayed state so the view never calls either async dependency directly.
@MainActor
@Observable
final class NotificationSoundSettingsModel {
    private let enrichmentStore: any SessionEnrichmentStoring
    /// `nil` in a model built without notification wiring (e.g. a narrower test) — `refresh()`
    /// then leaves `isNotificationPermissionDeclined` at its safe default (`false`): absence of
    /// information is never presented as a declined permission.
    private let notificationCenter: (any UserNotificationCentering)?

    /// Most-recent-first, ≤20 — loaded via `refresh()`. View-read, not `@ObservationIgnored`.
    private(set) var recentTaskNames: [String] = []
    private(set) var soundMuted = false
    private(set) var notificationAuthorizationStatus: UNAuthorizationStatus = .authorized

    static let declinedPermissionGuidance = "Notifications are off. Enable them in System Settings › Notifications › FocusBar."

    var isNotificationPermissionDeclined: Bool { notificationAuthorizationStatus == .denied }

    init(enrichmentStore: any SessionEnrichmentStoring, notificationCenter: (any UserNotificationCentering)? = nil) {
        self.enrichmentStore = enrichmentStore
        self.notificationCenter = notificationCenter
    }

    /// Called when the settings window opens/resyncs (mirrors `SettingsFormModel.resyncFromController`).
    /// AC-10: the authorization status is re-read fresh here too, same as `NotificationManager`
    /// never caches it — a permission granted later, via System Settings, clears the notice on the
    /// next visit with no app-side reset.
    func refresh() async {
        recentTaskNames = (try? await enrichmentStore.recentTaskNames()) ?? []
        soundMuted = (try? await enrichmentStore.loadSoundMuted()) ?? false
        if let notificationCenter {
            notificationAuthorizationStatus = await notificationCenter.currentAuthorizationStatus()
        }
    }

    /// AC-11: round-trips through `SessionEnrichmentStoring`.
    func setSoundMuted(_ muted: Bool) async {
        try? await enrichmentStore.saveSoundMuted(muted)
        soundMuted = muted
    }

    /// Removes exactly the one named entry (AC-05) — every other entry, and every already-recorded
    /// session's own title, is unaffected (the store's own contract; this only re-reads the list
    /// after).
    func removeTaskName(_ name: String) async {
        try? await enrichmentStore.removeTaskName(name)
        await refresh()
    }
}
