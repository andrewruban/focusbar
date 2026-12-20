import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// app-chrome-settings T8 — the session-start latch the reset holds from confirmation to completion
/// (ADR-0003, spec AC-12): while it is held, nothing starts a segment, whichever route the command
/// takes; everything else still works.
@MainActor
@Suite struct SessionControllerResetLatchTests {

    /// A controller resting between segments: a one-second focus run into overtime and finished.
    static func resting(_ clock: TestClock) -> SessionController {
        let sut = SessionController(clock: clock)
        sut.start(focusDuration: .seconds(1), title: nil)
        clock.advance(by: .seconds(2))
        _ = sut.tick()
        _ = sut.finishOvertime()
        return sut
    }

    @Test("from idle, a start is refused while the latch is held and works once it is released")
    func startRefusedFromIdle() throws {
        let sut = SessionController(clock: TestClock())
        let token = try #require(sut.takeStartLatch())

        sut.start(focusDuration: .seconds(1500), title: "x")
        #expect(sut.state == .idle)

        sut.releaseStartLatch(token)
        sut.start(focusDuration: .seconds(1500), title: "x")
        #expect(sut.state == .focus(remaining: .seconds(1500)))
    }

    @Test("from rest, starting the next segment is refused by both routes while the latch is held")
    func startNextRefusedFromRest() throws {
        let clock = TestClock()
        let sut = Self.resting(clock)
        guard case .awaitingNext = sut.state else {
            Issue.record("precondition: expected to rest between segments, got \(sut.state)")
            return
        }
        let resting = sut.state
        let token = try #require(sut.takeStartLatch())

        sut.startNext()
        #expect(sut.state == resting)
        sut.perform(.startNext)
        #expect(sut.state == resting)
        sut.start(focusDuration: .seconds(1500), title: nil)
        #expect(sut.state == resting)

        sut.releaseStartLatch(token)
        sut.perform(.startNext)
        #expect(sut.state != resting)
    }

    @Test("a refused start emits no state change, so the coordinator writes nothing for it")
    func refusedStartEmitsNothing() throws {
        let sut = SessionController(clock: TestClock())
        var changes = 0
        sut.onStateChange = { _, _, _ in changes += 1 }
        _ = try #require(sut.takeStartLatch())

        sut.start(focusDuration: .seconds(1500), title: nil)
        sut.startNext()
        sut.perform(.startNext)
        #expect(changes == 0)
    }

    @Test("commands that start nothing are unaffected while the latch is held")
    func nonStartingCommandsUnaffected() throws {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.start(focusDuration: .seconds(1500), title: nil)
        _ = try #require(sut.takeStartLatch())

        sut.pause()
        guard case .paused = sut.state else { Issue.record("pause refused: \(sut.state)"); return }
        sut.resume()
        guard case .focus = sut.state else { Issue.record("resume refused: \(sut.state)"); return }
        sut.perform(.stop)
        #expect(sut.state == .idle)
    }

    @Test("a second take is refused, and only the holder's token releases the latch")
    func releaseByTokenOnly() throws {
        let sut = SessionController(clock: TestClock())
        let token = try #require(sut.takeStartLatch())
        #expect(sut.isStartLatched)
        #expect(sut.takeStartLatch() == nil, "a second take must be refused while the first is held")

        // A token from another controller's latch is not this latch's token.
        let foreign = try #require(SessionController(clock: TestClock()).takeStartLatch())
        sut.releaseStartLatch(foreign)
        #expect(sut.isStartLatched)

        sut.releaseStartLatch(token)
        #expect(!sut.isStartLatched)
        // A stale token cannot release a later holder's latch.
        let later = try #require(sut.takeStartLatch())
        sut.releaseStartLatch(token)
        #expect(sut.isStartLatched)
        sut.releaseStartLatch(later)
        #expect(!sut.isStartLatched)
    }
}
