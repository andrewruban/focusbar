import FocusCore

/// One of exactly three immutable, named rhythm templates (CONTEXT.md "Preset"). Carries four
/// numbers only — never overtime/auto-start (US-08's behaviour toggles are independent of any
/// preset) — and is never stored; selecting one copies its numbers into the durable rhythm.
enum RhythmPreset: CaseIterable, Equatable {
    case deepWork
    case classic
    case sprint

    static let `default`: RhythmPreset = .deepWork

    var displayName: String {
        switch self {
        case .deepWork: return "Deep Work"
        case .classic: return "Classic"
        case .sprint: return "Sprint"
        }
    }

    var focusDuration: Duration {
        switch self {
        case .deepWork: return .seconds(50 * 60)
        case .classic: return .seconds(25 * 60)
        case .sprint: return .seconds(15 * 60)
        }
    }

    var shortBreakDuration: Duration {
        switch self {
        case .deepWork: return .seconds(10 * 60)
        case .classic: return .seconds(5 * 60)
        case .sprint: return .seconds(3 * 60)
        }
    }

    var longBreakDuration: Duration {
        switch self {
        case .deepWork: return .seconds(30 * 60)
        case .classic, .sprint: return .seconds(15 * 60)
        }
    }

    var focusesBeforeLongBreak: Int {
        switch self {
        case .deepWork: return 3
        case .classic, .sprint: return 4
        }
    }
}

/// The active preset or Custom (CONTEXT.md "Active preset" / "Custom") — derived by comparing the
/// four numbers, never stored as a choice, so a label can never disagree with the numbers behind
/// it (AC-05). Behaviour toggles are deliberately not part of this comparison.
enum ActiveRhythm: Equatable {
    case preset(RhythmPreset)
    case custom

    init(
        focusDuration: Duration,
        shortBreakDuration: Duration,
        longBreakDuration: Duration,
        focusesBeforeLongBreak: Int
    ) {
        if let match = RhythmPreset.allCases.first(where: {
            $0.focusDuration == focusDuration &&
            $0.shortBreakDuration == shortBreakDuration &&
            $0.longBreakDuration == longBreakDuration &&
            $0.focusesBeforeLongBreak == focusesBeforeLongBreak
        }) {
            self = .preset(match)
        } else {
            self = .custom
        }
    }
}
