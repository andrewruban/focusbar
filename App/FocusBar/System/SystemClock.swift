import Foundation
import FocusCore

/// The production `Clock` adapter (contract §4 / architecture-map §Ports): wall-clock "now".
/// `Instant` is `Date` in `FocusCore`, so `now` is simply the current `Date`. Tests inject a
/// controllable clock instead of this type, so all timing is deterministic under test.
struct SystemClock: Clock {
    var now: Instant { Date() }
}
