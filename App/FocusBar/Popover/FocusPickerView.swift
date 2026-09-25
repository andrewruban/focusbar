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

    /// The recent-task history, most-recent-first — loaded once via `loadRecentTaskNames(from:)`
    /// when the picker appears (T9, AC-03/AC-04). Empty until then, which is indistinguishable
    /// from "no history yet" — both correctly offer no suggestions.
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

    func loadRecentTaskNames(from store: any SessionEnrichmentStoring) async {
        recentTaskNames = (try? await store.recentTaskNames()) ?? []
    }

    /// Both start paths hand `onStart` the duration AND `titleOrNil` themselves (review round 8,
    /// R8-F3). `FocusPickerView.body`'s three buttons used to supply the title in their own
    /// closures, where replacing it with `nil` passed the full bundle — those buttons do not bridge
    /// to a clickable `NSButton` headlessly, so no test could press them. Supplied here, the title
    /// is pinned by `FocusPickerTests.commitHandsTheTitleToOnStart` /
    /// `quickPickHandsTheTitleToOnStart`, and the buttons forward `onStart` with no title to drop.
    func commit(onStart: (Duration, String?) -> Void) {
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
    func startQuickPick(_ duration: Duration, onStart: (Duration, String?) -> Void) {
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

    /// Handed a validated positive duration + the optional title when the user commits a valid focus.
    let onStart: (Duration, String?) -> Void

    /// Recent-task history source (T9, AC-03/AC-04) — the composition root (T14) supplies the real
    /// `SessionEnrichmentStore`, sharing the app's one physical `ModelContainer`. Defaults to a
    /// no-op so every existing `FocusPickerView(storedFocusDuration:onStart:)` call site (the
    /// session-persistence/settings-presets suites have dozens, and `PopoverView` itself predates
    /// this parameter) keeps compiling unchanged — the same pattern
    /// `SessionPersistenceCoordinator`'s optional `settingsStore`/`enrichmentStore` already use.
    var enrichmentStore: any SessionEnrichmentStoring = NoOpSessionEnrichmentStoring()

    @State private var model = FocusPickerModel()

    private let quickPicks: [Int] = [15, 25, 45, 60]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Start a focus")
                .font(.headline)

            if let storedFocusDuration {
                Button("Start (\(RhythmDurationValidator.minutesText(storedFocusDuration))m)") {
                    model.startQuickPick(storedFocusDuration, onStart: onStart)
                }
                .buttonStyle(.borderedProminent)
            }

            HStack {
                ForEach(quickPicks, id: \.self) { minutes in
                    Button("\(minutes)m") {
                        model.startQuickPick(.seconds(Double(minutes) * 60), onStart: onStart)
                    }
                    .buttonStyle(.bordered)
                }
            }

            TextField("Task (optional)", text: $model.title)
                .textFieldStyle(.roundedBorder)

            if !model.suggestions.isEmpty {
                SuggestionListView(names: model.suggestions, onSelect: model.selectSuggestion)
            }

            HStack {
                TextField("Custom minutes", text: $model.customMinutes)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                Button("Start") { model.commit(onStart: onStart) }
                    .buttonStyle(.borderedProminent)
            }

            if let error = model.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(12)
        .task { await model.loadRecentTaskNames(from: enrichmentStore) }
    }
}

/// The AC-03 suggestion list, extracted from `FocusPickerView.body` so it is directly testable with
/// a plain `[String]` — no async `.task` load, no opaque `@State private var model` to drive
/// (review round 2, R2-F7: this is F1's render gap one layer down — `PopoverViewTests` proved the
/// enrichment store reaches `FocusPickerView`, and `FocusPickerAutocompleteTests` proved
/// `FocusPickerModel.suggestions` computes correctly, but nothing joined the two: this exact
/// `if !model.suggestions.isEmpty { ... }` block, or the `.task` that loads the names, could be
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

/// The default `enrichmentStore` — never wired to any real storage. `FocusBarApp.wirePersistence`
/// (T14) passes the real `SessionEnrichmentStore` explicitly; a `FocusPickerView` built without
/// naming the parameter (every pre-T9 call site) simply offers no autocomplete suggestions, which
/// is the correct degraded behavior, not a crash.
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
