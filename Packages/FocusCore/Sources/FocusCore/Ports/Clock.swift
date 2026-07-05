import Foundation

/// The injected time port. The engine **never calls `Date()`** directly; it reads `clock.now`.
/// The app injects a real wall-clock; tests inject a controllable one. `Instant` is wall-clock
/// (must survive sleep/relaunch — a monotonic clock would not).
public protocol Clock: Sendable {
    var now: Instant { get }
}
