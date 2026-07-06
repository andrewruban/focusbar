import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// T3 — the async tick loop (ADR-0002): drives the ≤1s cadence while counting and retains **no**
/// scheduled work when not (AC-06), and a paused session stays frozen (AC-05). A short injected
/// tick interval keeps the timing assertions fast and deterministic-enough.
@MainActor
@Suite struct TickLoopTests {

    private func makeSUT(_ clock: TestClock) -> SessionController {
        SessionController(clock: clock, tickInterval: .milliseconds(20))
    }

    @Test("a counting focus advances state via the tick loop")
    func countingAdvances() async throws {
        let clock = TestClock()
        let sut = makeSUT(clock)
        sut.start(focusDuration: .seconds(1500), title: nil)

        clock.advance(by: .seconds(1))
        try await Task.sleep(for: .milliseconds(120))

        guard case .focus(let remaining) = sut.state else {
            Issue.record("expected focus, got \(sut.state)"); return
        }
        #expect(remaining < .seconds(1500))
    }

    @Test("idle schedules no tick — advancing the clock changes nothing (AC-06)")
    func idleNoTick() async throws {
        let clock = TestClock()
        let sut = makeSUT(clock)

        clock.advance(by: .seconds(5))
        try await Task.sleep(for: .milliseconds(120))

        #expect(sut.state == .idle)
    }

    @Test("paused stays frozen — no tick fires while paused (AC-05)")
    func pausedFrozen() async throws {
        let clock = TestClock()
        let sut = makeSUT(clock)
        sut.start(focusDuration: .seconds(1500), title: nil)
        sut.pause()
        guard case .paused(let p) = sut.state else { Issue.record("expected paused"); return }
        let frozen = p.remaining

        clock.advance(by: .seconds(30))
        try await Task.sleep(for: .milliseconds(120))

        guard case .paused(let p2) = sut.state else { Issue.record("expected still paused"); return }
        #expect(p2.remaining == frozen)
    }

    @Test("resume restarts the loop after a pause")
    func resumeRestarts() async throws {
        let clock = TestClock()
        let sut = makeSUT(clock)
        sut.start(focusDuration: .seconds(1500), title: nil)
        sut.pause()
        sut.resume()

        clock.advance(by: .seconds(2))
        try await Task.sleep(for: .milliseconds(120))

        guard case .focus(let remaining) = sut.state else {
            Issue.record("expected focus, got \(sut.state)"); return
        }
        #expect(remaining < .seconds(1500))
    }
}
