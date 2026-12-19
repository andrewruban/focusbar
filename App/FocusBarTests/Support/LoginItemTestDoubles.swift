import Foundation
@testable import FocusBar

// Test support for app-chrome-settings: a stand-in for macOS's login-item service, so no test ever
// registers the test host as a login item (ADR-0005).

/// What a scripted login-item change fails with. A dedicated type so a test can tell its own
/// injected refusal from anything else.
struct LoginItemRefusal: Error, Equatable {}

/// A `LoginItemControlling` whose reported state the test sets, which can refuse either change, and
/// which counts every call — the counts are how a test proves the popover asks it nothing (spec §6,
/// "Work added to opening the popover").
///
/// An accepted `register()` moves the state to `stateAfterRegister` (`.on` by default; a test sets
/// `.approvalNeeded` for a system that holds the registration for approval). An accepted
/// `unregister()` moves it to `.off`. A refused change leaves the state alone, which is what a
/// refused change does to the real service.
@MainActor
final class FakeLoginItem: LoginItemControlling {
    var reportedState: LoginItemState
    var stateAfterRegister: LoginItemState = .on
    var refusesRegister = false
    var refusesUnregister = false

    private(set) var stateQueries = 0
    private(set) var registerCalls = 0
    private(set) var unregisterCalls = 0
    private(set) var openSettingsCalls = 0

    init(reporting state: LoginItemState = .off) {
        reportedState = state
    }

    func state() -> LoginItemState {
        stateQueries += 1
        return reportedState
    }

    func register() throws {
        registerCalls += 1
        if refusesRegister { throw LoginItemRefusal() }
        reportedState = stateAfterRegister
    }

    func unregister() throws {
        unregisterCalls += 1
        if refusesUnregister { throw LoginItemRefusal() }
        reportedState = .off
    }

    func openLoginItemsSettings() {
        openSettingsCalls += 1
    }
}
