import AppKit
import Observation
import FocusData

/// How the reset talks to the Engineer: one question and one message at a time. A seam so the
/// sequence of alerts is tested without showing a modal in the test host.
@MainActor
protocol ResetAlertPresenting: AnyObject {
    /// Shows the confirmation (spec AC-09) and answers `true` only if the Engineer chose Reset.
    func confirmReset(counts: LocalDataCounts) async -> Bool
    /// Shows an outcome or a refusal.
    func inform(title: String, message: String) async
}

/// The settings window's "Reset local data…" action: asks `LocalDataReset`, shows the confirmation
/// or the refusal, and after a confirmation shows the outcome (spec AC-09 to AC-16). It never
/// decides anything itself; every rule lives in `LocalDataReset`. Once a reset that ran has had its
/// outcome dismissed it calls `onResetDone` (first-run-onboarding AC-10), which brings the welcome
/// back.
@MainActor
@Observable
final class LocalDataResetPrompt {

    /// From the button's press until the last alert is dismissed — the button is disabled meanwhile,
    /// so a second press cannot stack a second confirmation.
    private(set) var isBusy = false

    @ObservationIgnored private let reset: LocalDataReset
    @ObservationIgnored private let alerts: any ResetAlertPresenting
    /// Called once per reset that ran — done, or done with open at login still on — after its
    /// message returns, so the welcome is never put up under that message; never for a refusal, a
    /// failure or a cancelled confirmation (`LocalDataResetPromptCallbackTests`). A required
    /// parameter, so a composition that forgets to bring the welcome back does not compile; not
    /// private, so a composition test can call what the wiring passed without showing the real
    /// alerts (`WelcomeCompositionTests.resetCallbackBringsAFreshWelcome`).
    @ObservationIgnored let onResetDone: @MainActor () -> Void

    static let notResetTitle = "Local data was not reset"
    static let resetTitle = "Local data was reset"
    static let doneMessage = "FocusBar is back to its first launch."

    init(reset: LocalDataReset, alerts: any ResetAlertPresenting, onResetDone: @escaping @MainActor () -> Void) {
        self.reset = reset
        self.alerts = alerts
        self.onResetDone = onResetDone
    }

    func run() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }

        let counts: LocalDataCounts
        switch await reset.request() {
        case .refused(let refusal):
            await alerts.inform(title: Self.notResetTitle, message: LocalDataReset.message(for: refusal))
            return
        case .confirm(let read):
            counts = read
        }
        // Cancelling, or closing the alert, ends here with nothing changed (spec AC-10).
        guard await alerts.confirmReset(counts: counts) else { return }

        switch await reset.confirm() {
        case .refused(let refusal):
            await alerts.inform(title: Self.notResetTitle, message: LocalDataReset.message(for: refusal))
        case .failed:
            await alerts.inform(title: Self.notResetTitle, message: LocalDataReset.failedMessage)
        case .done:
            await alerts.inform(title: Self.resetTitle, message: Self.doneMessage)
            onResetDone()
        case .doneButOpenAtLoginStillOn:
            await alerts.inform(title: Self.resetTitle, message: LocalDataReset.openAtLoginStillOnMessage)
            onResetDone()
        }
    }
}

/// The real alerts: `NSAlert`s, as a sheet on the settings window when it exists.
@MainActor
final class SystemResetAlerts: ResetAlertPresenting {

    private let window: () -> NSWindow?

    static let confirmTitle = "Reset local data?"
    static let cancelButtonTitle = "Cancel"
    static let resetButtonTitle = "Reset"

    init(window: @escaping () -> NSWindow?) {
        self.window = window
    }

    /// Cancel is the default button and takes Return; Reset gets no key equivalent, so no key alone
    /// confirms (spec AC-09). Cancel's Return is set explicitly: `NSAlert` gives a button titled
    /// "Cancel" Escape even when it is added first (measured by
    /// `AppChromeSectionTests.confirmationAlertDefaultsToCancel` before this line existed), which
    /// left Return with no button at all. A button holds one key equivalent, so Cancel giving up
    /// Escape for Return left Escape doing nothing (review 2026-12-19, finding 5); `show` restores it
    /// with a key monitor while the confirmation is up (`cancelsOnEscape`). Built here, separately
    /// from showing it, so a test can read the buttons without running a modal.
    static func makeConfirmationAlert(counts: LocalDataCounts) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = confirmTitle
        alert.informativeText = LocalDataReset.confirmationMessage(for: counts)
        let cancel = alert.addButton(withTitle: cancelButtonTitle)
        cancel.keyEquivalent = "\r"
        let reset = alert.addButton(withTitle: resetButtonTitle)
        reset.keyEquivalent = ""
        reset.hasDestructiveAction = true
        return alert
    }

    func confirmReset(counts: LocalDataCounts) async -> Bool {
        let alert = Self.makeConfirmationAlert(counts: counts)
        let cancel = alert.buttons[0]
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak alert] event in
            Self.cancelsOnEscape(event, in: alert?.window) { cancel.performClick(nil) }
        }
        defer { if let monitor { NSEvent.removeMonitor(monitor) } }
        return await show(alert) == .alertSecondButtonReturn
    }

    /// The Escape half of the confirmation's keys: a plain Escape press in the confirmation's own
    /// window cancels — consumed, so it reaches nothing else — and every other event passes through
    /// untouched. The window check is needed: shown as a sheet, the confirmation is modal for the
    /// settings window only, so the popover can open and take key meanwhile, and an Escape meant
    /// for it — or for the focus picker's field — would otherwise cancel a confirmation the Engineer
    /// cannot see (review 2026-12-19 round 2, R2-2). Static and pure so a test can drive it with
    /// synthesized events; whether a local monitor sees a real Escape inside the alert's modal
    /// session is unverified on the real app (the test host cannot press a key into a modal).
    static func cancelsOnEscape(_ event: NSEvent, in alertWindow: NSWindow?, cancel: () -> Void) -> NSEvent? {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard event.type == .keyDown, event.keyCode == escapeKeyCode, modifiers.isEmpty,
              let alertWindow, alertWindow.windowNumber > 0, event.windowNumber == alertWindow.windowNumber
        else { return event }
        cancel()
        return nil
    }

    /// The Escape key's virtual key code (`kVK_Escape`).
    static let escapeKeyCode: UInt16 = 0x35

    func inform(title: String, message: String) async {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        _ = await show(alert)
    }

    private func show(_ alert: NSAlert) async -> NSApplication.ModalResponse {
        guard let window = window(), window.isVisible else { return alert.runModal() }
        return await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
        }
    }
}
