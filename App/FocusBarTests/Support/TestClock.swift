import Foundation
import FocusCore

/// A controllable wall-clock stub for the app-layer tests — mirrors `FocusCoreTests.TestClock`.
/// Reference type so the engine (held by value inside `SessionController`, but reading `any Clock`)
/// sees each time change. All engine access is confined to `@MainActor` (ADR-0001), so
/// single-threaded mutation is safe — hence `@unchecked Sendable`.
final class TestClock: Clock, @unchecked Sendable {
    private var current: Instant

    init(now: Instant = Date(timeIntervalSince1970: 1_700_000_000)) {
        current = now
    }

    var now: Instant { current }

    func advance(by duration: Duration) {
        current = current.addingTimeInterval(duration.timeInterval)
    }

    func set(_ instant: Instant) {
        current = instant
    }
}

extension Duration {
    /// Seconds as a `TimeInterval` (test-side clock arithmetic).
    var timeInterval: TimeInterval {
        TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1e18
    }
}
