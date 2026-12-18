import Testing
import Foundation
import FocusData
@testable import FocusBar

/// T5 — the pure aggregator (AC-01, AC-06, AC-07, AC-13, AC-14, AC-15; spec §8 rounding). Rounding
/// is whole minutes, half up; totals are sums of the values shown on the lines; counts use the
/// exact durations.
@Suite struct WorklogAggregatorTests {

    private typealias F = WorklogFixtures

    private func day(
        _ entries: [WorklogEntry], on: Bool = true, incomplete: Bool = false
    ) -> WorklogDay {
        WorklogAggregator.day(
            entries: entries, dayStart: F.dayStart,
            overtimeCountsAsFocus: on, isIncomplete: incomplete)
    }

    // MARK: figures (AC-01, AC-15)

    @Test("mixed day, setting on: focus includes the overtime")
    func mixedDayOn() {
        let s = day(F.mixedDay, on: true).summary
        #expect(s.focusMinutes == 122)
        #expect(s.sessionCount == 5)
        #expect(s.pomodoroCount == 3)
        #expect(s.overtimeMinutes == 10)
        #expect(s.overtimeCountsAsFocus)
    }

    @Test("mixed day, setting off: focus is the sum of the focus portions, overtime unchanged")
    func mixedDayOff() {
        let s = day(F.mixedDay, on: false).summary
        #expect(s.focusMinutes == 112)
        #expect(s.sessionCount == 5)
        #expect(s.pomodoroCount == 3)
        #expect(s.overtimeMinutes == 10)
        #expect(!s.overtimeCountsAsFocus)
    }

    @Test("exact figures equal the stored sums before rounding, in both settings")
    func exactFiguresMatchStored() {
        // focus portions: 25m + 25m + 12m + 50m + 20s = 112m20s; overtime: 10m + 20s = 10m20s.
        let on = day(F.mixedDay, on: true).summary
        let off = day(F.mixedDay, on: false).summary
        #expect(on.exactOvertime == .seconds(10 * 60 + 20))
        #expect(off.exactOvertime == .seconds(10 * 60 + 20))
        #expect(off.exactFocus == .seconds(112 * 60 + 20))
        #expect(on.exactFocus == .seconds(122 * 60 + 40))
        // Independent of the aggregator: the stored actuals sum to 122m40s.
        let storedActual = F.mixedDay.reduce(Duration.zero) { $0 + $1.actual }
        #expect(storedActual == .seconds(122 * 60 + 40))
        #expect(on.exactFocus == storedActual)
    }

    @Test("each total equals the sum of the values shown on the lines")
    func totalsAreSumsOfLines() {
        let off = day(F.mixedDay, on: false)
        #expect(off.summary.focusMinutes == off.lines.map(\.focusMinutes).reduce(0, +))
        #expect(off.summary.overtimeMinutes == off.lines.map(\.overtimeMinutes).reduce(0, +))
        let on = day(F.mixedDay, on: true)
        #expect(on.summary.focusMinutes
            == on.lines.map { $0.focusMinutes + $0.overtimeMinutes }.reduce(0, +))
    }

    @Test("line values of the mixed day: focus portion shown, sub-minute overtime hidden")
    func mixedDayLines() {
        let lines = day(F.mixedDay).lines
        #expect(lines.map(\.focusMinutes) == [25, 25, 12, 50, 0])
        #expect(lines.map(\.overtimeMinutes) == [0, 10, 0, 0, 0])
        #expect(lines.map(\.id) == F.mixedDay.map(\.id))
    }

    @Test("overtime that rounds to zero is not on the line but is in the exact overtime")
    func subMinuteOvertimeHidden() {
        let d = day([F.entry(plannedSeconds: 1500, actualSeconds: 1520, overtimeSeconds: 20)])
        #expect(d.lines[0].overtimeMinutes == 0)
        #expect(d.summary.overtimeMinutes == 0)
        #expect(d.summary.exactOvertime == .seconds(20))
    }

    @Test("toggling the setting off and on again gives an equal day")
    func toggleRoundTrip() {
        let first = day(F.mixedDay, on: true)
        _ = day(F.mixedDay, on: false)
        let again = day(F.mixedDay, on: true)
        #expect(first == again)
    }

    @Test("a sleep-inflated overtime is reported as stored, with no cap")
    func inflatedOvertimeNotCapped() {
        let nineHours = 9 * 3600
        let d = day([F.entry(plannedSeconds: 1500, actualSeconds: 1500 + nineHours, overtimeSeconds: nineHours)])
        #expect(d.summary.overtimeMinutes == 540)
        #expect(d.lines[0].overtimeMinutes == 540)
        #expect(d.summary.exactOvertime == .seconds(nineHours))
        #expect(d.summary.focusMinutes == 25 + 540)
    }

    // MARK: pomodoro rule (AC-01)

    @Test("actual equal to planned is a pomodoro; one second short is not; overtime is")
    func pomodoroBoundary() {
        #expect(day([F.entry(plannedSeconds: 1500, actualSeconds: 1500)]).summary.pomodoroCount == 1)
        #expect(day([F.entry(plannedSeconds: 1500, actualSeconds: 1499)]).summary.pomodoroCount == 0)
        #expect(day([F.entry(plannedSeconds: 1500, actualSeconds: 1800, overtimeSeconds: 300)]).summary.pomodoroCount == 1)
    }

    @Test("the pomodoro decision uses exact durations, not rounded minutes")
    func pomodoroUsesExactDurations() {
        // 24m40s rounds to 25 minutes but is still short of the 25 planned.
        let d = day([F.entry(plannedSeconds: 1500, actualSeconds: 1480)])
        #expect(d.lines[0].focusMinutes == 25)
        #expect(d.summary.pomodoroCount == 0)
        #expect(d.summary.sessionCount == 1)
    }

    // MARK: rounding (spec §8)

    @Test("wholeMinutes rounds to the nearest minute, half up")
    func wholeMinutesTable() {
        let table: [(Duration, Int)] = [
            (.seconds(0), 0), (.seconds(29), 0), (.milliseconds(29_900), 0),
            (.seconds(30), 1), (.seconds(59), 1), (.seconds(60), 1),
            (.seconds(89), 1), (.seconds(90), 2),
            (.seconds(59 * 60 + 30), 60), (.seconds(25 * 60), 25),
        ]
        for (duration, expected) in table {
            #expect(WorklogAggregator.wholeMinutes(duration) == expected, "\(duration)")
        }
    }

    // MARK: text (AC-07)

    @Test("blank-only title and note are absent; surrounding blank is trimmed")
    func blankTextHandling() {
        let d = day([
            F.entry(recordedAt: F.at(hour: 9, minute: 0), title: "   ", note: "\t \n"),
            F.entry(recordedAt: F.at(hour: 9, minute: 1), title: "\n", note: nil),
            F.entry(recordedAt: F.at(hour: 9, minute: 2), title: "  Focus \n", note: "\n done  "),
            F.entry(recordedAt: F.at(hour: 9, minute: 3), title: nil, note: ""),
        ])
        #expect(d.lines[0].title == nil)
        #expect(d.lines[0].note == nil)
        #expect(d.lines[1].title == nil)
        #expect(d.lines[2].title == "Focus")
        #expect(d.lines[2].note == "done")
        #expect(d.lines[3].title == nil)
        #expect(d.lines[3].note == nil)
    }

    @Test("a zero-minute session is kept and counted")
    func zeroMinuteSessionKept() {
        let d = day([F.entry(plannedSeconds: 1500, actualSeconds: 10)])
        #expect(d.lines.count == 1)
        #expect(d.lines[0].focusMinutes == 0)
        #expect(d.summary.sessionCount == 1)
        #expect(!d.isEmpty)
    }

    // MARK: order, empty, carried values

    @Test("lines are oldest first by recordedAt whatever the input order")
    func linesSortedOldestFirst() {
        let shuffled = [F.mixedDay[3], F.mixedDay[0], F.mixedDay[4], F.mixedDay[2], F.mixedDay[1]]
        let lines = day(shuffled).lines
        #expect(lines.map(\.recordedAt) == F.mixedDay.map(\.recordedAt))
        #expect(lines.map(\.id) == F.mixedDay.map(\.id))
        #expect(day(shuffled) == day(F.mixedDay))
    }

    @Test("no entries gives an empty day with all-zero figures in both settings")
    func emptyDay() {
        for on in [true, false] {
            let d = day([], on: on)
            #expect(d.isEmpty)
            #expect(d.lines.isEmpty)
            #expect(d.summary.focusMinutes == 0)
            #expect(d.summary.sessionCount == 0)
            #expect(d.summary.pomodoroCount == 0)
            #expect(d.summary.overtimeMinutes == 0)
            #expect(d.summary.exactFocus == .zero)
            #expect(d.summary.exactOvertime == .zero)
            #expect(d.summary.overtimeCountsAsFocus == on)
        }
    }

    @Test("isIncomplete and dayStart are carried through")
    func carriedValues() {
        #expect(day(F.mixedDay, incomplete: true).isIncomplete)
        #expect(!day(F.mixedDay, incomplete: false).isIncomplete)
        #expect(day([], incomplete: true).isIncomplete)
        #expect(day(F.mixedDay).dayStart == F.dayStart)
    }
}
