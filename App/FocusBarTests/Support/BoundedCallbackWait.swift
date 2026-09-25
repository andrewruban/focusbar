import Foundation

/// Bounded wait on a one-shot callback the test hands to the code under test — a terminate reply,
/// a coordinator hook — replacing a bare `withCheckedContinuation` whose continuation only that
/// callback can resume (review round 10, R10-F5).
///
/// Why a bare continuation is not enough. If a regression means the callback never fires, the
/// awaiting test suspends until the suite's `.timeLimit` trips — and a tripped limit restarts the
/// test host, so the run's summary silently drops every test that host would still have run.
/// Round 10 measured it: with `AppComposition.awaitWithTimeout`'s timeout never resuming, two
/// terminate tests each waited out the 60 s limit, the run took 171 s, and the summary read
/// "✔ Test run with 481 tests … passed" beneath `** TEST FAILED **`. The same lost-summary shape
/// R9-F5 closed for `DelayedSessionStoring`'s handshakes, one helper over.
///
/// Bounded here, the missing callback fails the one test that awaited it, in `timeout`, with the
/// summary intact: callers `try #require` the returned `Bool`.
///
/// `resume` is one-shot and idempotent: a callback that fires twice (a coordinator hook fires once
/// per drain iteration), or fires after the timeout already settled the wait, is ignored rather
/// than a fatal continuation-misuse trap.
///
/// - Parameters:
///   - timeout: the point at which a missing callback is declared a defect — not the expected
///     latency, which is typically a few milliseconds.
///   - start: receives `resume`; install it as the callback, then start the work.
/// - Returns: `true` if `resume` was called within `timeout`, `false` if it never was.
@MainActor
func awaitCallback(
    within timeout: Duration = .seconds(5),
    _ start: (_ resume: @escaping @Sendable @MainActor () -> Void) -> Void
) async -> Bool {
    await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
        let once = OneShotResume(continuation)
        // Armed BEFORE `start`, so a callback that fires synchronously inside `start` still finds
        // a timer to cancel.
        once.timer = Task { @MainActor in
            try? await Task.sleep(for: timeout)
            once.settle(false)
        }
        start { once.settle(true) }
    }
}

/// Resumes its continuation at most once; the first `settle` wins and cancels the timeout's sleep
/// so a successful wait leaves no task running for the rest of `timeout`.
@MainActor
private final class OneShotResume {
    private var continuation: CheckedContinuation<Bool, Never>?
    var timer: Task<Void, Never>?

    init(_ continuation: CheckedContinuation<Bool, Never>) {
        self.continuation = continuation
    }

    func settle(_ value: Bool) {
        guard let continuation else { return }
        self.continuation = nil
        timer?.cancel()
        continuation.resume(returning: value)
    }
}
