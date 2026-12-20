import AppKit

/// Whether FocusBar shows a Dock icon (app-chrome-settings CONTEXT, "Dock icon"). The bundle stays
/// a menu-bar agent (`LSUIElement`) and the presentation is switched at runtime, so a launch with
/// the default choice is exactly the launch FocusBar had before this setting existed (ADR-0006).
enum AppPresentation: Equatable, Sendable {
    /// No Dock icon and no app-switcher entry — the default, and `AppConfiguration.activationPolicy`.
    case agent
    /// A Dock icon and an app-switcher entry.
    case regular

    init(showsDockIcon: Bool) {
        self = showsDockIcon ? .regular : .agent
    }

    /// The presentation a running app is actually in. Read from the app rather than from the stored
    /// choice, so an activation is judged by what the Engineer can see. Anything but regular is
    /// the agent: FocusBar never uses `.prohibited`.
    init(activationPolicy: NSApplication.ActivationPolicy) {
        self = activationPolicy == .regular ? .regular : .agent
    }

    var activationPolicy: NSApplication.ActivationPolicy {
        switch self {
        case .agent:   return .accessory
        case .regular: return .regular
        }
    }
}

/// Applies a presentation to the running app. Applying never activates FocusBar: starting it at
/// login must not take focus or open a window whatever the Dock choice (spec AC-06b); keeping the
/// settings window in front after a change is the caller's job, done only when the Engineer made
/// the change from that window.
@MainActor
protocol PresentationApplying: AnyObject {
    func apply(_ presentation: AppPresentation)
}

/// The production adapter. `setActivationPolicy` takes effect before it returns, which is what
/// lets the suite prove the switch (spec §6, "Dock switch applied in-suite"); the Dock icon
/// appearing on screen is the manual check.
final class ApplicationPresentation: PresentationApplying {
    private let application: NSApplication

    init(application: NSApplication) {
        self.application = application
    }

    func apply(_ presentation: AppPresentation) {
        _ = application.setActivationPolicy(presentation.activationPolicy)
    }
}

/// How FocusBar came to be asked to show itself.
enum ActivationEvent: Equatable, Sendable {
    /// macOS asked the running app to reopen: a Dock-icon click, or opening FocusBar again from
    /// Finder, Launchpad or Spotlight (spec AC-06, AC-17).
    case reopen
    /// FocusBar became the active app — by the app switcher, or by anything else that activates it.
    case becameActive
}

/// What `ActivationResponse` needs to know at the moment of the event.
struct ActivationFacts: Equatable, Sendable, CustomStringConvertible {
    var presentation: AppPresentation
    /// Any FocusBar window on screen — the settings window, an alert.
    var hasVisibleWindow: Bool
    /// The launch wiring has built the settings window (`AppComposition.LaunchTail`); before it,
    /// there is nothing to show (SAD §11).
    var launchFinished: Bool
    /// The menu-bar controller marked this activation as its own: with the Dock icon shown, a click
    /// on the menu-bar item also activates the app, and must open the popover alone (ADR-0006,
    /// Negative). A click on one of FocusBar's notifications sets the same mark (T12,
    /// `MenuBarController.markOwnActivation()`); the name predates it.
    var activationFromMenuBarClick: Bool
    /// The activation came with FocusBar's own start — opened from Finder, Launchpad or Spotlight
    /// while not running, which activates the app as it launches. Spec AC-06b: a start opens no
    /// window, with the Dock icon on or off. Without this fact the start's activation read as a
    /// switch-in once the launch wiring had finished, and opened the settings window (review
    /// 2026-12-19, finding 3). Decided by `AppComposition.isLaunchActivation`.
    var isLaunchActivation: Bool
    /// The welcome is on screen (first-run-onboarding ADR-0004). While it is, every route that would
    /// bring the settings window forward brings the welcome forward instead (spec AC-08). Defaults to
    /// closed, so the app-chrome-settings matrices keep their meaning unchanged.
    var welcomeIsOpen: Bool = false

    var description: String {
        "\(presentation) visible:\(hasVisibleWindow) finished:\(launchFinished) menuBarClick:\(activationFromMenuBarClick) launch:\(isLaunchActivation) welcome:\(welcomeIsOpen)"
    }
}

/// Which FocusBar window an activation brings forward (first-run-onboarding ADR-0004).
enum ActivationTarget: Equatable, Sendable {
    case none
    case settings
    case welcome
}

/// The reopen / switch-in rule of ADR-0006, pure so every combination is a unit test.
enum ActivationResponse {

    /// Which window `event` brings forward (first-run-onboarding ADR-0004, spec AC-08).
    ///
    /// While the welcome is open it takes the settings window's place on every route that would have
    /// brought that window forward — also when the settings window is open too, and whether or not a
    /// window is visible, since the welcome itself is: a reopen in either presentation, and a
    /// switch-in with the Dock icon that is neither FocusBar's own click on the menu-bar item or a
    /// notification nor its own start. With the welcome closed this is `showsSettingsWindow` exactly
    /// (`WelcomePresenterTests.closedWelcomeKeepsTheSettingsRule`).
    static func target(for event: ActivationEvent, _ facts: ActivationFacts) -> ActivationTarget {
        guard facts.launchFinished else { return .none }
        if facts.welcomeIsOpen {
            switch event {
            case .reopen:
                return .welcome
            case .becameActive:
                let isSwitchIn = facts.presentation == .regular
                    && !facts.activationFromMenuBarClick
                    && !facts.isLaunchActivation
                return isSwitchIn ? .welcome : .none
            }
        }
        return showsSettingsWindow(for: event, facts) ? .settings : .none
    }

    /// Whether `event` brings the settings window forward.
    ///
    /// - A reopen always does once launch has finished, in either presentation: it is an explicit
    ///   request to see FocusBar, and FocusBar's one window is the settings window.
    /// - Becoming active does only when it can be a switch-in — the app switcher lists FocusBar only
    ///   while the Dock icon is shown, so with the agent presentation an activation came from
    ///   something else and opens nothing — and only when no FocusBar window is already visible and
    ///   the activation was not the Engineer's own click on the menu-bar item or on a notification,
    ///   nor FocusBar's own start (AC-06b).
    static func showsSettingsWindow(for event: ActivationEvent, _ facts: ActivationFacts) -> Bool {
        guard facts.launchFinished else { return false }
        switch event {
        case .reopen:
            return true
        case .becameActive:
            return facts.presentation == .regular
                && !facts.hasVisibleWindow
                && !facts.activationFromMenuBarClick
                && !facts.isLaunchActivation
        }
    }
}
