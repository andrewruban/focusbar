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

    /// The optional task title. Capped on assignment so the bound holds however the field is
    /// driven — typing, paste, or a programmatic set. Assigning inside `didSet` does not re-enter
    /// it, so this settles in one pass.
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

    func commit(onStart: (Duration) -> Void) {
        switch FocusDurationValidator.validate(customMinutes) {
        case .valid(let duration):
            errorMessage = nil
            onStart(duration)
        case .invalid(let message):
            errorMessage = message
        }
    }

    /// A quick-pick starts a known-good preset immediately (no validation — a preset is always
    /// positive), but must still clear any stale AC-03 message left by a prior invalid custom entry
    /// so the running-focus popover never shows a lingering error.
    func startQuickPick(_ duration: Duration, onStart: (Duration) -> Void) {
        errorMessage = nil
        onStart(duration)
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

    @State private var model = FocusPickerModel()

    private let quickPicks: [Int] = [15, 25, 45, 60]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Start a focus")
                .font(.headline)

            if let storedFocusDuration {
                Button("Start (\(RhythmDurationValidator.minutesText(storedFocusDuration))m)") {
                    model.startQuickPick(storedFocusDuration) { onStart($0, model.titleOrNil) }
                }
                .buttonStyle(.borderedProminent)
            }

            HStack {
                ForEach(quickPicks, id: \.self) { minutes in
                    Button("\(minutes)m") {
                        model.startQuickPick(.seconds(Double(minutes) * 60)) { onStart($0, model.titleOrNil) }
                    }
                    .buttonStyle(.bordered)
                }
            }

            TextField("Task (optional)", text: $model.title)
                .textFieldStyle(.roundedBorder)

            HStack {
                TextField("Custom minutes", text: $model.customMinutes)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                Button("Start") { model.commit { onStart($0, model.titleOrNil) } }
                    .buttonStyle(.borderedProminent)
            }

            if let error = model.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(12)
    }
}
