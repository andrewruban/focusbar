import Foundation
import UserNotifications
import FocusCore

/// The narrow slice of `UNUserNotificationCenter` `NotificationManager` actually needs — an
/// app-layer protocol (ADR-0003), not a `FocusCore` port: `TimerEngine` never consults
/// notifications. Exists so a test can inject a fake center instead of the real system one, which
/// has no usable public initializer and would pop a real permission dialog under test.
@MainActor
protocol UserNotificationCentering: AnyObject {
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    /// Read fresh every call — `NotificationManager` never caches this (AC-10).
    func currentAuthorizationStatus() async -> UNAuthorizationStatus
    func add(_ request: UNNotificationRequest) async throws
    func setNotificationCategories(_ categories: Set<UNNotificationCategory>)
}

extension UNUserNotificationCenter: UserNotificationCentering {
    func currentAuthorizationStatus() async -> UNAuthorizationStatus {
        await notificationSettings().authorizationStatus
    }
}

/// Requests/delivers actionable completion notifications (ADR-0003, sad.md §5) and issues the
/// tapped action's command back to the engine. Registered as a `SessionPersistenceCoordinator`
/// secondary observer (T7/T14) — `observe(_:_:_:)` IS the closure the coordinator fans a live
/// transition out to.
@MainActor
final class NotificationManager: NSObject {
    private let center: any UserNotificationCentering
    /// True once permission has been requested — AC-10: "the app never asks again through its own
    /// prompting", however many times a later focus starts and finds it still declined.
    private var hasRequestedPermission = false

    /// Weak: the controller owns the app's lifetime, never the other way around. Set by the
    /// composition root (T14) — `nil` in a `NotificationManager` built standalone for a T4-scoped
    /// test that only exercises delivery, never a tapped action.
    weak var controller: SessionController?

    /// The identifier of the notification currently eligible to issue a command, or `nil` — T5's
    /// staleness token (AC-09): a tap whose identifier doesn't match this is a no-op.
    private(set) var currentActionableNotificationID: String?

    static let startNextActionIdentifier = "session-flow.startNext"
    static let finishOvertimeActionIdentifier = "session-flow.finishOvertime"
    static let convertToBreakActionIdentifier = "session-flow.convertToBreak"

    private static let awaitingBreakCategory = "session-flow.awaitingBreak"
    private static let awaitingFocusCategory = "session-flow.awaitingFocus"
    private static let overtimeCategory = "session-flow.overtime"
    /// AC-07b: informational-only — no actions registered under this category.
    private static let informationalCategory = "session-flow.informational"

    init(center: any UserNotificationCentering) {
        self.center = center
        super.init()
        center.setNotificationCategories(Self.categories)
    }

    private static var categories: Set<UNNotificationCategory> {
        let startBreak = UNNotificationAction(identifier: startNextActionIdentifier, title: "Start Break", options: [])
        let startFocus = UNNotificationAction(identifier: startNextActionIdentifier, title: "Start Next", options: [])
        let finish = UNNotificationAction(identifier: finishOvertimeActionIdentifier, title: "Finish", options: [])
        let convert = UNNotificationAction(identifier: convertToBreakActionIdentifier, title: "Convert to Break", options: [])
        return [
            UNNotificationCategory(identifier: awaitingBreakCategory, actions: [startBreak], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: awaitingFocusCategory, actions: [startFocus], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: overtimeCategory, actions: [finish, convert], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: informationalCategory, actions: [], intentIdentifiers: [], options: []),
        ]
    }

    /// AC-10: requested lazily, at a focus start, and only the FIRST time — never re-prompted by
    /// the app itself no matter how many times permission stays declined.
    func requestPermissionIfNeeded() async {
        guard !hasRequestedPermission else { return }
        hasRequestedPermission = true
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    /// The coordinator's secondary-observer closure shape (T7). Only a TIMER-driven transition is
    /// a "live completion" boundary (AC-07's own carve-out: `finishOvertime`/`convertToBreak` are
    /// the Engineer's own action, `.command`-origin, and must never re-notify for the same focus).
    nonisolated func observe(_ state: TimerState, _ session: FocusSession?, _ origin: SessionController.StateChangeOrigin) {
        guard origin == .timer else { return }
        Task { @MainActor [weak self] in
            await self?.handleLiveCompletion(resultingState: state)
        }
    }

    /// T4: request delivery for a live completion, with the action(s) matching `resultingState`
    /// (AC-07). T5 extends this to also fire an informational-only notification when auto-start has
    /// already chained past `resultingState` into a running segment (AC-07b) — see
    /// `Self.makeRequest`.
    func handleLiveCompletion(resultingState: TimerState) async {
        // AC-10: fresh on EVERY attempt — never gated on `hasRequestedPermission` or any cached
        // status, so a permission granted later (via System Settings, outside the app) resumes
        // delivery on the very next completion with no app-side reset.
        guard await center.currentAuthorizationStatus() == .authorized else { return }
        guard let (request, isActionable) = Self.makeRequest(for: resultingState) else { return }
        currentActionableNotificationID = isActionable ? request.identifier : nil
        try? await center.add(request)
    }

    /// `nil` for a state that is not itself a notifiable boundary (T4 scope: `.idle`, `.focus`,
    /// `.paused`, `.breakRunning` — the last two are T5's informational branch, added there).
    /// The `Bool` says whether the built request carries action buttons (AC-07) vs. is
    /// informational-only (AC-07b, added in T5).
    private static func makeRequest(for state: TimerState) -> (UNNotificationRequest, isActionable: Bool)? {
        let content = UNMutableNotificationContent()
        switch state {
        case .overtime:
            content.title = "Focus complete"
            content.body = "Your planned focus time is up — still counting."
            content.categoryIdentifier = overtimeCategory
        case .awaitingNext(let next):
            switch next {
            case .shortBreak, .longBreak:
                content.title = "Focus complete"
                content.body = "Ready for a break."
                content.categoryIdentifier = awaitingBreakCategory
            case .focus:
                content.title = "Break complete"
                content.body = "Ready for the next focus."
                content.categoryIdentifier = awaitingFocusCategory
            }
        default:
            return nil
        }
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        return (request, true)
    }
}
