import Testing
import Foundation
import FocusCore
@testable import FocusBar

@MainActor
@Suite("SessionPersistenceCoordinator — persistent write failure (flow 6, AC-10)")
struct SessionPersistenceWriteFailureTests {

    @Test("the write-failure notice queues only after exactly 2 consecutive failures, not 1")
    func noticeAtExactlyTwoFailures() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        await store.setShouldThrowOnWrite(true)
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil) // 1st failed transition write
        try await Task.sleep(for: .milliseconds(20))
        var notices = await store.noticeChanges
        #expect(!notices.contains { $0.0 == .writeFailure && $0.1 == true }, "must not fire after only 1 failure")
        #expect(coordinator.consecutiveFailures == 1)

        controller.pause() // 2nd failed transition write
        try await Task.sleep(for: .milliseconds(20))
        notices = await store.noticeChanges
        #expect(notices.contains { $0.0 == .writeFailure && $0.1 == true })
        #expect(coordinator.consecutiveFailures == 2)
    }

    @Test("a failure on the restore path and a failure on the wake path increment the same counter")
    func restoreAndWakeShareTheCounter() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_700_001_000))
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        await store.setStubbedSnapshot(makeSnapshot(
            state: .focus(remaining: .seconds(1500)),
            capturedAt: Date(timeIntervalSince1970: 1_700_000_500)
        ))
        await store.setShouldThrowOnWrite(true)
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        await coordinator.restore() // 1st failure (the write after a successful reconcile fails)
        #expect(coordinator.consecutiveFailures == 1)

        await coordinator.realignAfterWake() // 2nd failure — same counter, different path
        #expect(coordinator.consecutiveFailures == 2)
        let notices = await store.noticeChanges
        #expect(notices.contains { $0.0 == .writeFailure && $0.1 == true })
    }

    @Test("a success after one failure resets the counter — a subsequent lone failure does not immediately retrigger")
    func successResetsCounter() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        await store.setShouldThrowOnWrite(true)
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil) // 1st failure
        try await Task.sleep(for: .milliseconds(20))
        #expect(coordinator.consecutiveFailures == 1)

        await store.setShouldThrowOnWrite(false)
        controller.pause() // succeeds — resets to 0
        try await Task.sleep(for: .milliseconds(20))
        #expect(coordinator.consecutiveFailures == 0)

        await store.setShouldThrowOnWrite(true)
        controller.resume() // a single failure again — must not immediately fire the notice
        try await Task.sleep(for: .milliseconds(20))
        let notices = await store.noticeChanges
        let writeFailureFires = notices.filter { $0.0 == .writeFailure && $0.1 == true }.count
        #expect(writeFailureFires == 0, "the notice must not fire on a single failure after a reset")
    }

    @Test("the timer keeps counting correctly in memory through repeated write failures")
    func timerUnaffectedByWriteFailures() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        await store.setShouldThrowOnWrite(true)
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(20))

        for _ in 0..<5 {
            clock.advance(by: .seconds(1))
            controller.tick()
        }
        try await Task.sleep(for: .milliseconds(20))

        if case .focus(let remaining) = controller.state {
            #expect(remaining.asTestSeconds == 1495, "the engine must keep ticking correctly regardless of persistence failures")
        } else {
            Issue.record("expected .focus, got \(controller.state)")
        }
    }
}
