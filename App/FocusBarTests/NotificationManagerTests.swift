import Testing
import Foundation
import UserNotifications
import FocusCore
@testable import FocusBar

/// A fake `UserNotificationCentering` — no real system permission dialog, full control over the
/// authorization status a test sees.
@MainActor
final class FakeUserNotificationCentering: UserNotificationCentering {
    var stubbedAuthorizationStatus: UNAuthorizationStatus = .authorized
    var stubbedRequestAuthorizationResult = true
    /// Thrown by `requestAuthorization(options:)` after it is counted, when set — so a test can drive
    /// the request's failure branch, not only its two answers (review round 17, R17-T1).
    var stubbedRequestAuthorizationError: (any Error)?
    private(set) var requestAuthorizationCallCount = 0
    private(set) var lastRequestedOptions: UNAuthorizationOptions?
    private(set) var addedRequests: [UNNotificationRequest] = []
    private(set) var registeredCategories: Set<UNNotificationCategory> = []
    private(set) var currentAuthorizationStatusCallCount = 0
    private(set) var delegate: (any UNUserNotificationCenterDelegate)?

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        requestAuthorizationCallCount += 1
        lastRequestedOptions = options
        if let stubbedRequestAuthorizationError { throw stubbedRequestAuthorizationError }
        return stubbedRequestAuthorizationResult
    }

    func setDelegate(_ delegate: (any UNUserNotificationCenterDelegate)?) {
        self.delegate = delegate
    }

    func currentAuthorizationStatus() async -> UNAuthorizationStatus {
        currentAuthorizationStatusCallCount += 1
        return stubbedAuthorizationStatus
    }

    /// Thrown by `add(_:)` after it is counted, when set — the request is then NOT recorded as added
    /// (review round 18, R18-T1: until then no fake's `add` ever failed).
    var stubbedAddError: (any Error)?
    private(set) var addAttemptCount = 0

    func add(_ request: UNNotificationRequest) async throws {
        addAttemptCount += 1
        if let stubbedAddError { throw stubbedAddError }
        addedRequests.append(request)
    }

    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {
        registeredCategories = categories
    }
}

/// T4: request delivery + fresh permission recheck (AC-07, AC-10).
@MainActor
@Suite("NotificationManager — delivery + permission (T4)")
struct NotificationManagerTests {

    /// How the one permission request is answered. AC-10's Given is the Engineer DECLINING it, yet
    /// until review round 17 (R17-T1) every fake granted: resetting the one-shot after a decline
    /// (mutation REQ-reaskOnDecline) or after a thrown request (REQ-reaskOnThrow) left the full bundle
    /// green.
    enum PermissionAnswer: String, CaseIterable, Sendable {
        case granted, declined, throwing
    }

    struct PermissionRequestFailed: Error {}

    @Test(
        "requestPermissionIfNeeded requests authorization exactly once, even across repeated calls, however the request is answered (AC-10: lazy, first-use only, never asked again after a decline)",
        arguments: PermissionAnswer.allCases
    )
    func requestPermissionIfNeededIsOneShot(answer: PermissionAnswer) async {
        let fake = FakeUserNotificationCentering()
        switch answer {
        case .granted: fake.stubbedRequestAuthorizationResult = true
        case .declined: fake.stubbedRequestAuthorizationResult = false
        case .throwing: fake.stubbedRequestAuthorizationError = PermissionRequestFailed()
        }
        let sut = NotificationManager(center: fake)

        await sut.requestPermissionIfNeeded()
        await sut.requestPermissionIfNeeded()
        await sut.requestPermissionIfNeeded()

        #expect(
            fake.requestAuthorizationCallCount == 1,
            "a \(answer.rawValue) request must still spend the one-shot — the app asked \(fake.requestAuthorizationCallCount) times"
        )
    }

    @Test("requestPermissionIfNeeded requests ONLY .alert — the app never lets a delivered notification carry its own sound (AC-11, review F11)")
    func requestPermissionIfNeededRequestsAlertOnly() async {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        await sut.requestPermissionIfNeeded()

        #expect(fake.lastRequestedOptions == [.alert], "requesting .sound authorization describes a capability the app never uses — SoundPlayer plays the sound itself, independently of delivery")
    }

    @Test("a live completion into .overtime requests delivery with the overtime category (Finish / Convert to Break), carrying no sound of its own (AC-11)")
    func overtimeCompletionRequestsOvertimeCategory() async {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        await sut.handleLiveCompletion(resultingState: .overtime(elapsed: .zero))

        #expect(fake.addedRequests.count == 1)
        #expect(fake.addedRequests.first?.content.categoryIdentifier == "session-flow.overtime")
        #expect(fake.addedRequests.first?.content.sound == nil, "review F12c: a delivered notification must never carry its own sound — SoundPlayer plays it separately")
    }

    @Test("a live completion into awaitingNext(.shortBreak) requests delivery with the awaiting-break category")
    func awaitingBreakCompletionRequestsBreakCategory() async {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        await sut.handleLiveCompletion(resultingState: .awaitingNext(next: .shortBreak))

        #expect(fake.addedRequests.count == 1)
        #expect(fake.addedRequests.first?.content.categoryIdentifier == "session-flow.awaitingBreak")
    }

    @Test("a live completion into awaitingNext(.focus) requests delivery with the awaiting-focus category")
    func awaitingFocusCompletionRequestsFocusCategory() async {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        await sut.handleLiveCompletion(resultingState: .awaitingNext(next: .focus))

        #expect(fake.addedRequests.count == 1)
        #expect(fake.addedRequests.first?.content.categoryIdentifier == "session-flow.awaitingFocus")
    }

    @Test("a non-boundary state (.idle, .paused) requests no delivery at all")
    func nonBoundaryStatesRequestNothing() async {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        await sut.handleLiveCompletion(resultingState: .idle)
        await sut.handleLiveCompletion(resultingState: .paused(Paused(segment: .focus, remaining: .seconds(10))))

        #expect(fake.addedRequests.isEmpty)
    }

    @Test("authorization is checked FRESH on every single attempt — never cached (AC-10)")
    func authorizationCheckedFreshEveryAttempt() async {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        await sut.handleLiveCompletion(resultingState: .overtime(elapsed: .zero))
        await sut.handleLiveCompletion(resultingState: .awaitingNext(next: .shortBreak))
        await sut.handleLiveCompletion(resultingState: .awaitingNext(next: .focus))

        #expect(fake.currentAuthorizationStatusCallCount == 3, "one fresh check per attempt, not a single cached read reused three times")
    }

    /// `.notDetermined` too (review round 18, R18-T2): a live completion can arrive while the first
    /// permission prompt is still unanswered, and until then only `.authorized` and `.denied` ever
    /// reached `handleLiveCompletion` — delivering on anything but `.denied` (mutation AUTH-notDenied)
    /// left the full bundle green.
    @Test(
        "an authorization status other than .authorized delivers nothing and arms no token, without ever throwing or crashing (AC-10)",
        arguments: [UNAuthorizationStatus.denied, .notDetermined]
    )
    func declinedAuthorizationDeliversNothing(status: UNAuthorizationStatus) async {
        let fake = FakeUserNotificationCentering()
        fake.stubbedAuthorizationStatus = status
        let sut = NotificationManager(center: fake)

        await sut.handleLiveCompletion(resultingState: .overtime(elapsed: .zero))

        #expect(fake.addedRequests.isEmpty, "status \(status.rawValue) must deliver nothing")
        #expect(sut.currentActionableNotificationID == nil, "status \(status.rawValue) must arm no token")
    }

    /// A failed post is swallowed, not fatal (review round 18, R18-T1). The real `add` can fail —
    /// e.g. permission revoked in System Settings between the authorization check and the post — and
    /// no fake's `add` ever failed, so `try!` in its place (mutation ADD-tryBang) left the full bundle
    /// green: a crash that would take the timer down with it. A crash here fails `make test`: in
    /// round 19's runs of ADD-tryBang, xcodebuild itself exited 65 every time (4 of 4); run on an
    /// ADD-tryBang bundle, `scripts/check-test-run.sh` (R18-G1) flags the restart too (round 18's
    /// run, and round 20's: check exit 1 — attribution corrected, review round 20, R20-Q2). The
    /// check is what catches the exit-0 case xcodebuild can produce for a crashed case (see its
    /// header for what it does not).
    @Test("a failed notification post neither crashes nor blocks the next completion's delivery (AC-07, AC-10)")
    func failedPostIsSwallowedAndTheNextCompletionStillPosts() async throws {
        let fake = FakeUserNotificationCentering()
        fake.stubbedAddError = NotificationPostFailed()
        let sut = NotificationManager(center: fake)

        await sut.handleLiveCompletion(resultingState: .awaitingNext(next: .shortBreak))
        #expect(fake.addAttemptCount == 1, "sanity: the post was attempted and failed")
        #expect(fake.addedRequests.isEmpty)

        fake.stubbedAddError = nil
        await sut.handleLiveCompletion(resultingState: .awaitingNext(next: .shortBreak))

        let posted = try #require(fake.addedRequests.first, "the next completion must still be posted after a failed one")
        #expect(sut.currentActionableNotificationID == posted.identifier, "and arm its own token")
    }

    struct NotificationPostFailed: Error {}

    @Test("a later-granted authorization resumes delivery on the very next attempt, no app-side reset needed (AC-10)")
    func laterGrantedAuthorizationResumesWithoutReset() async {
        let fake = FakeUserNotificationCentering()
        fake.stubbedAuthorizationStatus = .denied
        let sut = NotificationManager(center: fake)

        await sut.handleLiveCompletion(resultingState: .overtime(elapsed: .zero))
        #expect(fake.addedRequests.isEmpty)

        fake.stubbedAuthorizationStatus = .authorized // e.g. the Engineer granted it via System Settings
        await sut.handleLiveCompletion(resultingState: .awaitingNext(next: .shortBreak))
        #expect(fake.addedRequests.count == 1)
    }

    @Test("categories are registered at init, matching every state's action identifiers")
    func categoriesRegisteredAtInit() {
        let fake = FakeUserNotificationCentering()
        _ = NotificationManager(center: fake)

        let overtimeCategory = fake.registeredCategories.first { $0.identifier == "session-flow.overtime" }
        #expect(Set(overtimeCategory?.actions.map(\.identifier) ?? []) == [
            NotificationManager.finishOvertimeActionIdentifier, NotificationManager.convertToBreakActionIdentifier,
        ])

        #expect(Set(overtimeCategory?.actions.map(\.title) ?? []) == ["Finish", "Convert to Break"])

        let awaitingBreak = fake.registeredCategories.first { $0.identifier == "session-flow.awaitingBreak" }
        #expect(awaitingBreak?.actions.map(\.identifier) == [NotificationManager.startNextActionIdentifier])
        #expect(awaitingBreak?.actions.map(\.title) == ["Start Break"])

        // A break's end (review round 19, R19-S2): AC-07 names "Start Next" for it, and until then
        // only this category's ID was asserted — registering it with no action, or the wrong one,
        // was reasoned to pass the full bundle, not run (corrected, review round 20, R20-Q1).
        let awaitingFocus = fake.registeredCategories.first { $0.identifier == "session-flow.awaitingFocus" }
        #expect(awaitingFocus?.actions.map(\.identifier) == [NotificationManager.startNextActionIdentifier], "a break's end must offer Start Next")
        #expect(awaitingFocus?.actions.map(\.title) == ["Start Next"])
    }

    /// Parameterised over the states the Engineer's commands actually PRODUCE (review round 8,
    /// R8-F4): this used to drive `.overtime` only — a state neither Finish nor Convert to Break
    /// lands in — so letting `.command` events in `.breakRunning` or `.awaitingNext` through passed
    /// the full bundle (mutations M11c, M11d). `SessionFlowIntegrationTests.overtimeActionsDoNotNotifyAgain`
    /// drives the two actions themselves through the real controller.
    @Test(
        "observe(_:_:_:) ignores a .command-origin transition (finishOvertime/convertToBreak are the Engineer's own action, not a segment boundary — AC-07's own carve-out)",
        arguments: [
            TimerState.overtime(elapsed: .zero),
            .breakRunning(.shortBreak, remaining: .seconds(300)), // convertToBreak, startNext
            .awaitingNext(next: .shortBreak),                    // finishOvertime, auto-start off
        ]
    )
    func observeIgnoresCommandOrigin(state: TimerState) async throws {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        // Control-instance barrier (review round 7, R7-F5 — replacing round 6's R6-F8 fix, which did
        // not close the race it was filed on). Round 6 drove both events through THIS sut and
        // asserted the category list equalled `["session-flow.informational"]`, claiming a leaked
        // `.command` delivery would show up as a second, `session-flow.overtime` entry. It could
        // not: both `observe` calls take their generation synchronously, before either Task runs,
        // so the leaked overtime event is the SUPERSEDED generation and R5-F12 downgrades it to
        // informational too — the regression produced `[informational, informational]` (executed),
        // and the "identity" check reduced to a count, sampled after `eventually { count >= 1 }`.
        //
        // Now the sut receives ONLY the `.command` event, and a SEPARATE manager over its own fake —
        // `observeDoesNotRequestPermissionOnChainedFocusStart`'s pattern (R6-F5) — takes the same
        // event through the `.timer` path as the barrier. No generation is shared, so nothing can
        // downgrade or mask the sut's delivery, and the assertion is emptiness, not a count.
        //
        // THE PREMISE, stated because the barrier rests on it (R7-F8): for the control's delivery
        // to prove the sut's Task already ran, the barrier REQUIRES both to run the same pipeline
        // without ever leaving the main actor (`handleLiveCompletion`'s two awaits against a fake
        // that never suspends) — and then either of two things is sufficient: both being main-actor
        // Tasks created in this order, at the same priority, which the main executor starts FIFO,
        // or the wait's own suspension draining every queued main-actor Task. Neither is shown
        // necessary (corrected, review round 18, R18-Q1: this said "only because" of that order;
        // and round 19, R19-Q1: round 18's rewrite made the main-actor pipeline alone sufficient). The one barrier in this bundle that was run reordered,
        // and replaced by a single `Task.yield()`, still caught its mutant both ways, because the
        // wait's own suspension lets every queued main-actor Task run
        // (`NotificationManagerStalenessTests.secondManualStartDuringAHeldPermissionRequestDoesNotRequestAgain`,
        // review round 17); this barrier was not run that way. `NotificationManager`'s own
        // `observationGeneration` doc declines to rely on start order for PRODUCTION correctness; a
        // test may rely on it only where it says so. The carve-out
        // itself is pinned with no barrier by `observationPlanNeverDeliversForACommand` below (review
        // round 9, R9-F7).
        sut.observe(state, nil, .command)

        let controlFake = FakeUserNotificationCentering()
        let controlSut = NotificationManager(center: controlFake)
        controlSut.observe(state, nil, .timer)

        let controlDelivered = await eventually { controlFake.addedRequests.count == 1 }
        #expect(controlDelivered, "the control's .timer-origin event must have delivered — without it, the assertion below cannot distinguish 'ignored' from 'not yet run'. Saw \(controlFake.addedRequests.count)")
        #expect(
            fake.addedRequests.isEmpty,
            "a .command-origin transition must deliver nothing — the identical .timer event on the control delivered, so this one was ignored, not late. Delivered: \(fake.addedRequests.map(\.content.categoryIdentifier))"
        )
    }

    /// The `.command` carve-out, asserted with no barrier (review round 9, R9-F7): `observe` decides
    /// through this pure function before any `Task` exists, and hands the `Task` only its result.
    /// Every state, both origins — delivery exactly for `.timer`, the permission request exactly
    /// for a manual (`.command`) arrival at `.focus`.
    @Test(
        "observationPlan delivers only for a .timer-origin transition, and requests permission only on a manual focus start (AC-07/AC-10, review round 9 R9-F7)",
        arguments: [
            TimerState.idle,
            .focus(remaining: .seconds(1500)),
            .paused(Paused(segment: .focus, remaining: .seconds(10))),
            .overtime(elapsed: .zero),
            .breakRunning(.shortBreak, remaining: .seconds(300)),
            .awaitingNext(next: .shortBreak),
            .awaitingNext(next: .longBreak),
            .awaitingNext(next: .focus),
        ]
    )
    func observationPlanNeverDeliversForACommand(state: TimerState) {
        let command = NotificationManager.observationPlan(for: state, origin: .command)
        let timer = NotificationManager.observationPlan(for: state, origin: .timer)
        let isFocus: Bool
        if case .focus = state { isFocus = true } else { isFocus = false }

        #expect(command.deliverable == nil, "a .command-origin transition must never be handed to delivery — the Engineer's own action is not a segment boundary (AC-07)")
        #expect(timer.deliverable == state, "a .timer-origin transition is handed to delivery as-is")
        #expect(command.requestsPermission == isFocus, "permission is requested at a MANUAL focus start only (AC-10)")
        #expect(!timer.requestsPermission, "a chained (.timer) arrival never requests permission — the manual start that began its chain already did")
    }

    @Test("observe(_:_:_:) requests delivery for a .timer-origin transition")
    func observeHandlesTimerOrigin() async throws {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        sut.observe(.overtime(elapsed: .zero), nil, .timer)
        try await Task.sleep(for: .milliseconds(20))

        #expect(fake.addedRequests.count == 1)
    }

    @Test("observe(_:_:_:) requests permission on a MANUAL (.command-origin) arrival at .focus (AC-10: lazy, at a focus start)")
    func observeRequestsPermissionOnManualFocusStart() async throws {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        sut.observe(.focus(remaining: .seconds(1500)), nil, .command)
        try await Task.sleep(for: .milliseconds(20))

        #expect(fake.requestAuthorizationCallCount == 1)
    }

    @Test("observe(_:_:_:) does NOT request permission on a chained (.timer-origin) arrival at .focus — the manual start that began its chain already did")
    func observeDoesNotRequestPermissionOnChainedFocusStart() async throws {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        sut.observe(.focus(remaining: .seconds(1500)), nil, .timer)

        // Positive barrier after a negative assertion (review round 5, R5-F10; corrected round 6,
        // R6-F5 — round 5's version was UNFAILABLE). `requestPermissionIfNeeded()` is a one-shot
        // gated by `hasRequestedPermission`, set before its first `await` (pinned by
        // `secondManualStartDuringAHeldPermissionRequestDoesNotRequestAgain`). Driving both the chained
        // (.timer) and manual (.command) arrivals against the SAME `sut` means whichever runs first
        // consumes the one-shot: if the regression this test guards against fires (the chained
        // arrival wrongly requests), the flag is now set, so the manual arrival's own LEGITIMATE
        // request is the one suppressed — `requestAuthorizationCallCount` still lands on exactly 1
        // either way, and the assertion's own failure message ("2 means the chained arrival also
        // requested") describes a value the one-shot makes structurally unreachable. Proven by
        // execution: reverting the `origin == .command` guard this test exists to pin left the
        // original version green.
        //
        // The barrier is instead a SEPARATE `NotificationManager` over its own fake, driven by the
        // manual arrival — mirrors `SoundPlayerTests.mutedSilencesSound`'s control player, for the
        // identical reason: two independent instances share the scheduler but no one-shot state, so
        // the control requesting proves the window was long enough without the chained sut's own
        // assertion being able to hide behind it.
        //
        // PREMISE (stated in review round 7, R7-F8 — round 6 wrote "proves" without it): for the
        // control's request to prove the sut's Task has already run, the barrier REQUIRES a
        // regressed sut to take the same main-actor path to the request the control does; then
        // both being main-actor Tasks created in this order from the same context at the same
        // priority, which the main executor starts FIFO — or the wait's own suspension — is
        // sufficient, neither shown necessary (corrected, review round 18, R18-Q1: this said "only
        // because"; round 19, R19-Q1: round 18's rewrite made the shared path alone sufficient; see
        // `observeIgnoresCommandOrigin`'s premise for the run that showed a barrier resting on the
        // wait). `NotificationManager`'s
        // `observationGeneration` doc declines to rely on that start order for production
        // correctness; this test relies on it deliberately, and says so.
        let controlFake = FakeUserNotificationCentering()
        let controlSut = NotificationManager(center: controlFake)
        controlSut.observe(.focus(remaining: .seconds(1500)), nil, .command)

        let controlRequested = await eventually { controlFake.requestAuthorizationCallCount == 1 }
        #expect(controlRequested, "the control's own manual arrival must have requested permission — without it, the chained sut's assertion below cannot distinguish 'suppressed' from 'not yet run'. Saw \(controlFake.requestAuthorizationCallCount)")
        #expect(fake.requestAuthorizationCallCount == 0, "the chained (.timer-origin) arrival must never request permission — that is the manual start's job alone")
    }

    @Test("the willPresent presentation options let a notification show as a banner even while FocusBar itself is the frontmost app, and never carry .sound (AC-07/AC-09/AC-11, review round 2 R2-F1)")
    func willPresentOptionsAllowBannerWithoutSound() {
        let options = NotificationManager.presentationOptionsWhileAppIsActive

        #expect(options == [.banner, .list], "without .banner/.list here, macOS suppresses the notification entirely whenever FocusBar itself is frontmost — e.g. the popover or Settings window has focus")
        #expect(!options.contains(.sound), "AC-11: the app plays its own sound via SoundPlayer — a delivered notification must never carry a second, system-chosen one")
    }

    @Test("NotificationManager actually implements the willPresent delegate method the constant above claims to back (review round 3, R3-F6/T-F9)")
    func implementsWillPresentDelegateMethod() {
        // The test above only pins the CONSTANT `willPresent` returns — deleting the delegate
        // method itself (which the OS calls to decide whether to show a banner while FocusBar is
        // frontmost, R2-F1) left that test green, since `presentationOptionsWhileAppIsActive` is a
        // plain, separately-defined constant. `UNNotification` has no public initializer, so the
        // method body cannot be driven directly here — this instead proves the method EXISTS on the
        // object the OS actually calls, via the `@objc` selector the `UNUserNotificationCenterDelegate`
        // protocol declares it under.
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        let selector = #selector(
            UNUserNotificationCenterDelegate.userNotificationCenter(_:willPresent:withCompletionHandler:)
        )
        #expect(
            sut.responds(to: selector),
            "the willPresent delegate method itself must exist on NotificationManager — without it, macOS suppresses a notification's banner entirely whenever FocusBar is frontmost, no matter what presentationOptionsWhileAppIsActive contains"
        )
    }
}
