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
    /// Read fresh on every `refresh()` for AC-10's declined-permission notice.
    private let notificationCenter: any UserNotificationCentering
    /// Routes the mute-save and history-removal writes through the coordinator (review session-flow
    /// F7) — CLAUDE.md: the coordinator is the only path to the store.
    private let coordinator: SessionPersistenceCoordinator

    /// Most-recent-first, ≤20 — loaded via `refresh()`. View-read, not `@ObservationIgnored`.
    private(set) var recentTaskNames: [String] = []
    private(set) var soundMuted = false
    private(set) var notificationAuthorizationStatus: UNAuthorizationStatus = .authorized

    static let declinedPermissionGuidance = "Notifications are off. Enable them in System Settings › Notifications › FocusBar."

    var isNotificationPermissionDeclined: Bool { notificationAuthorizationStatus == .denied }

    /// No parameter is optional or defaulted (review round 7, R7-F2). `notificationCenter` and
    /// `coordinator` both defaulted to `nil` while `wirePersistence` — the one production
    /// construction — always passed both, so each omission compiled and ran a branch production
    /// never takes: a `nil` center kept AC-10's declined-permission notice silent forever, and a
    /// `nil` coordinator wrote `enrichmentStore` directly, a second path to the store no failure
    /// counter saw. Both branches are deleted with the defaults.
    init(
        enrichmentStore: any SessionEnrichmentStoring, notificationCenter: any UserNotificationCentering,
        coordinator: SessionPersistenceCoordinator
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
        notificationAuthorizationStatus = await notificationCenter.currentAuthorizationStatus()
    }

    /// The local-data reset's re-seed (app-chrome-settings ADR-0004): the store now holds no recent
    /// task names and no mute choice, so re-reading it shows the first-launch values — an empty
    /// list and unmuted. A separate name from `refresh()` so the reset's list of owners reads as
    /// the ADR names them.
    func resetToFirstLaunch() async {
        await refresh()
    }

    /// AC-11: round-trips through `SessionEnrichmentStoring`, via the coordinator (F7). Only assigns
    /// the displayed `soundMuted` on a SUCCESSFUL write (review session-flow F9): assigning unconditionally, as this used to, showed "muted" in Settings —
    /// and kept `SoundPlayer` re-reading a store that still held the OLD value — even when the write
    /// had failed, falsely confirming AC-11's "silences it for every future completion".
    ///
    /// Nor when a local-data reset held the write and discarded it (review 2026-12-19, finding 1):
    /// that answers success too, after the reset's re-seed has already shown the first-launch
    /// value, and assigning then would show "muted" over a store that holds no mute choice.
    func setSoundMuted(_ muted: Bool) async {
        let generation = coordinator.localDataResetGeneration
        guard await coordinator.saveSoundMuted(muted),
              coordinator.localDataResetGeneration == generation else { return }
        soundMuted = muted
    }

    /// Removes exactly the one named entry (AC-05) — every other entry, and every already-recorded
    /// session's own title, is unaffected (the store's own contract; this only re-reads the list
    /// after). Routed through the coordinator (F7).
    func removeTaskName(_ name: String) async {
        await coordinator.removeTaskName(name)
        await refresh()
    }
}
