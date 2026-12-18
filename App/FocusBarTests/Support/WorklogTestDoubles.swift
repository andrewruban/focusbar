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
    private var _readIntervals: [(start: Date, end: Date)] = []
    private var _holdsRemaining = 0
    private var _held: [CheckedContinuation<Void, Never>] = []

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
    /// The `recordedFrom` / `before` arguments of every `entries` call, in call order — for a test
    /// that must tell which day each of several reads asked for.
    var readIntervals: [(start: Date, end: Date)] { locked { _readIntervals } }

    /// Makes the next `count` `entries` calls park, AFTER they have taken their answer, until the
    /// test releases them — so a read can finish later than a read that started after it, and still
    /// return what the store held when it started. Reads past `count` are unaffected, and so is
    /// everything else about this double.
    func holdNextReads(_ count: Int) { locked { _holdsRemaining = count } }
    /// How many reads are parked right now.
    var heldReadCount: Int { locked { _held.count } }
    /// Releases the parked read that arrived `index`-th (0 = the oldest still parked).
    func releaseHeldRead(at index: Int = 0) {
        let continuation: CheckedContinuation<Void, Never>? = locked {
            _held.indices.contains(index) ? _held.remove(at: index) : nil
        }
        continuation?.resume()
    }
    func releaseAllHeldReads() {
        let all: [CheckedContinuation<Void, Never>] = locked {
            defer { _held = []; _holdsRemaining = 0 }
            return _held
        }
        for continuation in all { continuation.resume() }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    func entries(recordedFrom start: Date, before end: Date) async throws -> WorklogDayRead {
        let (error, read, parks): (Error?, WorklogDayRead, Bool) = locked {
            _readCalls += 1
            _lastReadInterval = (start, end)
            _readIntervals.append((start, end))
            let parks = _holdsRemaining > 0
            if parks { _holdsRemaining -= 1 }
            return (_readError, _dayRead, parks)
        }
        if parks {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                lock.lock()
                _held.append(continuation)
                lock.unlock()
            }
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

// MARK: - Today model doubles (today-worklog T9/T10)

/// Records every string handed to it, including the ones it refuses. `accepts` is what `setString`
/// answers. Stands in for `NSPasteboard.general`, which no test may touch.
@MainActor
final class RecordingPasteboard: Pasteboarding {
    private(set) var strings: [String] = []
    var accepts = true

    func setString(_ string: String) -> Bool {
        strings.append(string)
        return accepts
    }
}

/// A `TodaySleeper` the test drives by hand: every call records the requested `Duration` and then
/// suspends until `fireNext` / `fireAll` resumes it, or until its task is cancelled — in which case
/// it throws `CancellationError`, as the real `Task.sleep` does. Nothing here waits on a wall clock.
///
/// `fireNext(duration:)` exists because two waits can be pending at once (the day-boundary wait and
/// the copy confirmation), and "the oldest" would then be the wrong one to release.
final class ManualSleeper: @unchecked Sendable {
    private let lock = NSLock()
    private var _requested: [Duration] = []
    private var waiters: [(id: Int, duration: Duration, continuation: CheckedContinuation<Void, Error>)] = []
    private var cancelledBeforeParking: Set<Int> = []
    private var nextID = 0

    var sleeper: TodaySleeper {
        { [self] duration in try await self.sleep(duration) }
    }

    /// Every duration ever asked for, in order, including waits that were cancelled.
    var requested: [Duration] { locked { _requested } }
    /// Waits that have been asked for and neither fired nor cancelled.
    var pendingCount: Int { locked { waiters.count } }
    /// Pending waits that asked for exactly `duration`.
    func pendingCount(duration: Duration) -> Int { locked { waiters.filter { $0.duration == duration }.count } }

    /// Resumes the oldest pending wait, normally.
    func fireNext() {
        let waiter: CheckedContinuation<Void, Error>? = locked {
            waiters.isEmpty ? nil : waiters.removeFirst().continuation
        }
        waiter?.resume()
    }

    /// Resumes the oldest pending wait that asked for exactly `duration`.
    func fireNext(duration: Duration) {
        let waiter: CheckedContinuation<Void, Error>? = locked {
            guard let index = waiters.firstIndex(where: { $0.duration == duration }) else { return nil }
            return waiters.remove(at: index).continuation
        }
        waiter?.resume()
    }

    func fireAll() {
        let all: [CheckedContinuation<Void, Error>] = locked {
            defer { waiters = [] }
            return waiters.map(\.continuation)
        }
        for waiter in all { waiter.resume() }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    private func sleep(_ duration: Duration) async throws {
        let id: Int = locked {
            nextID += 1
            return nextID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                lock.lock()
                _requested.append(duration)
                if cancelledBeforeParking.remove(id) != nil || Task.isCancelled {
                    lock.unlock()
                    continuation.resume(throwing: CancellationError())
                    return
                }
                waiters.append((id, duration, continuation))
                lock.unlock()
            }
        } onCancel: {
            let waiter: CheckedContinuation<Void, Error>? = locked {
                if let index = waiters.firstIndex(where: { $0.id == id }) {
                    return waiters.remove(at: index).continuation
                }
                cancelledBeforeParking.insert(id)
                return nil
            }
            waiter?.resume(throwing: CancellationError())
        }
    }
}

/// A `SessionStoring` that records completed focuses as real `StoredFocusSession` rows in the
/// container a real `WorklogStore` reads — stamped with the TEST clock, because the shipping
/// `SessionStore` stamps `Date()` and a test may not depend on the machine's clock. Can be told to
/// fail its record writes. Writes nothing else.
actor WorklogBackedSessionStoring: SessionStoring {
    private let container: ModelContainer
    private let clock: TestClock
    private(set) var failsRecordWrites = false

    init(container: ModelContainer, clock: TestClock) {
        self.container = container
        self.clock = clock
    }

    func setFailsRecordWrites(_ value: Bool) { failsRecordWrites = value }

    func loadLiveSnapshot() async throws -> Snapshot? { nil }
    func saveLiveSnapshot(_ snapshot: Snapshot, markingPending notice: PendingNotice?) async throws {}

    func recordCompletedFocus(
        _ session: FocusSession, advancingTo snapshot: Snapshot, markingPending notice: PendingNotice?
    ) async throws {
        if failsRecordWrites { throw WorklogTestFailure() }
        let context = ModelContext(container)
        context.insert(StoredFocusSession(
            id: session.id, plannedSeconds: session.planned.timeInterval,
            actualSeconds: session.actual.timeInterval, overtimeSeconds: session.overtime.timeInterval,
            title: session.title, completedAt: clock.now
        ))
        try context.save()
    }

    func updateSessionTitle(_ title: String, for sessionID: UUID) async throws {
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<StoredFocusSession>(predicate: #Predicate { $0.id == sessionID })
        guard let row = try context.fetch(descriptor).first else { return }
        row.title = title
        try context.save()
    }

    func loadHistory() async throws -> HistoryLoadResult { HistoryLoadResult(sessions: [], hadDamagedRecords: false) }
    func setNoticePending(_ notice: PendingNotice, _ isPending: Bool) async throws {}
    func pendingNotices() async throws -> Set<PendingNotice> { [] }
}

/// The calendar the model asks for afresh on every load and copy. A box so a test can change the
/// zone after the model exists.
@MainActor
final class CalendarBox {
    var calendar = WorklogFixtures.calendar
}

/// A `TodayModel` over a real `SessionPersistenceCoordinator`, a `SessionController` on the same
/// `TestClock` (one-second phases, so a focus completes in one tick), fixed calendar, a private
/// `NotificationCenter`, and the pasteboard and sleeper doubles. Two storage modes:
/// - `.scripted`: a `ScriptedWorklogStore` — for failing or ordering a read and counting reads. It
///   returns its scripted day whatever interval it is asked for, so it cannot answer "which day".
/// - `.real`: a real `WorklogStore` over `makeWorklogTestContainer()`, with completed focuses
///   written into it by `WorklogBackedSessionStoring` and notes by a real `SessionEnrichmentStore`.
///
/// The clock starts at noon on `WorklogFixtures`' day in its zone.
@MainActor
final class TodayModelRig {
    enum Storage { case scripted, real }

    let clock: TestClock
    let calendarBox = CalendarBox()
    let controller: SessionController
    let coordinator: SessionPersistenceCoordinator
    let pasteboard = RecordingPasteboard()
    let sleeper = ManualSleeper()
    let notifications = NotificationCenter()
    let model: TodayModel

    private let scriptedStore: ScriptedWorklogStore?
    private let spyStore: SpySessionStoring?
    private let backedStore: WorklogBackedSessionStoring?
    let container: ModelContainer?

    var scripted: ScriptedWorklogStore { scriptedStore! }
    /// The session store of `.scripted` mode — its writes can be failed.
    var spy: SpySessionStoring { spyStore! }
    /// The session store of `.real` mode — its record writes can be failed.
    var backed: WorklogBackedSessionStoring { backedStore! }

    var calendar: Calendar {
        get { calendarBox.calendar }
        set { calendarBox.calendar = newValue }
    }

    init(_ storage: Storage, now: Date = WorklogFixtures.at(hour: 12, minute: 0)) throws {
        let clock = TestClock(now: now)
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
        switch storage {
        case .scripted:
            let scripted = ScriptedWorklogStore()
            let spy = SpySessionStoring()
            scriptedStore = scripted
            spyStore = spy
            backedStore = nil
            container = nil
            coordinator = SessionPersistenceCoordinator(store: spy, worklogStore: scripted, clock: clock)
        case .real:
            let container = try makeWorklogTestContainer()
            let backed = WorklogBackedSessionStoring(container: container, clock: clock)
            self.container = container
            backedStore = backed
            scriptedStore = nil
            spyStore = nil
            coordinator = SessionPersistenceCoordinator(
                store: backed, enrichmentStore: SessionEnrichmentStore(container: container),
                worklogStore: WorklogStore(container: container), clock: clock)
        }
        coordinator.attach(to: controller)
        let box = calendarBox
        model = TodayModel(
            coordinator: coordinator, clock: clock, calendar: { box.calendar },
            pasteboard: pasteboard, sleeper: sleeper.sleeper, notificationCenter: notifications)
    }

    /// Shows the model and waits for the first load to land (any state but `.notLoaded`).
    @discardableResult
    func showAndWaitForLoad() async -> Bool {
        model.show()
        return await eventually { model.state != .notLoaded }
    }

    /// Gives work that SHOULD NOT happen a chance to happen, so a test can assert it did not. A
    /// negative cannot be polled for; this is a fixed grace period, so such an assertion proves
    /// "nothing within 50 ms of the main actor being free", not "never".
    func settle() async {
        try? await Task.sleep(for: .milliseconds(50))
    }

    /// Runs `model.copy()` in a task of its own and returns it. Whether `copy()` returns once the
    /// confirmation is shown or only after the confirmation wait is not part of the contract, so a
    /// test that fires the sleeper by hand must not `await` the copy itself before doing so.
    func startCopy() -> Task<Void, Never> {
        Task { @MainActor in await model.copy() }
    }

    /// The day window of the rig's clock in the rig's current calendar.
    var todayWindow: DayWindow { DayWindow(containing: clock.now, calendar: calendar) }

    // MARK: Driving a real focus through the controller

    func startFocus(title: String? = nil) async {
        controller.start(focusDuration: .seconds(1), title: title)
        await coordinator.drainPendingOperations()
    }

    func finishRunningPhase() async {
        clock.advance(by: .seconds(1))
        _ = controller.tick()
        await coordinator.drainPendingOperations()
    }

    func startNext() async {
        controller.startNext()
        await coordinator.drainPendingOperations()
    }

    func completeOneFocus(title: String? = nil) async {
        await startFocus(title: title)
        await finishRunningPhase()
    }
}

extension TodayModel.State {
    /// The day of a `.loaded` state; `nil` for `.notLoaded` and `.failed`.
    var loadedDay: WorklogDay? {
        if case .loaded(let day) = self { return day }
        return nil
    }
}

// MARK: - Popover side switch and worklog settings doubles (today-worklog T12/T13)

/// A `SessionStoring` that forwards everything to a `SpySessionStoring` and counts `loadHistory`
/// calls. `SpySessionStoring` has no such counter; this one exists to prove that opening the popover,
/// or showing the Today side, adds no history read (sad.md §6, "The popover opens and the Engineer
/// switches sides"). It counts reads; it does not say who made them.
actor CountingSessionStoring: SessionStoring {
    let inner = SpySessionStoring()
    private(set) var loadHistoryCalls = 0

    func loadLiveSnapshot() async throws -> Snapshot? { try await inner.loadLiveSnapshot() }
    func saveLiveSnapshot(_ snapshot: Snapshot, markingPending notice: PendingNotice?) async throws {
        try await inner.saveLiveSnapshot(snapshot, markingPending: notice)
    }
    func recordCompletedFocus(
        _ session: FocusSession, advancingTo snapshot: Snapshot, markingPending notice: PendingNotice?
    ) async throws {
        try await inner.recordCompletedFocus(session, advancingTo: snapshot, markingPending: notice)
    }
    func updateSessionTitle(_ title: String, for sessionID: UUID) async throws {
        try await inner.updateSessionTitle(title, for: sessionID)
    }
    func loadHistory() async throws -> HistoryLoadResult {
        loadHistoryCalls += 1
        return try await inner.loadHistory()
    }
    func setNoticePending(_ notice: PendingNotice, _ isPending: Bool) async throws {
        try await inner.setNoticePending(notice, isPending)
    }
    func pendingNotices() async throws -> Set<PendingNotice> { try await inner.pendingNotices() }
}
