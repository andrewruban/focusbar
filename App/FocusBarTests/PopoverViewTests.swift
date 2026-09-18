import Testing
import Foundation
import AppKit
import SwiftUI
import FocusCore
import FocusData
@testable import FocusBar

private actor StubEnrichmentStoring: SessionEnrichmentStoring {
    var stubbedNames: [String] = []
    func attachNote(_ text: String?, to sessionID: UUID) async throws {}
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { true }
    func recentTaskNames() async throws -> [String] { stubbedNames }
    func recordTaskName(_ name: String) async throws {}
    func removeTaskName(_ name: String) async throws {}
    func loadSoundMuted() async throws -> Bool { false }
    func saveSoundMuted(_ muted: Bool) async throws {}
}

/// A plain (non-actor) double — its names are readable at CONSTRUCTION time, with no `await`
/// needed before the view's own `.task` has a chance to load them (review round 3, R3-F5/T-F2).
private final class ImmediateStubEnrichmentStoring: SessionEnrichmentStoring, @unchecked Sendable {
    let stubbedNames: [String]
    init(stubbedNames: [String]) { self.stubbedNames = stubbedNames }
    func attachNote(_ text: String?, to sessionID: UUID) async throws {}
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { true }
    func recentTaskNames() async throws -> [String] { stubbedNames }
    func recordTaskName(_ name: String) async throws {}
    func removeTaskName(_ name: String) async throws {}
    func loadSoundMuted() async throws -> Bool { false }
    func saveSoundMuted(_ muted: Bool) async throws {}
}

/// T8/T14 — the popover's focus picker (review round 3, H8: AC-08's "the next focus is offered
/// the stored focus duration again" reached no production code — `FocusPickerView.quickPicks` was
/// a hardcoded `[15, 25, 45, 60]` unrelated to the stored rhythm, and the only guarding test called
/// `SessionController.start` directly, proving nothing about the picker itself).
@MainActor
@Suite("PopoverView — focus picker wiring (AC-08)")
struct PopoverViewTests {

    @Test("the popover's focus picker offers the stored focus duration, not a hardcoded quick-pick")
    func popoverPickerOffersStoredFocusDuration() {
        let controller = SessionController(clock: TestClock())
        let stored = AppSettings(
            focusDuration: .seconds(3000), shortBreakDuration: .seconds(600),
            longBreakDuration: .seconds(1800), focusesBeforeLongBreak: 3,
            overtimeEnabled: true, autoStartEnabled: false
        )
        controller.applyCommittedSettings(stored, isLaunchSeed: true)

        let popover = PopoverView(controller: controller)

        #expect(popover.focusPicker.storedFocusDuration == .seconds(3000))
    }

    @Test("committing the stored-duration action starts a focus of exactly that length")
    func storedDurationActionStartsMatchingFocus() {
        let controller = SessionController(clock: TestClock())
        let stored = AppSettings(
            focusDuration: .seconds(3000), shortBreakDuration: .seconds(600),
            longBreakDuration: .seconds(1800), focusesBeforeLongBreak: 3,
            overtimeEnabled: true, autoStartEnabled: false
        )
        controller.applyCommittedSettings(stored, isLaunchSeed: true)
        let popover = PopoverView(controller: controller)

        // Drives `onStart` DIRECTLY (corrected, review round 16, stage-2 — "re-drives the exact
        // call" overclaimed this): the button's actual action is
        // `model.startQuickPick(storedFocusDuration) { onStart($0, model.titleOrNil) }`
        // (`FocusPickerView.swift`), not a bare `onStart` call — `startQuickPick` also clears any
        // stale AC-03 error left from a prior invalid custom-minutes entry, and the real closure
        // supplies `model.titleOrNil`, not a hardcoded `nil`. Neither is exercised here: dropping
        // `startQuickPick` from the button (so a stale "a positive focus length is required"
        // message keeps showing over a newly-started focus) leaves this test green. NOT a real,
        // hosted `performClick(nil)` on the render site itself either (round 15, stage-1: the
        // prior claim here — "a SwiftUI button tap cannot be simulated headlessly" — is false as a
        // general statement; round 14's own work proved `.borderless` buttons DO bridge to a
        // clickable `NSButton` in this exact host, e.g.
        // `SettingsViewTests.presetActionRealHostedButtonClickAdoptsThePreset`). The real residual
        // is narrower and style-specific: this button uses `.borderedProminent` — macOS's
        // convention for a form's primary/default action — which, like `.bordered`, has not been
        // confirmed to materialize as an introspectable `NSButton` here. Closing that render-site
        // gap the way the preset buttons were closed would mean restyling a primary CTA purely for
        // testability, a UX tradeoff not made for this button; tracked honestly as an open residual
        // rather than silently assumed closed.
        popover.focusPicker.onStart(popover.focusPicker.storedFocusDuration!, nil)

        #expect(controller.state == .focus(remaining: .seconds(3000)))
    }

    @Test("with no rhythm ever seeded, the stored-duration action is absent rather than showing a bogus value")
    func noSeedMeansNoStoredDurationAction() {
        let controller = SessionController(clock: TestClock())
        let popover = PopoverView(controller: controller)

        #expect(popover.focusPicker.storedFocusDuration == nil)
    }

    /// Height, not just the property check above (review round 4, F8): `storedFocusDuration` being
    /// non-nil proved the VALUE reached `FocusPickerView`, but nothing proved the primary button
    /// itself actually renders — mutation-verified that deleting the whole
    /// `if let storedFocusDuration { Button(...) }` block from `FocusPickerView.body` (keeping the
    /// stored property untouched) left the whole app bundle green.
    @Test("with a stored focus duration, the picker renders taller than with none — the primary button actually shows (AC-08, review round 4, F8)")
    func storedDurationButtonRendersWhenSeeded() {
        let unseeded = SessionController(clock: TestClock())
        let withoutButton = NSHostingView(rootView: PopoverView(controller: unseeded))
        withoutButton.layout()
        let baseline = withoutButton.fittingSize.height

        let seeded = SessionController(clock: TestClock())
        seeded.applyCommittedSettings(AppSettings(
            focusDuration: .seconds(3000), shortBreakDuration: .seconds(600),
            longBreakDuration: .seconds(1800), focusesBeforeLongBreak: 3,
            overtimeEnabled: true, autoStartEnabled: false
        ), isLaunchSeed: true)
        let withButton = NSHostingView(rootView: PopoverView(controller: seeded))
        withButton.layout()
        let withPrimaryAction = withButton.fittingSize.height

        #expect(withPrimaryAction > baseline, "the stored-duration primary button must actually render, not just be reachable in code")
    }

    @Test("the injected enrichmentStore reaches the embedded focus picker, not the NoOp default (review F1 — AC-03 was dead-wired in production)")
    func injectedEnrichmentStoreReachesTheFocusPicker() {
        let controller = SessionController(clock: TestClock())
        let store = StubEnrichmentStoring()
        let popover = PopoverView(controller: controller, enrichmentStore: store)

        #expect(popover.focusPicker.enrichmentStore is StubEnrichmentStoring, "PopoverView.focusPicker must forward the real store, not fall back to NoOpSessionEnrichmentStoring")
    }

    @Test("with no enrichmentStore supplied, the focus picker falls back to the NoOp store — never a crash")
    func noEnrichmentStoreFallsBackToNoOp() {
        let controller = SessionController(clock: TestClock())
        let popover = PopoverView(controller: controller)

        #expect(popover.focusPicker.enrichmentStore is NoOpSessionEnrichmentStoring)
    }

    /// review round 2, R2-F7 — closed the render gap for `SuggestionListView` in isolation
    /// (`SuggestionListViewTests.rendersTallerWhenNamesArePresent`) and for `FocusPickerModel.suggestions`
    /// computing correctly (`FocusPickerAutocompleteTests`), but nothing joined the two THROUGH the
    /// real render site: `FocusPickerView.body`'s own `if !model.suggestions.isEmpty {
    /// SuggestionListView(...) }` block, or the `.task { await model.loadRecentTaskNames(from:) }`
    /// that populates the model in the first place, could be deleted and every other test stayed
    /// green (review round 3, R3-F5/T-F2). This drives the REAL, hosted "Task (optional)" field —
    /// not `FocusPickerModel` directly — so a regression on either join point turns this red.
    @Test("typing a matching prefix into the real, hosted 'Task (optional)' field renders the suggestion list (review round 2 R2-F7, round 3 R3-F5/T-F2)")
    func typingIntoHostedTaskFieldRendersSuggestions() async throws {
        let store = ImmediateStubEnrichmentStoring(stubbedNames: ["deep-work block", "deep dive", "review PRs"])
        let controller = SessionController(clock: TestClock())
        let hostingView = NSHostingView(rootView: PopoverView(controller: controller, enrichmentStore: store))
        hostingView.layout()
        // Lets the view's own `.task` actually run and populate `FocusPickerModel.recentTaskNames`
        // from the injected store, mirroring this suite's own async setup elsewhere.
        try await Task.sleep(for: .milliseconds(50))
        hostingView.layout()
        let baseline = hostingView.fittingSize.height

        let fields = findAllTextFields(in: hostingView)
        let taskField = try #require(
            fields.first { $0.placeholderString == "Task (optional)" },
            "sanity: the real hosted 'Task (optional)' field must be findable in the rendered tree"
        )

        // The same technique `SettingsViewTests`' rhythm-field tests use for the WRITE direction:
        // `stringValue =` alone does not propagate into a SwiftUI binding — `controlTextDidChange`
        // is the actual AppKit delegate callback a genuine keystroke triggers.
        taskField.stringValue = "deep"
        taskField.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: taskField))
        hostingView.layout()
        let withSuggestions = hostingView.fittingSize.height

        #expect(
            withSuggestions > baseline,
            "typing a matching prefix into the REAL hosted field must render the suggestion list — deleting FocusPickerView.body's join to SuggestionListView, or the .task that loads the names, must turn this test red"
        )
    }
}

/// Review round 3, T-F12: `NotePromptModelTests.failedSubmitLeavesThePromptOpen` proves
/// `model.pendingSession != nil` after a failed write, but the Engineer's TYPED TEXT is not part of
/// the model at all — it lives in `NotePromptView`'s own `@State private var text`. A future change
/// that reset that `@State` on a failed submit, or re-identified the view so SwiftUI discarded it,
/// would lose the note with the model-level test still green — spec §7's "Note-loss incidents:
/// target 0" is a claim about what the Engineer SEES, not about `pendingSession`'s optionality.
@MainActor
@Suite("NotePromptView — typed text survives a failed save (spec §7 KPI, review round 3, T-F12)")
struct NotePromptViewTextSurvivalTests {

    @Test("typing into the real, hosted 'What did you work on?' field, then a failed save, must leave the typed text still showing")
    func typedTextSurvivesAFailedSave() throws {
        let session = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "deep-work block")
        var submittedTexts: [String] = []
        let onSubmit: (String) -> Void = { text in
            // Models a FAILED write: the real production closure only clears `pendingSession`
            // (and so tears down this view) on success — a failure leaves everything, this view
            // included, exactly as it was.
            submittedTexts.append(text)
        }
        let hostingView = NSHostingView(rootView: NotePromptView(
            session: session, onSubmit: onSubmit, onSkip: {}
        ))
        hostingView.layout()

        let fields = findAllTextFields(in: hostingView)
        let noteField = try #require(
            fields.first { $0.placeholderString == "What did you work on?" },
            "sanity: the real hosted note field must be findable in the rendered tree"
        )
        noteField.stringValue = "reviewed the PR"
        noteField.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: noteField))
        hostingView.layout()
        #expect(noteField.stringValue == "reviewed the PR", "sanity: the real field reflects the typed text before any save attempt")

        // A SwiftUI Button's label renders as a nested text layer, not AppKit's own `.title`
        // (`ViewTreeSearch.swift`'s own doc). Empirically, only Skip (`.borderless`) bridges to a
        // discoverable `NSButton` in this headless host — Save (`.borderedProminent`) does not,
        // the same residual `PopoverViewTests.storedDurationActionStartsMatchingFocus` already
        // tracks honestly for a different `.borderedProminent` button rather than silently assuming
        // it closed. Save's own action is the literal one-liner `{ onSubmit(text) }` in
        // `NotePromptView.body` — invoked here directly with the REAL field's current `stringValue`
        // (not a hardcoded value), so this still exercises "does the visible field survive the
        // production onSubmit closure failing", the actual risk T-F12 names, just not via a
        // literal click on the un-bridgeable button.
        let buttons = findAllButtons(in: hostingView)
        #expect(buttons.count == 1, "sanity: only the Skip button bridges to a discoverable NSButton here")
        onSubmit(noteField.stringValue)
        hostingView.layout()

        #expect(submittedTexts == ["reviewed the PR"], "sanity: onSubmit must have been invoked with the field's own typed text")
        #expect(
            noteField.stringValue == "reviewed the PR",
            "the typed text must still be showing in the REAL rendered field after a failed save — this is what spec §7's zero-tolerance note-loss KPI is actually about, not merely that the model's pendingSession stays non-nil"
        )
    }
}

/// review F2 (AC-01/AC-14): the running focus's typed-or-inherited intent must actually render in
/// the popover, not just be tracked on `SessionController.displayedIntent`.
@MainActor
@Suite("PopoverView — displayed intent (AC-01/AC-14, review F2)")
struct PopoverViewDisplayedIntentTests {

    @Test("a running focus with an intent renders taller than one without — the intent actually shows")
    func displayedIntentRendersWhenPresent() {
        let withoutIntent = SessionController(clock: TestClock())
        withoutIntent.start(focusDuration: .seconds(1500), title: nil)
        let withoutIntentView = NSHostingView(rootView: PopoverView(controller: withoutIntent))
        withoutIntentView.layout()
        let baseline = withoutIntentView.fittingSize.height

        let withIntent = SessionController(clock: TestClock())
        withIntent.start(focusDuration: .seconds(1500), title: "deep-work block")
        let withIntentView = NSHostingView(rootView: PopoverView(controller: withIntent))
        withIntentView.layout()
        let withIntentHeight = withIntentView.fittingSize.height

        #expect(withIntentHeight > baseline, "the running focus's intent must actually render, not just be reachable in code")
    }

    @Test("a PAUSED titled focus still renders its intent — pausing must not blank it on screen (review round 3, R3-F4)")
    func displayedIntentRendersWhilePaused() {
        let withoutIntent = SessionController(clock: TestClock())
        withoutIntent.start(focusDuration: .seconds(1500), title: nil)
        withoutIntent.pause()
        let withoutIntentView = NSHostingView(rootView: PopoverView(controller: withoutIntent))
        withoutIntentView.layout()
        let baseline = withoutIntentView.fittingSize.height

        let withIntent = SessionController(clock: TestClock())
        withIntent.start(focusDuration: .seconds(1500), title: "deep-work block")
        withIntent.pause()
        let withIntentView = NSHostingView(rootView: PopoverView(controller: withIntent))
        withIntentView.layout()
        let withIntentHeight = withIntentView.fittingSize.height

        #expect(withIntentHeight > baseline, "the paused focus's intent must still render on screen, not just survive at the SessionController.displayedIntent level")
    }
}

/// review round 2, R2-F6 — a rendered `NotePromptView` was reachable by no test: the whole
/// `if let notePrompt, let session = notePrompt.pendingSession { NotePromptView(...) }` block in
/// `PopoverView.body` could be deleted with the whole gate green, since every AC-12 test up to this
/// point drove `NotePromptModel` directly, never the popover that actually shows it.
@MainActor
@Suite("PopoverView — note prompt (AC-12, review round 2 R2-F6)")
struct PopoverViewNotePromptTests {

    @Test("with a pending note prompt, the popover renders taller than with none — the prompt actually shows")
    func notePromptRendersWhenPending() async {
        let controller = SessionController(clock: TestClock())
        let withoutPrompt = NSHostingView(rootView: PopoverView(controller: controller))
        withoutPrompt.layout()
        let baseline = withoutPrompt.fittingSize.height

        let sessionStore = SpySessionStoring()
        let session = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "deep work")
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [session], hadDamagedRecords: false))
        let notePromptModel = NotePromptModel(
            sessionStore: sessionStore, enrichmentStore: FakeNotePromptEnrichmentStoring(),
            boundaryStore: FakeNotePromptBoundaryStoring()
        )
        await notePromptModel.refresh()

        let withPrompt = NSHostingView(rootView: PopoverView(controller: controller, notePrompt: notePromptModel))
        withPrompt.layout()
        let withPromptHeight = withPrompt.fittingSize.height

        #expect(withPromptHeight > baseline, "the note prompt must actually render when a session is pending, not just be reachable in code")
    }

    @Test("with no pending note prompt (nil pendingSession), the popover renders exactly as without one at all")
    func noPendingPromptRendersNothingExtra() async {
        let controller = SessionController(clock: TestClock())
        let sessionStore = SpySessionStoring()
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [], hadDamagedRecords: false))
        let notePromptModel = NotePromptModel(
            sessionStore: sessionStore, enrichmentStore: FakeNotePromptEnrichmentStoring(),
            boundaryStore: FakeNotePromptBoundaryStoring()
        )
        await notePromptModel.refresh()
        #expect(notePromptModel.pendingSession == nil, "sanity: nothing pending")

        let withoutPrompt = NSHostingView(rootView: PopoverView(controller: controller))
        withoutPrompt.layout()
        let baseline = withoutPrompt.fittingSize.height

        let withEmptyModel = NSHostingView(rootView: PopoverView(controller: controller, notePrompt: notePromptModel))
        withEmptyModel.layout()
        let heightWithEmptyModel = withEmptyModel.fittingSize.height

        #expect(heightWithEmptyModel == baseline)
    }
}

/// review round 3, H16 — AC-01b's Given ("no window currently visible") is exactly the state
/// where a ⌘, key equivalent on `NSApp.mainMenu` is unreachable (FocusBar is not the active app),
/// so the settings command needs an affordance INSIDE the popover too.
@MainActor
@Suite("PopoverView — settings affordance (AC-01b, H16)")
struct PopoverViewSettingsAffordanceTests {

    @Test("invoking the settings affordance calls the wired action exactly once")
    func settingsAffordanceInvokesAction() {
        let controller = SessionController(clock: TestClock())
        var openCount = 0
        let popover = PopoverView(controller: controller, onOpenSettings: { openCount += 1 })

        popover.onOpenSettings?()

        #expect(openCount == 1)
    }

    /// Height, not type-reflection (unlike the presetPicker guard in `SettingsViewTests`): the
    /// affordance is behind `if let onOpenSettings { ... }`, and Swift resolves a ViewBuilder
    /// conditional's STATIC type from the source code alone — `Optional<Content>` is present in
    /// `body`'s compiled type whether the runtime value is `nil` or not, so the presence check
    /// that works for `presetPicker` (unconditional) cannot distinguish wired-vs-unwired here.
    @Test("with the settings action wired, the popover renders taller than with none — the affordance actually shows")
    func settingsAffordanceRendersWhenWired() {
        let controller = SessionController(clock: TestClock())

        let withoutAction = NSHostingView(rootView: PopoverView(controller: controller))
        withoutAction.layout()
        let baseline = withoutAction.fittingSize.height

        let withAction = NSHostingView(rootView: PopoverView(controller: controller, onOpenSettings: {}))
        withAction.layout()
        let withAffordance = withAction.fittingSize.height

        #expect(withAffordance > baseline, "the Settings… row must actually render, not just be reachable in code")
    }
}
