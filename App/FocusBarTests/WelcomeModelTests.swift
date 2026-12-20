import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// first-run-onboarding T4 (ADR-0003; spec AC-01, AC-02, AC-03, AC-11, AC-12): the welcome's
/// opening snapshot, and Start / Skip applied through the settings window's own owners, writing
/// only what changed against the snapshot.
@MainActor
@Suite("WelcomeModel — snapshot, Start and Skip (first-run-onboarding T4)", .serialized)
struct WelcomeModelTests {

    // MARK: The opening snapshot (AC-01)

    @Test("on a first launch the welcome opens on Deep Work, Dock off, open at login off, shortcuts on")
    func firstLaunchSnapshot() async {
        let rig = await WelcomeRig()
        let model = rig.openWelcome()
        #expect(model.opening == WelcomeChoices(
            preset: .deepWork, showsDockIcon: false, opensAtLogin: false, usesGlobalShortcuts: true))
        #expect(model.choices == model.opening, "the choices start as the snapshot")
    }

    @Test("open at login opens as macOS reports it; waiting for approval counts as on", arguments: [
        (LoginItemState.off, false), (.on, true), (.approvalNeeded, true),
    ])
    func loginSnapshot(_ pair: (LoginItemState, Bool)) async {
        let rig = await WelcomeRig(login: pair.0)
        let model = rig.openWelcome()
        #expect(model.opening.opensAtLogin == pair.1)
        #expect(model.openingLoginState == pair.0, "the row can name approval needed as such")
    }

    @Test("a rhythm that matches no preset opens with no preset selected")
    func customRhythmSelectsNoPreset() async {
        let custom = AppSettings.mvpDefaults(focusDuration: .seconds(37 * 60))
        let rig = await WelcomeRig(storedRhythm: custom)
        #expect(rig.openWelcome().opening.preset == nil)
    }

    // MARK: Start (AC-02)

    @Test("Start with nothing changed writes nothing and ends as started, everything in effect")
    func unchangedStartWritesNothing() async {
        let rig = await WelcomeRig()
        let before = await rig.writes()
        let model = rig.openWelcome()
        await model.start()
        #expect(await rig.writes() == before)
        #expect(rig.endings == [.started(WelcomeStartOutcome())])
        #expect(WelcomeStartOutcome().everythingTookEffect)
    }

    @Test("a changed preset commits its four numbers through the settings commit, keeping the toggles")
    func presetIsCommitted() async {
        // Non-default toggles, so "kept" is distinguishable from "reset to the defaults".
        let stored = AppSettings(
            focusDuration: RhythmPreset.deepWork.focusDuration,
            shortBreakDuration: RhythmPreset.deepWork.shortBreakDuration,
            longBreakDuration: RhythmPreset.deepWork.longBreakDuration,
            focusesBeforeLongBreak: RhythmPreset.deepWork.focusesBeforeLongBreak,
            overtimeEnabled: false, autoStartEnabled: true)
        let rig = await WelcomeRig(storedRhythm: stored)
        let model = rig.openWelcome()
        model.choices.preset = .classic
        await model.start()

        let expected = RhythmPreset.classic.applied(to: stored)
        #expect(await rig.savedSettings() == [expected])
        #expect(rig.session.lastAppliedSettings == expected, "in effect on the engine, under next-segment application")
        #expect(rig.settingsController.stagedSettings == expected, "a settings window opened afterwards shows it")
        #expect(rig.form.focusText == "25")
        #expect(rig.endings == [.started(WelcomeStartOutcome())])
    }

    @Test("a changed Dock icon is saved and applied before Start returns")
    func dockIsApplied() async {
        let rig = await WelcomeRig()
        let model = rig.openWelcome()
        model.choices.showsDockIcon = true
        await model.start()
        #expect(rig.preferences.showsDockIcon)
        #expect(rig.presentation.applied == [.regular])
        #expect(rig.appChrome.dockIconVisible, "the settings window's own model shows it")
        #expect(await rig.savedSettings().isEmpty)
    }

    @Test("shortcuts turned off are saved and both combinations released; the settings section shows off")
    func shortcutsAreReleased() async {
        let rig = await WelcomeRig()
        #expect(rig.shortcutsRig.registrar.held == Set(GlobalShortcut.allCases), "precondition: claimed at launch")
        let model = rig.openWelcome()
        model.choices.usesGlobalShortcuts = false
        await model.start()
        #expect(rig.shortcutsRig.registrar.held.isEmpty)
        #expect(rig.preferences.globalShortcutsEnabled == false)
        #expect(rig.shortcuts.isOn == false, "AC-11: the same setting the settings window shows")
    }

    // MARK: Skip (AC-03)

    @Test("Skip applies nothing, whatever was changed in the welcome")
    func skipAppliesNothing() async {
        let rig = await WelcomeRig()
        let before = await rig.writes()
        let model = rig.openWelcome()
        model.choices = WelcomeChoices(preset: .sprint, showsDockIcon: true, opensAtLogin: true, usesGlobalShortcuts: false)
        model.skip()
        #expect(await rig.writes() == before)
        #expect((rig.notifications as? FakeWelcomeNotifications)?.requests == 0, "macOS is asked for nothing")
        #expect(rig.endings == [.skipped])
        #expect(rig.session.lastAppliedSettings?.focusDuration == RhythmPreset.deepWork.focusDuration)
    }

    @Test("the welcome ends once: Start then Skip, or Skip then Start, reports one ending and applies at most once")
    func endsOnce() async {
        let rig = await WelcomeRig()
        let started = rig.openWelcome()
        started.choices.showsDockIcon = true
        await started.start()
        started.skip()
        await started.start()
        #expect(rig.endings.count == 1)
        #expect(rig.presentation.applied.count == 1)

        let rig2 = await WelcomeRig()
        let skipped = rig2.openWelcome()
        skipped.choices.showsDockIcon = true
        skipped.skip()
        await skipped.start()
        #expect(rig2.endings == [.skipped])
        #expect(rig2.presentation.applied.isEmpty)
    }

    // MARK: The settings window open at the same time (AC-12)

    @Test("a Dock icon turned on in the settings window stays on when Start changes something else")
    func settingsWindowChangeIsKept() async {
        let rig = await WelcomeRig()
        let model = rig.openWelcome()
        rig.appChrome.setDockIconVisible(true)          // in the settings window, meanwhile
        model.choices.preset = .sprint
        await model.start()
        #expect(rig.preferences.showsDockIcon)
        #expect(rig.preferences.writes.filter { $0 == FocusBarPreferenceKeys.showsDockIcon }.count == 1,
                "only the settings window wrote it; Start never writes back a value it did not change")
        #expect(model.choices.showsDockIcon == false, "the welcome does not follow the settings window")
    }

    @Test("the welcome's own change wins over the settings window's for the same choice")
    func welcomeChangeWinsForTheSameChoice() async {
        let rig = await WelcomeRig()
        let model = rig.openWelcome()
        rig.shortcuts.setOn(false)                       // in the settings window, meanwhile
        model.choices.usesGlobalShortcuts = false        // the same choice, in the welcome
        rig.shortcuts.setOn(true)                        // changed back in the window before Start
        await model.start()
        #expect(rig.shortcuts.isOn == false)
        #expect(rig.shortcutsRig.registrar.held.isEmpty)
    }

    @Test("a rhythm saved in the settings window is kept when the welcome's preset is untouched")
    func savedRhythmIsKept() async {
        let rig = await WelcomeRig()
        let model = rig.openWelcome()
        rig.form.selectPreset(.classic)
        await rig.settingsController.commitOnClose()     // the window closed, saving Classic
        model.choices.showsDockIcon = true
        await model.start()
        #expect(await rig.savedSettings().count == 1, "only the window's own save")
        #expect(rig.session.lastAppliedSettings?.focusDuration == RhythmPreset.classic.focusDuration)
    }

    @Test("a preset changed in the welcome replaces unsaved rhythm edits in the open settings window")
    func presetReplacesUnsavedEdits() async {
        let rig = await WelcomeRig()
        let model = rig.openWelcome()
        rig.form.focusText = "37"
        rig.form.commitFocusText()                       // staged in the window, not saved
        model.choices.preset = .sprint
        await model.start()
        #expect(rig.settingsController.focusDuration == RhythmPreset.sprint.focusDuration)
        #expect(rig.form.focusText == "15", "the window shows the preset")
        await rig.settingsController.commitOnClose()     // the window's later save keeps the preset
        #expect(await rig.savedSettings().last?.focusDuration == RhythmPreset.sprint.focusDuration)
    }

    @Test("without a preset change, unsaved rhythm edits stay for the settings window to save")
    func unsavedEditsStayWithoutAPresetChange() async {
        let rig = await WelcomeRig()
        let model = rig.openWelcome()
        rig.form.focusText = "37"
        rig.form.commitFocusText()
        model.choices.showsDockIcon = true
        await model.start()
        #expect(rig.settingsController.focusDuration == .seconds(37 * 60))
        #expect(await rig.savedSettings().isEmpty)
    }
}
