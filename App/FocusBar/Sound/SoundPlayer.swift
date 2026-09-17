import Foundation
import AppKit
import FocusCore
import FocusData

/// The narrow slice of `NSSound` `SoundPlayer` actually needs — an app-layer protocol
/// (ADR-0003), not a `FocusCore` port: `TimerEngine` never consults sound. Exists so a test can
/// inject a fake instead of the real system sound (which would audibly play during a test run).
@MainActor
protocol SystemSoundPlaying {
    func play()
}

/// The real adapter: a calm, built-in system sound (AC-11).
struct NSSoundPlayer: SystemSoundPlaying {
    func play() {
        NSSound(named: "Glass")?.play()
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

    /// The coordinator's secondary-observer closure shape (T7). Only a TIMER-driven transition is
    /// a live completion boundary — matching `NotificationManager.observe`'s own carve-out (a
    /// manually-issued `finishOvertime`/`convertToBreak` is the Engineer's own action, not a
    /// segment boundary, and must not sound again for the same focus).
    nonisolated func observe(_ state: TimerState, _ session: FocusSession?, _ origin: SessionController.StateChangeOrigin) {
        guard origin == .timer, Self.isCompletionBoundary(state) else { return }
        Task { @MainActor [weak self] in
            await self?.playIfNotMuted()
        }
    }

    /// A segment reaching `.overtime` or `.awaitingNext` (the two "waiting for the Engineer" cases)
    /// and `.breakRunning`/`.focus` reached via auto-start (AC-07b's own chained boundary — the
    /// sound plays exactly where an informational notification would, per Flow 1) are all live
    /// completions. `.idle` and `.paused` are not.
    private nonisolated static func isCompletionBoundary(_ state: TimerState) -> Bool {
        switch state {
        case .overtime, .awaitingNext, .breakRunning, .focus: return true
        case .idle, .paused: return false
        }
    }

    private func playIfNotMuted() async {
        let muted = (try? await enrichmentStore.loadSoundMuted()) ?? false
        guard !muted else { return }
        player.play()
    }
}
