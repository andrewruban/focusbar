import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// T4 — the app-side state-validity guard (AC-04): each state offers exactly its valid actions,
/// and "end early" maps to the reconciled engine edge (focus→endFocus, break→cancel).
@MainActor
@Suite struct ActionSetTests {

    @Test("each engine state offers exactly its valid action set (AC-04)")
    func actionSetPerState() {
        #expect(SessionAction.validActions(for: .idle) == [.start])
        #expect(SessionAction.validActions(for: .focus(remaining: .seconds(60))) == [.pause, .endEarly, .stop])
        #expect(SessionAction.validActions(for: .overtime(elapsed: .seconds(5))) == [.finishOvertime, .convertToBreak, .stop])
        #expect(SessionAction.validActions(for: .breakRunning(.shortBreak, remaining: .seconds(60))) == [.pause, .stop])
        #expect(SessionAction.validActions(for: .paused(Paused(segment: .focus, remaining: .seconds(60)))) == [.resume, .stop])
        #expect(SessionAction.validActions(for: .awaitingNext(next: .shortBreak)) == [.startNext, .stop])
    }

    @Test("end-early resolves to endFocus for a focus (records a partial, rests in awaitingNext)")
    func endEarlyFromFocus() {
        let sut = SessionController(clock: TestClock())
        sut.start(focusDuration: .seconds(1500), title: nil)

        sut.endEarly()

        guard case .awaitingNext = sut.state else {
            Issue.record("focus end-early should rest in awaitingNext, got \(sut.state)")
            return
        }
    }

    @Test("end-early resolves to cancel for a running break (discards to idle)")
    func endEarlyFromBreak() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.start(focusDuration: .seconds(1), title: nil)
        clock.advance(by: .seconds(2))
        _ = sut.tick()            // → overtime
        _ = sut.convertToBreak()  // → breakRunning

        sut.endEarly()

        #expect(sut.state == .idle)
    }
}
