import Foundation
import ServiceManagement

/// Whether macOS opens FocusBar at login, as FocusBar shows it (app-chrome-settings CONTEXT,
/// "Open at login" and "Approval needed"). macOS holds the truth; this is only ever a fresh reading
/// of it, never a remembered choice (ADR-0005).
enum LoginItemState: Equatable, Sendable {
    case on
    /// Registered, but macOS waits for the Engineer's approval in System Settings before it will
    /// open FocusBar at login — shown as its own state, never as on (spec AC-02).
    case approvalNeeded
    case off

    /// Enabled is on and requires approval is approval needed; every other report — not
    /// registered, not found, and any status a later macOS adds — is off (spec AC-04: "any report
    /// other than on or approval needed is shown as off").
    init(systemStatus: SMAppService.Status) {
        switch systemStatus {
        case .enabled:          self = .on
        case .requiresApproval: self = .approvalNeeded
        case .notRegistered, .notFound: self = .off
        @unknown default:       self = .off
        }
    }

    /// Whether this state, read after a change the system answered with an error, shows the change
    /// in effect anyway. The service throws for requests that are already true — registering an
    /// app that is already registered, unregistering one it cannot find — and for a registration it
    /// holds for approval; none of those is the refusal AC-03 tells the Engineer about. Deciding
    /// from the state read afterwards, not from the error's code, means an error FocusBar did not
    /// anticipate is judged by what macOS now reports rather than by a list that can fall behind.
    func reflects(registering: Bool) -> Bool {
        registering ? self != .off : self == .off
    }
}

/// macOS's login-item service as FocusBar uses it: the main app only, no helper bundle (ADR-0005).
/// `@MainActor` because its one caller, `AppChromeSettingsModel`, is; the system calls are
/// synchronous and quick.
@MainActor
protocol LoginItemControlling: AnyObject {
    /// A fresh reading. Callers ask on every showing of the settings window and never cache it.
    func state() -> LoginItemState
    /// Asks macOS to open FocusBar at login. Throws only when macOS did not accept the change
    /// (spec AC-03); a registration held for approval returns normally and reads as
    /// `.approvalNeeded`.
    func register() throws
    /// Asks macOS to stop opening FocusBar at login. Throws only when macOS did not accept it.
    func unregister() throws
    /// Opens the Login Items pane of System Settings, where the Engineer gives the approval
    /// (spec AC-02).
    func openLoginItemsSettings()
}

/// The production adapter over `SMAppService.mainApp`.
///
/// Never constructed in the test host: `AppDelegate.applicationDidFinishLaunching` returns before
/// the launch wiring that builds it when the host runs the unit-test bundle, and tests inject a
/// double instead. The assertion makes a construction there crash the host — which
/// `scripts/check-test-run.sh` reports as a test-host restart — rather than quietly register the
/// test host as a login item of the developer's account.
final class SystemLoginItem: LoginItemControlling {
    private let service = SMAppService.mainApp

    init() {
        assert(ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
               "SystemLoginItem must not be constructed in the unit-test host; inject a double")
    }

    func state() -> LoginItemState {
        LoginItemState(systemStatus: service.status)
    }

    func register() throws {
        do {
            try service.register()
        } catch {
            guard state().reflects(registering: true) else { throw error }
        }
    }

    func unregister() throws {
        do {
            try service.unregister()
        } catch {
            guard state().reflects(registering: false) else { throw error }
        }
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
