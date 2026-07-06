import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// T2 — the SessionController observation seam over the frozen engine (AC-01).
/// All access is on `@MainActor` (ADR-0001), so the suite is `@MainActor`.
@MainActor
@Suite struct SessionControllerTests {

    @Test("start with a positive duration enters .focus with the picked remaining (AC-01)")
    func startEntersFocus() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)

        sut.start(focusDuration: .seconds(1500), title: "deep-work block")

        #expect(sut.state == .focus(remaining: .seconds(1500)))
    }

    @Test("start latches the fixed MVP defaults — overtime is on")
    func startUsesFixedDefaults() {
        // overtime on (fixed default) ⇒ crossing zero carries into overtime, not completion.
        let clock = TestClock()
        let sut = SessionController(clock: clock)

        sut.start(focusDuration: .seconds(1), title: nil)
        clock.advance(by: .seconds(2))
        _ = sut.tick()

        #expect(sut.state == .overtime(elapsed: .seconds(1)))
    }

    @Test("start carries the optional title into the recorded session")
    func startCarriesTitle() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)

        sut.start(focusDuration: .seconds(1500), title: "deep-work block")
        let recorded = sut.endFocus()   // early end emits the partial FocusSession

        #expect(recorded?.title == "deep-work block")
    }
}

/// T10 — host-drive integration: drive the real `SessionController` (real engine + injected Clock)
/// across a full session and assert the quality goals the per-task units can't cover alone —
/// cadence (AC-05/06), the overtime indicator (AC-02), the 0-wakeup guarantee (AC-06 / ADR-0002),
/// drive accuracy, and the state-valid action set (AC-04).
@MainActor
@Suite struct HostDriveIntegrationTests {

    private func makeSUT(_ clock: TestClock) -> SessionController {
        SessionController(clock: clock, tickInterval: .milliseconds(20))
    }

    @Test("the title reflects an engine state change within ≤1s of a tick (AC-05/AC-06)")
    func titleTracksStateWithinOneSecond() async throws {
        let clock = TestClock()
        let sut = makeSUT(clock)
        sut.start(focusDuration: .seconds(60), title: nil)
        #expect(TitleFormatter.timeText(for: sut.state) == "01:00")

        clock.advance(by: .seconds(1))
        try await Task.sleep(for: .milliseconds(120))

        #expect(TitleFormatter.timeText(for: sut.state) == "00:59")
    }

    @Test("crossing zero renders the distinct signed overtime indicator (AC-02)")
    func drivenOvertimeShowsSignedIndicator() async throws {
        let clock = TestClock()
        let sut = makeSUT(clock)
        sut.start(focusDuration: .seconds(1), title: nil)

        clock.advance(by: .seconds(3))
        try await Task.sleep(for: .milliseconds(120))

        guard case .overtime = sut.state else { Issue.record("expected overtime, got \(sut.state)"); return }
        #expect(TitleFormatter.timeText(for: sut.state).hasPrefix("+"))
    }

    @Test("no tick fires in any non-counting state — idle, awaitingNext, paused (AC-06, ADR-0002)")
    func zeroWakeupsWhenNotCounting() async throws {
        // idle — never started
        let idleClock = TestClock()
        let idle = makeSUT(idleClock)
        idleClock.advance(by: .seconds(10))
        try await Task.sleep(for: .milliseconds(80))
        #expect(idle.state == .idle)

        // awaitingNext — reached via early end
        let awaitClock = TestClock()
        let awaiting = makeSUT(awaitClock)
        awaiting.start(focusDuration: .seconds(60), title: nil)
        awaiting.endEarly()
        guard case .awaitingNext = awaiting.state else { Issue.record("expected awaitingNext"); return }
        awaitClock.advance(by: .seconds(30))
        try await Task.sleep(for: .milliseconds(80))
        guard case .awaitingNext = awaiting.state else { Issue.record("awaitingNext must not advance"); return }

        // paused — frozen remaining
        let pauseClock = TestClock()
        let paused = makeSUT(pauseClock)
        paused.start(focusDuration: .seconds(60), title: nil)
        paused.pause()
        guard case .paused(let before) = paused.state else { Issue.record("expected paused"); return }
        pauseClock.advance(by: .seconds(30))
        try await Task.sleep(for: .milliseconds(80))
        guard case .paused(let after) = paused.state else { Issue.record("expected still paused"); return }
        #expect(after.remaining == before.remaining)
    }

    @Test("reported time stays within ≤1s of true wall-clock over a driven session")
    func driveAccuracyWithinOneSecond() async throws {
        let clock = TestClock()
        let sut = makeSUT(clock)
        sut.start(focusDuration: .seconds(60), title: nil)

        for _ in 0..<6 {
            clock.advance(by: .seconds(5))          // 30s of wall-clock total
            try await Task.sleep(for: .milliseconds(50))
        }

        guard case .focus(let remaining) = sut.state else { Issue.record("expected focus, got \(sut.state)"); return }
        #expect(abs(Double(remaining.components.seconds) - 30) <= 1)
    }

    @Test("the state-valid action set matches per state across a driven loop (AC-04)")
    func actionSetAcrossDrivenSession() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        #expect(sut.validActions == [.start])

        sut.start(focusDuration: .seconds(1), title: nil)
        #expect(sut.validActions == [.pause, .endEarly, .stop])

        clock.advance(by: .seconds(2))
        _ = sut.tick()
        #expect(sut.validActions == [.finishOvertime, .convertToBreak, .stop])

        _ = sut.convertToBreak()
        #expect(sut.validActions == [.pause, .stop])
    }
}
