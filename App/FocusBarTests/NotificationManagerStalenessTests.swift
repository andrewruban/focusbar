import Testing
import Foundation
import UserNotifications
import FocusCore
@testable import FocusBar

/// Lets a test control the ORDER two concurrent `currentAuthorizationStatus()` calls resolve in —
/// the async-ordering race regression test (review F8) needs to hold an earlier call's authorization
/// check suspended while a later one resolves immediately, then release the earlier one afterwards.
@MainActor
final class OrderControllableNotificationCentering: UserNotificationCentering {
    /// When `true` (the default), every call resolves immediately with `.authorized`. Set to
    /// `false` before a call that should hang until `releaseOldest()` is called.
    var releaseAutomatically = true
    private var pendingContinuations: [CheckedContinuation<UNAuthorizationStatus, Never>] = []
    private(set) var addedRequests: [UNNotificationRequest] = []

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool { true }

    func currentAuthorizationStatus() async -> UNAuthorizationStatus {
        if releaseAutomatically { return .authorized }
        return await withCheckedContinuation { pendingContinuations.append($0) }
    }

    func add(_ request: UNNotificationRequest) async throws { addedRequests.append(request) }
    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {}
    func setDelegate(_ delegate: (any UNUserNotificationCenterDelegate)?) {}

    /// Resumes the OLDEST still-suspended `currentAuthorizationStatus()` call with `.authorized`.
    func releaseOldest() {
        guard !pendingContinuations.isEmpty else { return }
        pendingContinuations.removeFirst().resume(returning: .authorized)
    }
}

/// A `TransitionFanOutTracking` a test flips by hand — so a transition can start awaiting its fan-out
/// at a chosen moment, e.g. while a delivery is held in its authorization check (review round 13,
/// R13-T1).
@MainActor
final class StubTransitionFanOut: TransitionFanOutTracking {
    var hasTransitionAwaitingFanOut = false
}

/// Holds every `add(_:)` suspended until `releaseHeldAdd()` — so a transition can be observed while
/// a delivery is inside its post to the notification center (review round 14, R14-T2). Authorization
/// always resolves immediately. `heldAddCount` lets a test REQUIRE that the delivery reached `add`,
/// rather than assume it from a sleep.
@MainActor
final class AddHoldingNotificationCentering: UserNotificationCentering {
    private var heldAdds: [CheckedContinuation<Void, Never>] = []
    private(set) var addedRequests: [UNNotificationRequest] = []
    var heldAddCount: Int { heldAdds.count }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool { true }
    func currentAuthorizationStatus() async -> UNAuthorizationStatus { .authorized }

    func add(_ request: UNNotificationRequest) async throws {
        await withCheckedContinuation { heldAdds.append($0) }
        addedRequests.append(request)
    }

    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {}
    func setDelegate(_ delegate: (any UNUserNotificationCenterDelegate)?) {}

    /// Resumes the oldest held `add(_:)`.
    func releaseHeldAdd() {
        guard !heldAdds.isEmpty else { return }
        heldAdds.removeFirst().resume()
    }
}

/// Holds every `requestAuthorization(options:)` suspended until `releaseHeldPermissionRequest()` —
/// so a test can look at the staleness token while a manual focus start's `observe` `Task` is inside
/// its permission request (review round 15, R15-T1). Authorization status and `add(_:)` resolve
/// immediately, so a live completion arms its token as usual. `heldPermissionRequestCount` lets a
/// test REQUIRE that the request is held, rather than assume it from a sleep; it is also the count
/// `secondManualStartDuringAHeldPermissionRequestDoesNotRequestAgain` asserts on (review round 16,
/// R16-T1). It is derived from the stored continuations, not a separate counter, so a request is
/// only counted once it is really held.
///
/// Keep its methods main-actor isolated (review round 17, R17-Q1; corrected round 18, R18-Q2): that
/// test relies on a request being stored before the requesting `Task` first suspends, which holds
/// only while this fake runs on the caller's actor. The lever is `UserNotificationCentering`'s own
/// `@MainActor`, which this conformance inherits — so removing the attribute here alone should change
/// nothing, while removing the protocol's, or marking a witness `nonisolated`, would (reasoned from
/// Swift's conformance isolation inference, not run).
@MainActor
final class PermissionHoldingNotificationCentering: UserNotificationCentering {
    private var heldPermissionRequests: [CheckedContinuation<Void, Never>] = []
    private(set) var addedRequests: [UNNotificationRequest] = []
    var heldPermissionRequestCount: Int { heldPermissionRequests.count }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        await withCheckedContinuation { heldPermissionRequests.append($0) }
        return true
    }
    func currentAuthorizationStatus() async -> UNAuthorizationStatus { .authorized }
    func add(_ request: UNNotificationRequest) async throws { addedRequests.append(request) }
    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {}
    func setDelegate(_ delegate: (any UNUserNotificationCenterDelegate)?) {}

    /// Resumes the oldest held `requestAuthorization(options:)`.
    func releaseHeldPermissionRequest() {
        guard !heldPermissionRequests.isEmpty else { return }
        heldPermissionRequests.removeFirst().resume()
    }
}

/// T5 (AC-07b, AC-09): the auto-start-chained informational branch, and the stale-action no-op.
///
/// `.timeLimit` (review round 9, R9-F5's sweep): `OrderControllableNotificationCentering` holds
/// `currentAuthorizationStatus()` calls on continuations only `releaseOldest()` resumes, and
/// `AddHoldingNotificationCentering` (review round 14) holds `add(_:)` calls the same way until
/// `releaseHeldAdd()`, and `PermissionHoldingNotificationCentering` (review round 15) holds
/// `requestAuthorization(options:)` until `releaseHeldPermissionRequest()`, so a regression that
/// changes how many checks, posts or permission requests a case makes, or when, can strand one —
/// and Swift Testing applies no default limit.
@MainActor
@Suite("NotificationManager — staleness + informational branch (T5)", .timeLimit(.minutes(1)))
struct NotificationManagerStalenessTests {

    @Test("auto-start chaining straight into a running break delivers an INFORMATIONAL notification — no actionable token (AC-07b)")
    func chainedIntoBreakIsInformational() async {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        await sut.handleLiveCompletion(resultingState: .breakRunning(.shortBreak, remaining: .seconds(300)))

        #expect(fake.addedRequests.count == 1)
        #expect(fake.addedRequests.first?.content.categoryIdentifier == "session-flow.informational")
        #expect(sut.currentActionableNotificationID == nil, "an informational notification must never be actionable")
    }

    @Test("auto-start chaining straight into the next focus delivers an INFORMATIONAL notification — no actionable token (AC-07b)")
    func chainedIntoFocusIsInformational() async {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        await sut.handleLiveCompletion(resultingState: .focus(remaining: .seconds(1500)))

        #expect(fake.addedRequests.count == 1)
        #expect(fake.addedRequests.first?.content.categoryIdentifier == "session-flow.informational")
        #expect(sut.currentActionableNotificationID == nil)
    }

    @Test("the informational category carries no actions at all")
    func informationalCategoryHasNoActions() {
        let fake = FakeUserNotificationCentering()
        _ = NotificationManager(center: fake)

        let informational = fake.registeredCategories.first { $0.identifier == "session-flow.informational" }
        #expect(informational?.actions.isEmpty == true)
    }

    @Test("tapping the action on the CURRENT actionable notification issues the matching command")
    func tappingCurrentNotificationIssuesCommand() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(
            AppSettings(
                focusDuration: .seconds(1), shortBreakDuration: .seconds(300), longBreakDuration: .seconds(900),
                focusesBeforeLongBreak: 4, overtimeEnabled: false, autoStartEnabled: false
            ),
            isLaunchSeed: true
        )
        controller.start(focusDuration: .seconds(1), title: nil)
        clock.advance(by: .seconds(1))
        controller.tick() // -> .awaitingNext(next: .shortBreak)

        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)
        sut.controller = controller

        await sut.handleLiveCompletion(resultingState: controller.state)
        let notificationID = try #require(sut.currentActionableNotificationID)

        sut.handleTappedAction(notificationID: notificationID, actionIdentifier: NotificationManager.startNextActionIdentifier)

        guard case .breakRunning = controller.state else {
            Issue.record("expected the tap to issue startNext(), landing in .breakRunning; got \(controller.state)"); return
        }
    }

    /// The two overtime actions' dispatch (review round 7, R7-F4). Until round 7 only
    /// `startNextActionIdentifier` was ever passed to `handleTappedAction` in any test; swapping the
    /// Finish and Convert-to-Break cases' commands left the whole app bundle green (mutations B07 /
    /// B07d, executed). AC-07: "tapping an action issues the same command the equivalent popover
    /// button would". With auto-start off the two commands land in DIFFERENT states, which is what
    /// lets each test tell its own command from the other one.
    private func overtimeWithActionableNotification() async throws -> (SessionController, NotificationManager, String) {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(
            AppSettings(
                focusDuration: .seconds(1), shortBreakDuration: .seconds(300), longBreakDuration: .seconds(900),
                focusesBeforeLongBreak: 4, overtimeEnabled: true, autoStartEnabled: false
            ),
            isLaunchSeed: true
        )
        controller.start(focusDuration: .seconds(1), title: nil)
        clock.advance(by: .seconds(1))
        controller.tick()
        guard case .overtime = controller.state else {
            Issue.record("sanity: overtimeEnabled must carry the finished focus into .overtime, got \(controller.state)")
            throw CancellationError()
        }

        let sut = NotificationManager(center: FakeUserNotificationCentering())
        sut.controller = controller
        await sut.handleLiveCompletion(resultingState: controller.state)
        let notificationID = try #require(sut.currentActionableNotificationID, "sanity: an overtime notification must be actionable")
        return (controller, sut, notificationID)
    }

    @Test("tapping Finish on an overtime notification issues finishOvertime() — with auto-start off, the next segment awaits (AC-07, R7-F4)")
    func tappingFinishIssuesFinishOvertime() async throws {
        let (controller, sut, notificationID) = try await overtimeWithActionableNotification()

        sut.handleTappedAction(notificationID: notificationID, actionIdentifier: NotificationManager.finishOvertimeActionIdentifier)

        #expect(
            controller.state == .awaitingNext(next: .shortBreak),
            "Finish must issue finishOvertime() — with auto-start off that awaits the next segment; a running break means the tap issued convertToBreak() instead"
        )
    }

    @Test("tapping Convert to Break on an overtime notification issues convertToBreak() — the break starts running (AC-07, R7-F4)")
    func tappingConvertToBreakIssuesConvertToBreak() async throws {
        let (controller, sut, notificationID) = try await overtimeWithActionableNotification()

        sut.handleTappedAction(notificationID: notificationID, actionIdentifier: NotificationManager.convertToBreakActionIdentifier)

        guard case .breakRunning(.shortBreak, _) = controller.state else {
            Issue.record("Convert to Break must issue convertToBreak(), landing in a running short break; got \(controller.state) — .awaitingNext means the tap issued finishOvertime() instead")
            return
        }
    }

    @Test("tapping a STALE notification (superseded by a later transition of any origin) is a no-op — no command issued (AC-09)")
    func tappingStaleNotificationIsANoOp() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(
            AppSettings(
                focusDuration: .seconds(1), shortBreakDuration: .seconds(300), longBreakDuration: .seconds(900),
                focusesBeforeLongBreak: 4, overtimeEnabled: false, autoStartEnabled: false
            ),
            isLaunchSeed: true
        )
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)
        sut.controller = controller
        coordinator.addObserver { state, session, origin in sut.observe(state, session, origin) }
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1), title: "session A")
        clock.advance(by: .seconds(1))
        controller.tick() // -> .awaitingNext(next: .shortBreak) — "session A"'s completion, fanned out through the coordinator
        try await Task.sleep(for: .milliseconds(30))
        let staleNotificationID = try #require(sut.currentActionableNotificationID)

        // Meanwhile the Engineer cancels manually — no new live completion, just an ordinary
        // (.command-origin) transition — which the SAME fan-out path invalidates the token through.
        controller.cancel()
        try await Task.sleep(for: .milliseconds(30))
        // The invalidation itself, asserted (review round 10, R10-F2). The tap below cannot show it:
        // from `.idle` the engine rejects `startNext()` whether or not the token survived — so with
        // the clear deleted outright (mutation RUN-noclear) this test still passed.
        let invalidated = await eventually { sut.currentActionableNotificationID == nil }
        #expect(invalidated, "the cancel's .command fan-out must clear session A's token — left set, a later session reaching .awaitingNext without a fan-out (a wake reconcile) would accept A's stale tap")

        sut.handleTappedAction(notificationID: staleNotificationID, actionIdentifier: NotificationManager.startNextActionIdentifier)

        #expect(controller.state == .idle, "the stale tap must not have chained startNext() — the engine stays exactly where cancel() left it")
    }

    /// The clear a `.command` event is owed even though it delivers nothing (review round 10,
    /// R10-F2). `observationPlan(for:origin:)` makes a `.command` plan with no deliverable, and
    /// `run(_:generation:)` still spawns its `Task` — for this clear, and at a manual focus start for
    /// AC-10's permission request too. Nothing asserted the clear: with it deleted (mutation
    /// RUN-noclear), or run only when the plan has a deliverable (RUN-clearTimerOnly), the full
    /// bundle passed. The shipped consequence: session A's notification arrives, the Engineer
    /// cancels and starts focus B, B completes during sleep and wake's reconcile lands in
    /// `.awaitingNext` with no fan-out — so no new token is armed, and tapping A's stale "Start
    /// Break" starts B's break.
    @Test(
        "a .command transition clears the current actionable token though it delivers nothing (AC-09, review round 10 R10-F2)",
        arguments: [
            TimerState.idle,                                       // cancel()
            .focus(remaining: .seconds(1500)),                     // a manual start
            .breakRunning(.shortBreak, remaining: .seconds(300)), // startNext() / convertToBreak()
            .awaitingNext(next: .shortBreak),                      // finishOvertime()
        ]
    )
    func commandTransitionClearsTheCurrentToken(state: TimerState) async throws {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        sut.observe(.overtime(elapsed: .zero), nil, .timer)
        let armed = await eventually { sut.currentActionableNotificationID != nil }
        try #require(armed, "sanity: the live overtime crossing arms a token")

        sut.observe(state, nil, .command)

        let cleared = await eventually { sut.currentActionableNotificationID == nil }
        #expect(cleared, "a .command transition to \(state) must clear the token it superseded")
        #expect(fake.addedRequests.count == 1, "and must deliver nothing itself (AC-07's carve-out)")
    }

    /// The window between an observation and its clear (review round 11, R11-F5). `observe` returns
    /// before its `Task` runs the clear, so a tap handled in the same main-actor turn — as the
    /// delegate's hop can be, queued ahead of that `Task` — still matched the superseded token and
    /// dispatched against the NEW state. Here the controller really is in `.awaitingNext`, so a
    /// dispatched `startNext()` would visibly start a break.
    @Test("a tap handled after an observation but before its Task has cleared the token is a no-op (AC-09, review round 11 R11-F5)")
    func tapBeforeTheObservationsClearHasRunIsANoOp() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(
            AppSettings(
                focusDuration: .seconds(1), shortBreakDuration: .seconds(300), longBreakDuration: .seconds(900),
                focusesBeforeLongBreak: 4, overtimeEnabled: false, autoStartEnabled: false
            ),
            isLaunchSeed: true
        )
        controller.start(focusDuration: .seconds(1), title: nil)
        clock.advance(by: .seconds(1))
        controller.tick() // -> .awaitingNext(next: .shortBreak)
        let sut = NotificationManager(center: FakeUserNotificationCentering())
        sut.controller = controller
        sut.observe(controller.state, nil, .timer)
        let armed = await eventually { sut.currentActionableNotificationID != nil }
        let staleID = try #require(sut.currentActionableNotificationID, "sanity: the live completion arms a token (armed: \(armed))")

        // A later transition is observed; its Task has not run yet when the tap is handled.
        sut.observe(.awaitingNext(next: .shortBreak), nil, .command)
        sut.handleTappedAction(notificationID: staleID, actionIdentifier: NotificationManager.startNextActionIdentifier)

        #expect(
            controller.state == .awaitingNext(next: .shortBreak),
            "a tap superseded by an observed transition must be a no-op even before that transition's Task clears the token — got \(controller.state)"
        )
    }

    @Test("a second live completion invalidates the previous notification's token, even before any tap (AC-09)")
    func secondLiveCompletionInvalidatesThePrevious() async throws {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        await sut.handleLiveCompletion(resultingState: .awaitingNext(next: .shortBreak))
        let firstID = try #require(sut.currentActionableNotificationID)

        await sut.handleLiveCompletion(resultingState: .awaitingNext(next: .focus))
        let secondID = try #require(sut.currentActionableNotificationID)

        #expect(firstID != secondID)
        sut.handleTappedAction(notificationID: firstID, actionIdentifier: NotificationManager.startNextActionIdentifier)
        #expect(sut.currentActionableNotificationID == secondID, "the stale (first) tap must not have cleared the SECOND, still-current token")
    }

    @Test("an OLDER live completion's delayed authorization check can never overwrite a NEWER completion's staleness token (review F8: async-ordering guard)")
    func olderDelayedCompletionNeverClobbersNewerToken() async throws {
        let fake = OrderControllableNotificationCentering()
        let sut = NotificationManager(center: fake)

        fake.releaseAutomatically = false
        sut.observe(.awaitingNext(next: .shortBreak), nil, .timer) // completion #1 — its authorization check hangs
        try await Task.sleep(for: .milliseconds(20))

        fake.releaseAutomatically = true
        sut.observe(.awaitingNext(next: .focus), nil, .timer) // completion #2 — resolves immediately, sets the token
        try await Task.sleep(for: .milliseconds(20))
        let newerID = try #require(sut.currentActionableNotificationID)

        fake.releaseOldest() // let completion #1's authorization check finally resolve
        try await Task.sleep(for: .milliseconds(20))

        #expect(sut.currentActionableNotificationID == newerID, "the older, just-resolved completion must not overwrite the newer, still-current token")
    }

    @Test("an OLDER invocation's belated CLEAR must never wipe a NEWER, already-set token (review round 3, S2-F3)")
    func olderBelatedClearNeverWipesNewerToken() async throws {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        // Two genuine `observe()` calls, allocating generations 1 and 2 in order and letting each
        // one's own Task run to completion — this is the ordinary, non-racing case, and leaves
        // generation 2's token as the current one.
        sut.observe(.awaitingNext(next: .shortBreak), nil, .timer)
        try await Task.sleep(for: .milliseconds(20))
        sut.observe(.awaitingNext(next: .focus), nil, .timer)
        try await Task.sleep(for: .milliseconds(20))
        let newerID = try #require(sut.currentActionableNotificationID, "sanity: generation 2's own Task must have set the token")

        // Generation 1's `observe` Task is modeled as running its CLEAR late — after generation 2
        // has already both cleared (harmlessly, onto `nil`) and set its own token above. Driven
        // directly, since real unstructured-`Task` scheduling order is exactly the non-determinism
        // this guard exists to be safe under (see `clearStaleTokenIfCurrent`'s own doc) and is not a
        // reliable thing to reproduce deterministically by racing real `Task`s in a test.
        sut.clearStaleTokenIfCurrent(generation: 1)

        #expect(
            sut.currentActionableNotificationID == newerID,
            "a stale (generation 1) invocation's clear must be a no-op once a NEWER generation is current — it must never wipe the newer token"
        )
    }

    @Test("the CURRENT generation's own clear still clears normally (sanity for clearStaleTokenIfCurrent)")
    func currentGenerationClearStillClears() async throws {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        sut.observe(.awaitingNext(next: .shortBreak), nil, .timer)
        try await Task.sleep(for: .milliseconds(20))
        #expect(sut.currentActionableNotificationID != nil, "sanity: a token is set before the clear under test")

        sut.clearStaleTokenIfCurrent(generation: 1)

        #expect(sut.currentActionableNotificationID == nil, "the clear must still work when its generation IS the current one — this guard must not turn into a permanent no-op")
    }

    @Test("tapping an informational notification's (nonexistent) action is a no-op — there is no token to match")
    func tappingInformationalNotificationIsANoOp() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)
        sut.controller = controller

        await sut.handleLiveCompletion(resultingState: .breakRunning(.shortBreak, remaining: .seconds(300)))
        let informationalID = try #require(fake.addedRequests.first?.identifier)

        sut.handleTappedAction(notificationID: informationalID, actionIdentifier: NotificationManager.startNextActionIdentifier)

        #expect(controller.state == .idle, "an informational notification was never actionable — tapping it must never issue a command")
    }

    /// Review round 5, R5-F12. Round 4 recorded this as a carried note — "a superseded-generation
    /// `observe` still delivers an actionable notification whose action is guaranteed to no-op …
    /// decide explicitly and record the choice" — and the decision was never made.
    ///
    /// It is made here: a generation already superseded when `handleLiveCompletion` reads `isCurrent`
    /// delivers INFORMATIONAL copy with no action buttons. (One superseded later, while the post is in
    /// flight, keeps its buttons with no token behind them — `transitionDuringTheAddLeavesNoStaleToken`.)
    /// Delivering buttons that `handleTappedAction` is guaranteed to reject is a worse outcome than
    /// AC-07b's own already-chained case, which this now matches — there, too, there is nothing left
    /// for the Engineer to start, and the notification says so rather than offering a dead control.
    @Test("a completion already superseded when its delivery reads isCurrent delivers an INFORMATIONAL notification, never buttons guaranteed to no-op (AC-07/AC-09)")
    func supersededGenerationDeliversInformationalOnly() async throws {
        let fake = FakeUserNotificationCentering()
        fake.stubbedAuthorizationStatus = .authorized
        let sut = NotificationManager(center: fake)

        // Bump the generation so the one passed below is no longer current.
        sut.observe(.overtime(elapsed: .zero), nil, .timer)
        let firstDelivered = await eventually { fake.addedRequests.count == 1 }
        // `#require` before `addedRequests[0]` (review round 8, R8-F8 — R7-F8's class).
        try #require(firstDelivered, "sanity: the live completion must deliver before its generation can be superseded")
        #expect(
            fake.addedRequests[0].content.categoryIdentifier == "session-flow.overtime",
            "sanity: the CURRENT generation's overtime completion must still carry its action buttons — otherwise this test would pass for the wrong reason"
        )

        await sut.handleLiveCompletion(resultingState: .overtime(elapsed: .zero), generation: 0)

        let stale = try #require(fake.addedRequests.last, "the superseded completion must still be delivered — it is informational, not suppressed")
        #expect(fake.addedRequests.count == 2)
        #expect(
            stale.content.categoryIdentifier == "session-flow.informational",
            "a superseded generation must deliver informational copy with no actions; it delivered '\(stale.content.categoryIdentifier)', whose buttons handleTappedAction is guaranteed to reject"
        )
    }

    /// R12-F8's check is read AFTER `handleLiveCompletion`'s authorization `await`, not before it
    /// (review round 13, R13-T1). The Engineer can act from the popover while that XPC call is in
    /// flight; a check read at entry would miss the transition, ship a live "Start Break" and arm a
    /// token that `handleTappedAction`'s fan-out gate then rejects — the dead button R5-F12 and R12-F8
    /// exist to prevent. `completionDeliveredBehindAPendingTransitionIsInformational` cannot show this:
    /// its transition is pending before delivery begins, so it passes on either side of the `await`.
    @Test("a transition that starts awaiting fan-out while the authorization check is suspended still downgrades the notification (AC-07/AC-09, R13-T1)")
    func fanOutPendingDuringTheAuthorizationCheckDowngrades() async throws {
        let fake = OrderControllableNotificationCentering()
        fake.releaseAutomatically = false
        let sut = NotificationManager(center: fake)
        let fanOut = StubTransitionFanOut()
        sut.transitionFanOut = fanOut

        let delivery = Task { await sut.handleLiveCompletion(resultingState: .awaitingNext(next: .shortBreak)) }
        try await Task.sleep(for: .milliseconds(20)) // the delivery is now suspended in its authorization check
        #expect(fake.addedRequests.isEmpty, "sanity: the delivery must still be suspended in its authorization check")

        fanOut.hasTransitionAwaitingFanOut = true // the Engineer acts; the command's write is queued
        fake.releaseOldest()
        await delivery.value

        let delivered = try #require(fake.addedRequests.first, "sanity: the completion is still delivered — informational, not suppressed")
        #expect(
            delivered.content.categoryIdentifier == "session-flow.informational",
            "a transition queued during the authorization check must downgrade the notification — got '\(delivered.content.categoryIdentifier)'"
        )
        #expect(sut.currentActionableNotificationID == nil, "and must arm no staleness token")
    }

    /// The control for `fanOutPendingDuringTheAuthorizationCheckDowngrades`: the same held delivery
    /// with nothing pending keeps its buttons, so the downgrade above is the fan-out's doing, not the
    /// hold's.
    @Test("control: with no transition pending, the same held delivery stays actionable (R13-T1)")
    func heldDeliveryWithNothingPendingStaysActionable() async throws {
        let fake = OrderControllableNotificationCentering()
        fake.releaseAutomatically = false
        let sut = NotificationManager(center: fake)
        let fanOut = StubTransitionFanOut()
        sut.transitionFanOut = fanOut

        let delivery = Task { await sut.handleLiveCompletion(resultingState: .awaitingNext(next: .shortBreak)) }
        try await Task.sleep(for: .milliseconds(20))
        fake.releaseOldest()
        await delivery.value

        let delivered = try #require(fake.addedRequests.first, "sanity: the held completion is delivered once released")
        #expect(delivered.content.categoryIdentifier == "session-flow.awaitingBreak", "nothing pending, so the held delivery keeps its Start Break button")
        #expect(sut.currentActionableNotificationID == delivered.identifier, "and arms its token")
    }

    /// `handleLiveCompletion` arms the token BEFORE `await center.add`, not after it (review round
    /// 14, R14-T2 — R13-T1's "when is it read" rule at the next suspension point). `isCurrent` is
    /// computed before the add; arming after it would act on that stale answer, overwriting the
    /// clear of a transition observed while the post was in flight and leaving the superseded
    /// notification's id armed. No other fake suspends inside `add`, so with the arm moved below it
    /// (mutation NM-armAfterAdd) the full bundle passed.
    ///
    /// Driven through `observe(… .timer)` with a real generation (review round 15, R15-O1), the path
    /// production takes, not a direct nil-generation `handleLiveCompletion` call. The token is
    /// REQUIRED armed while the add is held (R15-O2), so the test stands on its own and pins the
    /// arm-before-add order literally, as the arm site's "never after it" does. That require is
    /// also why the test fails when the arm is moved after the add, even with `isCurrent` re-read
    /// there.
    ///
    /// The notification it posts keeps its buttons (R15-S1): `isCurrent` was true when read, so
    /// nothing downgraded it. The transition's cleared token is what makes a tap on them a no-op,
    /// which is the residual the R5-F12 downgrade cannot reach — so the test taps the posted button
    /// and requires the controller unchanged (review round 16, R16-S2; with `handleTappedAction`'s
    /// id check removed, mutation TAP-idGate, that tap starts a break and this test fails).
    @Test("a transition observed while the delivery is inside center.add leaves no stale token armed (AC-09, R14-T2)")
    func transitionDuringTheAddLeavesNoStaleToken() async throws {
        // The controller is parked in `.awaitingNext` so the tap at the end has something to act on:
        // a `startNext()` dispatched from it would visibly start a break.
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(
            AppSettings(
                focusDuration: .seconds(1), shortBreakDuration: .seconds(300), longBreakDuration: .seconds(900),
                focusesBeforeLongBreak: 4, overtimeEnabled: false, autoStartEnabled: false
            ),
            isLaunchSeed: true
        )
        controller.start(focusDuration: .seconds(1), title: nil)
        clock.advance(by: .seconds(1))
        controller.tick() // -> .awaitingNext(next: .shortBreak)
        let fake = AddHoldingNotificationCentering()
        let sut = NotificationManager(center: fake)
        sut.controller = controller

        sut.observe(.awaitingNext(next: .shortBreak), nil, .timer) // a live completion
        let held = await eventually { fake.heldAddCount == 1 }
        try #require(held, "sanity: the delivery must be held inside center.add, or this test proves nothing")
        try #require(
            sut.currentActionableNotificationID != nil,
            "the token must be armed BEFORE center.add, while the post is still in flight — it is not armed yet"
        )

        // The Engineer starts a new focus while the post is in flight. The token was required armed
        // above, so its going nil proves the focus start's `observe` `Task` has run its clear BEFORE
        // the add is released — a clear landing after a late arm would hide exactly the regression
        // this test exists for.
        sut.observe(.focus(remaining: .seconds(1500)), nil, .command)
        let cleared = await eventually { sut.currentActionableNotificationID == nil }
        try #require(cleared, "sanity: the focus start's observe Task must have run its clear before the add is released")
        fake.releaseHeldAdd()
        let posted = await eventually { fake.addedRequests.count == 1 }
        try #require(posted, "sanity: the completion is still posted once the add is released")
        let request = fake.addedRequests[0]

        #expect(
            request.content.categoryIdentifier == "session-flow.awaitingBreak",
            "current when isCurrent was read, the notification is posted with its buttons — got '\(request.content.categoryIdentifier)'"
        )
        #expect(
            sut.currentActionableNotificationID == nil,
            "a transition observed during the add must leave no token armed — got \(String(describing: sut.currentActionableNotificationID)), the superseded notification's id"
        )

        // The Engineer taps the button the posted notification carries.
        sut.handleTappedAction(notificationID: request.identifier, actionIdentifier: NotificationManager.startNextActionIdentifier)
        #expect(
            controller.state == .awaitingNext(next: .shortBreak),
            "a tap on the buttons of a notification superseded during its add must be a no-op — got \(controller.state)"
        )
    }

    /// `run(_:generation:)` clears the token BEFORE awaiting the permission request, not after it
    /// (review round 15, R15-T1 — the same "which suspension" rule as R13-T1 and R14-T2, at the
    /// `await` in `run` itself). A manual focus start supersedes the notification that is armed. In
    /// production, `requestAuthorization` is an XPC call on the first manual start. If the clear
    /// waited for it, a stale tap arriving during that call would still match the armed token. No
    /// fake held the permission request, so with the clear moved below that `await` (mutation
    /// NM-clearAfterPermission) the full bundle passed.
    @Test("a manual focus start clears the token before its permission request, not after it (AC-09/AC-10, R15-T1)")
    func tokenIsClearedWhileThePermissionRequestIsHeld() async throws {
        let fake = PermissionHoldingNotificationCentering()
        let sut = NotificationManager(center: fake)

        sut.observe(.awaitingNext(next: .shortBreak), nil, .timer)
        let armed = await eventually { sut.currentActionableNotificationID != nil }
        try #require(armed, "sanity: the live completion arms a token")

        sut.observe(.focus(remaining: .seconds(1500)), nil, .command) // a manual focus start
        let held = await eventually { fake.heldPermissionRequestCount == 1 }
        try #require(held, "sanity: the focus start's observe Task must be held inside its permission request, or this test proves nothing")

        #expect(
            sut.currentActionableNotificationID == nil,
            "the superseded token must already be cleared while the permission request is in flight — got \(String(describing: sut.currentActionableNotificationID))"
        )
        fake.releaseHeldPermissionRequest()
    }

    /// `requestPermissionIfNeeded()` sets its one-shot flag BEFORE awaiting the permission request,
    /// not after it (review round 16, R16-T1 — the "which suspension" rule once more, at a write
    /// inside the awaited callee rather than in `run`). The request stays open while the system
    /// prompt is unanswered; the Engineer can cancel and start another focus from the popover in that
    /// time. `requestPermissionIfNeededIsOneShot` calls one after another against a fake that never
    /// suspends, so with the flag moved below that `await` (mutation AW3-flagAfterAwait) the full
    /// bundle passed and the second start asked again.
    ///
    /// What the catch rests on is the barrier's WAIT, not the order its `Task` starts in (review
    /// round 17, R17-Q1 — this doc said "start in order", which `newestStartedObservationGeneration`'s
    /// own doc says Swift does not promise). `eventually` checks once, then suspends, and that
    /// suspension lets every queued main-actor `Task` run, whatever order they start in. Round 17's
    /// runs under AW3-flagAfterAwait: the barrier observed BEFORE `.idle` and the second start, or
    /// replaced by a single `Task.yield()`, still fails the test; the barrier and its wait removed
    /// altogether, the `#expect` runs before the second start's `Task` and the test passes — a
    /// false green. The barrier's post is what makes the wait bounded and positive rather than a
    /// sleep.
    ///
    /// PREMISE: the second start's path to its held request never leaves the main actor.
    /// `requestPermissionIfNeeded` is a same-actor call and the fake's `requestAuthorization` is
    /// main-actor isolated — through `UserNotificationCentering`, which is itself `@MainActor` — so
    /// the request is stored before that `Task` first suspends. If that isolation changed (the
    /// protocol's `@MainActor` removed, or the witness marked `nonisolated`), the second request and
    /// the barrier's post could race, and the count could be read before the second request lands —
    /// reasoned, not run (review round 18, R18-Q2: this said "would").
    @Test("a second manual focus start while the first permission request is in flight does not request again (AC-10, R16-T1)")
    func secondManualStartDuringAHeldPermissionRequestDoesNotRequestAgain() async throws {
        let fake = PermissionHoldingNotificationCentering()
        let sut = NotificationManager(center: fake)
        defer { while fake.heldPermissionRequestCount > 0 { fake.releaseHeldPermissionRequest() } }

        sut.observe(.focus(remaining: .seconds(1500)), nil, .command) // the first manual focus start
        let held = await eventually { fake.heldPermissionRequestCount == 1 }
        try #require(held, "sanity: the first focus start must be held inside its permission request, or this test proves nothing")

        sut.observe(.idle, nil, .command) // the Engineer cancels while the system prompt is up …
        sut.observe(.focus(remaining: .seconds(1500)), nil, .command) // … and starts again
        sut.observe(.awaitingNext(next: .shortBreak), nil, .timer) // the barrier
        let barrier = await eventually { fake.addedRequests.count == 1 }
        try #require(barrier, "sanity: the barrier completion must be posted, or the second start's Task may not have run yet")

        #expect(
            fake.heldPermissionRequestCount == 1,
            "a second manual focus start must not request permission while the first request is still in flight — requested \(fake.heldPermissionRequestCount) times"
        )
    }
}
