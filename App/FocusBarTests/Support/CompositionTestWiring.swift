import Foundation
import AppKit
import UserNotifications
import FocusCore
import FocusData
@testable import FocusBar

extension AppComposition {
    /// A Today model for a test that is not about the Today side (today-worklog T12): the test's own
    /// coordinator, a `RecordingPasteboard`, a private `NotificationCenter`, and a day-boundary wait
    /// that ends only by cancellation. This — not `AppComposition.makeTodayModel` — is what
    /// `wirePersistenceForTesting` falls back to, so no test can reach `SystemPasteboard` and
    /// overwrite the clipboard of whoever is running the suite.
    @MainActor
    static func makeTodayModelForTesting(coordinator: SessionPersistenceCoordinator) -> TodayModel {
        TodayModel(
            coordinator: coordinator, clock: SystemClock(),
            calendar: { Calendar(identifier: .gregorian) },
            pasteboard: RecordingPasteboard(),
            sleeper: ManualSleeper().sleeper,
            notificationCenter: NotificationCenter()
        )
    }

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
    /// What this still guarantees: it ends in the production `wirePersistence`, and when the caller
    /// passes neither `coordinator:` nor `restoreTask:`, the pieces it builds come from the SAME
    /// production constructors the delegate uses — `makePersistence` for the coordinator,
    /// `makeLaunchRestoreTask` for the launch restore (boundary established, then `restore()`, in one
    /// Task). Two departures from production, stated because each has hidden a defect before:
    /// - with `restoreTask:`, the note-prompt model is built here directly, NOT by
    ///   `makeLaunchRestoreTask`, so the task the caller passed does not drive that model's boundary
    ///   establishment — `wirePersistence`'s own `establishBoundaryIfNeeded()` call is then the first
    ///   to run it;
    /// - `settingsStore` defaults to `nil`, where production always passes one.
    ///
    /// `enrichmentStore` has NO default (review round 8, R8-F2). It defaulted to
    /// `NoOpSessionEnrichmentStoring()`, and every one of the 24 call sites omitted it, so every
    /// composition test ran a note-prompt model that answers "resolved" for every session and a
    /// popover with no history — the surfaces round 8 found silently droppable could not show up in
    /// any of them. A test that has no use for enrichment now says so at its call site;
    /// `CompositionEnrichmentSurfaceTests` passes a real one.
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
        enrichmentStore: any SessionEnrichmentStoring,
        storeIsDurable: Bool,
        notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        notificationAuthorizationCenter: any UserNotificationCentering = UNUserNotificationCenter.current(),
        coordinator existingCoordinator: SessionPersistenceCoordinator? = nil,
        restoreTask existingRestoreTask: Task<Void, Never>? = nil,
        settingsCommitTimeout: Duration = AppComposition.terminateRestoreTimeout,
        notePromptBoundaryStore: any NotePromptBoundaryStoring,
        todayModel: TodayModel? = nil,
        appChrome: AppChromeDependencies? = nil,
        globalShortcuts: GlobalShortcutDependencies? = nil,
        welcome: WelcomeDependencies? = nil
    ) async -> PersistenceWiring {
        let coordinator = existingCoordinator ?? makePersistence(
            controller: controller, store: store, settingsStore: settingsStore,
            enrichmentStore: enrichmentStore, worklogStore: UnavailableWorklogStore(), localDataResetter: UnavailableLocalDataResetter(), clock: SystemClock(), storeIsDurable: storeIsDurable
        )
        let launchRestore: LaunchRestore
        if let existingRestoreTask {
            // A test that pre-built its own restore task (G5, R10-4) gets a model over the same
            // inputs `makeLaunchRestoreTask` would use — but that task does not establish its
            // boundary; see this helper's doc.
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
            todayModel: todayModel ?? makeTodayModelForTesting(coordinator: coordinator),
            appChrome: appChrome ?? .forTesting(),
            globalShortcuts: globalShortcuts ?? .forTesting(),
            welcome: welcome ?? .forTesting(),
            notificationCenter: notificationCenter,
            notificationAuthorizationCenter: notificationAuthorizationCenter,
            settingsCommitTimeout: settingsCommitTimeout
        )
    }
}
