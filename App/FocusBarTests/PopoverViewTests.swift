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
    func storedDurationActionStartsMatchingFocus() throws {
        let controller = SessionController(clock: TestClock())
        let stored = AppSettings(
            focusDuration: .seconds(3000), shortBreakDuration: .seconds(600),
            longBreakDuration: .seconds(1800), focusesBeforeLongBreak: 3,
            overtimeEnabled: true, autoStartEnabled: false
        )
        controller.applyCommittedSettings(stored, isLaunchSeed: true)
        let popover = PopoverView(controller: controller)
        let picker = popover.focusPicker

        // Drives the action the primary button calls, `model.startQuickPick(storedFocusDuration)`,
        // on the model `FocusPickerView.init` built around the popover's own `onStart` — not the
        // button itself. The picker's `.bordered`/`.borderedProminent` buttons do not bridge to an
        // `NSButton` in this host (measured, review round 9: the idle popover renders none), unlike
        // the settings form's `.borderless` preset buttons, which round 14 made clickable
        // (`SettingsViewTests.presetActionRealHostedButtonClickAdoptsThePreset`).
        picker.model.startQuickPick(try #require(picker.storedFocusDuration))

        #expect(controller.state == .focus(remaining: .seconds(3000)))
    }

    /// AC-01's title, from the picker's model through to the running focus (review round 7, R7-F3;
    /// round 9, R9-F9). Two hops in a row could each drop it with the full bundle green: the
    /// popover's `onStart` closure passing `title: nil` to `controller.start` (mutation B01, round
    /// 7), and a picker button wrapping `onStart` as `{ d, _ in onStart(d, nil) }` (mutation CPv,
    /// round 8). This test used to call `focusPicker.onStart` directly with the title the picker
    /// "would pass", so it saw the first hop only. The model now captures `onStart` in
    /// `FocusPickerView.init` and the buttons call parameterless actions, so typing into the model
    /// the view built and starting through it covers model → view initializer → popover closure →
    /// controller — every hop that can see the title.
    @Test("a title typed into the popover's picker reaches the running focus (AC-01, R7-F3, R9-F9)")
    func popoverStartActionCarriesTheTitle() {
        let controller = SessionController(clock: TestClock())
        let picker = PopoverView(controller: controller).focusPicker

        picker.model.title = "write the report"
        picker.model.startQuickPick(.seconds(1500))

        #expect(controller.state == .focus(remaining: .seconds(1500)), "sanity: the start itself happened")
        #expect(
            controller.displayedIntent == "write the report",
            "the title typed into the picker must reach the running focus — nil here means the picker's model, FocusPickerView.init's construction of it, or PopoverView's onStart dropped it on the way to controller.start"
        )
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

    @Test("the injected enrichmentStore reaches the embedded focus picker, not the NoOp fallback (review F1 — AC-03 was dead-wired in production)")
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

    /// `persistenceAware` makes omitting an input at `wirePersistence`'s two swaps a compile error
    /// (review round 8, R8-F2), but its own body is one memberwise call — the one place an input
    /// could still be dropped silently. This pins that each one arrives.
    @Test("PopoverView.persistenceAware forwards every input it requires onto the view (review round 8, R8-F2)")
    func persistenceAwareForwardsEveryInput() async throws {
        let controller = SessionController(clock: TestClock())
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring())
        let notePrompt = NotePromptModel.forTesting(
            sessionStore: SpySessionStoring(), enrichmentStore: FakeNotePromptEnrichmentStoring(),
            boundaryStore: FakeNotePromptBoundaryStoring()
        )
        var opened = 0
        var quits = 0
        let popoverOpens = PopoverOpenSignal()

        let popover = PopoverView.persistenceAware(
            controller: controller, persistence: coordinator, notePrompt: notePrompt,
            enrichmentStore: StubEnrichmentStoring(), onOpenSettings: { opened += 1 }, onQuit: { quits += 1 },
            popoverOpens: popoverOpens,
            sides: PopoverSideModel(today: AppComposition.makeTodayModelForTesting(coordinator: coordinator)),
            shortcutHints: ShortcutHints(isActive: { _ in true }, combination: { _ in "⌃⌥⌘X" })
        )

        #expect(popover.persistence === coordinator)
        #expect(popover.shortcutHints?.hint(for: .pause) == "Global shortcut: ⌃⌥⌘X")
        #expect(popover.focusPicker.shortcutHints?.hint(for: .start) == "Global shortcut: ⌃⌥⌘X",
                "the picker's stored-length Start gets the popover's hints")
        #expect(popover.notePrompt === notePrompt)
        #expect(popover.focusPicker.enrichmentStore is StubEnrichmentStoring)
        // The picker's name reload is keyed on the signal's count (review round 19, R19-S1).
        #expect(popover.popoverOpens === popoverOpens)
        popoverOpens.bump()
        popoverOpens.bump()
        #expect(popover.focusPicker.namesReloadID == 2, "the picker must key its name reload on the signal's count")
        let onOpenSettings = try #require(popover.onOpenSettings)
        onOpenSettings()
        #expect(opened == 1)
        let onQuit = try #require(popover.onQuit, "the factory must forward the quit action")
        onQuit()
        #expect(quits == 1)
        #expect(opened == 1, "quitting must not be the settings action")
    }

    /// review round 2, R2-F7 — closed the render gap for `SuggestionListView` in isolation
    /// (`SuggestionListViewTests.rendersTallerWhenNamesArePresent`) and for `FocusPickerModel.suggestions`
    /// computing correctly (`FocusPickerAutocompleteTests`), but nothing joined the two THROUGH the
    /// real render site: the condition in `FocusPickerView.body` that shows `SuggestionListView`
    /// (since review round 20 also gated on the reload id; cited by symbol, not quoted — review round
    /// 21, R21-Q1), or the `.task` (since review round 19, `.task(id:)`) that
    /// calls `model.loadRecentTaskNames(from:forReloadID:)` in the first place, could be deleted and every other test stayed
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

    /// Proves the binding ROUND-TRIPS, which is what round 3's version did not (review round 4,
    /// R4-F6). That version set `noteField.stringValue` itself, invoked its OWN `onSubmit` closure,
    /// then asserted the value it had just written — reading back an `NSTextField` nothing else had
    /// touched. Round 4 measured the consequence: severing the field binding to `.constant("")` AND
    /// deleting the whole Save button left it green.
    ///
    /// The lever here is the 200-character cap in `NotePromptView.body`'s `.onChange(of: text)`,
    /// which WRITES BACK through the binding. Typing 250 characters and observing the rendered field
    /// come back holding exactly 200 is only possible if the typed text reached SwiftUI's `@State`
    /// and SwiftUI's correction reached AppKit — i.e. the join the old test never exercised. With
    /// `text: .constant("")` the field would still read 250.
    @Test("the hosted note field is genuinely bound to the view's own state — the 200-char cap writes back through it")
    func hostedNoteFieldIsGenuinelyBound() throws {
        let session = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "deep-work block")
        let hostingView = NSHostingView(rootView: NotePromptView(
            session: session, onSubmit: { _ in }, onSkip: {}
        ))
        hostingView.layout()

        let noteField = try #require(
            findAllTextFields(in: hostingView).first { $0.placeholderString == "What did you work on?" },
            "sanity: the real hosted note field must be findable in the rendered tree"
        )

        let overlong = String(repeating: "x", count: 250)
        noteField.stringValue = overlong
        noteField.delegate?.controlTextDidChange?(
            Notification(name: NSControl.textDidChangeNotification, object: noteField)
        )
        hostingView.layout()

        #expect(
            noteField.stringValue.count == NotePromptModel.maxNoteLength,
            "the rendered field must come back holding exactly \(NotePromptModel.maxNoteLength) characters — that correction happens in the view's @State and can only reach AppKit through a live two-way binding, so a severed binding (or a deleted cap) fails here"
        )
    }

    // DELETED (review round 5, R5-F4): `typedTextSurvivesAFailedSave`.
    //
    // It supplied `onSubmit` itself, invoked `onSubmit(noteField.stringValue)` itself, then asserted
    // `submittedTexts` — a value it had just written. Round 4 (R4-F6) identified that shape and its
    // resolution was explicit: if the Save action cannot be clicked headlessly, DELETE the test and
    // record the gap honestly rather than ship one that pins nothing. It was kept instead, and round
    // 5 measured the consequence: deleting `NotePromptView`'s entire `Button("Save")` left the FULL
    // app bundle green.
    //
    // Its one non-tautological assertion — that the rendered field still holds the typed text — is
    // subsumed by `hostedNoteFieldIsGenuinelyBound` above, which severing the binding does turn red.
    //
    // The gap this leaves is real and is recorded in `sad.md` §11: the Save button's wiring to
    // `onSubmit` is covered by NO test, because `.borderedProminent` does not bridge to a
    // discoverable `NSButton` headlessly (only the `.borderless` Skip does). If a future SwiftUI
    // release makes it discoverable, `findAllButtons(in:)` on this view will return 2 instead of 1 —
    // at which point click the real Save button and close the debt.

    /// The other half of AC-12's "type up to 200 characters OR skip it in one action" — round 6,
    /// R6-F7 (§11's debt named only Save; Skip and `PopoverView`'s own `onSubmit`/`onSkip` closures
    /// were pinned by nothing, so deleting Skip, or swapping the two closures at the `PopoverView`
    /// call site, shipped green). Drives a REAL `performClick(nil)` on the hosted button, the same
    /// technique `SettingsViewTests` uses, not a bare closure invocation. Also arms the debt's own
    /// exit condition: `findAllButtons` returning exactly 1 here is what makes Save's absence
    /// legible rather than a silent miscount.
    @Test("the hosted Skip button is genuinely wired to onSkip — a real performClick, not a closure invoked by the test itself")
    func hostedSkipButtonInvokesOnSkip() throws {
        let session = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "deep-work block")
        var skipped = false
        let hostingView = NSHostingView(rootView: NotePromptView(
            session: session, onSubmit: { _ in }, onSkip: { skipped = true }
        ))
        hostingView.layout()

        let buttons = findAllButtons(in: hostingView)
        #expect(buttons.count == 1, "sanity, and the debt's own exit condition (sad.md §11): only Skip bridges to a discoverable NSButton — 2 here means Save started bridging too and the debt can be closed")
        // `#require`, not `buttons[0]` (review round 7, R7-F8): with Skip deleted, indexing an empty
        // array after the non-fatal `#expect` above crashed the test HOST — executed, the launch's
        // summary read "0 tests … passed" and every other result from that launch was lost.
        let skip = try #require(buttons.first)
        skip.performClick(nil)

        #expect(skipped, "the rendered Skip button must actually invoke the onSkip closure it was given, not merely exist")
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

    /// The pixels of a running focus's popover, drawn in an offscreen window at a fixed size.
    private func renderedPixels(intent: String, size: NSSize) throws -> Data {
        let controller = SessionController(clock: TestClock())
        controller.start(focusDuration: .seconds(1500), title: intent)
        let view = NSHostingView(rootView: PopoverView(controller: controller))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = view
        view.frame = NSRect(origin: .zero, size: size)
        view.layoutSubtreeIfNeeded()
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds), "sanity: the hosting view can cache its display")
        view.cacheDisplay(in: view.bounds, to: rep)
        let bytes = try #require(rep.bitmapData, "sanity: the cached display has pixel data")
        return Data(bytes: bytes, count: rep.bytesPerRow * rep.pixelsHigh)
    }

    /// The intent's TEXT, not just its line (review round 11, R11-F2). The two tests above compare
    /// heights, and an empty `.headline` `Text` keeps its line height, so rendering
    /// `Text("")` in place of the intent in `ControlsView.body` (mutation CV-noIntentText) passed the
    /// full bundle — a blank line where the name should be. Two different names of equal length, at
    /// one fixed size, must draw different pixels; two renders of the same name must draw identical
    /// ones, or the difference would prove nothing.
    @Test("a running focus's intent draws its own text — different names draw different pixels, the same name the same (AC-01, review round 11 R11-F2)")
    func displayedIntentDrawsItsText() throws {
        let sizing = SessionController(clock: TestClock())
        sizing.start(focusDuration: .seconds(1500), title: "deep-work block")
        let sizingView = NSHostingView(rootView: PopoverView(controller: sizing))
        sizingView.layout()
        let size = sizingView.fittingSize

        let first = try renderedPixels(intent: "deep-work block", size: size)
        let again = try renderedPixels(intent: "deep-work block", size: size)
        let other = try renderedPixels(intent: "write the specs", size: size)

        try #require(first == again, "sanity: the same popover must render identically twice — otherwise a difference below proves nothing")
        try #require(first.contains { $0 != first.first }, "sanity: the popover must render something, not a uniform bitmap")
        #expect(first != other, "two different intents must draw different pixels — identical output means the intent's text is not drawn")

        // Through its LAST character, not only its first glyph (review round 12, R12-F3): the pair
        // above differs at its first character, so drawing only `prefix(1)` (mutation CV-firstChar),
        // or a frame that tail-truncates the name to about "de…" (CV-narrowFrame), still differed and
        // passed. This shows the name's end is drawn, not that every character is: dropping its first
        // character, or head/middle truncation, still passes (review round 13 — AC-01 names no
        // truncation mode, and no edit short of those mutants produces one).
        let lastCharacterChanged = try renderedPixels(intent: "deep-work blocs", size: size)
        #expect(first != lastCharacterChanged, "names differing only in their LAST character must draw differently — identical output means the name's end is not drawn (e.g. tail-truncated or only its first glyph)")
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
        let notePromptModel = NotePromptModel.forTesting(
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
        let notePromptModel = NotePromptModel.forTesting(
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

    /// `PopoverView.body`'s `NotePromptView(session:onSubmit:onSkip:)` call was pinned by nothing
    /// (review round 6, R6-F7): no test constructed `PopoverView` itself with a pending prompt and
    /// drove a REAL click through it — only `NotePromptModel.skip()` directly, or `NotePromptView`'s
    /// own `onSkip` as a bare closure (`hostedSkipButtonInvokesOnSkip` above). Deleting the whole
    /// `if let notePrompt, let session = notePrompt.pendingSession { NotePromptView(...) }` block,
    /// or wiring `onSkip` to a no-op, both left the gate green until this. (`onSkip`'s own type,
    /// `() -> Void`, has no access to the typed note text, so this cannot additionally distinguish
    /// `skip()` from a same-call-site `submit("")` — those two are genuinely behaviourally identical
    /// for an untyped note; NOT claiming otherwise here, unlike an earlier draft of this test.)
    @Test("clicking the popover's real hosted Skip button reaches the note-prompt model and clears the pending slot (AC-12, review round 6 R6-F7)")
    func hostedSkipButtonThroughPopoverViewReachesTheModel() async throws {
        let controller = SessionController(clock: TestClock())
        let sessionStore = SpySessionStoring()
        let session = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "deep work")
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [session], hadDamagedRecords: false))
        let enrichmentStore = FakeNotePromptEnrichmentStoring()
        let notePromptModel = NotePromptModel.forTesting(
            sessionStore: sessionStore, enrichmentStore: enrichmentStore,
            boundaryStore: FakeNotePromptBoundaryStoring()
        )
        await notePromptModel.refresh()
        #expect(notePromptModel.pendingSession?.id == session.id, "sanity")

        let hostingView = NSHostingView(rootView: PopoverView(controller: controller, notePrompt: notePromptModel))
        hostingView.layout()

        // Corrected (review round 7, R7-F7): this used to filter on `$0.title.isEmpty` — a no-op,
        // since `findAllButtons`' own doc says no SwiftUI button sets AppKit's `.title` — and claim
        // the note prompt was "the only content on screen". It is not: the controller is idle, so
        // `PopoverView.body` renders `focusPicker` below the prompt too. What holds, and is
        // asserted, is that exactly one button in this whole tree bridges to a discoverable
        // `NSButton`: the picker's buttons do not, for the same bridging limit `sad.md` §11 records
        // for Save. If that ever changes, this count moves and the test says so.
        let noteButtons = findAllButtons(in: hostingView)
        #expect(noteButtons.count == 1, "sanity: exactly one discoverable button in this tree — the note prompt's Skip. More means another control started bridging and this test can no longer tell which one it clicks")
        // `#require`, not `[0]` — see `hostedSkipButtonInvokesOnSkip` (R7-F8).
        let skip = try #require(noteButtons.first)
        skip.performClick(nil)

        await eventually { notePromptModel.pendingSession == nil }
        #expect(notePromptModel.pendingSession == nil, "clicking the rendered Skip button must reach the model and clear the pending slot — a deleted or no-op wiring would leave this stuck")

        let attached = await enrichmentStore.attachedNotes
        #expect(attached.first?.1 == nil, "sanity: a skip (as opposed to a submit) resolves with no note text")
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

/// The popover's way out of the app (fix record 2026-12-18-no-way-to-quit): FocusBar has no Dock
/// icon and no window, and its ⌘Q is a main-menu key equivalent that only reaches it while it is
/// the active app.
///
/// Which control is which is told by position, not by title — `findAllButtons`' doc says why a
/// hosted SwiftUI `Button` has no readable title here. The footer puts the quit control before the
/// settings one in render order.
@MainActor
@Suite("PopoverView — quit control (fix 2026-12-18-no-way-to-quit)")
struct PopoverViewQuitControlTests {

    private func hostedButtons(_ view: PopoverView) -> (buttons: [NSButton], window: NSWindow) {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 300, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        return (findAllButtons(in: host), window)
    }

    @Test("with the quit action wired, the popover hosts one control and a real click on it quits exactly once")
    func quitControlIsRenderedAndWired() throws {
        let controller = SessionController(clock: TestClock())
        var quits = 0

        let bare = hostedButtons(PopoverView(controller: controller))
        defer { bare.window.close() }
        try #require(bare.buttons.isEmpty, "sanity: the idle popover hosts no NSButton of its own on this host")

        let hosted = hostedButtons(PopoverView(controller: controller, onQuit: { quits += 1 }))
        defer { hosted.window.close() }
        let quit = try #require(hosted.buttons.first, "the quit control must render when its action is wired")
        #expect(hosted.buttons.count == 1)

        quit.performClick(nil)

        #expect(quits == 1)
    }

    @Test("with both footer actions wired, the first control quits and the last opens settings — neither does the other's job")
    func quitAndSettingsAreSeparateControls() throws {
        let controller = SessionController(clock: TestClock())
        var quits = 0
        var opened = 0

        let hosted = hostedButtons(PopoverView(controller: controller, onOpenSettings: { opened += 1 }, onQuit: { quits += 1 }))
        defer { hosted.window.close() }
        try #require(hosted.buttons.count == 2, "the footer must host both controls; got \(hosted.buttons.count)")

        hosted.buttons[0].performClick(nil)
        #expect(quits == 1)
        #expect(opened == 0, "the quit control must not open settings")

        hosted.buttons[1].performClick(nil)
        #expect(opened == 1)
        #expect(quits == 1, "the settings control must not quit")
    }

    @Test("the footer is one row: wiring quit beside settings adds no height")
    func quitSharesTheSettingsRow() {
        let controller = SessionController(clock: TestClock())
        func height(_ view: PopoverView) -> CGFloat {
            let host = NSHostingView(rootView: view)
            host.layout()
            return host.fittingSize.height
        }

        let settingsOnly = height(PopoverView(controller: controller, onOpenSettings: {}))
        let both = height(PopoverView(controller: controller, onOpenSettings: {}, onQuit: {}))
        let quitOnly = height(PopoverView(controller: controller, onQuit: {}))
        let neither = height(PopoverView(controller: controller))

        #expect(abs(both - settingsOnly) < 0.5)
        #expect(abs(quitOnly - settingsOnly) < 0.5, "the footer row is the same height whichever control it holds")
        #expect(quitOnly > neither, "with quit alone the footer row must still render")
    }
}
