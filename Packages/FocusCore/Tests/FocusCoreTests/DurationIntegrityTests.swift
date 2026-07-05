import Foundation
import Testing

@testable import FocusCore

/// A reproducible PRNG so a fuzz failure can be replayed from its seed.
private struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// T12 — duration-integrity property/fuzz (AC-09 / §7 KPI): across many randomized command
/// sequences — including backward clock jumps — **no** emitted `FocusSession` ever has a negative
/// or overlapping duration. Target: 0 defective records.
@Suite("KPI — duration integrity")
struct DurationIntegrityTests {

    private func assertWellFormed(_ s: FocusSession, seed: UInt64) {
        #expect(s.planned >= .zero, "planned < 0 (seed \(seed))")
        #expect(s.actual >= .zero, "actual < 0 (seed \(seed))")
        #expect(s.overtime >= .zero, "overtime < 0 (seed \(seed))")
        // Non-overlapping: overtime path → actual == planned + overtime; otherwise actual ≤ planned.
        if s.overtime > .zero {
            #expect(s.actual == s.planned + s.overtime, "overtime overlap (seed \(seed))")
        } else {
            #expect(s.actual <= s.planned, "partial exceeds planned (seed \(seed))")
        }
    }

    private func randomSettings(_ rng: inout SplitMix64) -> AppSettings {
        makeSettings(
            focus: .seconds(Int.random(in: 1...50, using: &rng)),
            shortBreak: .seconds(Int.random(in: 1...20, using: &rng)),
            longBreak: .seconds(Int.random(in: 1...40, using: &rng)),
            threshold: Int.random(in: 1...4, using: &rng),
            overtime: Bool.random(using: &rng),
            autoStart: Bool.random(using: &rng)
        )
    }

    @Test("fuzz: no emitted session has a negative or overlapping duration")
    func fuzzDurationIntegrity() {
        var emittedCount = 0
        func check(_ s: FocusSession?, seed: UInt64) {
            guard let s else { return }
            emittedCount += 1
            assertWellFormed(s, seed: seed)
        }

        for seed in UInt64(1)...200 {
            var rng = SplitMix64(seed: seed)
            let clock = TestClock(now: Date(timeIntervalSince1970: 1000))
            var engine = TimerEngine(clock: clock)
            engine.updateSettings(randomSettings(&rng))

            for _ in 0..<60 {
                let delta = Int.random(in: -30...120, using: &rng)
                if delta >= 0 { clock.advance(by: .seconds(delta)) } else { clock.reverse(by: .seconds(-delta)) }

                switch Int.random(in: 0...9, using: &rng) {
                case 0: try? engine.start(settings: randomSettings(&rng), title: Bool.random(using: &rng) ? "deep-work block" : nil)
                case 1: check(engine.tick(), seed: seed)
                case 2: engine.pause()
                case 3: engine.resume()
                case 4: check(engine.endFocus(), seed: seed)
                case 5: check(engine.finishOvertime(), seed: seed)
                case 6: check(engine.convertToBreak(), seed: seed)
                case 7: try? engine.startNext()
                case 8: engine.cancel()
                default:
                    let snap = engine.snapshot()
                    clock.advance(by: .seconds(Int.random(in: 0...200, using: &rng)))
                    check(engine.reconcile(snap), seed: seed)
                }
                engine.updateSettings(randomSettings(&rng))
            }
        }
        // Guard against a vacuous pass: the fuzz must actually exercise the emit paths.
        #expect(emittedCount > 100, "fuzz emitted only \(emittedCount) sessions — invariant barely tested")
    }
}
