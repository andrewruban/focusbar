import Foundation
import FocusCore
import FocusData
@testable import FocusBar

// Review round 7, R7-F2: `NotePromptModel.init` and `NotificationSoundSettingsModel.init` no longer
// accept a `nil` coordinator (or, for the settings model, a `nil` notification center). The `nil`
// branches were paths production never took — each model has exactly one production construction,
// and it passes everything — but deleting one argument there compiled and switched production onto
// them: a direct store write no failure counter saw, or an AC-10 notice that could never appear.
//
// These factories are for the unit tests that only care about the model's own behaviour. They build
// the coordinator over the SAME enrichment-store instance the model gets, so a write the test then
// inspects on its fake still lands there — it just travels through the coordinator, the way every
// production write does.

extension NotePromptModel {
    @MainActor
    static func forTesting(
        sessionStore: any SessionStoring,
        enrichmentStore: any SessionEnrichmentStoring,
        boundaryStore: any NotePromptBoundaryStoring
    ) -> NotePromptModel {
        NotePromptModel(
            sessionStore: sessionStore, enrichmentStore: enrichmentStore,
            coordinator: SessionPersistenceCoordinator(store: sessionStore, enrichmentStore: enrichmentStore),
            boundaryStore: boundaryStore
        )
    }
}

extension NotificationSoundSettingsModel {
    @MainActor
    static func forTesting(
        enrichmentStore: any SessionEnrichmentStoring,
        notificationCenter: any UserNotificationCentering = FakeMuteNotificationCentering()
    ) -> NotificationSoundSettingsModel {
        NotificationSoundSettingsModel(
            enrichmentStore: enrichmentStore, notificationCenter: notificationCenter,
            coordinator: SessionPersistenceCoordinator(store: SpySessionStoring(), enrichmentStore: enrichmentStore)
        )
    }
}
