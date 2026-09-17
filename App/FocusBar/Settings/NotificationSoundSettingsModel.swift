import Foundation
import FocusData

/// The testable seam behind the "Notifications & Sound" settings section (T11/T12): recent-task
/// history removal (AC-05) and the sound-mute toggle (AC-11). Mirrors `SettingsFormModel`'s role —
/// a thin `@Observable` layer over `SessionEnrichmentStoring`, holding the displayed list/toggle
/// state so the view never calls the (async) store directly.
@MainActor
@Observable
final class NotificationSoundSettingsModel {
    private let enrichmentStore: any SessionEnrichmentStoring

    /// Most-recent-first, ≤20 — loaded via `refresh()`. View-read, not `@ObservationIgnored`.
    private(set) var recentTaskNames: [String] = []

    init(enrichmentStore: any SessionEnrichmentStoring) {
        self.enrichmentStore = enrichmentStore
    }

    /// Called when the settings window opens/resyncs (mirrors `SettingsFormModel.resyncFromController`).
    func refresh() async {
        recentTaskNames = (try? await enrichmentStore.recentTaskNames()) ?? []
    }

    /// Removes exactly the one named entry (AC-05) — every other entry, and every already-recorded
    /// session's own title, is unaffected (the store's own contract; this only re-reads the list
    /// after).
    func removeTaskName(_ name: String) async {
        try? await enrichmentStore.removeTaskName(name)
        await refresh()
    }
}
