import Testing
import Foundation
import ServiceManagement
@testable import FocusBar

/// app-chrome-settings T4 — how FocusBar reads open at login from macOS (ADR-0005). The production
/// adapter is not exercised here: constructing it in the test host would talk to the real
/// login-item service, so its two decisions are pure functions tested directly, and the
/// end-to-end behaviour is the manual real-app check (SAD §11).
@Suite struct LoginItemStateTests {

    @Test("enabled is on, requires approval is approval needed, and every other report is off (AC-02, AC-04)")
    func mapsEverySystemReport() {
        #expect(LoginItemState(systemStatus: .enabled) == .on)
        #expect(LoginItemState(systemStatus: .requiresApproval) == .approvalNeeded)
        #expect(LoginItemState(systemStatus: .notRegistered) == .off)
        #expect(LoginItemState(systemStatus: .notFound) == .off)
    }

    @Test("a change that failed but is already in effect is not reported as refused (AC-03)")
    func failedChangeAlreadyInEffect() {
        // Registering: anything but off means macOS holds the registration — on, or held for the
        // Engineer's approval, which AC-02 explains rather than calling a refusal.
        #expect(LoginItemState.on.reflects(registering: true))
        #expect(LoginItemState.approvalNeeded.reflects(registering: true))
        #expect(!LoginItemState.off.reflects(registering: true))
        // Unregistering: only off is in effect.
        #expect(LoginItemState.off.reflects(registering: false))
        #expect(!LoginItemState.on.reflects(registering: false))
        #expect(!LoginItemState.approvalNeeded.reflects(registering: false))
    }

    @Test("the double reports any state and can refuse either change, leaving the state alone")
    @MainActor
    func doubleScriptsStatesAndRefusals() {
        for state in [LoginItemState.on, .approvalNeeded, .off] {
            #expect(FakeLoginItem(reporting: state).state() == state)
        }

        let accepting = FakeLoginItem(reporting: .off)
        #expect(throws: Never.self) { try accepting.register() }
        #expect(accepting.state() == .on)
        #expect(throws: Never.self) { try accepting.unregister() }
        #expect(accepting.state() == .off)

        let held = FakeLoginItem(reporting: .off)
        held.stateAfterRegister = .approvalNeeded
        try? held.register()
        #expect(held.state() == .approvalNeeded)

        let refusing = FakeLoginItem(reporting: .off)
        refusing.refusesRegister = true
        #expect(throws: LoginItemRefusal.self) { try refusing.register() }
        #expect(refusing.state() == .off)
        refusing.reportedState = .on
        refusing.refusesUnregister = true
        #expect(throws: LoginItemRefusal.self) { try refusing.unregister() }
        #expect(refusing.state() == .on)
        #expect(refusing.registerCalls == 1 && refusing.unregisterCalls == 1 && refusing.stateQueries == 2)
    }
}
