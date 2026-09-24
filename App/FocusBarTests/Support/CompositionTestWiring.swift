import Foundation
import AppKit
import UserNotifications
import FocusCore
import FocusData
@testable import FocusBar

extension AppComposition {
    /// The "build whatever I didn't pass" convenience `wirePersistence` itself offered until review
    /// round 7 (R7-F1) — kept for the composition tests that only care about one slice of the launch
    /// wiring, and moved HERE, into the test target, so production cannot reach it.
    ///
    /// Why it had to move: in production every one of these optionals was always supplied, so each
    /// `?? build-a-replacement` branch was a path production never took but a one-argument deletion
    /// would silently switch it onto — mutation-proven, round 7: dropping `notePrompt:` rebuilt
    /// R5-F1's second model, dropping `restoreTask:` started an overlapping second `restore()`, both
    /// with the whole gate green. `wirePersistence` now takes the coordinator and `LaunchRestore`
    /// whole and has no such branch.
    ///
    /// What this still guarantees: the pieces it builds come from the SAME production constructors
    /// the delegate uses — `makePersistence` for the coordinator, `makeLaunchRestoreTask` for the
    /// launch restore (boundary established, then `restore()`, in one Task) — and then it calls the
    /// production `wirePersistence`. A test through this helper runs production's shape; it just
    /// does not have to assemble it by hand.
    ///
    /// `notePromptBoundaryStore` stays required, for the same reason it is required on
    /// `makeLaunchRestoreTask` (R6-F3): a test that omitted it would write into the shipped app's own
    /// `com.focusbar.app` defaults domain (the R4-F10 leak).
    @MainActor
    static func wirePersistenceForTesting(
        controller: SessionController,
        menuBar: MenuBarController,
        store: any SessionStoring,
        settingsStore: (any SettingsStoring)? = nil,
        enrichmentStore: any SessionEnrichmentStoring = NoOpSessionEnrichmentStoring(),
        storeIsDurable: Bool,
        notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        notificationAuthorizationCenter: any UserNotificationCentering = UNUserNotificationCenter.current(),
        coordinator existingCoordinator: SessionPersistenceCoordinator? = nil,
        restoreTask existingRestoreTask: Task<Void, Never>? = nil,
        settingsCommitTimeout: Duration = AppComposition.terminateRestoreTimeout,
        notePromptBoundaryStore: any NotePromptBoundaryStoring
    ) async -> PersistenceWiring {
        let coordinator = existingCoordinator ?? makePersistence(
            controller: controller, store: store, settingsStore: settingsStore,
            enrichmentStore: enrichmentStore, storeIsDurable: storeIsDurable
        )
        let launchRestore: LaunchRestore
        if let existingRestoreTask {
            // A test that pre-built its own restore task (G5, R10-4) still gets a model built the
            // way `makeLaunchRestoreTask` builds one — only the task is the caller's.
            launchRestore = LaunchRestore(
                task: existingRestoreTask,
                notePrompt: NotePromptModel(
                    sessionStore: store, enrichmentStore: enrichmentStore, coordinator: coordinator,
                    boundaryStore: notePromptBoundaryStore
                )
            )
        } else {
            launchRestore = makeLaunchRestoreTask(
                coordinator: coordinator, sessionStore: store, enrichmentStore: enrichmentStore,
                notePromptBoundaryStore: notePromptBoundaryStore
            )
        }
        return await wirePersistence(
            controller: controller, menuBar: menuBar, coordinator: coordinator,
            launchRestore: launchRestore, enrichmentStore: enrichmentStore,
            notificationCenter: notificationCenter,
            notificationAuthorizationCenter: notificationAuthorizationCenter,
            settingsCommitTimeout: settingsCommitTimeout
        )
    }
}
