import Foundation
import os
import UserNotifications
import FocusCore

/// The narrow slice of `UNUserNotificationCenter` `NotificationManager` actually needs — an
/// app-layer protocol (ADR-0003), not a `FocusCore` port: `TimerEngine` never consults
/// notifications. Exists so a test can inject a fake center instead of the real system one, which
/// has no usable public initializer and would pop a real permission dialog under test.
///
/// `@MainActor` is load-bearing for tests, not only for production: several barrier tests assume a
/// fake's calls run on the caller's actor without hopping (review round 18, R18-Q2 — see
/// `NotificationManagerStalenessTests.secondManualStartDuringAHeldPermissionRequestDoesNotRequestAgain`'s
/// PREMISE). Removing it, or marking a conformer's witness `nonisolated`, can make them racy.
@MainActor
protocol UserNotificationCentering: AnyObject {
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    /// Read fresh every call — `NotificationManager` never caches this (AC-10).
    func currentAuthorizationStatus() async -> UNAuthorizationStatus
    func add(_ request: UNNotificationRequest) async throws
    func setNotificationCategories(_ categories: Set<UNNotificationCategory>)
    /// Installs the delegate that receives a tapped action (review session-flow F3) — without this
    /// seam, production had no way to assign `UNUserNotificationCenter.current().delegate`, so
    /// `NotificationManager`'s `UNUserNotificationCenterDelegate` conformance below was never reached
    /// by the OS; every AC-07/AC-09 test called `handleTappedAction` directly, masking the gap.
    func setDelegate(_ delegate: (any UNUserNotificationCenterDelegate)?)
}

extension UNUserNotificationCenter: UserNotificationCentering {
    func currentAuthorizationStatus() async -> UNAuthorizationStatus {
        await notificationSettings().authorizationStatus
    }
    func setDelegate(_ delegate: (any UNUserNotificationCenterDelegate)?) {
        self.delegate = delegate
    }
}

/// What macOS allows for FocusBar's notifications, as the welcome shows it (first-run-onboarding
/// AC-04). FocusBar has no notifications setting of its own; this is only ever a fresh reading.
enum NotificationPermissionState: Equatable, Sendable {
    /// macOS has not been asked yet: the welcome offers its button.
    case notAsked
    /// Allowed — provisional delivery included, which shows notifications quietly.
    case allowed
    /// Declined in macOS's prompt or turned off in System Settings, where it can be turned back on.
    case denied

    /// Any status a later macOS adds reads as denied: the row then says where to turn notifications
    /// on, which is never wrong, rather than claiming they are on.
    init(status: UNAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notAsked
        case .authorized, .provisional: self = .allowed
        case .denied: self = .denied
        @unknown default: self = .denied
        }
    }
}

/// What `NotificationManager` needs to know about the coordinator's fan-out, and nothing more — a
/// read-only seam, so the notifier holds no path to the store (review round 11, R11-F5).
@MainActor
protocol TransitionFanOutTracking: AnyObject {
    /// True from the moment a transition owes a write until its fan-out to observers has begun.
    var hasTransitionAwaitingFanOut: Bool { get }
}

/// Requests/delivers actionable completion notifications (ADR-0003, sad.md §5) and issues the
/// tapped action's command back to the engine. Registered as a `SessionPersistenceCoordinator`
/// secondary observer (T7/T14) — `observe(_:_:_:)` IS the closure the coordinator fans a live
/// transition out to.
@MainActor
final class NotificationManager: NSObject {
    private let center: any UserNotificationCentering
    /// True from the moment permission is first requested — set before that request's `await`, not
    /// when it returns (see `requestPermissionIfNeeded`) — AC-10: "the app never asks again through
    /// its own prompting", however many times a later focus starts and finds it still declined. Held
    /// whether the request is granted, declined or throws (review round 17, R17-T1: the three cases
    /// of `requestPermissionIfNeededIsOneShot`). Per launch, not per install: it is instance state,
    /// so a relaunch's first manual focus start requests again, and that AC-10 still holds across
    /// launches rests on macOS not re-showing its prompt once it has been answered — reasoned, never
    /// run against the real app (review round 18).
    private var hasRequestedPermission = false

    /// Weak: the controller owns the app's lifetime, never the other way around. Set by the
    /// composition root (T14) — `nil` in a `NotificationManager` built standalone for a T4-scoped
    /// test that only exercises delivery, never a tapped action.
    weak var controller: SessionController?

    /// The identifier of the notification currently eligible to issue a command, or `nil` — T5's
    /// staleness token (AC-09): a tap whose identifier doesn't match this is a no-op.
    private(set) var currentActionableNotificationID: String?

    /// Called on the main actor for every response the Engineer gives a notification — a click on
    /// its body or on an action — before the action is dispatched. With the Dock icon shown, such a
    /// click activates FocusBar; composition uses this to mark that activation as FocusBar's own
    /// (`AppComposition.markNotificationResponsesAsOwnActivations`), so it never opens the settings
    /// window (app-chrome-settings T12).
    var onResponse: (() -> Void)?

    /// Whether a transition has happened that this notifier has not yet been told about — the
    /// coordinator's side of `handleTappedAction`'s staleness check (review round 11, R11-F5), and of
    /// `handleLiveCompletion`'s, which delivers informational copy while it reports one (review round
    /// 12, R12-F8). Weak, like `controller`, and set by the composition root
    /// (`wireNotificationAndSound`); `nil` in a notifier built standalone for a test that drives
    /// `observe` itself, which both sides read as "nothing pending".
    weak var transitionFanOut: (any TransitionFanOutTracking)?

    /// The newest generation whose `run(_:generation:)` `Task` has started — so its clear has run,
    /// or been skipped because a newer generation's clear supersedes it. Below
    /// `currentObservationGeneration`, an `observe` has returned whose `Task` has not run yet, and
    /// the token may still be the one that observation supersedes (review round 11, R11-F5). A max,
    /// not a plain assignment, because Swift does not promise those `Task`s start in creation order
    /// (`observationGeneration`'s doc). In practice they do — the coordinator calls `observe` in
    /// order on the main actor — so the max is defensive, and no test can force the other order
    /// (mutation F5-plainAssign is equivalent, review round 12).
    private var newestStartedObservationGeneration = 0

    /// Bumped genuinely synchronously — a lock-protected counter, not `@MainActor`-isolated state —
    /// at the very top of `observe(_:_:_:)` itself, before the `Task` it spawns even exists. The
    /// async-ordering guard for `currentActionableNotificationID` (review session-flow F8, doc
    /// corrected round 2 R2-F12): two live completions arriving close together each spawn an
    /// independent `Task`; both call `handleLiveCompletion`, which awaits
    /// `center.currentAuthorizationStatus()` before assigning the token, and those awaits can
    /// resume in EITHER order — without this guard, an OLDER completion's delayed resume could
    /// overwrite the token with its own (now-superseded) notification id, right after a NEWER
    /// completion had correctly set it, letting AC-09's stale tap protection be defeated by exactly
    /// the kind of tap it exists to reject. Only the invocation whose captured generation still
    /// matches the counter's CURRENT value, at the moment it is ready to assign, is allowed to.
    ///
    /// `observe` is `nonisolated` so it can be registered as a plain observer closure. Its one
    /// production caller, `SessionPersistenceCoordinator.attach(to:)`'s chained `@MainActor` `Task`,
    /// does call it on the main actor (corrected, review round 12, R12-F5: this said "off the main
    /// actor"), but the `Task` `observe` spawns runs later. A `@MainActor`-isolated `var` bumped
    /// inside that `Task`'s body — as an earlier version of this fix did — therefore rested on an
    /// unstated assumption that those unstructured `Task`s begin executing in creation order, which
    /// Swift does not promise. A lock-backed counter bumped here, at `observe`'s own call site and
    /// readable from its `nonisolated` context, removes that dependency: the generation captured by
    /// the SECOND call to `observe` is always numerically greater than the first's, decided before
    /// either `Task` has had a chance to run at all.
    private let observationGeneration = OSAllocatedUnfairLock(initialState: 0)

    /// Atomically increments the counter and returns the NEW value — the generation this call to
    /// `observe` captures and later compares against. `nonisolated`: `OSAllocatedUnfairLock` is
    /// safe to call from any isolation domain, including `observe`'s own `nonisolated` context —
    /// the whole point of this counter is that it does NOT need the main actor to be synchronous.
    private nonisolated func nextObservationGeneration() -> Int {
        observationGeneration.withLock { value in
            value += 1
            return value
        }
    }

    /// The counter's current value, read under the same lock — used by `handleLiveCompletion` to
    /// decide whether its captured generation is still the most recent one. `nonisolated` for the
    /// same reason as `nextObservationGeneration()` above.
    private nonisolated var currentObservationGeneration: Int {
        observationGeneration.withLock { $0 }
    }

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
    /// the app itself no matter how many times permission stays declined — nor after the request
    /// itself fails (`requestPermissionIfNeededIsOneShot`, its declined and throwing cases).
    func requestPermissionIfNeeded() async {
        guard !hasRequestedPermission else { return }
        // Set BEFORE the request's `await`, never after it (review round 16, R16-T1). The request
        // stays open while the system prompt is unanswered, and a second manual focus start in that
        // time must find the one-shot already spent
        // (`secondManualStartDuringAHeldPermissionRequestDoesNotRequestAgain`).
        hasRequestedPermission = true
        // `.alert` only (review session-flow F11) — a delivered notification never carries its own
        // sound (AC-11: the app plays it itself, via `SoundPlayer`, independently of delivery), so
        // requesting `.sound` authorization surfaced an inert "Play sound for notifications" toggle
        // in System Settings that described a capability the app never uses.
        _ = try? await center.requestAuthorization(options: [.alert])
    }

    /// What the welcome's notifications row shows (first-run-onboarding AC-04, ADR-0005): macOS's
    /// answer, read fresh like every other read of it here (AC-10). Never asks.
    func permissionState() async -> NotificationPermissionState {
        NotificationPermissionState(status: await center.currentAuthorizationStatus())
    }

    /// The welcome's "Allow notifications" button (first-run-onboarding AC-04, ADR-0005): asks
    /// through `requestPermissionIfNeeded()`, the same one-shot a focus start spends, then answers
    /// with what macOS reports. So a launch asks at most once, whichever comes first — the button or
    /// a focus started from the popover — and choosing the button again asks nothing
    /// (`NotificationManagerWelcomeTests.welcomeRequestSpendsTheOneShot`).
    func requestPermissionFromWelcome() async -> NotificationPermissionState {
        await requestPermissionIfNeeded()
        return await permissionState()
    }

    /// The coordinator's secondary-observer closure shape (T7). Invalidates the staleness token
    /// FIRST (AC-09: a tap that arrives after ANY later transition — a manual start/cancel just as
    /// much as a new completion — must be a no-op) — *unless a newer `observe` has already
    /// superseded this one*, see `clearStaleTokenIfCurrent`. Corrected (review round 4, R4-F13):
    /// this said "Unconditionally" until round 3's S2-F3 made the clear generation-guarded, leaving
    /// the word standing three lines above the call that overturned it. THEN, only for a
    /// TIMER-driven transition, requests a fresh notification (AC-07's own carve-out:
    /// `finishOvertime`/`convertToBreak` are the Engineer's own action, `.command`-origin, and must
    /// never re-notify for the same focus).
    ///
    /// If, once `handleLiveCompletion` has its authorization answer, a newer `observe` of any origin
    /// has superseded this one (review round 5, R5-F12) or a later transition still awaits its fan-out
    /// (review round 12, R12-F8), the notification is still delivered but is downgraded to
    /// informational — see that method. It is not suppressed: the Engineer still gets told the
    /// segment ended; it simply carries no button that would be guaranteed to no-op.
    ///
    /// **The `.command` carve-out is decided here, synchronously, never inside the `Task`** (review
    /// round 9, R9-F7). `observationPlan(for:origin:)` — a pure function, pinned for every state by
    /// `NotificationManagerTests.observationPlanNeverDeliversForACommand` (`.command`/`.timer`) and
    /// `ShortcutOriginTests.shortcutFocusRequestsNoPermission` (`.shortcut`) — turns
    /// the event into what is owed, and `run(_:generation:)` spawns the `Task` from that plan alone:
    /// neither `state` nor `origin` is in its scope, so nothing in the `Task` can deliver for a
    /// `.command` event. The carve-out used to be a `guard origin == .timer` inside the `Task`, where
    /// a leak delayed past the tests' barriers (mutation M11, a 100 ms sleep) passed the full bundle
    /// — each barrier test conceded as much in a comment. A `Task` still runs for a `.command`
    /// event, because the stale-token clear (AC-09) and the permission request (AC-10) are owed for
    /// one; delivery is not.
    nonisolated func observe(_ state: TimerState, _ session: FocusSession?, _ origin: SessionController.StateChangeOrigin) {
        // Bumped HERE, genuinely synchronously — before the `Task` below even exists, let alone
        // runs — see `observationGeneration`'s own doc (F8/R2-F12) for why this must not depend on
        // main-actor `Task` scheduling order.
        let generation = nextObservationGeneration()
        run(Self.observationPlan(for: state, origin: origin), generation: generation)
    }

    /// What one observed transition owes, decided before any `Task` exists (R9-F7).
    struct ObservationPlan: Equatable {
        /// AC-10: "requested only at a focus start" — a MANUAL start (`.command`-origin arrival at
        /// `.focus`; a chained/auto-started one is `.timer`-origin and already covered by the manual
        /// start that began its chain). A `.shortcut`-origin start is manual too but never prompts
        /// (global-hotkeys AC-13): the request waits for the next `.command` start. `requestPermissionIfNeeded()` is itself a one-shot no matter
        /// how many focuses this is set for — spent before its `await`, so even while the first
        /// request is in flight (review round 16, R16-T1:
        /// `secondManualStartDuringAHeldPermissionRequestDoesNotRequestAgain`).
        let requestsPermission: Bool
        /// The state to notify about, or `nil`. Only a TIMER-driven transition is a live completion
        /// boundary (AC-07's own carve-out: `finishOvertime`/`convertToBreak` are the Engineer's
        /// own action and must never re-notify for the same focus).
        let deliverable: TimerState?
    }

    nonisolated static func observationPlan(
        for state: TimerState, origin: SessionController.StateChangeOrigin
    ) -> ObservationPlan {
        // Exhaustive per origin, never `==` (global-hotkeys ADR-0003): a `.shortcut` focus start is
        // manual but must not prompt (AC-13) — the request waits for the next `.command` start.
        let isFocus: Bool
        if case .focus = state { isFocus = true } else { isFocus = false }
        switch origin {
        case .command:
            return ObservationPlan(requestsPermission: isFocus, deliverable: nil)
        case .shortcut:
            return ObservationPlan(requestsPermission: false, deliverable: nil)
        case .timer:
            return ObservationPlan(requestsPermission: false, deliverable: state)
        }
    }

    /// Spawns the one `Task` an observation needs, from its plan alone — see `observe`'s doc for why
    /// this takes no `state` or `origin`.
    private nonisolated func run(_ plan: ObservationPlan, generation: Int) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.newestStartedObservationGeneration = max(self.newestStartedObservationGeneration, generation)
            // Cleared BEFORE the permission request's `await`, never after it (review round 15,
            // R15-T1). That request is an XPC call at the FIRST manual focus start
            // (`requestPermissionIfNeeded` returns without suspending after that); a clear waiting
            // behind it leaves the superseded token armed for the whole call
            // (`tokenIsClearedWhileThePermissionRequestIsHeld`).
            self.clearStaleTokenIfCurrent(generation: generation)
            if plan.requestsPermission {
                await self.requestPermissionIfNeeded()
            }
            guard let deliverable = plan.deliverable else { return }
            await self.handleLiveCompletion(resultingState: deliverable, generation: generation)
        }
    }

    /// Clears the staleness token, but only if `generation` is still the most recently allocated one
    /// (review round 3, S2-F3) — mirrors the guard `handleLiveCompletion` already applies to the
    /// ASSIGNMENT below. Before this existed, `observe`'s `Task` cleared the token
    /// unconditionally: since these `Task`s are unstructured and can resume — or even BEGIN
    /// running their synchronous prefix — in either order (`observationGeneration`'s own doc), an
    /// OLDER invocation's belated clear could wipe a NEWER, still-current token a later `observe`
    /// call had already written. AC-09's "no cross-session effect" survived regardless — the token
    /// merely read `nil` instead of someone else's id — but that still silently broke AC-07's
    /// "tapping an action issues the same command the popover button would" for the notification
    /// the Engineer actually tapped: a stale-guarded no-op is not the same as the command firing.
    ///
    /// `internal`, not `private`: exposed so a test can drive the exact generation ordering
    /// directly (mirroring `handleLiveCompletion`'s own `generation` parameter), without depending
    /// on unstructured `Task` scheduling order, which this file's own doc already documents as
    /// unreliable and therefore unusable as a deterministic test seam.
    func clearStaleTokenIfCurrent(generation: Int) {
        guard generation == currentObservationGeneration else { return }
        currentActionableNotificationID = nil
    }

    /// T4: request delivery for a live completion, with the action(s) matching `resultingState`
    /// (AC-07). T5 (AC-07b): a `resultingState` that auto-start has already chained PAST — a
    /// running `.breakRunning`/`.focus`, not the waiting `.overtime`/`.awaitingNext` — still
    /// delivers, but informational-only, since there's nothing left for the Engineer to start.
    ///
    /// `generation`, `nil` by default (a direct-call test passes none): `observe` passes its own
    /// captured generation (F8), so only the invocation still current when it's ready to assign the
    /// staleness token actually does. "Current" also requires no later transition awaiting fan-out
    /// (review round 12, R12-F8), which a notifier with no `transitionFanOut` never reports.
    func handleLiveCompletion(resultingState: TimerState, generation: Int? = nil) async {
        // AC-10: fresh on EVERY attempt — never gated on `hasRequestedPermission` or any cached
        // status, so a permission granted later (via System Settings, outside the app) resumes
        // delivery on the very next completion with no app-side reset.
        guard await center.currentAuthorizationStatus() == .authorized else { return }
        guard var (request, isActionable) = Self.makeRequest(for: resultingState) else { return }
        // Superseded two ways (review round 12, R12-F8): a newer `observe` has run, or a later
        // transition has changed `controller.state` and still awaits its fan-out. The second is the
        // delivery twin of `handleTappedAction`'s gate — this call runs after its OWN fan-out has
        // begun, so a pending one is always a later transition, and the tap it would arm a button
        // for is one `handleTappedAction` now rejects. Both are read here, AFTER the authorization
        // `await`, so a transition the Engineer makes while that check is in flight still counts
        // (review round 13, R13-T1: `fanOutPendingDuringTheAuthorizationCheckDowngrades`).
        let isCurrent = (generation == nil || generation == currentObservationGeneration)
            && transitionFanOut?.hasTransitionAwaitingFanOut != true

        // A notification found superseded when `isCurrent` is read above delivers INFORMATIONAL
        // copy, not dead buttons (review round 5, R5-F12 — round 4 carried this as an undecided
        // note). One superseded LATER, while `center.add` below is in flight, was current when read,
        // so it is posted with its buttons; the transition's own clear leaves no token for them to
        // match, and a tap on them is a no-op (review round 15, R15-S1; review round 16, R16-S2:
        // `transitionDuringTheAddLeavesNoStaleToken` asserts the posted category, the cleared token,
        // and that tapping the posted button leaves the controller where it was).
        //
        // The staleness token below is only armed when current, so an action button on a
        // notification found superseded here is guaranteed to be rejected by `handleTappedAction`.
        // Shipping a button that cannot do anything is worse than saying plainly that the moment has
        // passed, and it is the same situation AC-07b already has an answer for: when there is
        // nothing left for the Engineer to start, the notification is informational. This makes the
        // two agree.
        if isActionable, !isCurrent {
            request = Self.informationalRequest(like: request)
            isActionable = false
        }

        // `observe` already cleared this at the top of its own Task; only actionable requests
        // re-arm it, one per live notification (T5, AC-09) — and only if, when `isCurrent` was read
        // above, no newer `observe`, of any origin, had run since this one's generation was captured
        // (F8) and no later transition awaited its fan-out (R12-F8).
        //
        // Armed BEFORE `center.add`, never after it (review round 14, R14-T2). `isCurrent` is not
        // re-read across that suspension: a transition observed while the post is in flight is
        // handled by its own `observe` Task's clear, which only works if the arm has already
        // happened. Armed after the add, the stale answer would overwrite that clear and leave the
        // superseded notification's id armed. `transitionDuringTheAddLeavesNoStaleToken` requires the
        // token armed while the add is held, so it fails an arm moved after the add at that require,
        // whether or not `isCurrent` is re-read there (review round 15, R15-O2).
        if isActionable, isCurrent {
            currentActionableNotificationID = request.identifier
        }
        try? await center.add(request)
    }

    /// The same notification, stripped of its action category (review round 5, R5-F12). Keeps the
    /// title/body — the Engineer still wants to know the segment ended — and swaps only the category,
    /// so no button is offered that `handleTappedAction` would reject. Reuses the request identifier
    /// so nothing downstream has to care which branch built it.
    private static func informationalRequest(like request: UNNotificationRequest) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = request.content.title
        content.body = request.content.body
        content.categoryIdentifier = informationalCategory
        return UNNotificationRequest(identifier: request.identifier, content: content, trigger: nil)
    }

    /// `nil` for a state that is not itself a notifiable boundary (`.idle`, `.paused` — a
    /// TIMER-origin transition never lands on either, but `handleLiveCompletion` is also callable
    /// directly in tests). The `Bool` says whether the built request carries action buttons
    /// (AC-07) vs. is informational-only (AC-07b).
    private static func makeRequest(for state: TimerState) -> (UNNotificationRequest, isActionable: Bool)? {
        let content = UNMutableNotificationContent()
        let isActionable: Bool
        switch state {
        case .overtime:
            content.title = "Focus complete"
            content.body = "Your planned focus time is up — still counting."
            content.categoryIdentifier = overtimeCategory
            isActionable = true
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
            isActionable = true
        case .focus:
            // AC-07b: auto-start already chained straight into the next focus.
            content.title = "Break complete"
            content.body = "The next focus has already started."
            content.categoryIdentifier = informationalCategory
            isActionable = false
        case .breakRunning:
            // AC-07b: auto-start already chained straight into the break.
            content.title = "Focus complete"
            content.body = "Your break has already started."
            content.categoryIdentifier = informationalCategory
            isActionable = false
        default:
            return nil
        }
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        return (request, isActionable)
    }

    /// The staleness check and dispatch for a tapped notification action, reached from the
    /// `UNUserNotificationCenterDelegate` below via `receiveTappedAction` — kept separate and
    /// directly callable so a test can exercise the staleness/dispatch logic without constructing a
    /// real `UNNotificationResponse` (no usable public initializer). AC-09: a tap whose notification id
    /// no longer matches the CURRENT actionable one — because a later transition, of ANY origin,
    /// already invalidated it in `observe` — is a no-op: the notification is dismissed, no command
    /// is issued.
    ///
    /// A matching id is not enough on its own (review round 11, R11-F5). The token is cleared by
    /// the NEXT transition's fan-out, and that arrives late twice over: the coordinator fans out only
    /// after the transition's store write lands, and `observe` clears only once its `Task` runs. In
    /// either gap `controller.state` has already moved on while the old id still matches — a tap
    /// there dispatched against the new state (A's "Start Break" starting B's break). So the tap is
    /// also a no-op while `transitionFanOut` reports a transition not yet fanned out, or while an
    /// observation's `Task` has not started. Both gaps end in a clear, so rejecting early changes
    /// only when the no-op happens, never which taps count. Pinned by
    /// `SessionFlowIntegrationTests.staleTapDuringAnInFlightWriteIsANoOp` and
    /// `NotificationManagerStalenessTests.tapBeforeTheObservationsClearHasRunIsANoOp`.
    func handleTappedAction(notificationID: String, actionIdentifier: String) {
        guard notificationID == currentActionableNotificationID,
              newestStartedObservationGeneration == currentObservationGeneration,
              transitionFanOut?.hasTransitionAwaitingFanOut != true
        else { return }
        currentActionableNotificationID = nil
        switch actionIdentifier {
        case Self.startNextActionIdentifier: controller?.startNext()
        case Self.finishOvertimeActionIdentifier: controller?.finishOvertime()
        case Self.convertToBreakActionIdentifier: controller?.convertToBreak()
        default: break
        }
    }

    /// Everything the `didReceive` delegate callback does after reading the two identifiers off the
    /// response: hop to the main actor, dispatch the tap, then call the OS's completion handler.
    /// Split out of the delegate method (review round 10, R10-F1) because `UNNotificationResponse`
    /// has no usable public initializer, so the delegate method itself cannot be driven from a
    /// test — before this, the hop and the completion call ran in no test at all, and deleting the
    /// dispatch left every notification button dead with the gate green. Tests cover this method
    /// onward, entered through `fakeCenter.delegate as? NotificationManager` — the delegate
    /// `wireNotificationAndSound` installs — by
    /// `SessionFlowIntegrationTests.delegateEntryTapIssuesItsOwnCommand(tap:)` (each action) and
    /// `wireNotificationAndSoundWiresBothObserversTheControllerAndTheMuteStore`. What runs in no
    /// test is the delegate method's one statement: reading `response.notification.request.identifier`
    /// and `response.actionIdentifier` and forwarding them here. Deleting that call, or swapping its
    /// two arguments, is uncaught — recorded as debt in `sad.md` §11 (review round 11, R11-F6).
    nonisolated func receiveTappedAction(
        notificationID: String,
        actionIdentifier: String,
        completion: @escaping @Sendable () -> Void
    ) {
        Task { @MainActor [weak self] in
            self?.onResponse?()
            self?.handleTappedAction(notificationID: notificationID, actionIdentifier: actionIdentifier)
            completion()
        }
    }
}

extension NotificationManager: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        receiveTappedAction(
            notificationID: response.notification.request.identifier,
            actionIdentifier: response.actionIdentifier,
            completion: completionHandler
        )
    }

    /// Without this delegate method, macOS suppresses a notification's banner entirely whenever
    /// FocusBar itself is the frontmost app (review session-flow round 2, R2-F1) — reachable any
    /// time the popover's text fields or the Settings window have focus, which a completion firing
    /// mid-edit easily hits. Like `didReceive`'s, this body runs in no test (`UNNotification` has
    /// no public initializer): only the constant it passes is asserted — the same `sad.md` §11 entry.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler(Self.presentationOptionsWhileAppIsActive)
    }
}

extension NotificationManager {
    /// `.banner` + `.list`, never `.sound` (AC-11/F11: the app plays its own sound via
    /// `SoundPlayer`, independently of delivery — carrying `.sound` here would let a delivered
    /// notification play a SECOND, system-chosen sound on top of it). A plain constant, not inlined
    /// into `willPresent`, so a test can assert the actual value — `UNNotification` has no public
    /// initializer, so the delegate method itself cannot be driven directly from a test.
    nonisolated static let presentationOptionsWhileAppIsActive: UNNotificationPresentationOptions = [.banner, .list]
}
