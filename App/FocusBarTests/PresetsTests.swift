import Testing
import FocusCore
@testable import FocusBar

/// T4: pins the three presets' exact numbers (CONTEXT.md "Preset" table) and proves Custom /
/// active-preset derivation compares only the four numbers, never a stored marker (AC-05).
@Suite("RhythmPreset + ActiveRhythm")
struct PresetsTests {

    @Test("Deep Work is the default preset with its exact four numbers")
    func deepWorkNumbers() {
        #expect(RhythmPreset.default == .deepWork)
        #expect(RhythmPreset.deepWork.focusDuration == .seconds(50 * 60))
        #expect(RhythmPreset.deepWork.shortBreakDuration == .seconds(10 * 60))
        #expect(RhythmPreset.deepWork.longBreakDuration == .seconds(30 * 60))
        #expect(RhythmPreset.deepWork.focusesBeforeLongBreak == 3)
    }

    @Test("Classic has its exact four numbers")
    func classicNumbers() {
        #expect(RhythmPreset.classic.focusDuration == .seconds(25 * 60))
        #expect(RhythmPreset.classic.shortBreakDuration == .seconds(5 * 60))
        #expect(RhythmPreset.classic.longBreakDuration == .seconds(15 * 60))
        #expect(RhythmPreset.classic.focusesBeforeLongBreak == 4)
    }

    @Test("Sprint has its exact four numbers")
    func sprintNumbers() {
        #expect(RhythmPreset.sprint.focusDuration == .seconds(15 * 60))
        #expect(RhythmPreset.sprint.shortBreakDuration == .seconds(3 * 60))
        #expect(RhythmPreset.sprint.longBreakDuration == .seconds(15 * 60))
        #expect(RhythmPreset.sprint.focusesBeforeLongBreak == 4)
    }

    @Test("four numbers matching a preset derive that preset as active")
    func derivesMatchingPreset() {
        let active = ActiveRhythm(
            focusDuration: .seconds(25 * 60),
            shortBreakDuration: .seconds(5 * 60),
            longBreakDuration: .seconds(15 * 60),
            focusesBeforeLongBreak: 4
        )
        #expect(active == .preset(.classic))
    }

    @Test("four numbers matching no preset derive Custom, with no stored marker involved")
    func derivesCustomWhenNoPresetMatches() {
        let active = ActiveRhythm(
            focusDuration: .seconds(37 * 60),
            shortBreakDuration: .seconds(10 * 60),
            longBreakDuration: .seconds(30 * 60),
            focusesBeforeLongBreak: 3
        )
        #expect(active == .custom)
    }

    @Test("a single differing number is enough to become Custom, not the nearest preset")
    func oneFieldOffIsCustom() {
        let active = ActiveRhythm(
            focusDuration: .seconds(50 * 60),
            shortBreakDuration: .seconds(10 * 60),
            longBreakDuration: .seconds(30 * 60),
            focusesBeforeLongBreak: 4 // Deep Work's threshold is 3
        )
        #expect(active == .custom)
    }
}
