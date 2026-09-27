import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// T8: a dedicated regression net for ADR-0001's fan-out contract, independent of
/// `SessionPersistenceCoordinatorObserverTests`' feature-level assertions — this suite would fail
/// if `addObserver` ever regressed from "append" back to "assign" (a single `onSecondaryObserver`
/// slot, the shape `SessionController.onStateChange` itself uses, would be the natural — and
/// wrong — copy-paste source for a future edit here).
@MainActor
@Suite("SessionPersistenceCoordinator — dispatcher fan-out regression net (T8, ADR-0001)")
struct SessionPersistenceCoordinatorDispatcherRegressionTests {

    private final class CallCounter {
        private(set) var count = 0
        func increment() { count += 1 }
    }

    @Test("THREE observers registered in sequence all fire on one transition, in registration order — a regression here means a later registration silently replaced an earlier one")
    func threeObserversAllFireInRegistrationOrder() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)

        var firedOrder: [Int] = []
        for id in 1...3 {
            coordinator.addObserver { _, _, _ in firedOrder.append(id) }
        }
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(30))

        #expect(firedOrder == [1, 2, 3], "every registered observer must fire, in the order it was registered — none displaced by a later one")
    }

    @Test("registering an observer AFTER attach(to:) still fires on the next transition — order of registration vs. attach must not matter")
    func observerRegisteredAfterAttachStillFires() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        let counter = CallCounter()
        coordinator.addObserver { _, _, _ in counter.increment() }

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(30))

        #expect(counter.count == 1)
    }

    @Test("a SECOND transition re-fires every observer — the fan-out is not a one-shot wiring")
    func everyObserverRefiresOnASecondTransition() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        let first = CallCounter()
        let second = CallCounter()
        coordinator.addObserver { _, _, _ in first.increment() }
        coordinator.addObserver { _, _, _ in second.increment() }
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(30))
        controller.pause()
        try await Task.sleep(for: .milliseconds(30))

        #expect(first.count == 2)
        #expect(second.count == 2)
    }
}
