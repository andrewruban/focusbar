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
    /// Routes the mute-save and history-removal writes through the coordinator (review session-flow
    /// F7) — same reasoning and same optional-with-nil-default pattern as `NotePromptModel`'s own
    /// `coordinator`; `wirePersistence` (T14) always supplies a real one.
    private let coordinator: SessionPersistenceCoordinator?

    /// Most-recent-first, ≤20 — loaded via `refresh()`. View-read, not `@ObservationIgnored`.
    private(set) var recentTaskNames: [String] = []
    private(set) var soundMuted = false
    private(set) var notificationAuthorizationStatus: UNAuthorizationStatus = .authorized

    static let declinedPermissionGuidance = "Notifications are off. Enable them in System Settings › Notifications › FocusBar."

    var isNotificationPermissionDeclined: Bool { notificationAuthorizationStatus == .denied }

    init(
        enrichmentStore: any SessionEnrichmentStoring, notificationCenter: (any UserNotificationCentering)? = nil,
        coordinator: SessionPersistenceCoordinator? = nil
    ) {
        self.enrichmentStore = enrichmentStore
        self.notificationCenter = notificationCenter
        self.coordinator = coordinator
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

    /// AC-11: round-trips through `SessionEnrichmentStoring` — routed through the coordinator when
    /// one is supplied (F7). Only assigns the displayed `soundMuted` on a SUCCESSFUL write (review
    /// session-flow F9): assigning unconditionally, as this used to, showed "muted" in Settings —
    /// and kept `SoundPlayer` re-reading a store that still held the OLD value — even when the write
    /// had failed, falsely confirming AC-11's "silences it for every future completion".
    func setSoundMuted(_ muted: Bool) async {
        let succeeded: Bool
        if let coordinator {
            succeeded = await coordinator.saveSoundMuted(muted)
        } else {
            succeeded = (try? await enrichmentStore.saveSoundMuted(muted)) != nil
        }
        if succeeded { soundMuted = muted }
    }

    /// Removes exactly the one named entry (AC-05) — every other entry, and every already-recorded
    /// session's own title, is unaffected (the store's own contract; this only re-reads the list
    /// after). Routed through the coordinator when one is supplied (F7).
    func removeTaskName(_ name: String) async {
        if let coordinator {
            await coordinator.removeTaskName(name)
        } else {
            try? await enrichmentStore.removeTaskName(name)
        }
        await refresh()
    }
}
