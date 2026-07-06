import Testing
import AppKit
import FocusCore
@testable import FocusBar

/// T1 scaffold smoke test — the red→green anchor for the app skeleton (implement scaffold rule):
/// the target builds, the composition root is a menu-bar-only agent, and the real `Clock`
/// adapter conforms to the frozen `FocusCore.Clock` port.
@Suite struct ScaffoldSmokeTests {

    @Test("app is a menu-bar-only agent (no Dock icon)")
    func menuBarOnlyAgent() {
        // LSUIElement + .accessory policy ⇒ status-item-only, no Dock presence (spec §8).
        #expect(AppConfiguration.activationPolicy == .accessory)
    }

    @Test("SystemClock conforms to the FocusCore Clock port and reads wall-clock now")
    func systemClockIsAClock() {
        let clock: any Clock = SystemClock()
        let before = Date()
        let now = clock.now
        let after = Date()
        // `Instant` is wall-clock `Date`; `now` must fall within the sampling window.
        #expect(now >= before && now <= after)
    }
}
