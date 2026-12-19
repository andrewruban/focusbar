import Foundation
import Observation
import FocusCore

/// Holds the current rhythm in memory, main-actor (sad.md §5). Mirrors `SessionController`'s
/// persistence seam: this controller never holds a `SettingsStoring` reference itself — CLAUDE.md's
/// "coordinator is the only path to the store" rule means `onCommit` is the sole write seam, and
/// `SessionPersistenceCoordinator` attaches to it (T6/T7), exactly as it attaches to
/// `SessionController.onStateChange`.
@Observable
@MainActor
final class SettingsController {

    private(set) var focusDuration: Duration
    private(set) var shortBreakDuration: Duration
    private(set) var longBreakDuration: Duration
    private(set) var focusesBeforeLongBreak: Int
    private(set) var overtimeEnabled: Bool
    private(set) var autoStartEnabled: Bool

    /// Fires exactly once per `commitOnClose()`, carrying the accumulated staged edits
    /// (CONTEXT.md "Commit-on-close"). Returns whether the write landed durably (review round 3,
    /// H15) — `SettingsWindowController` keeps the window open on `false` so AC-10's failure
    /// notice is shown at the moment it happens, not deferred to whenever the popover next opens.
    /// `nil` by default so tests that don't exercise commit need no stub.
    @ObservationIgnored var onCommit: ((AppSettings) async -> Bool)?

    /// Fires when `commitOnClose()`'s underlying write has not resolved by the injected timeout
    /// (review round 8, R8-1), gated to fire only when the timeout side actually won the race
    /// against the real write (review round 9, R9-1) — see `SettingsWindowController.
    /// commitOrTimeout`. The real write is still racing in the background and reaches `onCommit`
    /// above whenever it eventually resolves; this call is a PROVISIONAL failure signal so the
    /// Engineer isn't left waiting silently until then. If the real write later ALSO genuinely
    /// fails, `SessionPersistenceCoordinator.consecutiveSettingsWriteFailures` counts both — a
    /// known, accepted double-count with no production reader today (see
    /// `noteSettingsCommitTimedOut`'s doc; round 10's attempted reconciliation was reverted round
    /// 11, R11-2, after it introduced a worse under-count).
    /// `nil` by default so tests that don't wire a coordinator need no stub.
    @ObservationIgnored var onCommitTimeout: (() -> Void)?

    /// The active preset or Custom (CONTEXT.md "Active preset" / "Custom"), derived from the four
    /// staged numbers — never a stored marker (AC-05).
    var activeRhythm: ActiveRhythm {
        ActiveRhythm(
            focusDuration: focusDuration,
            shortBreakDuration: shortBreakDuration,
            longBreakDuration: longBreakDuration,
            focusesBeforeLongBreak: focusesBeforeLongBreak
        )
    }

    /// `loaded` is the rhythm the coordinator already read back at launch (AC-02) — this
    /// initializer only stages it, it never itself talks to storage.
    init(loaded: AppSettings) {
        self.focusDuration = loaded.focusDuration
        self.shortBreakDuration = loaded.shortBreakDuration
        self.longBreakDuration = loaded.longBreakDuration
        self.focusesBeforeLongBreak = loaded.focusesBeforeLongBreak
        self.overtimeEnabled = loaded.overtimeEnabled
        self.autoStartEnabled = loaded.autoStartEnabled
    }

    /// AC-01/AC-05: adopts the preset's four numbers immediately, in memory. The two behaviour
    /// toggles are untouched — a preset never carries them (US-08).
    func selectPreset(_ preset: RhythmPreset) {
        focusDuration = preset.focusDuration
        shortBreakDuration = preset.shortBreakDuration
        longBreakDuration = preset.longBreakDuration
        focusesBeforeLongBreak = preset.focusesBeforeLongBreak
    }

    /// The local-data reset's re-seed (app-chrome-settings ADR-0004): replaces every staged value,
    /// edits included, with `settings` — the first-launch rhythm
    /// (`SessionPersistenceCoordinator.firstLaunchSettings`). Nothing is committed here; a later
    /// `commitOnClose()` writes these values, never the edits the reset replaced (spec AC-15). The
    /// window's field text follows through `SettingsFormModel.resyncFromController()`.
    func resetToFirstLaunch(to settings: AppSettings) {
        focusDuration = settings.focusDuration
        shortBreakDuration = settings.shortBreakDuration
        longBreakDuration = settings.longBreakDuration
        focusesBeforeLongBreak = settings.focusesBeforeLongBreak
        overtimeEnabled = settings.overtimeEnabled
        autoStartEnabled = settings.autoStartEnabled
    }

    func setFocusDuration(_ duration: Duration) { focusDuration = duration }
    func setShortBreakDuration(_ duration: Duration) { shortBreakDuration = duration }
    func setLongBreakDuration(_ duration: Duration) { longBreakDuration = duration }
    func setFocusesBeforeLongBreak(_ value: Int) { focusesBeforeLongBreak = value }
    func setOvertimeEnabled(_ isEnabled: Bool) { overtimeEnabled = isEnabled }
    func setAutoStartEnabled(_ isEnabled: Bool) { autoStartEnabled = isEnabled }

    /// The staged rhythm as a plain `AppSettings`, assembled on demand — never cached, so it can
    /// never drift from the six staged fields above.
    var stagedSettings: AppSettings {
        AppSettings(
            focusDuration: focusDuration,
            shortBreakDuration: shortBreakDuration,
            longBreakDuration: longBreakDuration,
            focusesBeforeLongBreak: focusesBeforeLongBreak,
            overtimeEnabled: overtimeEnabled,
            autoStartEnabled: autoStartEnabled
        )
    }

    /// Commit-on-close (CONTEXT.md "Commit-on-close"): called once when the settings window
    /// closes. Fires `onCommit` exactly once with the accumulated staged edits, regardless of
    /// whether they differ from what was loaded — dedup/failure accounting is the coordinator's
    /// job (T6), not this controller's. Returns whether the write landed durably; `true` (never
    /// blocks a close) when no `onCommit` is wired at all, e.g. a standalone/test controller.
    @discardableResult
    func commitOnClose() async -> Bool {
        await onCommit?(stagedSettings) ?? true
    }
}
