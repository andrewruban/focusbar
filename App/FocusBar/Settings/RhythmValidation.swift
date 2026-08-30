import FocusCore
import FocusData

/// Floor-only validation for a rhythm duration field (AC-03) and for a duration read back from
/// durable storage (AC-04b) — spec: "the same floor-only validation applies whether the value came
/// from the Engineer's typing or from storage". Mirrors `FocusDurationValidator`'s shape
/// (Popover/FocusPickerView.swift); reuses its `ValidatedDuration` result type.
enum RhythmDurationValidator {
    static let errorMessage = "a positive length is required"

    /// A DISTINCT message from `errorMessage` for the overflow-ceiling rejection below (review
    /// round 2, G9) — "a positive length is required" is untrue of an input this large (it IS
    /// positive) and contradicts AC-03's own "never rejected for being too large" text; only the
    /// crash-safety ceiling, not largeness itself, is the reason for this rejection.
    static let overflowErrorMessage = "that length is too large to store"

    /// Reads `FocusData.SettingsStore.maxFiniteSeconds` directly rather than duplicating the
    /// literal (review round 4, F22 — the two used to carry independent `1e15` copies with a
    /// comment claiming they "mirror" each other, but nothing enforced that): `Duration.seconds(_:)`
    /// traps on a value whose `Int64` seconds conversion overflows. That read-path guard only
    /// protects a value coming back FROM storage — this Engineer-typed-minutes path had no
    /// equivalent, so a large enough input (`minutes * 60` overflowing) crashed the app outright,
    /// and a value just under the overflow line was accepted, persisted, then read back as `.zero`
    /// and reported as a *corrupted* rhythm the Engineer never corrupted (review 2026-08-22, F11) —
    /// a drift between two independent literals could reintroduce exactly that.
    private static let maxSeconds: Double = SettingsStore.maxFiniteSeconds

    /// AC-03: raw field text — empty / zero / negative / non-numeric / non-finite are all this one
    /// message; fractional minutes accepted; rejected only past the shared overflow ceiling (its
    /// own distinct message), never merely for being large.
    static func validate(_ text: String) -> ValidatedDuration {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let minutes = Double(trimmed), minutes.isFinite, minutes > 0 else {
            return .invalid(errorMessage)
        }
        let seconds = minutes * 60
        guard seconds.isFinite, seconds < maxSeconds else {
            return .invalid(overflowErrorMessage)
        }
        let duration = Duration.seconds(seconds)
        // `minutes > 0` on the raw Double is not sufficient (review round 12, R12-5): a subnormal
        // value (e.g. `5e-324`) is positive and finite, but `Duration`'s own fixed-point
        // representation (attosecond granularity) rounds it down to `.zero` — accepted here, it
        // would then be rejected as `.corruptedSettings` on the very next launch by the read-back
        // validator below, which correctly enforces `duration > .zero`.
        guard duration > .zero else {
            return .invalid(errorMessage)
        }
        return .valid(duration)
    }

    /// AC-04b, as used by `SessionPersistenceCoordinator.loadSettingsAtLaunch()`: `SettingsStore`
    /// already guards non-finite/out-of-range seconds down to `.zero` before this ever runs (T3),
    /// so the floor check here only needs `Duration`'s own ordering — no re-parsing of seconds.
    static func validate(_ duration: Duration) -> ValidatedDuration {
        duration > .zero ? .valid(duration) : .invalid(errorMessage)
    }

    /// The inverse of `validate`'s minutes parsing — a `Duration` back to the minutes text a field
    /// displays. Shared (review round 17, stage-2) rather than duplicated a second time: this was
    /// byte-identical between `SettingsFormModel.minutesText` (the settings form's four duration
    /// fields) and `FocusPickerView.minutesLabel` (the popover's stored-duration primary action) —
    /// both render THE SAME stored focus duration on two different surfaces, with nothing forcing
    /// them to agree if one changed rounding/precision, the exact class of drift F22 was raised for
    /// when `maxFiniteSeconds` was independently duplicated instead of shared.
    static func minutesText(_ duration: Duration) -> String {
        let totalSeconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        let minutes = totalSeconds / 60
        if minutes == minutes.rounded() { return String(Int(minutes)) }
        return String(format: "%.2f", minutes)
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

    /// A DISTINCT message for a count past `Int`'s range (review round 8, R8-6) — mirrors
    /// `RhythmDurationValidator.overflowErrorMessage`'s reasoning: `errorMessage` claims the input
    /// is below one, which is untrue of an overflowing (and therefore huge, positive) count, and
    /// contradicts AC-04's own "no upper bound" text.
    static let overflowErrorMessage = "that count is too large to store"

    /// A DISTINCT message for a finite, in-range value that is simply not a whole number (review
    /// round 9, R9-3): R8-6's fix routed ANY `Int(trimmed)` failure short of below-one through
    /// `Double` and, if merely finite and `>= 1`, called it `overflowErrorMessage` — true of
    /// `"1e30"` but false of `"3.5"`, which is neither too large nor below one, just fractional.
    /// The threshold field shares the same fractional-friendly text entry AC-03 requires for
    /// durations, so a value like this is a realistic entry, not an edge case.
    ///
    /// R9-3's OWN fix routed on whether `Int(trimmed)` could PARSE the text, not on whether the
    /// value is actually an integer (review round 10, R10-1) — so a whole number spelled in a way
    /// `Int.init(String)` doesn't accept (`"1e3"`, `"3.0"`, `"4.00"`) was rejected with this exact
    /// message, untrue of an input that genuinely is a whole number. `validate(_:)` below now
    /// checks integrality directly (`asDouble.rounded(.towardZero) == asDouble`), so this message
    /// fires only for a value that truly has a fractional part.
    static let notWholeNumberErrorMessage = "that must be a whole number"

    static func validate(_ text: String) -> ValidatedThreshold {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if let value = Int(trimmed) {
            return value >= 1 ? .valid(value) : .invalid(errorMessage)
        }
        // `Int(trimmed)` fails for non-numeric text AND for any numeric spelling `Int.init(String)`
        // doesn't accept — including whole numbers like `"1e3"`/`"3.0"` (review round 10, R10-1),
        // a genuine overflow, and a genuinely fractional value. `Double` distinguishes all four so
        // each gets its own honest message.
        //
        // The FLOOR check runs before the finiteness/overflow check (review round 11, R11-3):
        // round 10's fix put finiteness first specifically to route a POSITIVE non-finite parse
        // (`"1e309"`) to `overflowErrorMessage` instead of the untrue floor message — but that same
        // ordering then routed a NEGATIVE non-finite parse (`"-inf"`, `"-1e400"`) to
        // `overflowErrorMessage` too, which is equally untrue: a value below one is a floor
        // violation, not "too large to store", however it's spelled. Checking the sign first
        // handles both: `-infinity >= 1` is false (floor message, correct), `+infinity >= 1` is
        // true and then fails the finiteness check below (overflow message, still correct).
        guard let asDouble = Double(trimmed), !asDouble.isNaN else {
            return .invalid(errorMessage)
        }
        guard asDouble >= 1 else {
            return .invalid(errorMessage)
        }
        guard asDouble.isFinite, asDouble < Double(Int.max) else {
            return .invalid(overflowErrorMessage)
        }
        guard asDouble.rounded(.towardZero) == asDouble else {
            return .invalid(notWholeNumberErrorMessage)
        }
        return .valid(Int(asDouble))
    }

    static func validate(stored value: Int) -> ValidatedThreshold {
        guard value >= 1 else { return .invalid(errorMessage) }
        return .valid(value)
    }
}
