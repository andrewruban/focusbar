import Foundation

@testable import FocusCore

/// A controllable wall-clock stub whose `now` can be advanced **and reversed** (for the AC-11
/// backward-clock property). It is a reference type so the engine, which holds `any Clock`, sees
/// each time change. The engine is a non-concurrent reducer confined to one actor (contract §4),
/// so single-threaded mutation is safe here — hence `@unchecked Sendable`.
final class TestClock: Clock, @unchecked Sendable {
    private var current: Instant

    init(now: Instant = Date(timeIntervalSince1970: 1_700_000_000)) {
        current = now
    }

    var now: Instant { current }

    func advance(by duration: Duration) {
        current = current.addingTimeInterval(duration.timeInterval)
    }

    func reverse(by duration: Duration) {
        current = current.addingTimeInterval(-duration.timeInterval)
    }

    func set(_ instant: Instant) {
        current = instant
    }
}

extension Duration {
    /// Seconds as a `TimeInterval` (test-side clock arithmetic).
    fileprivate var timeInterval: TimeInterval {
        TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1e18
    }
}
