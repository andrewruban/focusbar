import Testing
import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// app-chrome-settings T11 — the reset sequence (ADR-0003, ADR-0004; spec AC-09 to AC-16): when it
/// refuses, what it asks, and what each outcome leaves behind. The stores are real and share one
/// container; the login item, the Dock presentation and the preferences domain are doubles, so no
/// test touches the test host's real login item, Dock icon or the developer's FocusBar preferences.
@MainActor
@Suite(.serialized) struct LocalDataResetTests {

    @MainActor
    final class Rig {
        let container: ModelContainer
        let clock = TestClock()
        let controller: SessionController
        let session: SessionStore
        let settings: SettingsStore
        let enrichment: SessionEnrichmentStore
        let resetter: ScriptedLocalDataResetter
        let coordinator: SessionPersistenceCoordinator
        let throwaway = ThrowawayAppChromePreferences()
        let loginItem: FakeLoginItem
        let presentation = RecordingPresentation()
        let appChrome: AppChromeSettingsModel
        let settingsController: SettingsController
        let form: SettingsFormModel
        let notePrompt: NotePromptModel
        let sound: NotificationSoundSettingsModel
        let worklog: WorklogSettingsModel
        let reset: LocalDataReset

        init(login: LoginItemState = .off, restored: Bool = true) async throws {
            throwawaySuite = throwaway.suiteName
            container = try makeWorklogTestContainer()
            controller = SessionController(clock: clock)
            session = SessionStore(container: container)
            settings = SettingsStore(container: container)
            enrichment = SessionEnrichmentStore(container: container)
            resetter = ScriptedLocalDataResetter(container: container)
            coordinator = SessionPersistenceCoordinator(
                store: session, settingsStore: settings, enrichmentStore: enrichment,
                worklogStore: WorklogStore(container: container), localDataResetter: resetter, clock: clock
            )
            coordinator.attach(to: controller)
            if restored { await coordinator.restore() }
            let loaded = await coordinator.loadSettingsAtLaunch()
            controller.applyCommittedSettings(loaded, isLaunchSeed: true)

            loginItem = FakeLoginItem(reporting: login)
            appChrome = AppChromeSettingsModel(
                preferences: throwaway.preferences, loginItem: loginItem, presentation: presentation)
            settingsController = SettingsController(loaded: loaded)
            settingsController.onCommit = AppComposition.settingsCommit(coordinator: coordinator, controller: controller)
            form = SettingsFormModel(controller: settingsController)
            notePrompt = NotePromptModel(
                sessionStore: session, enrichmentStore: enrichment, coordinator: coordinator,
                boundaryStore: throwaway.defaults)
            sound = NotificationSoundSettingsModel(
                enrichmentStore: enrichment, notificationCenter: FakeMuteNotificationCentering(),
                coordinator: coordinator)
            worklog = WorklogSettingsModel(coordinator: coordinator)
            let owners = LocalDataReset.FirstLaunchOwners(
                settingsController: settingsController, settingsForm: form,
                sound: sound, worklog: worklog, notePrompt: notePrompt, appChrome: appChrome, globalShortcuts: nil)
            reset = LocalDataReset(
                controller: controller, coordinator: coordinator,
                preferences: throwaway.preferences, owners: owners)
        }

        /// A completed, titled focus with a note: one session, one note, one recent name; the
        /// controller then rests before the short break, one focus into the cycle. A focus starts
        /// only from idle, so a controller already resting is stopped first.
        @discardableResult
        func recordOneFocus(title: String = "alpha", note: String? = "a note") async throws -> UUID {
            if controller.state != .idle { controller.cancel() }
            controller.start(focusDuration: .seconds(1), title: title)
            clock.advance(by: .seconds(2))
            _ = controller.tick()
            _ = controller.finishOvertime()
            await coordinator.drainPendingOperations()
            let id = try #require(try await session.loadHistory().sessions.last?.id)
            if let note { _ = await coordinator.attachNote(note, to: id) }
            return id
        }

        /// Changes every preference the App section owns and the stored rhythm.
        func changeEverySetting() async {
            appChrome.setDockIconVisible(true)
            appChrome.setFormat(.timeOnly)
            // The same preference `GlobalShortcutsSettingsModel.setOn(_:)` writes (its own tests
            // pin that); the reset rig wires no shortcut controller.
            throwaway.preferences.globalShortcutsEnabled = false
            // The welcome record (first-run-onboarding ADR-0002), as the welcome writes it on any
            // ending — so the reset is seen to clear it with the rest.
            throwaway.preferences.welcomeFinished = true
            settingsController.setFocusDuration(.seconds(37 * 60))
            await settingsController.commitOnClose()
            _ = await coordinator.saveSoundMuted(true)
            _ = await coordinator.saveOvertimeCountsAsFocus(false)
        }

        func counts() async throws -> LocalDataCounts { try await resetter.localDataCounts() }

        /// The throwaway domain's name, kept as a `String` because the deinit is nonisolated.
        private let throwawaySuite: String

        deinit { UserDefaults.standard.removePersistentDomain(forName: throwawaySuite) }
    }

    static let empty = LocalDataCounts(sessions: 0, notes: 0, recentTaskNames: 0)

    // MARK: Refusals before confirmation (AC-11, AC-14)

    @Test("a focus, overtime, a break and a paused segment are each refused before confirmation; rest and idle are not (AC-11)")
    func refusedWhileASessionIsInProgress() async throws {
        let rig = try await Rig()
        #expect(await rig.reset.request() == .confirm(Self.empty), "idle offers the reset, even with nothing recorded")

        rig.controller.start(focusDuration: .seconds(1), title: nil)
        #expect(await rig.reset.request() == .refused(.sessionInProgress), "focus")
        rig.controller.pause()
        #expect(await rig.reset.request() == .refused(.sessionInProgress), "paused")
        rig.controller.resume()
        rig.clock.advance(by: .seconds(2))
        _ = rig.controller.tick()
        #expect(TimerStateCase(rig.controller.state) == .overtime)
        #expect(await rig.reset.request() == .refused(.sessionInProgress), "overtime")
        _ = rig.controller.finishOvertime()
        #expect(TimerStateCase(rig.controller.state) == .awaitingNext)
        guard case .confirm = await rig.reset.request() else {
            Issue.record("resting between segments is not a session in progress"); return
        }
        rig.controller.startNext()
        #expect(TimerStateCase(rig.controller.state) == .breakRunning)
        #expect(await rig.reset.request() == .refused(.sessionInProgress), "break")
        #expect(await rig.resetter.removalCalls == 0)
    }

    @Test("unreachable stored data and an unfinished launch restore are refused before confirmation (AC-14)")
    func refusedWhenTheStoreCannotBeReached() async throws {
        let unrestored = try await Rig(restored: false)
        #expect(await unrestored.reset.request() == .refused(.restoreUnfinished))
        #expect(await unrestored.reset.confirm() == .refused(.restoreUnfinished))

        let rig = try await Rig()
        rig.coordinator.markStoreNotDurable()
        #expect(await rig.reset.request() == .refused(.storedDataUnreachable))
        #expect(await rig.reset.confirm() == .refused(.storedDataUnreachable))
        #expect(await rig.resetter.removalCalls == 0)
        #expect(await unrestored.resetter.removalCalls == 0)
        #expect(LocalDataReset.message(for: .storedDataUnreachable).contains("can't reach its stored data"))
        #expect(LocalDataReset.message(for: .storedDataUnreachable).contains("Quitting and opening FocusBar again"))
        #expect(LocalDataReset.message(for: .sessionInProgress).contains("Stop the session first"))
    }

    // MARK: Confirmation (AC-09, AC-10)

    @Test("the confirmation names each count and every setting, and asking changes nothing (AC-09, AC-10)")
    func confirmationCountsAndCancelChangesNothing() async throws {
        let rig = try await Rig()
        try await rig.recordOneFocus()
        await rig.changeEverySetting()

        let outcome = await rig.reset.request()
        #expect(outcome == .confirm(LocalDataCounts(sessions: 1, notes: 1, recentTaskNames: 1)))

        // Cancelling is not calling `confirm()`: nothing was removed or changed by asking.
        #expect(try await rig.counts() == LocalDataCounts(sessions: 1, notes: 1, recentTaskNames: 1))
        #expect(rig.throwaway.preferences.showsDockIcon)
        #expect(rig.throwaway.preferences.menuBarTitleFormat == .timeOnly)
        #expect(try await rig.settings.loadSettings()?.focusDuration == .seconds(37 * 60))
        #expect(await rig.resetter.removalCalls == 0)

        let zero = LocalDataReset.confirmationMessage(for: Self.empty)
        #expect(zero.contains("0 recorded sessions"))
        #expect(zero.contains("0 notes"))
        #expect(zero.contains("0 recent task names"))
        #expect(zero.contains("every setting"))
        #expect(zero.contains("cannot be undone"))
        #expect(LocalDataReset.confirmationMessage(for: LocalDataCounts(sessions: 1, notes: 1, recentTaskNames: 1))
            .contains("1 recorded session, 1 note and 1 recent task name"))
    }

    // MARK: Confirming (AC-09, AC-11)

    @Test("confirming empties the store and leaves FocusBar in its first-launch state without a relaunch (AC-09)")
    func confirmingReturnsToFirstLaunch() async throws {
        let rig = try await Rig(login: .on)
        try await rig.recordOneFocus()
        try await rig.recordOneFocus(title: "beta", note: nil)
        await rig.changeEverySetting()
        #expect(TimerStateCase(rig.controller.state) == .awaitingNext, "precondition: resting mid-cycle")
        #expect(rig.controller.snapshot().cycle.longBreakTally > 0, "precondition: a position in the cycle")

        #expect(await rig.reset.confirm() == .done)

        #expect(try await rig.counts() == Self.empty)
        #expect(rig.controller.state == .idle)
        #expect(rig.controller.snapshot().cycle.longBreakTally == 0, "a reset from rest clears the cycle position (AC-11)")
        #expect(try await rig.session.loadLiveSnapshot() == nil, "the return to idle is not written back")
        #expect(rig.controller.lastAppliedSettings == SessionPersistenceCoordinator.firstLaunchSettings)
        #expect(rig.settingsController.stagedSettings == SessionPersistenceCoordinator.firstLaunchSettings)
        #expect(rig.appChrome.dockIconVisible == false)
        #expect(rig.appChrome.format == .default)
        #expect(rig.presentation.applied.last == .agent)
        #expect(rig.loginItem.reportedState == .off)
        #expect(rig.appChrome.loginItemState == .off)
        #expect(rig.loginItem.unregisterCalls == 1)
        #expect(!rig.controller.isStartLatched)
        #expect(rig.coordinator.localDataResetHold == .none)
        #expect(!rig.reset.isResetting)

        rig.controller.start(focusDuration: .seconds(60), title: nil)
        #expect(TimerStateCase(rig.controller.state) == .focus, "sessions start again once the reset is done")
    }

    @Test("with open at login already off, the login item is read and left alone")
    func openAtLoginOffIsNotTouched() async throws {
        let rig = try await Rig(login: .off)
        #expect(await rig.reset.confirm() == .done)
        #expect(rig.loginItem.unregisterCalls == 0)
        #expect(rig.loginItem.stateQueries >= 1, "the state shown is what macOS reports")
    }

    // MARK: A session starting while the confirmation is open (AC-12)

    @Test("a session in progress at the moment of confirming is refused, and nothing is removed (AC-12)")
    func sessionStartedBeforeConfirmingRefuses() async throws {
        let rig = try await Rig(login: .on)
        try await rig.recordOneFocus()
        guard case .confirm = await rig.reset.request() else { Issue.record("expected a confirmation"); return }

        rig.controller.startNext()                     // e.g. auto-start or a notification action
        #expect(await rig.reset.confirm() == .refused(.sessionInProgress))
        #expect(try await rig.counts() == LocalDataCounts(sessions: 1, notes: 1, recentTaskNames: 1))
        #expect(await rig.resetter.removalCalls == 0)
        #expect(rig.loginItem.unregisterCalls == 0)
        #expect(!rig.controller.isStartLatched)
    }

    @Test("a session recorded while the confirmation was open is removed with everything else (AC-12)")
    func sessionRecordedMeanwhileIsRemoved() async throws {
        let rig = try await Rig()
        try await rig.recordOneFocus()
        #expect(await rig.reset.request() == .confirm(LocalDataCounts(sessions: 1, notes: 1, recentTaskNames: 1)))

        try await rig.recordOneFocus(title: "beta")    // recorded while the confirmation was open
        #expect(try await rig.counts() == LocalDataCounts(sessions: 2, notes: 2, recentTaskNames: 2))

        #expect(await rig.reset.confirm() == .done)
        #expect(try await rig.counts() == Self.empty)
    }

    @Test("from confirmation until the reset finishes no session can start, by any route (AC-12)")
    func noSessionStartsDuringTheReset() async throws {
        let rig = try await Rig()
        try await rig.recordOneFocus()
        await rig.resetter.armRemovalGate()
        let running = Task { @MainActor in await rig.reset.confirm() }
        #expect(await eventually { await rig.resetter.isRemovalHeld })
        #expect(rig.reset.isResetting)

        rig.controller.startNext()
        rig.controller.perform(.startNext)
        #expect(TimerStateCase(rig.controller.state) == .awaitingNext, "a start from rest is refused")
        #expect(await rig.reset.request() == .refused(.resetInProgress))
        #expect(await rig.reset.confirm() == .refused(.resetInProgress), "a second confirmation does not run")

        await rig.resetter.releaseRemoval()
        #expect(await running.value == .done)
        #expect(await rig.resetter.removalCalls == 1)
        rig.controller.start(focusDuration: .seconds(60), title: nil)
        #expect(TimerStateCase(rig.controller.state) == .focus)
    }

    @Test("a mute or worklog choice the reset held and discarded is not shown after it (AC-15; review 2026-12-19, finding 1)")
    func heldToggleIsNotShownAfterTheReset() async throws {
        let rig = try await Rig()
        await rig.sound.refresh()
        await rig.worklog.refresh()
        #expect(!rig.sound.soundMuted && rig.worklog.overtimeCountsAsFocus, "sanity: first-launch values")
        await rig.resetter.armRemovalGate()
        let running = Task { @MainActor in await rig.reset.confirm() }
        #expect(await eventually { await rig.resetter.isRemovalHeld })

        let muting = Task { @MainActor in await rig.sound.setSoundMuted(true) }
        let excluding = Task { @MainActor in await rig.worklog.setOvertimeCountsAsFocus(false) }
        #expect(await eventually { rig.coordinator.heldLocalDataResetWriteCount == 2 })
        await rig.resetter.releaseRemoval()
        #expect(await running.value == .done)
        await muting.value
        await excluding.value

        #expect(!rig.sound.soundMuted, "the store holds no mute choice, so the window must not show one")
        #expect(try await rig.enrichment.loadSoundMuted() == false)
        #expect(rig.worklog.overtimeCountsAsFocus, "the never-saved default, overtime counted")
    }

    // MARK: Quit during the reset (review 2026-12-19, finding 2)

    @Test("⌘Q during a reset answers only after the reset has finished, and the store stays empty")
    func quitWaitsForTheReset() async throws {
        let rig = try await Rig()
        try await rig.recordOneFocus()
        await rig.resetter.armRemovalGate()
        let running = Task { @MainActor in await rig.reset.confirm() }
        #expect(await eventually { await rig.resetter.isRemovalHeld })

        var replied = false
        let answer = AppComposition.terminate(coordinator: rig.coordinator, awaiting: nil) { _ in replied = true }
        #expect(answer == .terminateLater)
        try await Task.sleep(for: .milliseconds(200))
        #expect(!replied, "the quit waits while the store is being emptied")

        await rig.resetter.releaseRemoval()
        #expect(await running.value == .done)
        #expect(await eventually { replied })
        #expect(try await rig.counts() == Self.empty)
        #expect(try await rig.session.loadHistory().sessions.isEmpty)
        let snapshot = try await rig.session.loadLiveSnapshot()
        #expect(snapshot == nil || snapshot?.state == .idle, "only the reset's idle state may be saved at exit")
    }

    @Test("a quit whose wait for the reset times out writes no snapshot while the reset holds")
    func quitTimeoutWritesNothingWhileHeld() async throws {
        let rig = try await Rig()
        try await rig.recordOneFocus()
        let before = try await rig.session.loadLiveSnapshot()
        await rig.resetter.armRemovalGate()
        let running = Task { @MainActor in await rig.reset.confirm() }
        #expect(await eventually { await rig.resetter.isRemovalHeld })
        rig.controller.cancel()   // a change the hold suppresses

        var replied = false
        _ = AppComposition.terminate(
            coordinator: rig.coordinator, awaiting: nil, restoreTimeout: .milliseconds(50)
        ) { _ in replied = true }
        #expect(await eventually { replied }, "the quit is bounded")
        #expect(try await rig.session.loadLiveSnapshot() == before, "nothing written while held")

        await rig.resetter.releaseRemoval()
        #expect(await running.value == .done)
    }

    @Test("the exit flush between a successful removal and the reset's end writes no snapshot")
    func flushAfterRemovalWritesNothing() async throws {
        let rig = try await Rig()
        try await rig.recordOneFocus()
        rig.coordinator.beginLocalDataReset()
        try await rig.coordinator.removeAllLocalData()

        await rig.coordinator.flushBeforeExit()

        #expect(try await rig.session.loadLiveSnapshot() == nil, "the removed session is not written back")
        await rig.coordinator.endLocalDataReset(removed: true)
    }

    // MARK: Failure (AC-13)

    @Test("when the store cannot be emptied, every row, every setting and open at login are as they were (AC-13)")
    func failureChangesNothing() async throws {
        let rig = try await Rig(login: .on)
        try await rig.recordOneFocus()
        await rig.changeEverySetting()
        let storedRhythm = try await rig.settings.loadSettings()
        let applied = rig.controller.lastAppliedSettings
        let presentationsBefore = rig.presentation.applied.count
        await rig.resetter.setFailsRemoval(true)

        #expect(await rig.reset.confirm() == .failed)

        #expect(try await rig.counts() == LocalDataCounts(sessions: 1, notes: 1, recentTaskNames: 1))
        #expect(try await rig.settings.loadSettings() == storedRhythm)
        #expect(try await rig.enrichment.loadSoundMuted() == true)
        #expect(rig.throwaway.preferences.showsDockIcon)
        #expect(rig.throwaway.preferences.menuBarTitleFormat == .timeOnly)
        #expect(rig.appChrome.dockIconVisible && rig.appChrome.format == .timeOnly)
        #expect(rig.presentation.applied.count == presentationsBefore, "the Dock presentation was not re-applied")
        #expect(rig.controller.lastAppliedSettings == applied)
        #expect(TimerStateCase(rig.controller.state) == .awaitingNext, "the timer is left where it was")
        #expect(rig.loginItem.reportedState == .on)
        #expect(rig.loginItem.unregisterCalls == 0, "open at login is turned off only once the data is gone")
        #expect(!rig.controller.isStartLatched, "the latch is released")
        #expect(rig.coordinator.localDataResetHold == .none)
        #expect(!rig.reset.isResetting)
        #expect(LocalDataReset.failedMessage.contains("did not happen"))
        #expect(LocalDataReset.failedMessage.contains("unchanged"))

        rig.controller.startNext()
        #expect(TimerStateCase(rig.controller.state) == .breakRunning, "sessions start again after a failure")
    }

    // MARK: Open at login refused (AC-16)

    @Test("macOS refusing to turn open at login off leaves the reset standing, with its own message (AC-16)")
    func loginRefusalDoesNotUndoTheReset() async throws {
        let rig = try await Rig(login: .on)
        try await rig.recordOneFocus()
        rig.loginItem.refusesUnregister = true

        #expect(await rig.reset.confirm() == .doneButOpenAtLoginStillOn)

        #expect(try await rig.counts() == Self.empty)
        #expect(rig.controller.state == .idle)
        #expect(rig.appChrome.loginItemState == .on, "the setting shows what macOS reports")
        #expect(!rig.controller.isStartLatched)
        #expect(LocalDataReset.openAtLoginStillOnMessage.contains("still set to open at login"))
        #expect(LocalDataReset.openAtLoginStillOnMessage.contains("System Settings › General › Login Items"))
    }

    // MARK: An open settings window (AC-15)

    @Test("an open settings window shows the first-launch values at once; old edits are dropped, later edits kept (AC-15)")
    func openSettingsWindowAcrossTheReset() async throws {
        let rig = try await Rig()
        rig.settingsController.setFocusDuration(.seconds(41 * 60))   // staged, window still open
        rig.form.focusText = "41"

        #expect(await rig.reset.confirm() == .done)

        let deepWork = RhythmDurationValidator.minutesText(RhythmPreset.deepWork.focusDuration)
        #expect(rig.form.focusText == deepWork, "the window shows the default the moment the reset finishes")
        #expect(rig.settingsController.activeRhythm == .preset(.deepWork))

        rig.settingsController.setShortBreakDuration(.seconds(6 * 60))   // an edit after the reset
        await rig.settingsController.commitOnClose()
        let stored = try #require(try await rig.settings.loadSettings())
        #expect(stored.focusDuration == RhythmPreset.deepWork.focusDuration, "the old edit is not written back")
        #expect(stored.shortBreakDuration == .seconds(6 * 60), "an edit after the reset is kept on close")
    }
}
