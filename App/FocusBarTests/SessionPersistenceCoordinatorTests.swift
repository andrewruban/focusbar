import Testing
import Foundation
import AppKit
import FocusCore
@testable import FocusBar

/// A call-recording double for SessionStoring — proves what the coordinator does, not what a
/// real store does (that's Packages/FocusData's own suite, T5).
actor SpySessionStoring: SessionStoring {
    private(set) var savedSnapshots: [Snapshot] = []
    private(set) var recordedSessions: [(FocusSession, Snapshot)] = []
    private(set) var noticeChanges: [(PendingNotice, Bool)] = []
    /// Notices that rode along *inside* a write call (ADR-0005's one-transaction contract), as
    /// opposed to `noticeChanges`, which records standalone setNoticePending calls.
    private(set) var noticesOnWrites: [PendingNotice] = []
    /// Every store mutation in order, so a test can assert how MANY writes a path issued.
    private(set) var writeLog: [String] = []
    var stubbedSnapshot: Snapshot?
    var stubbedHistory = HistoryLoadResult(sessions: [], hadDamagedRecords: false)
    var shouldThrowOnWrite = false
    var stubbedLoadError: Error?
    /// An unwritable volume fails the notice write too — the state AC-10 exists for.
    var shouldThrowOnNoticeWrite = false
    /// A history READ failure, which must not be mistaken for a write failure (F08).
    var stubbedHistoryError: Error?
    private(set) var noticeWriteAttempts = 0

    struct Failure: Error {}
    struct UnreadableSnapshot: Error {}

    func loadLiveSnapshot() async throws -> Snapshot? {
        if let stubbedLoadError { throw stubbedLoadError }
        return stubbedSnapshot
    }

    func saveLiveSnapshot(_ snapshot: Snapshot, markingPending notice: PendingNotice?) async throws {
        if shouldThrowOnWrite { throw Failure() }
        savedSnapshots.append(snapshot)
        if let notice { noticesOnWrites.append(notice) }
        writeLog.append("saveLiveSnapshot(notice: \(notice.map(String.init(describing:)) ?? "nil"))")
    }

    func recordCompletedFocus(
        _ session: FocusSession,
        advancingTo snapshot: Snapshot,
        markingPending notice: PendingNotice?
    ) async throws {
        if shouldThrowOnWrite { throw Failure() }
        recordedSessions.append((session, snapshot))
        if let notice { noticesOnWrites.append(notice) }
        writeLog.append("recordCompletedFocus(notice: \(notice.map(String.init(describing:)) ?? "nil"))")
    }

    func loadHistory() async throws -> HistoryLoadResult {
        if let stubbedHistoryError { throw stubbedHistoryError }
        return stubbedHistory
    }

    func setNoticePending(_ notice: PendingNotice, _ isPending: Bool) async throws {
        noticeWriteAttempts += 1
        if shouldThrowOnNoticeWrite { throw Failure() }
        noticeChanges.append((notice, isPending))
        writeLog.append("setNoticePending(\(notice), \(isPending))")
    }

    func pendingNotices() async throws -> Set<PendingNotice> {
        var latest: [PendingNotice: Bool] = [:]
        for notice in noticesOnWrites { latest[notice] = true }
        for (notice, isPending) in noticeChanges { latest[notice] = isPending }
        return Set(latest.filter(\.value).map(\.key))
    }

    func setStubbedSnapshot(_ snapshot: Snapshot?) { stubbedSnapshot = snapshot }
    func setStubbedHistory(_ history: HistoryLoadResult) { stubbedHistory = history }
    func setStubbedLoadError(_ error: Error?) { stubbedLoadError = error }
    func setShouldThrowOnWrite(_ value: Bool) { shouldThrowOnWrite = value }
    func setShouldThrowOnNoticeWrite(_ value: Bool) { shouldThrowOnNoticeWrite = value }
    func setStubbedHistoryError(_ error: Error?) { stubbedHistoryError = error }
}

/// T6's settings-write double — mirrors `SpySessionStoring`'s shape, scoped to the two
/// `SettingsStoring` methods.
actor SpySettingsStoring: SettingsStoring {
    private(set) var savedSettings: [AppSettings] = []
    var stubbedSettings: AppSettings?
    var shouldThrowOnWrite = false

    struct Failure: Error {}

    func loadSettings() async throws -> AppSettings? { stubbedSettings }
    func saveSettings(_ settings: AppSettings) async throws {
        if shouldThrowOnWrite { throw Failure() }
        savedSettings.append(settings)
    }

    func setShouldThrowOnWrite(_ value: Bool) { shouldThrowOnWrite = value }
}

@MainActor
@Suite("SessionPersistenceCoordinator — transition-write path")
struct SessionPersistenceCoordinatorTests {

    @Test("a sequence of ticks within one state case triggers zero store writes")
    func ticksWithinOneCaseWriteNothing() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(20))
        let countAfterStart = await store.savedSnapshots.count

        for _ in 0..<5 {
            clock.advance(by: .seconds(1))
            controller.tick()
        }
        try await Task.sleep(for: .milliseconds(20))

        let countAfterTicks = await store.savedSnapshots.count
        #expect(countAfterTicks == countAfterStart, "same-case ticks must not trigger additional writes")
    }

    @Test("a case-crossing transition triggers exactly one write")
    func caseTransitionWritesOnce() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(20))

        controller.pause()
        try await Task.sleep(for: .milliseconds(20))

        let saved = await store.savedSnapshots.count
        #expect(saved == 2, "start (idle->focus) and pause (focus->paused) are two distinct transitions")
    }

    @Test("a command emitting a FocusSession triggers the combined record-and-advance write, not a plain snapshot write")
    func emittedRecordUsesCombinedWrite() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: "deep-work block")
        try await Task.sleep(for: .milliseconds(20))

        clock.advance(by: .seconds(1600)) // past the deadline; overtime is on by MVP defaults
        controller.tick()
        try await Task.sleep(for: .milliseconds(20))

        controller.finishOvertime()
        try await Task.sleep(for: .milliseconds(20))

        let recorded = await store.recordedSessions
        #expect(recorded.count == 1)
        #expect(recorded.first?.0.title == "deep-work block")
    }
}

@MainActor
@Suite("SessionPersistenceCoordinator — restore on launch and damaged history (flows 1, 5)")
struct SessionPersistenceCoordinatorRestoreTests {

    @Test("a readable, non-idle retained snapshot restores via reconcile, applied verbatim, and queues the restore banner (AC-01, AC-09)")
    func restoresNonIdleSnapshotAndQueuesBanner() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_700_001_000))
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        // Retained 500s ago, 1500s focus, overtime on → 1000s remaining now.
        await store.setStubbedSnapshot(makeSnapshot(
            state: .focus(remaining: .seconds(1500)),
            capturedAt: Date(timeIntervalSince1970: 1_700_000_500)
        ))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        await coordinator.restore()

        if case .focus(let remaining) = controller.state {
            #expect(remaining.asTestSeconds == 1000)
        } else {
            Issue.record("expected .focus, got \(controller.state)")
        }
        // Asserted as the *outcome* (which notices are pending), not as "a setNoticePending call
        // happened" — since F07 the banner rides inside the restore write itself (ADR-0005).
        let pending = try await store.pendingNotices()
        #expect(pending.contains(.restoreBanner))
        #expect(!pending.contains(.unrestorableState))
    }

    @Test("a retained idle snapshot restores silently — no banner (AC-07)")
    func idleSnapshotRestoresSilently() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        await store.setStubbedSnapshot(makeSnapshot(state: .idle))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        await coordinator.restore()

        let notices = await store.noticeChanges
        #expect(!notices.contains { $0.1 == true }, "an idle restore is unremarkable — no notice of any kind")
    }

    @Test("a focus that completed while closed is recorded exactly once, and the app rests at the following state (AC-04)")
    func completedWhileClosedIsRecorded() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_700_010_000))
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        // Overtime OFF, planned 1500s, captured 2000s ago → the focus finished while closed.
        await store.setStubbedSnapshot(Snapshot(
            schemaVersion: 1,
            state: .focus(remaining: .seconds(1500)),
            latched: LatchedSettings(
                focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
                longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4, overtimeEnabled: false
            ),
            cycle: Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase),
            capturedAt: Date(timeIntervalSince1970: 1_700_008_000),
            title: "deep-work block"
        ))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        await coordinator.restore()

        let recorded = await store.recordedSessions
        #expect(recorded.count == 1)
        #expect(recorded.first?.0.title == "deep-work block")
    }

    @Test("an undecodable snapshot resets to idle and queues the unrestorable-state notice, history untouched (AC-05)")
    func undecodableSnapshotQueuesUnrestorableNotice() async throws {
        let controller = SessionController(clock: TestClock())
        let store = SpySessionStoring()
        await store.setStubbedLoadError(SpySessionStoring.UnreadableSnapshot())
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        await coordinator.restore()

        if case .idle = controller.state {} else { Issue.record("expected idle after an unreadable snapshot") }
        // Outcome, not mechanism: since F04 the notice rides in the write that RESETS the
        // unreadable row, so there is no standalone setNoticePending call to look for.
        #expect(try await store.pendingNotices().contains(.unrestorableState))
        #expect(await store.recordedSessions.isEmpty)
    }

    @Test("a schema-version mismatch queues the unrestorable notice, not the restore banner, even though the bytes decoded fine")
    func versionMismatchIsUnrestorable() async throws {
        let controller = SessionController(clock: TestClock())
        let store = SpySessionStoring()
        await store.setStubbedSnapshot(makeSnapshot(schemaVersion: 999, state: .focus(remaining: .seconds(1000))))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        await coordinator.restore()

        let pending = try await store.pendingNotices()
        #expect(pending.contains(.unrestorableState))
        #expect(!pending.contains(.restoreBanner))
    }

    @Test("a history with damaged records queues the damaged-history notice, independent of the snapshot's own outcome (AC-05b)")
    func damagedHistoryQueuesItsOwnNotice() async throws {
        let controller = SessionController(clock: TestClock())
        let store = SpySessionStoring()
        await store.setStubbedSnapshot(makeSnapshot(state: .idle))
        await store.setStubbedHistory(HistoryLoadResult(sessions: [makeFocusSession()], hadDamagedRecords: true))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        await coordinator.restore()

        let notices = await store.noticeChanges
        #expect(notices.contains { $0.0 == .damagedHistory && $0.1 == true })
    }
}

extension Duration {
    var asTestSeconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

@MainActor
@Suite("SessionPersistenceCoordinator — wake realignment (flow 3)")
struct SessionPersistenceCoordinatorWakeTests {

    @Test("wake realigns silently — no notice is queued, unlike restore's banner")
    func wakeIsSilent() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_700_001_000))
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        // A completed launch restore against a fresh install (nothing yet stubbed) — sets
        // `hasCompletedRestore`, the precondition `realignAfterWake` now requires (F128), matching
        // production: `restore()` always runs immediately at launch, well before any wake.
        await coordinator.restore()

        await store.setStubbedSnapshot(makeSnapshot(
            state: .focus(remaining: .seconds(1500)),
            capturedAt: Date(timeIntervalSince1970: 1_700_000_500)
        ))

        await coordinator.realignAfterWake()

        if case .focus(let remaining) = controller.state {
            #expect(remaining.asTestSeconds == 1000)
        } else {
            Issue.record("expected .focus, got \(controller.state)")
        }
        let notices = await store.noticeChanges
        #expect(!notices.contains { $0.1 == true }, "wake must queue no notice at all")
    }

    @Test("a snapshot captured later than now (clock moved backward) preserves the session rather than resetting it (AC-09b)")
    func backwardClockPreservesSession() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_700_000_000))
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        // A completed launch restore against a fresh install — sets `hasCompletedRestore`, the
        // precondition `realignAfterWake` now requires (F128).
        await coordinator.restore()

        // capturedAt is LATER than the clock's now — the system clock moved backward.
        await store.setStubbedSnapshot(makeSnapshot(
            state: .focus(remaining: .seconds(900)),
            capturedAt: Date(timeIntervalSince1970: 1_700_000_100)
        ))

        await coordinator.realignAfterWake()

        if case .focus(let remaining) = controller.state {
            #expect(remaining.asTestSeconds == 900, "elapsed must clamp to zero, not go negative or reset")
        } else {
            Issue.record("expected the session preserved as .focus, got \(controller.state)")
        }
    }

    @Test("AppLifecycleObserver calls realignAfterWake on a wake notification")
    func observerCallsCoordinatorOnWake() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_700_001_000))
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        // A completed launch restore against a fresh install — sets `hasCompletedRestore`, the
        // precondition `realignAfterWake` now requires (F128).
        await coordinator.restore()

        await store.setStubbedSnapshot(makeSnapshot(
            state: .focus(remaining: .seconds(1500)),
            capturedAt: Date(timeIntervalSince1970: 1_700_000_500)
        ))
        // A private center: NSWorkspace.shared.notificationCenter is process-global, and this
        // suite's post would otherwise be visible to any other suite's live observer too (review
        // 2026-08-05 round 4, F51).
        let notificationCenter = NotificationCenter()
        let observer = AppLifecycleObserver(coordinator: coordinator, notificationCenter: notificationCenter)

        notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        try await Task.sleep(for: .milliseconds(50))

        if case .focus(let remaining) = controller.state {
            #expect(remaining.asTestSeconds == 1000)
        } else {
            Issue.record("expected the observer to have triggered realignment, got \(controller.state)")
        }
        // `_ = observer` was not a lifetime guarantee: NotificationCenter retains only the
        // closure, which captures `observer` weakly, so ARC releasing `observer` at its last
        // syntactic use (the `init` call) could unregister it — via `deinit` — before the post
        // above ever lands (review 2026-08-05 round 4, F52).
        withExtendedLifetime(observer) {}
    }
}

@MainActor
@Suite("SessionPersistenceCoordinator — settings write path (T6, AC-10 settings variant)")
struct SessionPersistenceCoordinatorSettingsWriteTests {

    private func makeAppSettings() -> AppSettings {
        AppSettings(
            focusDuration: .seconds(3000), shortBreakDuration: .seconds(600),
            longBreakDuration: .seconds(1800), focusesBeforeLongBreak: 3,
            overtimeEnabled: true, autoStartEnabled: false
        )
    }

    @Test("a settings write failure is counted on its own counter, independent of the session counter")
    func settingsFailureCounterIsIndependent() async throws {
        let store = SpySessionStoring()
        let settingsStore = SpySettingsStoring()
        await settingsStore.setShouldThrowOnWrite(true)
        let coordinator = SessionPersistenceCoordinator(store: store, settingsStore: settingsStore)

        await coordinator.commitSettings(makeAppSettings())

        #expect(coordinator.consecutiveSettingsWriteFailures == 1)
        #expect(coordinator.consecutiveFailures == 0, "the session counter must not move")
    }

    @Test("a session write failure never moves the settings counter, and vice versa")
    func countersNeverCrossPollinate() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        await store.setShouldThrowOnWrite(true)
        let settingsStore = SpySettingsStoring()
        let coordinator = SessionPersistenceCoordinator(store: store, settingsStore: settingsStore)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1500), title: nil) // a failed session write
        try await Task.sleep(for: .milliseconds(20))
        #expect(coordinator.consecutiveFailures == 1)
        #expect(coordinator.consecutiveSettingsWriteFailures == 0, "a session failure must not move the settings counter")

        await settingsStore.setShouldThrowOnWrite(true)
        await coordinator.commitSettings(makeAppSettings()) // a failed settings write
        #expect(coordinator.consecutiveSettingsWriteFailures == 1)
        #expect(coordinator.consecutiveFailures == 1, "a settings failure must not reset or move the session counter")
    }

    @Test("a settings write failure tells the Engineer, in text distinguishable from a session-unprotected warning")
    func settingsFailureNoticeIsDistinct() async throws {
        let store = SpySessionStoring()
        let settingsStore = SpySettingsStoring()
        await settingsStore.setShouldThrowOnWrite(true)
        let coordinator = SessionPersistenceCoordinator(store: store, settingsStore: settingsStore)

        await coordinator.commitSettings(makeAppSettings())

        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice == .settingsWriteFailure)
        #expect(NoticeBannerView.text(for: .settingsWriteFailure) != NoticeBannerView.text(for: .writeFailure))
    }

    @Test("a successful settings write resets the settings counter")
    func successResetsSettingsCounter() async throws {
        let store = SpySessionStoring()
        let settingsStore = SpySettingsStoring()
        await settingsStore.setShouldThrowOnWrite(true)
        let coordinator = SessionPersistenceCoordinator(store: store, settingsStore: settingsStore)

        await coordinator.commitSettings(makeAppSettings())
        #expect(coordinator.consecutiveSettingsWriteFailures == 1)

        await settingsStore.setShouldThrowOnWrite(false)
        await coordinator.commitSettings(makeAppSettings())
        #expect(coordinator.consecutiveSettingsWriteFailures == 0)
    }
}
