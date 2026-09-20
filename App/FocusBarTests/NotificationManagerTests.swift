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
    private(set) var requestAuthorizationCallCount = 0
    private(set) var lastRequestedOptions: UNAuthorizationOptions?
    private(set) var addedRequests: [UNNotificationRequest] = []
    private(set) var registeredCategories: Set<UNNotificationCategory> = []
    private(set) var currentAuthorizationStatusCallCount = 0
    private(set) var delegate: (any UNUserNotificationCenterDelegate)?

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        requestAuthorizationCallCount += 1
        lastRequestedOptions = options
        return stubbedRequestAuthorizationResult
    }

    func setDelegate(_ delegate: (any UNUserNotificationCenterDelegate)?) {
        self.delegate = delegate
    }

    func currentAuthorizationStatus() async -> UNAuthorizationStatus {
        currentAuthorizationStatusCallCount += 1
        return stubbedAuthorizationStatus
    }

    func add(_ request: UNNotificationRequest) async throws {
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

    @Test("requestPermissionIfNeeded requests authorization exactly once, even across repeated calls (AC-10: lazy, first-use only)")
    func requestPermissionIfNeededIsOneShot() async {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        await sut.requestPermissionIfNeeded()
        await sut.requestPermissionIfNeeded()
        await sut.requestPermissionIfNeeded()

        #expect(fake.requestAuthorizationCallCount == 1)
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

    @Test("a declined authorization status delivers nothing, without ever throwing or crashing (AC-10)")
    func declinedAuthorizationDeliversNothing() async {
        let fake = FakeUserNotificationCentering()
        fake.stubbedAuthorizationStatus = .denied
        let sut = NotificationManager(center: fake)

        await sut.handleLiveCompletion(resultingState: .overtime(elapsed: .zero))

        #expect(fake.addedRequests.isEmpty)
    }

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

        let awaitingBreak = fake.registeredCategories.first { $0.identifier == "session-flow.awaitingBreak" }
        #expect(awaitingBreak?.actions.map(\.identifier) == [NotificationManager.startNextActionIdentifier])
    }

    @Test("observe(_:_:_:) ignores a .command-origin transition (finishOvertime/convertToBreak are the Engineer's own action, not a segment boundary — AC-07's own carve-out)")
    func observeIgnoresCommandOrigin() async throws {
        let fake = FakeUserNotificationCentering()
        let sut = NotificationManager(center: fake)

        sut.observe(.overtime(elapsed: .zero), nil, .command)

        // Positive barrier after a negative assertion (review round 5, R5-F10; strengthened round 6,
        // R6-F8). A count-based barrier is a sampling race: `fake.addedRequests.count == 1` is
        // satisfied the instant the count REACHES 1, including on its way to 2 — if the `.command`
        // event above delivers (the regression this guards against), the poll can catch the window
        // between the two `Task`s landing and pass on the very defect it names. Asserting the
        // category IDENTIFIER instead of a count is immune to that: a `.command`-origin delivery
        // would leave `.addedRequests` holding `["session-flow.overtime", "session-flow.informational"]`
        // (or the reverse, depending on scheduling) — never a list of exactly one element equal to
        // the `.timer` category alone.
        sut.observe(.breakRunning(.shortBreak, remaining: .seconds(300)), nil, .timer)
        let delivered = await eventually { fake.addedRequests.count >= 1 }
        #expect(delivered, "at least one request must have been added — the .timer one. 0 means the pipeline never ran, so the identity check below proves nothing. Saw \(fake.addedRequests.count)")

        #expect(
            fake.addedRequests.map(\.content.categoryIdentifier) == ["session-flow.informational"],
            "exactly one request, for the .timer breakRunning transition alone — a second entry (in either order) means the .command-origin overtime transition also delivered"
        )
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
        // gated by `hasRequestedPermission`, set before its first `await`. Driving both the chained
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
