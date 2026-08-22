import FocusCore

/// Floor-only validation for a rhythm duration field (AC-03) and for a duration read back from
/// durable storage (AC-04b) — spec: "the same floor-only validation applies whether the value came
/// from the Engineer's typing or from storage". Mirrors `FocusDurationValidator`'s shape
/// (Popover/FocusPickerView.swift); reuses its `ValidatedDuration` result type.
enum RhythmDurationValidator {
    static let errorMessage = "a positive length is required"

    /// AC-03: raw field text — empty / zero / negative / non-numeric / non-finite are all this one
    /// message; fractional minutes accepted; never rejected for being too large.
    static func validate(_ text: String) -> ValidatedDuration {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let minutes = Double(trimmed), minutes.isFinite, minutes > 0 else {
            return .invalid(errorMessage)
        }
        return .valid(.seconds(minutes * 60))
    }

    /// AC-04b: a duration read back from storage, already in seconds — no text parsing, same floor.
    static func validate(storedSeconds seconds: Double) -> ValidatedDuration {
        guard seconds.isFinite, seconds > 0 else { return .invalid(errorMessage) }
        return .valid(.seconds(seconds))
    }

    /// AC-04b, as used by `SessionPersistenceCoordinator.loadSettingsAtLaunch()`: `SettingsStore`
    /// already guards non-finite/out-of-range seconds down to `.zero` before this ever runs (T3),
    /// so the floor check here only needs `Duration`'s own ordering — no re-parsing of seconds.
    static func validate(_ duration: Duration) -> ValidatedDuration {
        duration > .zero ? .valid(duration) : .invalid(errorMessage)
    }
}

/// The result of validating the long-break threshold: an accepted whole number, or the AC-04
/// message.
enum ValidatedThreshold: Equatable {
    case valid(Int)
    case invalid(String)
}

/// AC-04: the long-break threshold is a whole number, >= 1, with no upper bound — blocked and
/// named rather than silently clamped, because a threshold of zero would make every break a long
/// one. AC-04b applies the same floor to a value read back from storage.
enum LongBreakThresholdValidator {
    static let errorMessage = "at least one focus must precede a long break"

    static func validate(_ text: String) -> ValidatedThreshold {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let value = Int(trimmed), value >= 1 else { return .invalid(errorMessage) }
        return .valid(value)
    }

    static func validate(stored value: Int) -> ValidatedThreshold {
        guard value >= 1 else { return .invalid(errorMessage) }
        return .valid(value)
    }
}
