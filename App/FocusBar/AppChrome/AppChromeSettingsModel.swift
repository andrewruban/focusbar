import Foundation
import Observation

/// The App section of the settings window: the menu-bar format, the Dock icon and open at login
/// (app-chrome-settings US-01–US-03).
///
/// The two presentation choices are the Engineer's and live in the preferences domain (ADR-0001);
/// each change is written, applied and announced before the setter returns. Open at login is
/// macOS's: the model holds only the last reading and the last failure message, and both are
/// replaced on every refresh, so it never shows a remembered state (ADR-0005). Building the model
/// asks macOS nothing — the settings window refreshes it on every showing, and the popover never
/// does (spec §6: opening the popover makes 0 login-service queries).
@MainActor
@Observable
final class AppChromeSettingsModel {

    private(set) var format: MenuBarTitleFormat
    private(set) var dockIconVisible: Bool
    /// The last reading of macOS's login-item state. `.off` until the first refresh; the section is
    /// never shown before one, because the window refreshes as it is shown.
    private(set) var loginItemState: LoginItemState = .off
    /// Plain-language words for the last change macOS did not accept (spec AC-03), or `nil`.
    /// Approval needed is not a failure and has no message here: the state itself carries it
    /// (spec AC-02).
    private(set) var loginItemMessage: String?

    /// Called after a format change with the new format — the menu bar re-draws from it
    /// (`MenuBarController.titleFormat`). Wired by the composition.
    @ObservationIgnored var onFormatChange: ((MenuBarTitleFormat) -> Void)?
    /// Called after the Dock presentation changed. The composition brings the settings window back
    /// to the front here: switching the activation policy can hand focus to another app, and the
    /// Engineer made the change from that window (spec AC-05, ADR-0006).
    @ObservationIgnored var onDockIconChange: (() -> Void)?

    @ObservationIgnored private let preferences: any AppChromePreferenceStoring
    @ObservationIgnored private let loginItem: any LoginItemControlling
    @ObservationIgnored private let presentation: any PresentationApplying

    static let registerRefusedMessage =
        "macOS did not turn on open at login. The setting shows what macOS reports."
    static let unregisterRefusedMessage =
        "macOS did not turn off open at login. The setting shows what macOS reports."

    init(preferences: any AppChromePreferenceStoring,
         loginItem: any LoginItemControlling,
         presentation: any PresentationApplying) {
        self.preferences = preferences
        self.loginItem = loginItem
        self.presentation = presentation
        format = preferences.menuBarTitleFormat
        dockIconVisible = preferences.showsDockIcon
    }

    /// Re-reads open at login from macOS and drops the last message. Called on every showing of the
    /// settings window (spec CONTEXT, "Showing the settings window"; AC-04).
    func refreshLoginItem() {
        loginItemState = loginItem.state()
        loginItemMessage = nil
    }

    /// Asks macOS to turn open at login on or off, then shows what macOS reports — whether or not it
    /// accepted. A refusal adds the message and changes nothing else (spec AC-03).
    func setOpenAtLogin(_ on: Bool) {
        var refused = false
        do {
            if on { try loginItem.register() } else { try loginItem.unregister() }
        } catch {
            refused = true
        }
        refreshLoginItem()
        if refused {
            loginItemMessage = on ? Self.registerRefusedMessage : Self.unregisterRefusedMessage
        }
    }

    /// Puts a refusal macOS gave elsewhere on the open-at-login row. The welcome's Start asks macOS
    /// itself, then opens the settings window for a choice that did not take effect — whose showing
    /// re-reads the login item and so drops the message (`refreshLoginItem()`); this puts the words
    /// back once the window is open (first-run-onboarding spec §1, AC-02).
    func presentLoginItemMessage(_ message: String) {
        loginItemMessage = message
    }

    func openLoginItemsSettings() {
        loginItem.openLoginItemsSettings()
    }

    /// Remembers the choice, applies the presentation — in effect before this returns — and
    /// announces it (spec AC-05). A running session is not touched.
    func setDockIconVisible(_ visible: Bool) {
        preferences.showsDockIcon = visible
        dockIconVisible = visible
        presentation.apply(AppPresentation(showsDockIcon: visible))
        onDockIconChange?()
    }

    /// Remembers the format and hands it to the menu bar (spec AC-07).
    func setFormat(_ newFormat: MenuBarTitleFormat) {
        preferences.menuBarTitleFormat = newFormat
        format = newFormat
        onFormatChange?(newFormat)
    }

    /// The reset's re-seed for this model (ADR-0004), called after the preferences were cleared:
    /// reloads the two choices — now their defaults — and re-applies them, so the Dock icon goes and
    /// the menu bar returns to icon and time at once. Open at login is not touched here: the reset
    /// turns it off as its last step and refreshes this model then (ADR-0003).
    ///
    /// When the Dock icon was shown, its removal is announced like the Engineer's own switch: the
    /// reset is confirmed from the settings window, and the policy change can hand focus to another
    /// app, leaving the window — and the reset's outcome alert on it — behind (review 2026-12-19,
    /// finding 6). Not announced when nothing changed, so a reset with the icon already off does not
    /// pull the window forward.
    func resetToFirstLaunch() {
        let wasVisible = dockIconVisible
        format = preferences.menuBarTitleFormat
        dockIconVisible = preferences.showsDockIcon
        presentation.apply(AppPresentation(showsDockIcon: dockIconVisible))
        onFormatChange?(format)
        if wasVisible != dockIconVisible { onDockIconChange?() }
    }
}
