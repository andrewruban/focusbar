import Foundation

/// One completed focus as the Today view and the worklog need it: the stored durations, the time
/// the record was written, the focus intent and the post-session note (today-worklog ADR-0001).
///
/// A value of `FocusData`, deliberately not a `FocusSession`: the engine's record carries no
/// timestamp and no note, and its public API is frozen. `title` and `note` are passed through as
/// stored — trimming and the "blank means absent" rule belong to the app's aggregator, so the
/// adapter never decides what the Engineer sees.
public struct WorklogEntry: Sendable, Equatable {
    public let id: UUID
    /// The stored `completedAt` — stamped when the record was written, not when the focus began.
    /// Day attribution, the time shown on the line and the order all come from this one value.
    public let recordedAt: Date
    public let planned: Duration
    public let actual: Duration
    public let overtime: Duration
    public let title: String?
    /// `nil` both when the session has no note row and when its row records a skipped prompt.
    public let note: String?

    public init(
        id: UUID,
        recordedAt: Date,
        planned: Duration,
        actual: Duration,
        overtime: Duration,
        title: String?,
        note: String?
    ) {
        self.id = id
        self.recordedAt = recordedAt
        self.planned = planned
        self.actual = actual
        self.overtime = overtime
        self.title = title
        self.note = note
    }
}

/// The result of reading one interval: what could be read, and how many rows inside the interval
/// could not. The count is limited to the interval so that a damaged row of an earlier day does
/// not mark today as incomplete (spec AC-13).
public struct WorklogDayRead: Sendable, Equatable {
    /// Oldest first by `recordedAt`.
    public let entries: [WorklogEntry]
    public let damagedCount: Int

    public init(entries: [WorklogEntry], damagedCount: Int) {
        self.entries = entries
        self.damagedCount = damagedCount
    }
}

/// The read side of the worklog (today-worklog ADR-0001). It has no write method on purpose: a
/// port that cannot write cannot be used to write around `SessionPersistenceCoordinator`.
public protocol WorklogReading: Sendable {
    /// The sessions recorded in the half-open interval — a row belongs to the result when
    /// `start <= completedAt < end` — joined with their notes.
    func entries(recordedFrom start: Date, before end: Date) async throws -> WorklogDayRead
}
