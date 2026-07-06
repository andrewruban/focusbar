import SwiftUI
import FocusCore

/// The AC-03 input guard, isolated as a pure function so it is testable without any view. Accepts a
/// positive number of minutes (fractional allowed, e.g. `0.1` = 6 s); blocks empty / zero / negative
/// / non-numeric with the one plain-language message. Defence in depth: the engine also throws
/// `nonPositiveFocusDuration` (contract §2.1) — this is the friendlier first gate (sad §6 flow 3).
enum FocusDurationValidator {
    static let errorMessage = "a positive focus length is required"

    static func validate(_ text: String) -> ValidatedDuration {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let minutes = Double(trimmed), minutes > 0, minutes.isFinite else {
            return .invalid(errorMessage)
        }
        return .valid(.seconds(minutes * 60))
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
    var customMinutes: String = ""
    var errorMessage: String?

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

    /// Handed a validated positive duration + the optional title when the user commits a valid focus.
    let onStart: (Duration, String?) -> Void

    @State private var model = FocusPickerModel()
    @State private var title: String = ""

    private let quickPicks: [Int] = [15, 25, 45, 60]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Start a focus")
                .font(.headline)

            HStack {
                ForEach(quickPicks, id: \.self) { minutes in
                    Button("\(minutes)m") {
                        model.startQuickPick(.seconds(Double(minutes) * 60)) { onStart($0, titleOrNil) }
                    }
                    .buttonStyle(.bordered)
                }
            }

            TextField("Task (optional)", text: $title)
                .textFieldStyle(.roundedBorder)

            HStack {
                TextField("Custom minutes", text: $model.customMinutes)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                Button("Start") { model.commit { onStart($0, titleOrNil) } }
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

    private var titleOrNil: String? {
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }
}
