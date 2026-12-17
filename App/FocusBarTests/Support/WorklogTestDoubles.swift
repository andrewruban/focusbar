import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

// Test support for today-worklog T7/T8: the coordinator's worklog read and preference path, and its
// `storeRevision`. Everything here is a double or a rig for `SessionPersistenceCoordinator`; none of
// it stands in for production code.

/// What a scripted worklog call fails with. A dedicated type so a test can tell its own injected
/// failure from a real one.
struct WorklogTestFailure: Error, Equatable {}

/// A `WorklogStoring` whose answers and failures the test scripts, and whose calls it can count.
///
/// Use it where a test needs the store to fail, or needs to prove a call did NOT reach the store.
/// Where the test is about what a real read returns (a damaged row, an interval boundary, a value
/// that survives a second store over the same container) use a real `WorklogStore` instead — a
/// double cannot prove what the adapter does.
///
/// A lock guards the state: the coordinator calls in from the main actor while a test mutates and
/// reads from there too, but the methods are `async` and run off it, hence `@unchecked Sendable`.
final class ScriptedWorklogStore: WorklogStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var _dayRead = WorklogDayRead(entries: [], damagedCount: 0)
    private var _readError: Error?
    private var _preference = true
    private var _loadError: Error?
    private var _saveError: Error?
    private var _readCalls = 0
    private var _saveCalls = 0
    private var _lastReadInterval: (start: Date, end: Date)?

    var dayRead: WorklogDayRead {
        get { locked { _dayRead } }
        set { locked { _dayRead = newValue } }
    }
    var readError: Error? {
        get { locked { _readError } }
        set { locked { _readError = newValue } }
    }
    /// What `loadOvertimeCountsAsFocus` answers and what a successful save overwrites.
    var preference: Bool {
        get { locked { _preference } }
        set { locked { _preference = newValue } }
    }
    var loadError: Error? {
        get { locked { _loadError } }
        set { locked { _loadError = newValue } }
    }
    var saveError: Error? {
        get { locked { _saveError } }
        set { locked { _saveError = newValue } }
    }
    /// Counts every `entries(recordedFrom:before:)` call, including one that throws.
    var readCalls: Int { locked { _readCalls } }
    /// Counts every `saveOvertimeCountsAsFocus` ATTEMPT, including one that throws — so a test can
    /// prove a save never reached the store at all (`== 0`) as well as that one did.
    var saveCalls: Int { locked { _saveCalls } }
    var lastReadInterval: (start: Date, end: Date)? { locked { _lastReadInterval } }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    func entries(recordedFrom start: Date, before end: Date) async throws -> WorklogDayRead {
        let (error, read): (Error?, WorklogDayRead) = locked {
            _readCalls += 1
            _lastReadInterval = (start, end)
            return (_readError, _dayRead)
        }
        if let error { throw error }
        return read
    }

    func loadOvertimeCountsAsFocus() async throws -> Bool {
        let (error, value): (Error?, Bool) = locked { (_loadError, _preference) }
        if let error { throw error }
        return value
    }

    func saveOvertimeCountsAsFocus(_ value: Bool) async throws {
        let error: Error? = locked {
            _saveCalls += 1
            return _saveError
        }
        if let error { throw error }
        locked { _preference = value }
    }
}

/// A `WorklogStoring` for composition call sites that have no worklog store: every method throws,
/// so a path that wrongly relies on it fails loudly rather than reading an empty day.
struct UnavailableWorklogStore: WorklogStoring {
    func entries(recordedFrom start: Date, before end: Date) async throws -> WorklogDayRead {
        throw WorklogTestFailure()
    }
    func loadOvertimeCountsAsFocus() async throws -> Bool { throw WorklogTestFailure() }
    func saveOvertimeCountsAsFocus(_ value: Bool) async throws { throw WorklogTestFailure() }
}

// MARK: - Container


/// Inserts one stored completed-focus row. `plannedSeconds: -1` makes the row fail the adapter's
/// validation (a negative duration), which is how a test plants a damaged record.
@discardableResult
func seedFocusRow(
    in container: ModelContainer,
    id: UUID = UUID(),
    plannedSeconds: Double = 1500,
    actualSeconds: Double = 1500,
    overtimeSeconds: Double = 0,
    title: String? = nil,
    completedAt: Date
) throws -> UUID {
    let context = ModelContext(container)
    context.insert(StoredFocusSession(
        id: id, plannedSeconds: plannedSeconds, actualSeconds: actualSeconds,
        overtimeSeconds: overtimeSeconds, title: title, completedAt: completedAt
    ))
    try context.save()
    return id
}

// MARK: - Outcome accessors

extension WorklogDayOutcome {
    /// The read of a `.loaded` outcome; `nil` for `.failed`.
    var loadedRead: WorklogDayRead? {
        if case .loaded(let read, _) = self { return read }
        return nil
    }

    /// The reasons of a `.loaded` outcome; `nil` for `.failed` — never an empty set, so a test that
    /// expects "loaded with no reasons" cannot be satisfied by a failed read.
    var incompleteness: Set<WorklogIncompleteness>? {
        if case .loaded(_, let incomplete) = self { return incomplete }
        return nil
    }
}

// MARK: - Coordinator rig

/// A coordinator attached to a real `SessionController` over a `TestClock`, on a `SpySessionStoring`
/// whose writes the test can fail, with 1-second phases so a focus completes in one tick.
@MainActor
final class WorklogCoordinatorRig {
    let clock: TestClock
    let controller: SessionController
    let sessionStore = SpySessionStoring()
    let coordinator: SessionPersistenceCoordinator

    init(
        worklogStore: (any WorklogStoring)? = ScriptedWorklogStore(),
        enrichmentStore: (any SessionEnrichmentStoring)? = nil,
        clock: TestClock = TestClock()
    ) {
        self.clock = clock
        controller = SessionController(clock: clock)
        controller.applyCommittedSettings(
            AppSettings(
                focusDuration: .seconds(1), shortBreakDuration: .seconds(1),
                longBreakDuration: .seconds(1), focusesBeforeLongBreak: 4,
                overtimeEnabled: false, autoStartEnabled: false
            ),
            isLaunchSeed: true
        )
        coordinator = SessionPersistenceCoordinator(
            store: sessionStore, enrichmentStore: enrichmentStore,
            worklogStore: worklogStore, clock: clock
        )
        coordinator.attach(to: controller)
    }

    /// Starts a one-second focus and waits for its snapshot write to finish.
    func startFocus(title: String? = nil) async {
        controller.start(focusDuration: .seconds(1), title: title)
        await coordinator.drainPendingOperations()
    }

    /// Lets the running one-second phase run out (a focus completes into `awaitingNext`) and waits
    /// for the chained write — and anything chained behind it — to finish.
    func finishRunningPhase() async {
        clock.advance(by: .seconds(1))
        _ = controller.tick()
        await coordinator.drainPendingOperations()
    }

    /// Opens the phase `awaitingNext` offers (a break after a focus, a focus after a break).
    func startNext() async {
        controller.startNext()
        await coordinator.drainPendingOperations()
    }

    /// Start, then complete, one focus.
    func completeOneFocus(title: String? = nil) async {
        await startFocus(title: title)
        await finishRunningPhase()
    }
}
