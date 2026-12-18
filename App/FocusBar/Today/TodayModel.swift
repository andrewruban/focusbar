import Foundation
import Observation
import FocusCore
import FocusData

/// How `TodayModel` waits: for the next day boundary and for the copy confirmation to expire.
/// Injected so tests decide when a wait ends. Must throw when its task is cancelled — that is how
/// `hide()` and a re-armed wait end the one in flight.
typealias TodaySleeper = @Sendable (Duration) async throws -> Void

/// The state behind the Today side of the popover (today-worklog sad.md §5): the day as stored,
/// kept current while the side is showing, and the copy action.
///
/// It holds no store and no `SessionController`. Every read goes through
/// `SessionPersistenceCoordinator`, and nothing here can send the timer a command — which is what
/// keeps a running session untouched by anything the Engineer does on this side (spec AC-18).
///
/// It reads only while showing. Opening the popover on the Timer side costs no worklog read at
/// all (spec §6), because nothing below runs until `show()`.
@MainActor
@Observable
final class TodayModel {

    enum State: Equatable {
        /// Not showing, or showing and the first read has not finished.
        case notLoaded
        case loaded(WorklogDay)
        /// The read failed. Deliberately not an empty day (spec AC-12).
        case failed
    }

    enum CopyStatus: Equatable {
        case idle
        /// The pasteboard accepted the text. Returns to `.idle` after `copyConfirmationDuration`.
        case copied
        /// The pasteboard refused the text. Stays until the next copy or until the side is hidden.
        case failed
    }

    static let copyConfirmationDuration: Duration = .seconds(2)

    private(set) var state: State = .notLoaded
    private(set) var copyStatus: CopyStatus = .idle
    /// The zone of the calendar the latest load used — what the view renders line times in, so
    /// the view and the copied text cannot disagree about the hour.
    private(set) var timeZone: TimeZone

    /// True only when there is a successfully read day with at least one session. With nothing to
    /// copy the action is unavailable, so it can never replace what is on the clipboard with
    /// nothing (spec AC-03, AC-12).
    var canCopy: Bool {
        if case .loaded(let day) = state { return !day.isEmpty }
        return false
    }

    @ObservationIgnored private let coordinator: SessionPersistenceCoordinator
    @ObservationIgnored private let clock: any Clock
    /// Asked afresh on every load and every copy: a changed time zone or region must take effect
    /// on the next read, not at the next launch.
    @ObservationIgnored private let calendar: @MainActor () -> Calendar
    @ObservationIgnored private let pasteboard: any Pasteboarding
    @ObservationIgnored private let sleeper: TodaySleeper
    @ObservationIgnored private let notificationCenter: NotificationCenter

    @ObservationIgnored private var isShowing = false
    /// Bumped by `show()` and `hide()`. A follow-up scheduled under an older value — a revision
    /// callback, a boundary wait, a notice — finds it changed and does nothing.
    @ObservationIgnored private var showGeneration = 0
    /// Bumped by every load that starts. A load applies its result only if it is still the latest,
    /// so a slow older read can never overwrite a newer one.
    @ObservationIgnored private var loadGeneration = 0
    /// Bumped by every copy. Only the latest copy's confirmation may clear `copyStatus`.
    @ObservationIgnored private var copyGeneration = 0
    @ObservationIgnored private var boundaryTask: Task<Void, Never>?
    @ObservationIgnored private var confirmationTask: Task<Void, Never>?
    @ObservationIgnored private var noticeObservers: [NSObjectProtocol] = []

    init(
        coordinator: SessionPersistenceCoordinator,
        clock: any Clock,
        calendar: @escaping @MainActor () -> Calendar,
        pasteboard: any Pasteboarding,
        sleeper: @escaping TodaySleeper,
        notificationCenter: NotificationCenter = .default
    ) {
        self.coordinator = coordinator
        self.clock = clock
        self.calendar = calendar
        self.pasteboard = pasteboard
        self.sleeper = sleeper
        self.notificationCenter = notificationCenter
        self.timeZone = calendar().timeZone
    }

    // MARK: Showing and hiding

    /// The Today side became visible: load, then follow the store and the day boundary until
    /// `hide()`.
    func show() {
        guard !isShowing else { return }
        isShowing = true
        showGeneration += 1
        followStoreRevision(showGeneration)
        observeDayNotices()
        reloadAndWaitForBoundary()
    }

    /// The Today side is hidden. Everything stops, and the day is dropped so that the next
    /// `show()` cannot flash a stale one before its read finishes.
    func hide() {
        guard isShowing else { return }
        isShowing = false
        showGeneration += 1
        loadGeneration += 1
        copyGeneration += 1
        boundaryTask?.cancel()
        boundaryTask = nil
        confirmationTask?.cancel()
        confirmationTask = nil
        for observer in noticeObservers { notificationCenter.removeObserver(observer) }
        noticeObservers = []
        state = .notLoaded
        copyStatus = .idle
    }

    // MARK: Copy

    /// Copies today's worklog. Reads first, so the text describes the day, the notes and the
    /// setting as they stand at this moment rather than as they stood when the view loaded — in
    /// particular the day that is current now, if midnight has passed since (spec AC-05, AC-08).
    ///
    /// Writes only a successfully read day that has at least one session. A failed read or an
    /// empty day leaves the pasteboard exactly as it was and shows that state instead.
    func copy() async {
        guard isShowing else { return }
        let shownAt = showGeneration
        copyGeneration += 1
        let thisCopy = copyGeneration
        confirmationTask?.cancel()
        confirmationTask = nil

        loadGeneration += 1
        let thisLoad = loadGeneration
        let loaded = await loadDay()
        // Hidden while reading: the Engineer is no longer looking at what would be copied.
        guard isShowing, showGeneration == shownAt else { return }
        if thisLoad == loadGeneration { apply(loaded) }

        guard let day = loaded.day, !day.isEmpty else {
            if thisCopy == copyGeneration { copyStatus = .idle }
            return
        }
        // The text is built from the day just read, whether or not a newer load has since taken
        // over `state`: a copy the Engineer asked for must not be silently dropped because a
        // store change happened to land during it.
        let text = WorklogFormatter.markdown(for: day, timeZone: loaded.timeZone)
        let accepted = pasteboard.setString(text)
        guard thisCopy == copyGeneration else { return }
        guard accepted else {
            copyStatus = .failed
            return
        }
        copyStatus = .copied
        confirmationTask = Task { [weak self, sleeper] in
            do { try await sleeper(Self.copyConfirmationDuration) } catch { return }
            guard let self, self.copyGeneration == thisCopy, self.copyStatus == .copied else { return }
            self.copyStatus = .idle
        }
    }

    // MARK: Loading

    private struct LoadedDay {
        /// `nil` when the read failed.
        let day: WorklogDay?
        let timeZone: TimeZone
        /// The day this read asked for. The boundary wait runs to its end.
        let window: DayWindow
    }

    /// One read of today. The window is computed here, from the clock and the calendar as they
    /// are now, and is never reused for a later read. It is returned with the result so that
    /// `reloadAndWaitForBoundary()` can sleep to its end (see `DayWindow`'s doc).
    ///
    /// A preference that could not be read fails the whole read, like an unreadable day (spec
    /// AC-12): without it the focus total cannot be stated either way, and a guess would be shown
    /// and copied as fact. `SessionPersistenceCoordinator.loadOvertimeCountsAsFocus()` has the
    /// history.
    private func loadDay() async -> LoadedDay {
        let calendar = calendar()
        let window = DayWindow(containing: clock.now, calendar: calendar)
        let failed = LoadedDay(day: nil, timeZone: calendar.timeZone, window: window)
        guard let overtimeCountsAsFocus = await coordinator.loadOvertimeCountsAsFocus() else { return failed }
        switch await coordinator.readWorklogDay(from: window.start, before: window.end) {
        case .failed:
            return failed
        case .loaded(let read, let incomplete):
            let day = WorklogAggregator.day(
                entries: read.entries,
                dayStart: window.start,
                overtimeCountsAsFocus: overtimeCountsAsFocus,
                isIncomplete: !incomplete.isEmpty
            )
            return LoadedDay(day: day, timeZone: calendar.timeZone, window: window)
        }
    }

    private func apply(_ loaded: LoadedDay) {
        timeZone = loaded.timeZone
        state = loaded.day.map(State.loaded) ?? .failed
    }

    /// Returns the window the read asked for — whether or not its result was applied — so the
    /// boundary wait can run to the end of the day that was actually read. `nil` when hidden.
    @discardableResult
    private func reload() async -> DayWindow? {
        guard isShowing else { return nil }
        let shownAt = showGeneration
        loadGeneration += 1
        let thisLoad = loadGeneration
        let loaded = await loadDay()
        guard isShowing, showGeneration == shownAt, thisLoad == loadGeneration else { return loaded.window }
        apply(loaded)
        return loaded.window
    }

    // MARK: Following

    /// Re-reads when the coordinator reports that the stored day changed (ADR-0003).
    ///
    /// Observation tracking fires once, so each change re-arms it. A change that lands between the
    /// firing and the re-arm is not observed — and does not need to be: the coordinator advances
    /// the revision only after its write has landed, so the read this schedules already sees it.
    private func followStoreRevision(_ shownAt: Int) {
        withObservationTracking {
            _ = coordinator.storeRevision
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isShowing, self.showGeneration == shownAt else { return }
                self.followStoreRevision(shownAt)
                await self.reload()
            }
        }
    }

    /// Reads now and starts a fresh wait for the next local midnight, replacing any wait already
    /// in flight.
    ///
    /// The wait is the primary mechanism for the day change: the system's day-change notice
    /// carries no promise about when it is delivered (see `observeDayNotices()`), and the spec
    /// requires the view to move on within a minute (spec AC-05).
    private func reloadAndWaitForBoundary() {
        let shownAt = showGeneration
        boundaryTask?.cancel()
        boundaryTask = Task { [weak self] in
            var readWindow = await self?.reload()
            while true {
                guard let self, self.isShowing, self.showGeneration == shownAt, !Task.isCancelled else { return }
                // The wait runs to the end of the day that was READ, not of the day it is now. A
                // read is asynchronous: if local midnight passed while it ran, the day on screen
                // is already yesterday, and a wait computed from the clock as it is now would
                // sleep through the whole new day with yesterday still showing. In that case the
                // end is not after now, there is nothing to wait for, and the read is repeated at
                // once — for a window computed after midnight, whose end is ahead again.
                let now = self.clock.now
                if let end = readWindow?.end, end > now {
                    let sleeper = self.sleeper
                    do { try await sleeper(.seconds(end.timeIntervalSince(now))) } catch { return }
                    guard self.isShowing, self.showGeneration == shownAt, !Task.isCancelled else { return }
                }
                readWindow = await self.reload()
            }
        }
    }

    /// The system's notices of a new day, a changed time zone and a changed clock. Each one means
    /// "today" may no longer be the day on screen, and that the boundary wait in flight was
    /// computed from a clock or a zone that no longer holds — so each re-reads and re-arms.
    private func observeDayNotices() {
        let shownAt = showGeneration
        let names: [Notification.Name] = [
            .NSCalendarDayChanged, .NSSystemTimeZoneDidChange, .NSSystemClockDidChange,
        ]
        noticeObservers = names.map { name in
            notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.isShowing, self.showGeneration == shownAt else { return }
                    self.reloadAndWaitForBoundary()
                }
            }
        }
    }
}
