import Foundation

/// The local calendar day that contains an instant, as a half-open interval (today-worklog
/// sad.md §5). The only place the feature turns "now" into a day.
///
/// The interval comes from the calendar, never from adding 24 hours: a daylight-saving day is 23
/// or 25 hours long, and a changed time zone moves both edges
/// (`DayWindowTests` covers both transition days and two zones for one instant). Callers build a
/// fresh window for every read and every copy; no window is reused for a later read. A read is
/// asynchronous, so local midnight can pass while it runs. `TodayModel`'s boundary wait therefore
/// keeps the window a read used for one purpose only — to sleep until that window's end, or to
/// re-read at once if the end has already passed
/// (`TodayModelRefreshTests.readSpanningMidnightIsRepeatedForTheNewDay`).
struct DayWindow: Equatable, Sendable {
    /// Start of the local day containing the instant. Inclusive.
    let start: Date
    /// Start of the next local day — exclusive, and also the next day boundary to wait for.
    let end: Date

    init(containing instant: Date, calendar: Calendar) {
        if let interval = calendar.dateInterval(of: .day, for: instant) {
            start = interval.start
            end = interval.end
        } else {
            // `dateInterval(of:for:)` is optional by signature; for `.day` in the calendars this
            // app uses it has a value. If it ever had none, a 24-hour window from the calendar's
            // start of day keeps the view working rather than trapping on a recoverable path.
            start = calendar.startOfDay(for: instant)
            end = start.addingTimeInterval(86_400)
        }
    }

    /// `start <= instant < end` — a session recorded at exactly midnight belongs to the new day.
    func contains(_ instant: Date) -> Bool {
        start <= instant && instant < end
    }
}
