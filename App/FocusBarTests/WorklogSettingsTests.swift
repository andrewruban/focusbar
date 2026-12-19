import Testing
import Foundation
import AppKit
import SwiftUI
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// today-worklog T13 (AC-15, AC-16): the overtime-as-focus setting in the settings window.
///
/// The model is driven over a real `SessionPersistenceCoordinator`, and over a real `WorklogStore`
/// wherever the claim is about what is stored (a second store over the same container reads the
/// value back). A `ScriptedWorklogStore` is used only to fail a save or count one.
///
/// NAMED RESIDUALS:
/// - R-TOGGLE: the section's `Toggle` is not an `NSButton` on this host (`HostedToggleBridging`), so a
///   real click on the rendered checkbox cannot be driven here. The Toggle's `Binding` is driven
///   instead (`overtimeBinding`), which proves what the binding does, not that the Toggle is bound to
///   it. That the Toggle's label reads `WorklogSectionView.overtimeToggleLabel` is likewise not
///   observable (a `Text` is drawn, not hosted).
/// - R-ORDER: that the section renders AFTER Notifications & Sound (and not before it) is not
///   observable headlessly; only that it renders at all is (a taller window).
@MainActor
@Suite("WorklogSettingsModel and section (AC-15, AC-16)", .timeLimit(.minutes(2)))
struct WorklogSettingsTests {

    private func scriptedCoordinator(_ worklog: ScriptedWorklogStore = ScriptedWorklogStore()) -> SessionPersistenceCoordinator {
        SessionPersistenceCoordinator(store: SpySessionStoring(), worklogStore: worklog, clock: TestClock())
    }

    private func realCoordinator(_ container: ModelContainer) -> SessionPersistenceCoordinator {
        SessionPersistenceCoordinator(
            store: SpySessionStoring(), worklogStore: WorklogStore(container: container), clock: TestClock())
    }

    // MARK: Model

    @Test("the model starts on true, the default, before anything has been read")
    func startsTrue() {
        let model = WorklogSettingsModel(coordinator: scriptedCoordinator())
        #expect(model.overtimeCountsAsFocus == true)
    }

    @Test("refresh reflects a stored false, and a stored true again")
    func refreshReflectsTheStoredValue() async throws {
        let container = try makeWorklogTestContainer()
        let model = WorklogSettingsModel(coordinator: realCoordinator(container))
        try await WorklogStore(container: container).saveOvertimeCountsAsFocus(false)

        await model.refresh()
        #expect(model.overtimeCountsAsFocus == false)

        try await WorklogStore(container: container).saveOvertimeCountsAsFocus(true)
        await model.refresh()
        #expect(model.overtimeCountsAsFocus == true)
    }

    @Test("setting false saves it, the model follows, and a second store over the same container reads false (AC-15)")
    func settingFalseIsSaved() async throws {
        let container = try makeWorklogTestContainer()
        let model = WorklogSettingsModel(coordinator: realCoordinator(container))

        await model.setOvertimeCountsAsFocus(false)

        #expect(model.overtimeCountsAsFocus == false)
        #expect(try await WorklogStore(container: container).loadOvertimeCountsAsFocus() == false)
    }

    @Test("a failed save leaves the model on the value it had, counts the failure and raises the existing notice (AC-16)")
    func failedSaveKeepsTheOldValue() async {
        let worklog = ScriptedWorklogStore()
        worklog.saveError = WorklogTestFailure()
        let coordinator = scriptedCoordinator(worklog)
        let model = WorklogSettingsModel(coordinator: coordinator)

        await model.setOvertimeCountsAsFocus(false)

        #expect(worklog.saveCalls == 1, "sanity: the failure came from the store call")
        #expect(model.overtimeCountsAsFocus == true, "the toggle must return to the stored value, not show the unsaved one")
        #expect(coordinator.consecutiveEnrichmentWriteFailures == 1)
        #expect(coordinator.pendingNotice == .enrichmentWriteFailure)
    }

    @Test("a failed save from a stored false keeps false")
    func failedSaveKeepsFalse() async throws {
        let worklog = ScriptedWorklogStore()
        worklog.preference = false
        let model = WorklogSettingsModel(coordinator: scriptedCoordinator(worklog))
        await model.refresh()
        try #require(model.overtimeCountsAsFocus == false)
        worklog.saveError = WorklogTestFailure()

        await model.setOvertimeCountsAsFocus(true)

        #expect(model.overtimeCountsAsFocus == false)
        #expect(worklog.preference == false, "the stored value is unchanged too")
    }

    @Test("a refresh whose preference read fails keeps the value the model already shows, not the default true")
    func failedRefreshKeepsTheShownValue() async {
        let worklog = ScriptedWorklogStore()
        let model = WorklogSettingsModel(coordinator: scriptedCoordinator(worklog))
        await model.setOvertimeCountsAsFocus(false)
        #expect(model.overtimeCountsAsFocus == false, "sanity: the successful save did not reach the model")
        worklog.loadError = WorklogTestFailure()

        await model.refresh()

        #expect(model.overtimeCountsAsFocus == false, "a failed read must not flip the toggle to the default")
    }

    /// Review round 2: `failedRefreshKeepsTheShownValue` covers a model that already knows the
    /// value. Before the first successful read there is no shown value to keep — only the
    /// placeholder `true` — so the toggle must not be offered as if it were the stored choice.
    @Test("until the stored value has been read the toggle is disabled; a failed first read leaves it disabled, a later successful one enables it")
    func toggleIsDisabledUntilTheValueIsKnown() async {
        let worklog = ScriptedWorklogStore()
        worklog.preference = false
        let model = WorklogSettingsModel(coordinator: scriptedCoordinator(worklog))
        let section = WorklogSectionView(model: model)
        #expect(model.isKnown == false)
        #expect(section.isToggleDisabled)

        worklog.loadError = WorklogTestFailure()
        await model.refresh()
        #expect(model.isKnown == false, "a failed read is not knowledge of the stored value")
        #expect(section.isToggleDisabled)

        worklog.loadError = nil
        await model.refresh()
        #expect(model.isKnown)
        #expect(model.overtimeCountsAsFocus == false)
        #expect(section.isToggleDisabled == false)
    }

    @Test("a successful save makes the value known; a failed one does not")
    func saveMakesTheValueKnown() async {
        let failing = ScriptedWorklogStore()
        failing.saveError = WorklogTestFailure()
        let unsaved = WorklogSettingsModel(coordinator: scriptedCoordinator(failing))
        await unsaved.setOvertimeCountsAsFocus(false)
        #expect(unsaved.isKnown == false)

        let saved = WorklogSettingsModel(coordinator: scriptedCoordinator())
        await saved.setOvertimeCountsAsFocus(false)
        #expect(saved.isKnown)
    }

    @Test("on a non-durable store the model keeps the old value and nothing is written (AC-16)")
    func nonDurableStoreKeepsTheOldValue() async {
        let worklog = ScriptedWorklogStore()
        let coordinator = scriptedCoordinator(worklog)
        coordinator.markStoreNotDurable()
        let model = WorklogSettingsModel(coordinator: coordinator)

        await model.setOvertimeCountsAsFocus(false)

        #expect(model.overtimeCountsAsFocus == true)
        #expect(worklog.saveCalls == 0)
        #expect(coordinator.consecutiveEnrichmentWriteFailures == 1)
    }

    // MARK: Binding

    @Test("overtimeBinding reads the model's value")
    func bindingGetFollowsTheModel() async {
        let worklog = ScriptedWorklogStore()
        worklog.preference = false
        let model = WorklogSettingsModel(coordinator: scriptedCoordinator(worklog))
        let section = WorklogSectionView(model: model)
        #expect(section.overtimeBinding.wrappedValue == true)

        await model.refresh()

        #expect(section.overtimeBinding.wrappedValue == false)
    }

    @Test("setting overtimeBinding starts the save: it is saved and the model follows (R-TOGGLE: this drives the binding, not the rendered Toggle)")
    func bindingSetSaves() async throws {
        let container = try makeWorklogTestContainer()
        let model = WorklogSettingsModel(coordinator: realCoordinator(container))
        let section = WorklogSectionView(model: model)

        section.overtimeBinding.wrappedValue = false

        #expect(await eventually { model.overtimeCountsAsFocus == false }, "the binding's set never reached the model")
        #expect(try await WorklogStore(container: container).loadOvertimeCountsAsFocus() == false)
    }

    @Test("the section's strings are the specified ones")
    func sectionStrings() {
        #expect(WorklogSectionView.heading == "Worklog")
        #expect(WorklogSectionView.overtimeToggleLabel == "Count overtime as focus time")
    }

    // MARK: Follow-through into a visible Today view

    @Test("a successful save advances storeRevision by one; a failed one does not")
    func storeRevisionAdvancesOnASuccessfulSave() async {
        let worklog = ScriptedWorklogStore()
        let coordinator = scriptedCoordinator(worklog)
        let model = WorklogSettingsModel(coordinator: coordinator)
        let before = coordinator.storeRevision

        await model.setOvertimeCountsAsFocus(false)
        #expect(coordinator.storeRevision == before + 1, "a visible Today view follows only if the revision moves")

        worklog.saveError = WorklogTestFailure()
        await model.setOvertimeCountsAsFocus(true)
        #expect(coordinator.storeRevision == before + 1, "a save that did not land changes nothing a view could show")
    }

    @Test("a Today view that is showing switches its summary to 'not included' after the setting is saved false (AC-15, end to end)")
    func visibleTodayViewFollowsTheSetting() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        try #require(await rig.showAndWaitForLoad())
        defer { rig.model.hide() }
        try #require(rig.model.state.loadedDay?.summary.overtimeCountsAsFocus == true, "sanity: starts as included")
        let model = WorklogSettingsModel(coordinator: rig.coordinator)

        await model.setOvertimeCountsAsFocus(false)

        let followed = await eventually { rig.model.state.loadedDay?.summary.overtimeCountsAsFocus == false }
        #expect(followed, "the open Today view never picked up the saved setting")
        let summary = try #require(rig.model.state.loadedDay?.summary)
        #expect(summary.focusMinutes == 112, "focus time is the sum of the focus portions with the setting off")
        #expect(TodayView.summaryRows(for: summary).last == "Overtime: 10m (not included in focus time)")
    }

    // MARK: Hosted settings window and launch wiring

    private func storedRhythm() -> AppSettings {
        AppSettings(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: true, autoStartEnabled: false)
    }

    private func settingsHeight(
        notificationSoundModel: NotificationSoundSettingsModel? = nil, worklogModel: WorklogSettingsModel? = nil
    ) -> CGFloat {
        let stored = storedRhythm()
        let hosting = NSHostingView(rootView: SettingsView(
            settingsController: SettingsController(loaded: stored), sessionController: SessionController(clock: TestClock()),
            storedRhythmAtLaunch: stored, notificationSoundModel: notificationSoundModel, worklogModel: worklogModel))
        hosting.layout()
        return hosting.fittingSize.height
    }

    @Test("SettingsView renders the Worklog section only when given a worklogModel: the window is taller with one")
    func settingsViewRendersTheSection() {
        let without = settingsHeight()
        let with = settingsHeight(worklogModel: WorklogSettingsModel(coordinator: scriptedCoordinator()))
        #expect(with > without, "the section must actually render when a model is supplied")
    }

    @Test("the Worklog section adds height on top of the Notifications & Sound section (R-ORDER: not where)")
    func settingsViewRendersTheSectionBesideNotifications() {
        let soundModel = NotificationSoundSettingsModel.forTesting(enrichmentStore: FakeMuteEnrichmentStoring())
        let soundOnly = settingsHeight(notificationSoundModel: soundModel)
        let both = settingsHeight(
            notificationSoundModel: soundModel, worklogModel: WorklogSettingsModel(coordinator: scriptedCoordinator()))
        #expect(both > soundOnly)
    }

    @Test("wirePersistence builds the worklog settings model, and the settings window's onWillShow refreshes it from the store (AC-15)")
    func settingsWindowRefreshesTheWorklogModel() async throws {
        let worklogContainer = try makeWorklogTestContainer()
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let coordinator = AppComposition.makePersistence(
            controller: controller, store: SpySessionStoring(), settingsStore: nil,
            enrichmentStore: NoOpSessionEnrichmentStoring(),
            worklogStore: WorklogStore(container: worklogContainer), localDataResetter: UnavailableLocalDataResetter(), clock: TestClock(), storeIsDurable: true)
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar, store: SpySessionStoring(),
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            coordinator: coordinator, notePromptBoundaryStore: FakeNotePromptBoundaryStoring())
        #expect(wiring.worklogSettingsModel.overtimeCountsAsFocus == true, "sanity: starts on the default")

        // Written through a separate store, bypassing the coordinator, so only a real read can notice.
        try await WorklogStore(container: worklogContainer).saveOvertimeCountsAsFocus(false)
        #expect(wiring.worklogSettingsModel.overtimeCountsAsFocus == true, "sanity: nothing has refreshed it yet")

        defer { wiring.settingsWindowController.window?.close() }
        wiring.settingsWindowController.show()

        #expect(
            await eventually { wiring.worklogSettingsModel.overtimeCountsAsFocus == false },
            "opening the settings window must refresh the Worklog model through the wired onWillShow hook")
    }
}
