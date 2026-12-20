import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// T9 — global-hotkeys spec §6: a press reaches the new state within 100 ms (p95), and turning the
/// shortcuts on claims both within 20 ms. Both run in the test host behind the recording registrar,
/// so they measure FocusBar's own share only: the press span starts at the registrar's raw event
/// (the system hot-key service's delivery time is outside it), and the claim span times the
/// controller around the double's `claim(_:)` — not `SystemHotKeyRegistrar`'s registration and
/// clash check (review F6). The real adapter's numbers are unmeasured; a real-app check.
@MainActor
@Suite("Global shortcut budgets (spec §6)", .timeLimit(.minutes(1)))
struct GlobalShortcutBudgetTests {

    private static func p95(_ samples: [Double]) -> Double {
        let sorted = samples.sorted()
        return sorted[Int((Double(sorted.count) * 0.95).rounded(.up)) - 1]
    }

    private static func ms(_ start: DispatchTime, _ end: DispatchTime) -> Double {
        Double(end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
    }

    @Test("press to new state p95 ≤ 100 ms over 20 measured presses after one warm-up")
    func pressToState() async {
        let rig = await GlobalShortcutControllerTests.Rig()
        rig.sut.setEnabled(true)
        var samples: [Double] = []
        for i in 0...20 {
            let start = DispatchTime.now()
            await rig.press(.startPause)   // idle → focus, then focus → paused, then resume…
            let end = DispatchTime.now()
            if i > 0 { samples.append(Self.ms(start, end)) }
        }
        let p95 = Self.p95(samples)
        print("BENCH shortcut-press p95_ms=\(String(format: "%.2f", p95)) n=\(samples.count)")
        #expect(p95 <= 100, "press p95 \(p95) ms exceeds the 100 ms budget")
        #expect(rig.presenter.shown.count == 21, "every measured press was handled and confirmed")
    }

    @Test("claiming both combinations p95 ≤ 20 ms over 20 measured toggles after one warm-up")
    func claimBoth() async {
        let rig = await GlobalShortcutControllerTests.Rig()
        var samples: [Double] = []
        for i in 0...20 {
            rig.sut.setEnabled(false)
            let start = DispatchTime.now()
            rig.sut.setEnabled(true)
            let end = DispatchTime.now()
            if i > 0 { samples.append(Self.ms(start, end)) }
        }
        let p95 = Self.p95(samples)
        print("BENCH shortcut-claim p95_ms=\(String(format: "%.3f", p95)) n=\(samples.count)")
        #expect(p95 <= 20, "claim p95 \(p95) ms exceeds the 20 ms budget")
        #expect(rig.registrar.held == Set(GlobalShortcut.allCases))
    }
}
