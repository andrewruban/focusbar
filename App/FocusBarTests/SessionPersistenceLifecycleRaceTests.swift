import Testing
import Foundation
import FocusCore
@testable import FocusBar

/// A store whose reads and writes take real time, so a test can act in the window a caller leaves
/// open — and can prove a caller truly awaited an outstanding write.
actor DelayedSessionStoring: SessionStoring {
    var stubbedSnapshot: Snapshot?
    let loadDelay: Duration
    let writeDelay: Duration
    /// Applied to recordCompletedFocus only, so a slow record write can be left in flight while
    /// the exit flush's own snapshot write is instant — otherwise the flush's own latency masks
    /// whether it actually awaited anything.
    let recordDelay: Duration
    private(set) var recordedSessions: [FocusSession] = []
    private(set) var savedSnapshots: [Snapshot] = []
    private(set) var completedWrites = 0

    init(loadDelay: Duration = .zero, writeDelay: Duration = .zero, recordDelay: Duration = .zero) {
        self.loadDelay = loadDelay
        self.writeDelay = writeDelay
        self.recordDelay = recordDelay
    }

    func setStubbedSnapshot(_ snapshot: Snapshot?) { stubbedSnapshot = snapshot }

    /// Signalling that the read has STARTED, so a test can act inside the window rather than
    /// guessing at it with a wall-clock sleep short enough to land there (review 2026-08-05
    /// round 2, F31). Without this, a stalled host let `restore()` finish first and the race test
    /// passed without ever entering the race.
    private var loadHasBegun = false
    private var loadBegunWaiters: [CheckedContinuation<Void, Never>] = []

    func waitUntilLoadBegins() async {
        if loadHasBegun { return }
        await withCheckedContinuation { loadBegunWaiters.append($0) }
    }

    private func signalLoadBegan() {
        loadHasBegun = true
        for waiter in loadBegunWaiters { waiter.resume() }
        loadBegunWaiters.removeAll()
    }

    func loadLiveSnapshot() async throws -> Snapshot? {
        signalLoadBegan()
        if loadDelay != .zero { try? await Task.sleep(for: loadDelay) }
        return stubbedSnapshot
    }
    func saveLiveSnapshot(_ snapshot: Snapshot, markingPending notice: PendingNotice?) async throws {
        if writeDelay != .zero { try? await Task.sleep(for: writeDelay) }
        savedSnapshots.append(snapshot)
        completedWrites += 1
    }
    func recordCompletedFocus(
        _ session: FocusSession,
        advancingTo snapshot: Snapshot,
        markingPending notice: PendingNotice?
    ) async throws {
        let delay = recordDelay != .zero ? recordDelay : writeDelay
        if delay != .zero { try? await Task.sleep(for: delay) }
        recordedSessions.append(session)
        completedWrites += 1
    }
    func loadHistory() async throws -> HistoryLoadResult { HistoryLoadResult(sessions: [], hadDamagedRecords: false) }
    func setNoticePending(_ notice: PendingNotice, _ isPending: Bool) async throws {}
    func pendingNotices() async throws -> Set<PendingNotice> { [] }
}

@MainActor
@Suite("Launch and exit lifecycle races (F16, F17)")
struct SessionPersistenceLifecycleRaceTests {

    /// F16 — the status item and popover are live while restore() awaits the disk read. A focus
    /// started in that window was silently clobbered by reconcile, and its own transition write was
    /// suppressed by isApplyingControlledReconcile, so it vanished from memory AND disk.
    @Test("a focus started while restore is still reading is not clobbered")
    func startDuringRestoreSurvives() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = DelayedSessionStoring(loadDelay: .milliseconds(120))
        await store.setStubbedSnapshot(makeAppSnapshot(state: .idle, capturedAt: clock.now))

        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        let restoring = Task { @MainActor in await coordinator.restore() }

        // Wait for the store to report the read has STARTED, rather than sleeping and hoping the
        // window is still open. The previous version raced a 30 ms sleep against a 120 ms load: on
        // a stalled host restore() finished first and the assertion below passed vacuously,
        // without the guard under test ever being reached (review 2026-08-05 round 2, F31).
        await store.waitUntilLoadBegins()

        // The Engineer clicks through and starts a focus before the read lands.
        controller.start(focusDuration: .seconds(1500), title: "started during launch")
        await restoring.value
        try await Task.sleep(for: .milliseconds(40))

        guard case .focus(let remaining) = controller.state else {
            Issue.record("a focus started during restore was clobbered; state = \(controller.state)")
            return
        }
        // The stored snapshot was idle, so a reconcile would have reset the session outright.
        // Asserting the live focus is intact — not merely that SOME focus exists — is what
        // distinguishes "the guard held" from "the timing happened to work out".
        #expect(remaining == .seconds(1500),
                "the live focus must be untouched by the snapshot that arrived mid-launch")
        #expect(controller.snapshot().title == "started during launch",
                "the Engineer's own input wins over the stored idle snapshot")
        withExtendedLifetime(controller) {}
    }

    /// F17 — transition writes are fire-and-forget Tasks; flushBeforeExit only issued its own
    /// snapshot write and never awaited an outstanding recordCompletedFocus, so the durability of a
    /// focus completed seconds before ⌘Q rested on unspecified task ordering.
    @Test("the exit flush waits for an in-flight completed-focus write")
    func exitFlushAwaitsOutstandingRecordWrite() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        // The record write is slow; the flush's own snapshot write is instant. So if the flush
        // does not explicitly await the outstanding record, it returns while that write is still
        // in flight — and the process would be allowed to exit with the focus unsaved.
        let store = DelayedSessionStoring(recordDelay: .milliseconds(150))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: "about to finish")
        try await Task.sleep(for: .milliseconds(10))
        clock.advance(by: .seconds(1600))
        controller.tick()
        controller.finishOvertime()      // emits the completed focus -> a slow record write starts

        // The Engineer hits ⌘Q immediately. Termination is gated on this call alone.
        await coordinator.flushBeforeExit()

        #expect(await store.recordedSessions.count == 1,
                "the completed focus must be durable before the process is allowed to exit")
        withExtendedLifetime(controller) {}
    }
}
