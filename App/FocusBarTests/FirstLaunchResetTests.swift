import Testing
import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// app-chrome-settings T10 — each live owner of state re-seeds itself in place after the store has
/// been emptied (ADR-0004; spec AC-09, AC-15): the settings window shows the first-launch values
/// the moment a reset finishes, and nothing an open window still holds puts the old values back.
@MainActor
@Suite struct FirstLaunchResetTests {

    static let edited = AppSettings(
        focusDuration: .seconds(37 * 60), shortBreakDuration: .seconds(7 * 60),
        longBreakDuration: .seconds(21 * 60), focusesBeforeLongBreak: 5,
        overtimeEnabled: false, autoStartEnabled: true
    )

    @Test("the first-launch rhythm is Deep Work with overtime on and auto-start off — what a fresh install loads")
    func firstLaunchSettingsAreTheFreshInstallValues() async throws {
        let fresh = SessionPersistenceCoordinator(store: SpySessionStoring(), settingsStore: try SettingsStore(container: makeWorklogTestContainer()))
        let loaded = await fresh.loadSettingsAtLaunch()
        #expect(SessionPersistenceCoordinator.firstLaunchSettings == loaded)
        #expect(ActiveRhythm(
            focusDuration: loaded.focusDuration, shortBreakDuration: loaded.shortBreakDuration,
            longBreakDuration: loaded.longBreakDuration, focusesBeforeLongBreak: loaded.focusesBeforeLongBreak
        ) == .preset(.deepWork))
    }

    @Test("staged rhythm edits are replaced, and the field text on screen shows the default preset (AC-15)")
    func settingsControllerAndFormReseed() {
        let controller = SettingsController(loaded: Self.edited)
        let form = SettingsFormModel(controller: controller)
        controller.setFocusDuration(.seconds(41 * 60))          // a staged, uncommitted edit
        form.focusText = "99"                                    // text typed but never applied

        controller.resetToFirstLaunch(to: SessionPersistenceCoordinator.firstLaunchSettings)
        form.resyncFromController()

        #expect(controller.stagedSettings == SessionPersistenceCoordinator.firstLaunchSettings)
        #expect(controller.activeRhythm == .preset(.deepWork))
        #expect(form.focusText == RhythmDurationValidator.minutesText(RhythmPreset.deepWork.focusDuration))
        #expect(form.thresholdText == String(RhythmPreset.deepWork.focusesBeforeLongBreak))
    }

    @Test("a close after the reset commits the default, not the old edit (AC-15)")
    func closeAfterResetCommitsTheDefault() async {
        let controller = SettingsController(loaded: Self.edited)
        var committed: [AppSettings] = []
        controller.onCommit = { committed.append($0); return true }
        controller.setOvertimeEnabled(true)

        controller.resetToFirstLaunch(to: SessionPersistenceCoordinator.firstLaunchSettings)
        await controller.commitOnClose()

        #expect(committed == [SessionPersistenceCoordinator.firstLaunchSettings])
    }

    @Test("the sound and worklog models re-read the emptied store")
    func soundAndWorklogModelsReread() async throws {
        let container = try makeWorklogTestContainer()
        let enrichment = SessionEnrichmentStore(container: container)
        let worklog = WorklogStore(container: container)
        let coordinator = SessionPersistenceCoordinator(
            store: SessionStore(container: container), enrichmentStore: enrichment, worklogStore: worklog
        )
        try await enrichment.saveSoundMuted(true)
        try await enrichment.recordTaskName("alpha")
        try await worklog.saveOvertimeCountsAsFocus(false)

        let sound = NotificationSoundSettingsModel(
            enrichmentStore: enrichment, notificationCenter: FakeMuteNotificationCentering(), coordinator: coordinator)
        let worklogModel = WorklogSettingsModel(coordinator: coordinator)
        await sound.refresh()
        await worklogModel.refresh()
        #expect(sound.soundMuted && sound.recentTaskNames == ["alpha"] && !worklogModel.overtimeCountsAsFocus)

        try await LocalDataStore(container: container).removeAllLocalData()
        await sound.resetToFirstLaunch()
        await worklogModel.resetToFirstLaunch()

        #expect(sound.soundMuted == false)
        #expect(sound.recentTaskNames.isEmpty)
        #expect(worklogModel.overtimeCountsAsFocus == true)
        #expect(worklogModel.isKnown)
    }

    @Test("the note prompt forgets its boundary and establishes it again, against the emptied history")
    func notePromptReestablishesTheBoundary() async throws {
        let container = try makeWorklogTestContainer()
        let sessions = SessionStore(container: container)
        let enrichment = SessionEnrichmentStore(container: container)
        let boundary = CountingNotePromptBoundaryStoring()
        let first = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: nil)
        try await sessions.recordCompletedFocus(first, advancingTo: makeSnapshot())
        let model = NotePromptModel.forTesting(sessionStore: sessions, enrichmentStore: enrichment, boundaryStore: boundary)

        await model.establishBoundaryIfNeeded()
        #expect(boundary.notePromptBoundarySessionID == first.id)
        #expect(boundary.establishmentWrites == 1)

        try await LocalDataStore(container: container).removeAllLocalData()
        await model.resetToFirstLaunch()

        // The double counts every write of the session-id key: the reset's own clear (2) and the
        // second establishment (3). The flag is the sharper proof: the reset set it to false, and
        // only an establishment sets it back.
        #expect(boundary.establishmentWrites == 3, "the clear and a second establishment, nothing more")
        #expect(boundary.notePromptBoundaryEstablished, "a second establishment runs after the reset")
        #expect(boundary.notePromptBoundarySessionID == nil, "the emptied history has no boundary session")
        #expect(model.pendingSession == nil)
    }
}
