import Testing
import Foundation
@testable import FocusBar

/// T4 — the local day as a half-open interval (AC-02, AC-05). Every date and zone is fixed; no test
/// reads the machine's clock, calendar or zone.
@Suite struct DayWindowTests {

    private func calendar(_ id: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: id)!
        return calendar
    }

    private func date(_ calendar: Calendar, _ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0, _ s: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min, second: s))!
    }

    @Test("an ordinary day runs from local midnight to the next local midnight")
    func ordinaryDay() {
        let cal = WorklogFixtures.calendar
        let window = DayWindow(containing: WorklogFixtures.at(hour: 13, minute: 37), calendar: cal)
        #expect(window.start == WorklogFixtures.dayStart)
        #expect(window.end == date(cal, 2026, 12, 18))
        #expect(window.end.timeIntervalSince(window.start) == 24 * 3600)
    }

    @Test("an instant exactly at midnight belongs to the new day")
    func midnightBelongsToNewDay() {
        let cal = WorklogFixtures.calendar
        let midnight = date(cal, 2026, 12, 18)
        let window = DayWindow(containing: midnight, calendar: cal)
        #expect(window.start == midnight)
        #expect(window.end == date(cal, 2026, 12, 19))
    }

    @Test("contains is half-open: start in, end out, one second either side")
    func containsIsHalfOpen() {
        let window = DayWindow(containing: WorklogFixtures.at(hour: 9, minute: 0), calendar: WorklogFixtures.calendar)
        #expect(window.contains(window.start))
        #expect(window.contains(window.start.addingTimeInterval(1)))
        #expect(window.contains(window.end.addingTimeInterval(-1)))
        #expect(!window.contains(window.start.addingTimeInterval(-1)))
        #expect(!window.contains(window.end))
        #expect(!window.contains(window.end.addingTimeInterval(1)))
    }

    @Test("end equals the next window's start, so consecutive days neither overlap nor leave a gap")
    func endIsNextStart() {
        let cal = WorklogFixtures.calendar
        let today = DayWindow(containing: WorklogFixtures.at(hour: 12, minute: 0), calendar: cal)
        let next = DayWindow(containing: today.end, calendar: cal)
        #expect(next.start == today.end)
        #expect(!today.contains(next.start))
        #expect(next.contains(next.start))
    }

    @Test("the spring-forward day is 23 hours long")
    func springForwardDay() {
        let cal = calendar("Europe/Berlin")
        let window = DayWindow(containing: date(cal, 2026, 3, 29, 12), calendar: cal)
        #expect(window.start == date(cal, 2026, 3, 29))
        #expect(window.end == date(cal, 2026, 3, 30))
        #expect(window.end.timeIntervalSince(window.start) == 23 * 3600)
    }

    @Test("the fall-back day is 25 hours long")
    func fallBackDay() {
        let cal = calendar("Europe/Berlin")
        let window = DayWindow(containing: date(cal, 2026, 10, 25, 12), calendar: cal)
        #expect(window.start == date(cal, 2026, 10, 25))
        #expect(window.end == date(cal, 2026, 10, 26))
        #expect(window.end.timeIntervalSince(window.start) == 25 * 3600)
    }

    @Test("the same instant falls in each zone's own day")
    func sameInstantDifferentZones() {
        // 2026-12-17 20:00 UTC is already the 18th in Auckland (09:00 NZDT) and still the 17th in
        // Los Angeles (12:00 PST).
        let instant = Date(timeIntervalSince1970: 1_797_537_600)  // 2026-12-17T20:00:00Z
        let auckland = calendar("Pacific/Auckland")
        let la = calendar("America/Los_Angeles")
        let a = DayWindow(containing: instant, calendar: auckland)
        let l = DayWindow(containing: instant, calendar: la)
        #expect(a.start == date(auckland, 2026, 12, 18))
        #expect(l.start == date(la, 2026, 12, 17))
        #expect(a != l)
        #expect(a.contains(instant))
        #expect(l.contains(instant))
    }

    @Test("a session begun before midnight and recorded after it falls in the later window only")
    func recordedAfterMidnightBelongsToLaterDay() {
        let cal = WorklogFixtures.calendar
        let begun = date(cal, 2026, 12, 17, 23, 50)
        let recorded = date(cal, 2026, 12, 18, 0, 15)  // the stored timestamp is the recording time
        let earlier = DayWindow(containing: begun, calendar: cal)
        let later = DayWindow(containing: recorded, calendar: cal)
        #expect(!earlier.contains(recorded))
        #expect(later.contains(recorded))
        #expect(later.start == earlier.end)
    }
}
