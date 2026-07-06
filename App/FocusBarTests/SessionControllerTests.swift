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
