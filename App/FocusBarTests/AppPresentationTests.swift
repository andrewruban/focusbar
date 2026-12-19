import Testing
import AppKit
@testable import FocusBar

/// app-chrome-settings T5 — the Dock presentation switch and the rule deciding when an activation
/// brings the settings window forward (ADR-0006).
@Suite struct ActivationResponseTests {

    /// Every combination of the facts the rule reads, so no case is left to a default.
    static let everyFacts: [ActivationFacts] = {
        var all: [ActivationFacts] = []
        for presentation in [AppPresentation.agent, .regular] {
            for visible in [false, true] {
                for finished in [false, true] {
                    for marked in [false, true] {
                        all.append(ActivationFacts(presentation: presentation,
                                                   hasVisibleWindow: visible,
                                                   launchFinished: finished,
                                                   activationFromMenuBarClick: marked))
                    }
                }
            }
        }
        return all
    }()

    @Test("a reopen shows the settings window in both presentations once launch has finished (AC-06, AC-17)")
    func reopenShowsInBothPresentations() {
        for facts in Self.everyFacts {
            #expect(ActivationResponse.showsSettingsWindow(for: .reopen, facts) == facts.launchFinished,
                    "reopen with \(facts)")
        }
    }

    @Test("a switch-in shows it only with the Dock icon, no visible window, launch finished and no menu-bar click (AC-06)")
    func switchInShowsOnlyWhenEveryFactAllows() {
        for facts in Self.everyFacts {
            let expected = facts.presentation == .regular
                && !facts.hasVisibleWindow
                && facts.launchFinished
                && !facts.activationFromMenuBarClick
            #expect(ActivationResponse.showsSettingsWindow(for: .becameActive, facts) == expected,
                    "became active with \(facts)")
        }
    }

    @Test("a click on the menu-bar item with the Dock icon shown never opens the settings window")
    func menuBarClickIsNotASwitchIn() {
        let click = ActivationFacts(presentation: .regular, hasVisibleWindow: false,
                                    launchFinished: true, activationFromMenuBarClick: true)
        #expect(!ActivationResponse.showsSettingsWindow(for: .becameActive, click))
    }
}

/// The `NSApplication` adapter, against the test host's own application. Each test puts the host
/// back to the agent presentation it launched with, so no later test inherits a Dock icon.
@Suite(.serialized) @MainActor
struct ApplicationPresentationTests {

    @Test("applying a presentation sets the activation policy before returning (AC-05)")
    func appliesPolicySynchronously() {
        let app = NSApplication.shared
        let original = app.activationPolicy()
        defer { _ = app.setActivationPolicy(original) }
        let adapter = ApplicationPresentation(application: app)

        adapter.apply(.regular)
        #expect(app.activationPolicy() == .regular)
        adapter.apply(.agent)
        #expect(app.activationPolicy() == .accessory)
    }

    @Test("the stored Dock choice maps to a presentation: on is regular, off is the agent default")
    func presentationFromDockChoice() {
        #expect(AppPresentation(showsDockIcon: true) == .regular)
        #expect(AppPresentation(showsDockIcon: false) == .agent)
        #expect(AppPresentation.agent.activationPolicy == AppConfiguration.activationPolicy,
                "the agent presentation must be exactly the policy main() applied before this setting existed")
    }
}
