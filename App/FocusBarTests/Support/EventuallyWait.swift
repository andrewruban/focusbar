import Foundation

/// Bounded polled wait on an observable condition, replacing the fixed `Task.sleep` that several
/// suites used to synchronize with work driven off a `@MainActor` hop they do not own (review
/// round 4, R4-F9).
///
/// Why this exists rather than "just sleep a bit longer". A fixed sleep encodes a guess about how
/// long someone else's continuation takes to be scheduled, and that guess is only ever validated on
/// the machine that wrote it. Round 4 measured the consequence directly: four full clean-tree runs
/// of the app bundle produced **two** reds at
/// `CompositionPersistenceTests.settingsWindowRefreshesNoticeBeforeShowing`, while the same suite
/// run alone was 3/3 green and the pre-feature base commit was 2/2 green. The failures were pure
/// scheduling contention — the assertion ran before a hop that had not yet been given a slot — so
/// the gate's "green" had become a coin flip, and a coin-flip gate silently converts every other
/// fix's verification into one too.
///
/// Raising the sleep is the wrong lever twice over: it makes the suite slower on every healthy run
/// *and* it does not remove the race, it only lengthens the odds. Polling inverts that trade — the
/// fast path returns as soon as the condition actually holds (typically the first poll, faster than
/// the 30 ms sleeps this replaces), and the timeout is a genuine upper bound on a real failure
/// rather than a load-bearing guess on a healthy one.
///
/// The `timeout` is deliberately generous relative to the work being awaited: it is the point at
/// which we declare a real defect, not the expected duration. A test that times out here has found
/// something; a test that used to flake here had not.
///
/// This does NOT replace the continuation handshakes in `SessionPersistenceLifecycleRaceTests`
/// (`waitUntilLoadBegins` / `waitUntilWriteBegins`). Those synchronize on a fake the test itself
/// owns and can signal from, which is strictly better — an exact handshake, no polling interval at
/// all. Use this only where the condition lives on a type the test cannot instrument, which is the
/// case for the composition-root and hosted-view seams below.
///
/// `isolation: isolated (any Actor)? = #isolation` makes this inherit the CALLER's isolation rather
/// than hopping off it. Without it the condition closure must be `@Sendable`, which forbids reading
/// the very `@MainActor` state these waits exist to observe — the first draft of this helper failed
/// to compile against `AppComposition.PersistenceWiring` for exactly that reason. Inheriting the
/// caller's actor also means the poll observes the same serialized view of state the assertion will,
/// so a condition cannot flip between the last poll and the `#expect` that follows it.
///
/// - Returns: `true` if `condition` became true within `timeout`, `false` if it never did. Callers
///   assert on the return value so the failure message names the condition rather than surfacing as
///   a bare assertion on stale state.
@discardableResult
func eventually(
    timeout: Duration = .milliseconds(2000),
    pollInterval: Duration = .milliseconds(5),
    isolation: isolated (any Actor)? = #isolation,
    _ condition: () async -> Bool
) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if await condition() { return true }
        try? await Task.sleep(for: pollInterval)
    }
    // One final check: the loop can exit on the deadline having never polled after the last
    // sleep, and a condition that became true in that window is a pass, not a timeout.
    return await condition()
}
