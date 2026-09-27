import SwiftUI
import FocusCore
import FocusData

/// The popover root (T8): observes the single `SessionController` and switches on its state —
/// embedding the `FocusPickerView` when idle (to start a focus, AC-01) and the state-valid
/// `ControlsView` otherwise (to drive the loop, AC-04/AC-07). Bound to the live controller in T9.
/// session-persistence (T12): when a `persistence` coordinator is supplied, renders its
/// `pendingNotice` if set — refreshed by `MenuBarController.onWillShowPopover` just before each
/// popover open, per spec AC-01/05/05b/10's "the next popover open".
///
/// The persistence-side inputs below are optional, and the memberwise initializer defaults them to
/// `nil`: `makeMenuBar` builds a persistence-unaware popover with it before any coordinator exists,
/// and tests build partial ones. `wirePersistence` does not use it — both of its swaps build
/// through `persistenceAware(...)`, where each input is required (review round 8, R8-F2) — and its
/// first swap replaces `makeMenuBar`'s placeholder (corrected, review round 9, R9-F8: this said the
/// composition root never uses the memberwise initializer; `makeMenuBar` is part of it and does).
struct PopoverView: View {

    let controller: SessionController
    var persistence: SessionPersistenceCoordinator?
    /// The post-session note prompt seam (T10, Flow G).
    var notePrompt: NotePromptModel?
    /// Recent-task history source, forwarded to `focusPicker` (T9). `nil` makes `focusPicker` pass
    /// `NoOpSessionEnrichmentStoring()` — `FocusPickerView.init` requires a store and has no default
    /// of its own (corrected, review round 10, R10-F6: this said `nil` used `FocusPickerView`'s own
    /// no-op default, which round 9 removed).
    var enrichmentStore: (any SessionEnrichmentStoring)?
    /// Opens the settings window (review round 3, H16). Before this, the only entry point was a
    /// ⌘, key equivalent on `NSApp.mainMenu` — but AC-01b's own Given is "no window currently
    /// visible", the exact state where FocusBar is not the active app and ⌘, routes to whatever
    /// IS frontmost instead.
    var onOpenSettings: (() -> Void)?
    /// Bumped by the pre-open hook; its count keys `focusPicker`'s recent-name reload (review round
    /// 19, R19-S1). `nil` (the placeholder and partial test popovers) keys it on `0` — no per-open
    /// reload, the behaviour before this existed (reworded, review round 21, R21-Q2: this said "a
    /// single load", which is what a plain `.task` does in a reopened `NSPopover` only by reasoning).
    var popoverOpens: PopoverOpenSignal?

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
            enrichmentStore: enrichmentStore ?? NoOpSessionEnrichmentStoring(),
            namesReloadID: popoverOpens?.count ?? 0
        )
    }
}

extension PopoverView {
    /// The popover `AppComposition.wirePersistence` installs — the only production path that gives
    /// `PopoverView` a coordinator, a note-prompt model and a real enrichment store.
    ///
    /// Every input is required and none is optional except `onOpenSettings`, which `wirePersistence`'s
    /// first swap passes as an explicit `nil` because no settings window exists yet (review round 8,
    /// R8-F2). Round 7 made each argument on the composition functions required; the popover swaps
    /// those functions made still went through the memberwise initializer, whose optionals default to
    /// `nil`, so dropping `notePrompt:`, `enrichmentStore:` or `persistence:` from the final swap
    /// compiled and passed the full bundle (mutations B4, B3b, B5, executed round 8): no note prompt
    /// (AC-12), no autocomplete (AC-03), no notice banner (AC-10). Round 7's fix author recorded this
    /// in `sad.md` §11 as a deferral instead of raising it. Here each omission is a compile error.
    ///
    /// Declared in an extension so the memberwise initializer survives for `makeMenuBar` and tests.
    /// This body is one of the two memberwise calls in production — the other is `makeMenuBar`'s
    /// persistence-unaware placeholder, which `wirePersistence`'s first swap replaces (corrected,
    /// review round 9, R9-F8: this said it was the only one). Dropping an argument here compiles,
    /// so `PopoverViewTests.persistenceAwareForwardsEveryInput` pins that each input reaches the view.
    static func persistenceAware(
        controller: SessionController,
        persistence: SessionPersistenceCoordinator,
        notePrompt: NotePromptModel,
        enrichmentStore: any SessionEnrichmentStoring,
        onOpenSettings: (() -> Void)?,
        popoverOpens: PopoverOpenSignal
    ) -> PopoverView {
        PopoverView(
            controller: controller, persistence: persistence, notePrompt: notePrompt,
            enrichmentStore: enrichmentStore, onOpenSettings: onOpenSettings, popoverOpens: popoverOpens
        )
    }
}
