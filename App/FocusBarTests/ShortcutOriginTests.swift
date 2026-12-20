import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// T2 — global-hotkeys ADR-0003 / AC-13: a global-shortcut press reaches the observers with its own
/// origin, `.shortcut`, and each observer decides in code what that means — no notification-permission
/// request and no sound, but it still counts as the Engineer acting for the restore arbitration.
@MainActor
@Suite("Shortcut state-change origin (AC-13)", .timeLimit(.minutes(1)))
struct ShortcutOriginTests {

    private static let everyState: [TimerState] = [
        .idle,
        .focus(remaining: .seconds(1500)),
        .overtime(elapsed: .seconds(5)),
        .breakRunning(.shortBreak, remaining: .seconds(300)),
        .paused(Paused(segment: .focus, remaining: .seconds(60))),
        .awaitingNext(next: .shortBreak),
    ]

    @Test("a shortcut-origin focus requests no notification permission and delivers nothing")
    func shortcutFocusRequestsNoPermission() {
        for state in Self.everyState {
            let plan = NotificationManager.observationPlan(for: state, origin: .shortcut)
            #expect(plan.requestsPermission == false, "a shortcut press must not prompt (\(state))")
            #expect(plan.deliverable == nil, "a shortcut press is not a live boundary (\(state))")
        }
        // The deferred request: the next non-shortcut focus start still makes it.
        let later = NotificationManager.observationPlan(for: .focus(remaining: .seconds(1500)), origin: .command)
        #expect(later.requestsPermission == true)
    }

    @Test("a shortcut-origin change plays no sound in any state")
    func shortcutPlaysNoSound() {
        for state in Self.everyState {
            #expect(SoundPlayer.soundToPlay(for: state, origin: .shortcut) == nil, "\(state)")
        }
    }

    @Test("a command issued from a shortcut reaches observers as .shortcut; the next popover command as .command")
    func controllerTagsShortcutCommands() {
        let controller = SessionController(clock: TestClock(), tickInterval: .seconds(3600))
        var origins: [SessionController.StateChangeOrigin] = []
        controller.onStateChange = { _, _, origin in origins.append(origin) }

        controller.issuingFromShortcut { controller.start(focusDuration: .seconds(1500), title: nil) }
        controller.pause()

        #expect(origins == [.shortcut, .command])
    }

    @Test("a refused shortcut command does not leak the shortcut origin into the next command")
    func scopeIsRestoredAfterARefusedCommand() {
        let controller = SessionController(clock: TestClock(), tickInterval: .seconds(3600))
        var origins: [SessionController.StateChangeOrigin] = []
        controller.onStateChange = { _, _, origin in origins.append(origin) }

        // `pause` from idle is invalid: whatever it emits (if anything), the scope must not leak.
        controller.issuingFromShortcut { controller.pause() }
        origins.removeAll()
        controller.start(focusDuration: .seconds(1500), title: nil)

        #expect(origins == [.command])
    }

    /// A shortcut press is the Engineer acting: a focus started by one during the launch restore's
    /// read must survive the stale snapshot, exactly like a popover start
    /// (`SessionPersistenceLifecycleRaceTests.startDuringRestoreSurvives`). Bumping the Engineer
    /// generation for `.command` only would let the idle row clobber it.
    @Test("a focus started by a shortcut during the restore read is not clobbered")
    func shortcutStartDuringRestoreSurvives() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = DelayedSessionStoring(loadDelay: .milliseconds(120))
        await store.setStubbedSnapshot(makeSnapshot(state: .idle, capturedAt: clock.now))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        let restoring = Task { @MainActor in await coordinator.restore() }
        try #require(await store.waitUntilLoadBegins(), "the read under test never began")

        controller.issuingFromShortcut { controller.start(focusDuration: .seconds(1500), title: nil) }
        await restoring.value

        guard case .focus(let remaining) = controller.state else {
            Issue.record("a shortcut start during restore was clobbered; state = \(controller.state)")
            return
        }
        #expect(remaining == .seconds(1500))
        withExtendedLifetime(controller) {}
    }
}
