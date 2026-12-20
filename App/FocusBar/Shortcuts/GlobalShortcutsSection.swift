import Observation
import SwiftUI

/// The "Global shortcuts" section of the settings window (global-hotkeys US-04): one switch for
/// both shortcuts, each listed with its action, its combination and — while on — why it is
/// unavailable, if it is.
///
/// The switch lives in the preferences domain (ADR-0005), so a change is saved before the setter
/// returns and survives a quit with the window still open, and a launch whose history cannot be
/// opened neither blocks nor loses it (AC-12). It does not go through
/// `SessionPersistenceCoordinator`: it is not a store write.
@MainActor
@Observable
final class GlobalShortcutsSettingsModel {
    private(set) var isOn: Bool

    @ObservationIgnored private let preferences: any AppChromePreferenceStoring
    @ObservationIgnored private let shortcuts: GlobalShortcutController
    @ObservationIgnored private let labels: ShortcutLabels

    nonisolated static let heading = "Global shortcuts"
    nonisolated static let switchLabel = "Use global shortcuts"
    nonisolated static let explanation = "Control FocusBar from any app. Finish needs a second press within two seconds."
    nonisolated static let startPauseAction = "Start, pause or resume"
    nonisolated static let finishAction = "Finish the focus (press twice)"
    nonisolated static let refusedText = "Unavailable: another app or macOS may already be using this combination."
    nonisolated static let clashText = "Unavailable: macOS already uses this combination for one of its own shortcuts."
    nonisolated static let protectedTypingText =
        "Shortcuts may not work while another app protects typing, such as a password field or a "
            + "terminal's secure keyboard entry."

    struct Row: Equatable, Identifiable {
        let shortcut: GlobalShortcut
        let action: String
        let combination: String
        /// The reason it is unavailable, or `nil` — available, or the switch is off.
        let status: String?
        var id: GlobalShortcut { shortcut }
    }

    init(preferences: any AppChromePreferenceStoring, shortcuts: GlobalShortcutController, labels: ShortcutLabels) {
        self.preferences = preferences
        self.shortcuts = shortcuts
        self.labels = labels
        isOn = preferences.globalShortcutsEnabled
    }

    /// Applies the saved choice — claims both combinations if on. The composition calls this once
    /// the launch restore has finished (AC-09).
    func apply() {
        shortcuts.setEnabled(isOn)
    }

    /// Saves the choice, then claims or releases both combinations, before returning (AC-06).
    func setOn(_ on: Bool) {
        preferences.globalShortcutsEnabled = on
        isOn = on
        shortcuts.setEnabled(on)
    }

    /// Re-reads the switch and applies it — after a reset cleared the preferences (AC-11), when it
    /// reads as on again.
    func reloadFromPreferences() {
        isOn = preferences.globalShortcutsEnabled
        apply()
    }

    var rows: [Row] {
        GlobalShortcut.allCases.map { shortcut in
            Row(
                shortcut: shortcut,
                action: shortcut == .startPause ? Self.startPauseAction : Self.finishAction,
                combination: labels.combination(for: shortcut),
                status: status(for: shortcuts.availability(of: shortcut))
            )
        }
    }

    private func status(for availability: ShortcutAvailability?) -> String? {
        switch availability {
        case .none, .available: return nil
        case .refusedBySystem: return Self.refusedText
        case .clashesWithSystemShortcut: return Self.clashText
        }
    }
}

/// The section's view. Reuses the settings form's `Toggle`, caption and subheadline conventions
/// (`AppChromeSectionView`); every action goes through `GlobalShortcutsSettingsModel`, which is
/// where it is tested — a hosted checkbox is not a control a test can click on this host
/// (`HostedToggleBridging`).
struct GlobalShortcutsSectionView: View {
    let model: GlobalShortcutsSettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(GlobalShortcutsSettingsModel.heading)
                .font(.subheadline)
            Toggle(GlobalShortcutsSettingsModel.switchLabel, isOn: Binding(
                get: { model.isOn },
                set: { model.setOn($0) }
            ))
            Text(GlobalShortcutsSettingsModel.explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(model.rows) { row in
                VStack(alignment: .leading, spacing: 1) {
                    HStack {
                        Text(row.action)
                        Spacer()
                        Text(row.combination)
                            .monospaced()
                            .foregroundStyle(model.isOn ? .primary : .secondary)
                    }
                    if let status = row.status {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            Text(GlobalShortcutsSettingsModel.protectedTypingText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
