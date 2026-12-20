import Testing
import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// first-run-onboarding T5 (ADR-0003, ADR-0005; spec AC-04, AC-05, AC-07, AC-09): what Start reports
/// when a choice does not take effect, the open-at-login rule, the session-in-progress line and the
/// notifications row.
@MainActor
@Suite("WelcomeModel — login, outcomes, session line, notifications (first-run-onboarding T5)", .serialized)
struct WelcomeModelOutcomeTests {

    // MARK: Open at login (AC-05)

    @Test("a switch turned on asks macOS once and, when macOS does it, reports everything in effect")
    func loginTurnedOn() async {
        let rig = await WelcomeRig(login: .off)
        let model = rig.openWelcome()
        model.choices.opensAtLogin = true
        await model.start()
        #expect(rig.login.registerCalls == 1)
        #expect(rig.endings == [.started(WelcomeStartOutcome())])
    }

    @Test("a switch turned off after a reset asks macOS to turn it off")
    func loginTurnedOff() async {
        let rig = await WelcomeRig(login: .on)
        let model = rig.openWelcome()
        model.choices.opensAtLogin = false
        await model.start()
        #expect(rig.login.unregisterCalls == 1)
        #expect(rig.endings == [.started(WelcomeStartOutcome())])
    }

    @Test("macOS is not asked when it already reports the chosen state at Start (changed in System Settings meanwhile)")
    func loginAlreadyAsChosen() async {
        let rig = await WelcomeRig(login: .off)
        let model = rig.openWelcome()
        rig.login.reportedState = .on                     // System Settings, while the welcome is open
        model.choices.opensAtLogin = true
        await model.start()
        #expect(rig.login.registerCalls + rig.login.unregisterCalls == 0)
        #expect(rig.endings == [.started(WelcomeStartOutcome())])
    }

    @Test("a switch left as it opened never asks macOS, even when macOS now differs — a change made in System Settings is never undone")
    func loginUntouchedNeverAsks() async {
        let rig = await WelcomeRig(login: .approvalNeeded)
        let model = rig.openWelcome()
        rig.login.reportedState = .off                    // System Settings, meanwhile
        model.choices.showsDockIcon = true
        await model.start()
        #expect(rig.login.registerCalls + rig.login.unregisterCalls == 0)
        #expect(rig.endings == [.started(WelcomeStartOutcome())])
    }

    @Test("macOS waiting for approval after the request is reported as not in effect, with no refusal message")
    func loginNeedsApproval() async {
        let rig = await WelcomeRig(login: .off)
        rig.login.stateAfterRegister = .approvalNeeded
        let model = rig.openWelcome()
        model.choices.opensAtLogin = true
        await model.start()
        #expect(rig.endings == [.started(WelcomeStartOutcome(openAtLoginNotInEffect: true))])
    }

    @Test("macOS refusing the change is reported as not in effect, with the settings window's message")
    func loginRefused() async {
        let rig = await WelcomeRig(login: .off)
        rig.login.refusesRegister = true
        let model = rig.openWelcome()
        model.choices.opensAtLogin = true
        await model.start()
        #expect(rig.endings == [.started(WelcomeStartOutcome(
            openAtLoginNotInEffect: true, loginMessage: AppChromeSettingsModel.registerRefusedMessage))])
    }

    // MARK: The rhythm not saved (AC-07)

    @Test("a rhythm that cannot be saved runs for this launch, the other choices still apply, and Start says so")
    func rhythmNotSaved() async {
        let spy = SpySettingsStoring()
        await spy.setShouldThrowOnWrite(true)
        let rig = await WelcomeRig(settingsStore: spy)
        let model = rig.openWelcome()
        model.choices.preset = .classic
        model.choices.showsDockIcon = true
        await model.start()
        #expect(rig.endings == [.started(WelcomeStartOutcome(rhythmNotSaved: true))])
        #expect(rig.session.lastAppliedSettings?.focusDuration == RhythmPreset.classic.focusDuration,
                "in effect for this launch, as for a rhythm the settings window could not save")
        #expect(rig.preferences.showsDockIcon)
        #expect(rig.coordinator.pendingSettingsNotice == .settingsWriteFailure,
                "the settings window's notice says the rhythm could not be saved")
    }

    @Test("both failures at once are both reported")
    func bothFailures() async {
        let spy = SpySettingsStoring()
        await spy.setShouldThrowOnWrite(true)
        let rig = await WelcomeRig(login: .off, settingsStore: spy)
        rig.login.refusesRegister = true
        let model = rig.openWelcome()
        model.choices.preset = .sprint
        model.choices.opensAtLogin = true
        await model.start()
        #expect(rig.endings == [.started(WelcomeStartOutcome(
            rhythmNotSaved: true, openAtLoginNotInEffect: true,
            loginMessage: AppChromeSettingsModel.registerRefusedMessage))])
    }

    // MARK: The session-in-progress line (AC-09)

    @Test("the line shows for a focus, overtime, a break and a paused segment, not when idle or resting")
    func lineForEveryState() {
        let showing: [TimerState] = [
            .focus(remaining: .seconds(60)), .overtime(elapsed: .seconds(5)),
            .breakRunning(.shortBreak, remaining: .seconds(60)), .breakRunning(.longBreak, remaining: .seconds(60)),
            .paused(Paused(segment: .focus, remaining: .seconds(30))),
            .paused(Paused(segment: .shortBreak, remaining: .seconds(30))),
        ]
        for state in showing { #expect(WelcomeModel.showsNextSegmentLine(for: state), "\(state)") }
        for state: TimerState in [.idle, .awaitingNext(next: .focus), .awaitingNext(next: .shortBreak)] {
            #expect(!WelcomeModel.showsNextSegmentLine(for: state), "\(state)")
        }
    }

    @Test("the line follows the timer while the welcome is open")
    func lineFollowsTheTimer() async {
        let rig = await WelcomeRig()
        let model = rig.openWelcome()
        #expect(!model.showsNextSegmentLine)
        rig.session.start(focusDuration: .seconds(50 * 60), title: nil)
        #expect(model.showsNextSegmentLine)
        rig.session.pause()
        #expect(model.showsNextSegmentLine)
        rig.session.cancel()
        #expect(!model.showsNextSegmentLine)
    }

    @Test("Start with another preset during a focus keeps the running segment and gives the next one the preset")
    func presetAppliesFromTheNextSegment() async {
        let rig = await WelcomeRig()
        let model = rig.openWelcome()
        rig.session.start(focusDuration: RhythmPreset.deepWork.focusDuration, title: nil)
        model.choices.preset = .sprint
        await model.start()
        #expect(rig.session.state == .focus(remaining: RhythmPreset.deepWork.focusDuration),
                "the running focus keeps its length")
        rig.session.endEarly()
        rig.session.startNext()
        #expect(rig.session.state == .breakRunning(.shortBreak, remaining: RhythmPreset.sprint.shortBreakDuration),
                "the next segment uses Sprint's numbers")
    }

    // MARK: The notifications row (AC-04)

    @Test("not asked yet: the row offers its button, which asks once and then shows macOS's answer")
    func buttonAsksOnce() async {
        let rig = await WelcomeRig()
        let fake = rig.notifications as! FakeWelcomeNotifications
        fake.answer = .denied
        let model = rig.openWelcome()
        await model.loadNotificationState()
        #expect(model.notificationState == .notAsked)
        #expect(model.offersNotificationButton)
        await model.allowNotifications()
        #expect(fake.requests == 1)
        #expect(model.notificationState == .denied)
        #expect(!model.offersNotificationButton)
        await model.allowNotifications()
        #expect(fake.requests == 1, "FocusBar never asks again by itself")
    }

    @Test("an answer macOS already has is shown with no button", arguments: [
        NotificationPermissionState.allowed, .denied,
    ])
    func alreadyAnswered(_ state: NotificationPermissionState) async {
        let rig = await WelcomeRig()
        let fake = rig.notifications as! FakeWelcomeNotifications
        fake.state = state
        let model = rig.openWelcome()
        await model.loadNotificationState()
        #expect(model.notificationState == state)
        #expect(!model.offersNotificationButton)
    }

    /// A notifications port whose status reads can be held and released in any order, so a test can
    /// land them out of order. A held read returns what it saw when it began.
    @MainActor
    final class GatedWelcomeNotifications: WelcomeNotificationAsking {
        var state: NotificationPermissionState = .notAsked
        var answer: NotificationPermissionState = .allowed
        var holdsReads = false
        private var held: [CheckedContinuation<Void, Never>?] = []
        var heldCount: Int { held.count }

        func permissionState() async -> NotificationPermissionState {
            let seen = state
            if holdsReads {
                await withCheckedContinuation { held.append($0) }
            }
            return seen
        }

        /// Holds the first request until `releaseRequest()`, as macOS's prompt waits for the
        /// Engineer. Like the launch's one-shot, a later request asks nothing and returns the
        /// status as it is.
        var holdsRequest = false
        private var heldRequest: CheckedContinuation<Void, Never>?
        private(set) var requests = 0
        var isHoldingRequest: Bool { heldRequest != nil }

        func requestPermissionFromWelcome() async -> NotificationPermissionState {
            requests += 1
            guard requests == 1 else { return state }
            if holdsRequest { await withCheckedContinuation { heldRequest = $0 } }
            state = answer
            return answer
        }

        func releaseRequest() {
            heldRequest?.resume()
            heldRequest = nil
        }

        /// Releases the `index`-th held read (in the order they began).
        func release(_ index: Int) {
            held[index]?.resume()
            held[index] = nil
        }
    }

    @Test("a row read begun before the Engineer answered does not bring the button back (AC-04; review 2026-12-20, N1)")
    func staleReadDoesNotOverwriteTheAnswer() async {
        let gate = GatedWelcomeNotifications()
        let rig = await WelcomeRig(notifications: gate)
        let model = rig.openWelcome()
        await model.loadNotificationState()
        #expect(model.offersNotificationButton, "sanity: not asked")

        gate.holdsReads = true
        let staleRead = Task { await model.loadNotificationState() }   // the window became key
        #expect(await eventually { gate.heldCount == 1 })
        gate.holdsReads = false
        await model.allowNotifications()
        #expect(model.notificationState == .allowed)

        gate.release(0)
        await staleRead.value
        #expect(model.notificationState == .allowed, "the read begun before the answer is dropped")
        #expect(!model.offersNotificationButton)
    }

    @Test("of two overlapping row reads, the one begun later wins even when it lands last (review 2026-12-20, N3)")
    func newerReadWins() async {
        let gate = GatedWelcomeNotifications()
        let rig = await WelcomeRig(notifications: gate)
        let model = rig.openWelcome()
        await model.loadNotificationState()

        gate.holdsReads = true
        let older = Task { await model.loadNotificationState() }        // sees .notAsked
        #expect(await eventually { gate.heldCount == 1 })
        gate.state = .denied                                            // answered meanwhile, elsewhere
        let newer = Task { await model.loadNotificationState() }        // sees .denied
        #expect(await eventually { gate.heldCount == 2 })

        gate.release(0)
        await older.value
        gate.release(1)
        await newer.value
        #expect(model.notificationState == .denied)

        // And landing in the other order, the older read is dropped.
        gate.state = .allowed
        let first = Task { await model.loadNotificationState() }        // sees .allowed
        #expect(await eventually { gate.heldCount == 3 })
        gate.state = .denied
        let second = Task { await model.loadNotificationState() }       // sees .denied
        #expect(await eventually { gate.heldCount == 4 })
        gate.release(3)
        await second.value
        gate.release(2)
        await first.value
        #expect(model.notificationState == .denied, "the older read, landing last, is dropped")
    }

    @Test("a second press while the first request waits does nothing, and the answer stands (review 2026-12-20, round 4)")
    func secondPressWhileWaitingDoesNothing() async {
        let gate = GatedWelcomeNotifications()
        gate.holdsRequest = true
        let rig = await WelcomeRig(notifications: gate)
        let model = rig.openWelcome()
        await model.loadNotificationState()

        let first = Task { await model.allowNotifications() }
        #expect(await eventually { gate.isHoldingRequest })
        await model.allowNotifications()
        #expect(gate.requests == 1, "the second press does nothing while the first waits")
        #expect(model.notificationState == .notAsked)

        gate.releaseRequest()
        await first.value
        #expect(model.notificationState == .allowed)
        #expect(!model.offersNotificationButton)
    }

    @Test("without the button the welcome asks nothing; a focus started from the popover while it is open still asks")
    func popoverFocusStillAsks() async {
        let center = FakeUserNotificationCentering()
        center.stubbedAuthorizationStatus = .notDetermined
        let notifier = NotificationManager(center: center)
        let rig = await WelcomeRig(notifications: notifier)
        notifier.controller = rig.session
        rig.coordinator.addObserver(notifier.observe)
        let model = rig.openWelcome()
        await model.loadNotificationState()
        #expect(center.requestAuthorizationCallCount == 0)

        rig.session.start(focusDuration: .seconds(1500), title: nil)     // the popover's start
        #expect(await eventually { center.requestAuthorizationCallCount == 1 })
        model.skip()
        #expect(center.requestAuthorizationCallCount == 1)
    }

    // MARK: Budget (spec §6, "Start applied")

    @Test("every changed choice is in effect within 1 s of Start, over an on-disk store")
    func startAppliedBudget() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-welcome-start-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let container = try makeTestContainer(at: dir.appendingPathComponent("store.sqlite"))
        let rig = await WelcomeRig(login: .off, settingsStore: SettingsStore(container: container))
        let model = rig.openWelcome()
        model.choices = WelcomeChoices(preset: .classic, showsDockIcon: true, opensAtLogin: true, usesGlobalShortcuts: false)

        let started = ContinuousClock.now
        await model.start()
        let elapsed = ContinuousClock.now - started
        let ms = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
        print("BENCH welcome-start-applied ms=\(String(format: "%.2f", ms)) budget_ms=1000")

        #expect(elapsed < .seconds(1))
        #expect(rig.session.lastAppliedSettings?.focusDuration == RhythmPreset.classic.focusDuration)
        #expect(rig.preferences.showsDockIcon && rig.login.registerCalls == 1 && rig.shortcuts.isOn == false)
        let reread = try await SettingsStore(container: container).loadSettings()
        #expect(reread?.focusDuration == RhythmPreset.classic.focusDuration, "the preset reached the file")
    }
}
