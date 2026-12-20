import Foundation
import FocusCore

/// What the presenter needs of a welcome window — `WelcomeWindowController` in the app, a recording
/// double in tests, so no test orders a window front (SAD §8, "Testing seams").
@MainActor
protocol WelcomeWindowing: AnyObject {
    var isOpen: Bool { get }
    func show()
    func bringToFront()
    func close()
}

extension WelcomeWindowController: WelcomeWindowing {}

/// The one owner of when the welcome shows, which window comes forward while it is open, and the
/// welcome record (first-run-onboarding ADR-0004).
///
/// - At launch, once the restore has returned, it gathers the facts of ADR-0001 and shows the
///   welcome only on a first launch (spec AC-06).
/// - After a successful reset, once its outcome message is dismissed, it shows a fresh welcome over
///   the defaults now in effect (spec AC-10).
/// - While the welcome is open, activations reach it through `bringToFront()` (spec AC-08).
/// - It writes the welcome record on every ending — Start, Skip, Escape, closing — and on none
///   else, so a quit with the welcome open records nothing (spec AC-03, AC-06).
@MainActor
final class WelcomePresenter {
    struct Dependencies {
        let preferences: any AppChromePreferenceStoring
        /// `SessionPersistenceCoordinator.canReachStoredData`.
        let storeIsDurable: () -> Bool
        /// `SessionPersistenceCoordinator.holdsAnyRecord()` — the one store read, off the main
        /// thread on the store's actor.
        let holdsAnyRecord: () async throws -> Bool
        /// Whether the restore left the timer idle is read from here.
        let session: SessionController
        /// A welcome over the owners as they are now — called at each showing, so a welcome shown
        /// after a reset snapshots the defaults, not what the last one saw.
        let makeModel: () -> WelcomeModel
        let makeWindow: (WelcomeModel) -> any WelcomeWindowing
        /// `SettingsWindowController.show()`, for a choice that did not take effect (spec §1).
        let showSettings: () -> Void
        /// Puts macOS's refusal back on the settings window's open-at-login row once it is open —
        /// its showing re-reads the login item, which clears the message.
        let presentLoginMessage: (String) -> Void
    }

    private let dependencies: Dependencies
    private var model: WelcomeModel?
    private var window: (any WelcomeWindowing)?

    init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    var isOpen: Bool { window?.isOpen == true }

    /// Gathers the first-launch facts (ADR-0001) and shows the welcome if they say so. Returns
    /// whether it showed. Called once, after the launch restore has returned.
    @discardableResult
    func offerAtLaunch() async -> Bool {
        let facts = await gatherFacts()
        guard FirstLaunchDecision.showsWelcome(facts) else { return false }
        show()
        return true
    }

    /// The facts, cheap ones first: the restored state and the two preferences are read without
    /// waiting, and the store only when they leave the decision open (SAD §6, "A launch that is not a
    /// first launch") — so a launch after the welcome was finished reads nothing from the store
    /// (review 2026-12-20, F4). Whether they leave it open is asked of the rule itself, as "would it
    /// show if the store held nothing", so the rule stays in `FirstLaunchDecision` alone. A store
    /// that is not durable is not read at all: its in-memory fallback is empty by construction
    /// (spec AC-06, the unreachable-store bullet); a read that throws counts the same way.
    func gatherFacts() async -> FirstLaunchFacts {
        let preferences = dependencies.preferences
        var facts = FirstLaunchFacts(
            storedData: .notRead,
            restoredTimerIsIdle: dependencies.session.state == .idle,
            holdsAnyEngineerPreference: preferences.holdsAnyEngineerPreference,
            welcomeFinished: preferences.welcomeFinished
        )
        var ifNothingStored = facts
        ifNothingStored.storedData = .holdsNoRecord
        guard FirstLaunchDecision.showsWelcome(ifNothingStored) else { return facts }
        facts.storedData = .unreachable
        if dependencies.storeIsDurable(), let holds = try? await dependencies.holdsAnyRecord() {
            facts.storedData = holds ? .holdsARecord : .holdsNoRecord
        }
        return facts
    }

    /// A successful reset's outcome message has been dismissed: show a fresh welcome (spec AC-10).
    /// A welcome still open from before the reset is replaced without recording anything — its
    /// snapshot is of data that no longer exists, and the reset has just cleared the record anyway.
    func showAfterReset() {
        if let window {
            model?.onEnd = nil
            window.close()
            self.window = nil
            model = nil
        }
        show()
    }

    /// Brings an open welcome to the front (spec AC-08). Nothing when it is closed.
    func bringToFront() {
        window?.bringToFront()
    }

    // MARK: Private

    private func show() {
        let model = dependencies.makeModel()
        let window = dependencies.makeWindow(model)
        model.onEnd = { [weak self] ending in self?.end(ending) }
        self.model = model
        self.window = window
        window.show()
        Task { await model.loadNotificationState() }
    }

    /// Every ending records the welcome finished — in the preferences domain, so it is kept even when
    /// the rhythm could not be saved (spec AC-07) — and closes the window. A choice that did not take
    /// effect opens the settings window, which shows each state with its message (spec §1).
    private func end(_ ending: WelcomeEnding) {
        dependencies.preferences.welcomeFinished = true
        window?.close()
        window = nil
        model = nil
        guard case .started(let outcome) = ending, !outcome.everythingTookEffect else { return }
        dependencies.showSettings()
        if let message = outcome.loginMessage { dependencies.presentLoginMessage(message) }
    }
}
