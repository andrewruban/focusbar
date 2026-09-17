import SwiftUI
import FocusCore
import FocusData

/// The popover root (T8): observes the single `SessionController` and switches on its state —
/// embedding the `FocusPickerView` when idle (to start a focus, AC-01) and the state-valid
/// `ControlsView` otherwise (to drive the loop, AC-04/AC-07). Bound to the live controller in T9.
/// session-persistence (T12): when a `persistence` coordinator is supplied, renders its
/// `pendingNotice` if set — refreshed by `MenuBarController.onWillShowPopover` just before each
/// popover open, per spec AC-01/05/05b/10's "the next popover open".
struct PopoverView: View {

    let controller: SessionController
    var persistence: SessionPersistenceCoordinator?
    /// The post-session note prompt seam (T10, Flow G) — `nil` by default so every existing
    /// `PopoverView` call site keeps compiling unchanged; the composition root (T14) supplies one.
    var notePrompt: NotePromptModel?
    /// Recent-task history source, forwarded to `focusPicker` (T9) — `nil` uses `FocusPickerView`'s
    /// own no-op default.
    var enrichmentStore: (any SessionEnrichmentStoring)?
    /// Opens the settings window (review round 3, H16). Before this, the only entry point was a
    /// ⌘, key equivalent on `NSApp.mainMenu` — but AC-01b's own Given is "no window currently
    /// visible", the exact state where FocusBar is not the active app and ⌘, routes to whatever
    /// IS frontmost instead. `nil` by default so tests that don't exercise settings need no stub.
    var onOpenSettings: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            if let persistence, let notice = persistence.pendingNotice {
                NoticeBannerView(notice: notice) {
                    Task { await persistence.dismissNotice() }
                }
            }
            if let notePrompt, let session = notePrompt.pendingSession {
                NotePromptView(
                    session: session,
                    onSubmit: { text in Task { await notePrompt.submit(text) } },
                    onSkip: { Task { await notePrompt.skip() } }
                )
            }
            if case .idle = controller.state {
                focusPicker
            } else {
                ControlsView(controller: controller)
            }
            if let onOpenSettings {
                Divider()
                HStack {
                    Spacer()
                    Button("Settings…", action: onOpenSettings)
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
        }
        .frame(minWidth: 260)
    }

    /// Extracted from `body` for testability (review round 3, H8): a plain, non-`private`
    /// computed property so a test can construct a `PopoverView` and directly inspect the
    /// `FocusPickerView` it would embed — proving the wiring actually reaches
    /// `controller.lastAppliedSettings?.focusDuration`, not just that `SessionController.start`
    /// accepts an override duration when called directly (the pre-existing AC-08 test proved only
    /// that, tautologically, per its own flagged comment — the picker itself never called it).
    var focusPicker: FocusPickerView {
        FocusPickerView(
            storedFocusDuration: controller.lastAppliedSettings?.focusDuration,
            onStart: { duration, title in controller.start(focusDuration: duration, title: title) },
            enrichmentStore: enrichmentStore ?? NoOpSessionEnrichmentStoring()
        )
    }
}
