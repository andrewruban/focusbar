import SwiftUI
import FocusCore
import FocusData

/// The AC-03 input guard, isolated as a pure function so it is testable without any view. Accepts a
/// positive number of minutes (fractional allowed, e.g. `0.1` = 6 s); blocks empty / zero / negative
/// / non-numeric with the one plain-language message. Defence in depth: the engine also throws
/// `nonPositiveFocusDuration` (contract §2.1) — this is the friendlier first gate (sad §6 flow 3).
enum FocusDurationValidator {
    static let errorMessage = "a positive focus length is required"

    /// Reuses `RhythmDurationValidator`'s overflow ceiling and message (review round 17, stage-2 —
    /// a real, reachable crash, mutation/coverage-confirmed): this validator's own `minutes * 60`
    /// conversion had NO overflow ceiling at all, despite this file's own doc above already
    /// calling `RhythmDurationValidator` (`Settings/RhythmValidation.swift`) a "mirror" of this
    /// one's shape. A large-enough input (e.g. `"1e20"` typed into the popover's "Custom minutes"
    /// field) overflows `Duration.seconds(_:)`'s internal `Int64` conversion and crashes the app
    /// outright — the EXACT defect `RhythmDurationValidator`'s ceiling (F11/F22) exists to prevent
    /// on the settings form's duration fields, left unguarded here the whole time. The message is
    /// shared rather than duplicated a third time, mirroring how `RhythmValidation.swift` already
    /// reads `SettingsStore.maxFiniteSeconds` directly instead of an independent literal, for the
    /// same drift reason.
    static func validate(_ text: String) -> ValidatedDuration {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let minutes = Double(trimmed), minutes > 0, minutes.isFinite else {
            return .invalid(errorMessage)
        }
        let seconds = minutes * 60
        guard seconds.isFinite, seconds < SettingsStore.maxFiniteSeconds else {
            return .invalid(RhythmDurationValidator.overflowErrorMessage)
        }
        return .valid(.seconds(seconds))
    }
}

/// The result of validating a custom focus length: a start-eligible duration, or the AC-03 message.
enum ValidatedDuration: Equatable {
    case valid(Duration)
    case invalid(String)
}

/// The testable seam behind the custom-minutes field: holds the field text + inline error and
/// commits at most one start on a valid value (AC-03 "issues no start" on a reject).
@MainActor
@Observable
final class FocusPickerModel {

    /// spec §6 — "Focus-title length: ≤ 200 characters, **enforced at input**; never truncated at
    /// save". Input is the only enforcement point: the store deliberately does not police length,
    /// because doing so turned a long title into a *lost* completed focus (review 2026-08-05, F01).
    static let maxTitleLength = 200

    var customMinutes: String = ""
    var errorMessage: String?

    /// The recent-task history, most-recent-first — loaded via `loadRecentTaskNames(from:forReloadID:)` when the
    /// picker appears and again on every popover open (T9, AC-03/AC-04; the reload is review round
    /// 19, R19-S1 — see `FocusPickerView.namesReloadID`). Empty until the first load, which is
    /// indistinguishable from "no history yet" — both correctly offer no suggestions.
    private(set) var recentTaskNames: [String] = []

    /// The optional task title. Capped on assignment so the bound holds however the field is
    /// driven — typing, paste, or a programmatic set.
    ///
    /// The capping assignment DOES re-enter this `didSet`, once (corrected, review round 8, R8-F6 —
    /// this used to say it "does not re-enter it, so this settles in one pass"). `@Observable`
    /// moves the observer onto the macro-generated backing storage, so the reassignment below goes
    /// back through the tracked setter; executed, a standalone `@Observable` class with this exact
    /// cap ran the observer twice for one over-long assignment (a plain class, once). It still
    /// settles: the second pass sees a title within the bound and does nothing. That depends on the
    /// cap actually reaching the bound — one that left the title over it would recurse without end,
    /// which is how review round 7's mutation B02 (`prefix(max + 1)`) crashed the test host.
    var title: String = "" {
        didSet {
            if title.count > Self.maxTitleLength {
                title = String(title.prefix(Self.maxTitleLength))
            }
        }
    }

    /// What actually reaches the engine: trimmed, with empty meaning "no title".
    var titleOrNil: String? {
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Up to 5 case-insensitive prefix matches from the recent-task history, most-recent-first —
    /// `recentTaskNames` is already most-recent-first, so filtering preserves that order (AC-03).
    /// Empty whenever the field itself is empty/untouched (AC-03: "nothing... until the Engineer
    /// has typed at least one character").
    var suggestions: [String] {
        let query = title.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return [] }
        let lowercasedQuery = query.lowercased()
        return Array(recentTaskNames.filter { $0.lowercased().hasPrefix(lowercasedQuery) }.prefix(5))
    }

    /// Fills the field with the EXACT suggested name (AC-03).
    func selectSuggestion(_ name: String) {
        title = name
    }

    /// The popover open (`FocusPickerView.namesReloadID`) the names were last loaded for — `nil`
    /// before the first load. The view offers suggestions only while this equals the current open
    /// (review round 20, R20-S1), so names loaded for an earlier open are never shown after a reopen.
    private(set) var loadedForReloadID: Int?

    /// Loads the names for popover open `reloadID`. A load cancelled before its read returns — which
    /// `.task(id:)` does to the previous open's load when the id changes — writes nothing: its names
    /// are older than the newer open's, and could hold one removed in between (review round 20,
    /// R20-T2; pinned by `FocusPickerAutocompleteTests.cancelledLoadNeverOverwritesANewerOne`).
    func loadRecentTaskNames(from store: any SessionEnrichmentStoring, forReloadID reloadID: Int) async {
        let names = (try? await store.recentTaskNames()) ?? []
        guard !Task.isCancelled else { return }
        recentTaskNames = names
        loadedForReloadID = reloadID
    }

    /// Where both start paths send the duration and the title. Held by the model, not passed in per
    /// call (review round 9, R9-F9), so `FocusPickerView.body` has no closure that ever sees the
    /// title. Round 8 (R8-F3) moved title supply into `commit` / `startQuickPick`, but each still
    /// took an `onStart` argument, and a button passing `{ d, _ in onStart(d, nil) }` instead of
    /// `onStart` passed the full bundle (mutation CPv) — those buttons do not bridge to a clickable
    /// `NSButton` headlessly (measured, round 9: the idle popover renders none), so no test can
    /// press them. Captured once here, the only place a title can be dropped is this model or one
    /// of the two places that construct it — `FocusPickerView.init`, and (today-worklog)
    /// `PopoverView.focusPicker`, which builds the draft `PopoverSideModel` keeps, the one the
    /// production popover shows. All are reachable without a click: `FocusPickerTests` drives the
    /// model, `PopoverViewTests.popoverStartActionCarriesTheTitle` drives the model the view built,
    /// and `PopoverTimerDraftTests` (`validCommitDiscardsTheDraft`,
    /// `quickPickThroughTheDraftCarriesTheTitle`) drives the draft through both start paths.
    private let onStart: (Duration, String?) -> Void

    init(onStart: @escaping (Duration, String?) -> Void) {
        self.onStart = onStart
    }

    /// Hands `onStart` the validated duration AND `titleOrNil` (review round 8, R8-F3). Pinned by
    /// `FocusPickerTests.commitHandsTheTitleToOnStart`.
    func commit() {
        switch FocusDurationValidator.validate(customMinutes) {
        case .valid(let duration):
            errorMessage = nil
            onStart(duration, titleOrNil)
        case .invalid(let message):
            errorMessage = message
        }
    }

    /// A quick-pick starts a known-good preset immediately (no validation — a preset is always
    /// positive), but must still clear any stale AC-03 message left by a prior invalid custom entry
    /// so the running-focus popover never shows a lingering error. Supplies the title like `commit`.
    func startQuickPick(_ duration: Duration) {
        errorMessage = nil
        onStart(duration, titleOrNil)
    }
}

/// The ephemeral focus-duration picker (spec §1¶3 / T7): quick-pick buttons + a custom-minutes
/// field with the inline AC-03 guard, plus an optional task title. The chosen length is not
/// persisted (Month 3). Reuses native SwiftUI primitives — no new design-system component.
struct FocusPickerView: View {

    /// The Engineer's stored rhythm's focus length (review round 3, H8) — AC-08's "the next focus
    /// is offered the stored focus duration again". `nil` only in the narrow window before launch
    /// ever seeds a rhythm (`SessionController.lastAppliedSettings` is `nil`); production always
    /// seeds it first (T14's `wirePersistence` guarantee), so the primary action is absent only in
    /// that theoretical gap, never in practice. Before this, the picker's `quickPicks` were a fixed
    /// `[15, 25, 45, 60]` unrelated to the stored rhythm — the stored focus length governed only
    /// engine-chained segments, never a focus the Engineer actually started from this picker.
    let storedFocusDuration: Duration?

    /// Recent-task history source (T9, AC-03/AC-04) — the composition root (T14) supplies the real
    /// `SessionEnrichmentStore`, sharing the app's one physical `ModelContainer`, through
    /// `PopoverView.focusPicker`, this view's only construction. Required, not defaulted (review
    /// round 9, R9-F9): it defaulted to `NoOpSessionEnrichmentStoring()` on the stated premise of
    /// "dozens" of call sites that did not name it; there was one, and it named it, so the default
    /// only let that argument be dropped silently.
    let enrichmentStore: any SessionEnrichmentStoring

    /// The names are reloaded whenever this changes (review round 19, R19-S1), and suggestions are
    /// offered only while the model's names were loaded for this value (round 20, R20-S1).
    /// `PopoverView` passes its `PopoverOpenSignal`'s count, which the pre-open hook bumps: the
    /// popover's hosted content outlives each open, so a plain `.task` is not relied on to reload
    /// the names (it is not a reliable open signal, per `MenuBarController.onWillShowPopover`'s doc
    /// — that it would keep a name removed in Settings suggested, against AC-05's "never appears in
    /// autocomplete again", is reasoned from that doc, not reproduced in the app; review round 20,
    /// R20-Q3). Pinned by `CompositionEnrichmentSurfaceTests.removedNameIsNoLongerSuggestedAfterTheNextPopoverOpen`.
    /// Not defaulted, so a construction that forgets it does not compile.
    let namesReloadID: Int

    /// The global shortcuts' hints (global-hotkeys AC-06). Only the stored-length Start carries
    /// one: it is the button the start/pause shortcut presses from idle.
    var shortcutHints: ShortcutHints? = nil

    /// The stored-length Start's help text and accessibility hint — what `body` applies.
    static func storedLengthStartHint(from hints: ShortcutHints?) -> String? {
        hints?.hint(for: .start)
    }

    /// Not `private` (review round 9, R9-F9): a test reads the model this view holds — built by
    /// `init`, or adopted from `PopoverSideModel.timerDraft(orMake:)` — and drives a start through it, which is the only headless route through the view's own wiring
    /// — its buttons cannot be clicked (see `FocusPickerModel.onStart`). Read outside an installed
    /// view, `@State` returns its initial value, which is this reference.
    @State var model: FocusPickerModel

    private let quickPicks: [Int] = [15, 25, 45, 60]

    /// `onStart` is handed a validated positive duration + the optional title when the user commits
    /// a valid focus. It goes straight into the model and is not stored on the view (review round 9,
    /// R9-F9), so `body` holds nothing that could drop the title.
    ///
    /// `@State` keeps the FIRST model across re-renders, so a later `onStart` passed by a
    /// re-evaluated parent is not adopted — the typed title and minutes survive a re-render only
    /// because of that. `PopoverView.focusPicker`'s closure captures its `controller`, the one
    /// `SessionController` for the popover's whole life, so every closure it passes is equivalent.
    ///
    /// `model`, when given, is adopted instead of building one: `PopoverView.focusPicker` passes
    /// the draft `PopoverSideModel` keeps, so a picker re-inserted after a visit to the Today side
    /// starts from what was typed. `onStart` is then already inside that model and the argument
    /// here is unused.
    init(
        storedFocusDuration: Duration?,
        onStart: @escaping (Duration, String?) -> Void,
        enrichmentStore: any SessionEnrichmentStoring,
        namesReloadID: Int,
        model: FocusPickerModel? = nil,
        shortcutHints: ShortcutHints? = nil
    ) {
        self.shortcutHints = shortcutHints
        self.storedFocusDuration = storedFocusDuration
        self.enrichmentStore = enrichmentStore
        self.namesReloadID = namesReloadID
        _model = State(initialValue: model ?? FocusPickerModel(onStart: onStart))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Start a focus")
                .font(.headline)

            if let storedFocusDuration {
                Button("Start (\(RhythmDurationValidator.minutesText(storedFocusDuration))m)") {
                    model.startQuickPick(storedFocusDuration)
                }
                .buttonStyle(.borderedProminent)
                .shortcutHint(Self.storedLengthStartHint(from: shortcutHints))
            }

            HStack {
                ForEach(quickPicks, id: \.self) { minutes in
                    Button("\(minutes)m") {
                        model.startQuickPick(.seconds(Double(minutes) * 60))
                    }
                    .buttonStyle(.bordered)
                }
            }

            TextField("Task (optional)", text: $model.title)
                .textFieldStyle(.roundedBorder)

            // Only names loaded for THIS open (review round 20, R20-S1): the reload below is an async
            // store read, and the popover shows straight after the pre-open hook bumps the id, so
            // without this the previous open's names — possibly one just removed in Settings (AC-05)
            // — rendered until the read landed. Until it does, nothing is offered.
            if model.loadedForReloadID == namesReloadID, !model.suggestions.isEmpty {
                SuggestionListView(names: model.suggestions, onSelect: model.selectSuggestion)
            }

            HStack {
                TextField("Custom minutes", text: $model.customMinutes)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                Button("Start") { model.commit() }
                    .buttonStyle(.borderedProminent)
            }

            if let error = model.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(12)
        .task(id: namesReloadID) { await model.loadRecentTaskNames(from: enrichmentStore, forReloadID: namesReloadID) }
    }
}

/// The AC-03 suggestion list, extracted from `FocusPickerView.body` so it is directly testable with
/// a plain `[String]` — no async `.task` load, and (when extracted) no `@State private var model`
/// a test could reach (review round 2, R2-F7: this is F1's render gap one layer down — `PopoverViewTests` proved the
/// enrichment store reaches `FocusPickerView`, and `FocusPickerAutocompleteTests` proved
/// `FocusPickerModel.suggestions` computes correctly, but nothing joined the two: the condition in
/// `FocusPickerView.body` that shows this list (since review round 20 also gated on the reload id —
/// cited by symbol, not quoted, review round 21, R21-Q1), or the `.task` that loads the names, could be
/// deleted with the whole gate green, silently returning autocomplete to "shows nothing when you
/// type" in the real app).
struct SuggestionListView: View {
    let names: [String]
    let onSelect: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(names, id: \.self) { suggestion in
                Button(suggestion) { onSelect(suggestion) }
                    .buttonStyle(.plain)
                    .font(.caption)
            }
        }
    }
}

/// An enrichment store wired to no real storage. In production it backs only the picker of a
/// persistence-unaware `PopoverView` — `makeMenuBar`'s placeholder, which `wirePersistence` replaces
/// with one over the real `SessionEnrichmentStore` — where it offers no autocomplete suggestions:
/// the correct degraded behaviour, not a crash. Tests pass it, by name, wherever a real store is
/// beside the point.
struct NoOpSessionEnrichmentStoring: SessionEnrichmentStoring {
    func attachNote(_ text: String?, to sessionID: UUID) async throws {}
    /// `true` — nothing here can ever store a note, so there is nothing to prompt for; `false`
    /// (review session-flow F10) left every session permanently "unresolved", producing a note
    /// prompt neither Save nor Skip could ever dismiss wherever this no-op is the resolved store.
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { true }
    func recentTaskNames() async throws -> [String] { [] }
    func recordTaskName(_ name: String) async throws {}
    func removeTaskName(_ name: String) async throws {}
    func loadSoundMuted() async throws -> Bool { false }
    func saveSoundMuted(_ muted: Bool) async throws {}
}
