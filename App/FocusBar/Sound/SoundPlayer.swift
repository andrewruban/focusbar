import Foundation
import AppKit
import FocusCore
import FocusData

/// The narrow slice of `NSSound` `SoundPlayer` actually needs — an app-layer protocol
/// (ADR-0003), not a `FocusCore` port: `TimerEngine` never consults sound. Exists so a test can
/// inject a fake instead of the real system sound (which would audibly play during a test run).
@MainActor
protocol SystemSoundPlaying {
    func play(_ sound: SystemSound)
}

/// The two built-in macOS System Sounds this feature uses (spec §8 OQ4, resolved default) — a
/// focus ending plays a different sound from a break ending, matching R16's "sounds matching the
/// state". Named after the completion they announce, not the system sound name, so the mapping
/// lives in one place (`SoundPlayer.completionSound(for:)`) rather than being re-derived at each
/// call site.
enum SystemSound: String {
    case focusEnd = "Glass"
    case breakEnd = "Pop"
}

/// The real adapter: a calm, built-in system sound (AC-11).
struct NSSoundPlayer: SystemSoundPlaying {
    func play(_ sound: SystemSound) {
        NSSound(named: sound.rawValue)?.play()
    }
}

/// Plays a completion sound for every live segment boundary (AC-11), silenced by the
/// "Notifications & Sound" mute toggle (`SessionEnrichmentStoring.loadSoundMuted`). Registered as
/// a `SessionPersistenceCoordinator` secondary observer (T7/T14), entirely independently of
/// `NotificationManager` — no shared state, no dependency on notification permission or delivery:
/// a declined/undetermined notification permission never silences the sound (AC-10's "sound...
/// continue working normally").
@MainActor
final class SoundPlayer {
    private let player: any SystemSoundPlaying
    private let enrichmentStore: any SessionEnrichmentStoring

    init(player: any SystemSoundPlaying, enrichmentStore: any SessionEnrichmentStoring) {
        self.player = player
        self.enrichmentStore = enrichmentStore
    }

    /// The coordinator's secondary-observer closure shape (T7). Decides synchronously, through
    /// `soundToPlay(for:origin:)` (review round 9, R9-F7): for a `.command` event the `guard` returns
    /// before any `Task` is created, so there is no `Task` that could sound for one. The `Task`
    /// captures only the sound. Not the same shape as `NotificationManager.observe`, which must still
    /// spawn a `Task` for a `.command` event (its stale-token clear) and so moves the spawn into
    /// `run(_:generation:)`, which receives only the plan and the generation, never the origin
    /// (corrected, review round 10, R10-F6: this claimed the two had the same shape).
    nonisolated func observe(_ state: TimerState, _ session: FocusSession?, _ origin: SessionController.StateChangeOrigin) {
        guard let sound = Self.soundToPlay(for: state, origin: origin) else { return }
        Task { @MainActor [weak self] in
            await self?.playIfNotMuted(sound)
        }
    }

    /// Only a TIMER-driven transition is a live completion boundary — matching
    /// `NotificationManager.observationPlan`'s carve-out (a manually-issued
    /// `finishOvertime`/`convertToBreak` is the Engineer's own action, not a segment boundary, and
    /// must not sound again for the same focus). A pure function (review round 9, R9-F7), pinned for
    /// every state by `SoundPlayerTests.soundToPlayIsNilForEveryCommand` (`.command`/`.timer`) and
    /// `ShortcutOriginTests.shortcutPlaysNoSound` (`.shortcut`), so the
    /// carve-out is asserted without a barrier: a delayed `.command` leak used to outrun every
    /// barrier test (mutation S2n).
    nonisolated static func soundToPlay(for state: TimerState, origin: SessionController.StateChangeOrigin) -> SystemSound? {
        // Exhaustive, never `==` (global-hotkeys ADR-0003): a shortcut press is the Engineer's own
        // action, like a popover command, and never a live boundary.
        switch origin {
        case .timer: return completionSound(for: state)
        case .command, .shortcut: return nil
        }
    }

    /// A segment reaching `.overtime` or `.awaitingNext` (the two "waiting for the Engineer" cases)
    /// and `.breakRunning`/`.focus` reached via auto-start (AC-07b's own chained boundary — the
    /// sound plays exactly where an informational notification would, per Flow 1) are all live
    /// completions; `.idle` and `.paused` are not (`nil`). Which sound plays mirrors
    /// `NotificationManager.makeRequest(for:)`'s own state→copy mapping: a FOCUS ending (`.overtime`,
    /// `.awaitingNext(.shortBreak/.longBreak)`, or auto-start chaining into `.breakRunning`) plays
    /// `.focusEnd`; a BREAK ending (`.awaitingNext(.focus)`, or auto-start chaining into `.focus`)
    /// plays `.breakEnd` (review session-flow F6 — both used to play the same sound).
    private nonisolated static func completionSound(for state: TimerState) -> SystemSound? {
        switch state {
        case .overtime, .breakRunning: return .focusEnd
        case .awaitingNext(let next):
            switch next {
            case .shortBreak, .longBreak: return .focusEnd
            case .focus: return .breakEnd
            }
        case .focus: return .breakEnd
        case .idle, .paused: return nil
        }
    }

    private func playIfNotMuted(_ sound: SystemSound) async {
        let muted = (try? await enrichmentStore.loadSoundMuted()) ?? false
        guard !muted else { return }
        player.play(sound)
    }
}
