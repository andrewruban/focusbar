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
    /// Quits the app (fix record 2026-12-18-no-way-to-quit). FocusBar has no Dock icon and no
    /// window, and ⌘Q is a key equivalent on `NSApp.mainMenu` — routed only while FocusBar is the
    /// active app, which it is not while the Engineer works in another one. Without a control here
    /// the only way out was `pkill`. `nil` — partial test popovers — renders no control.
    var onQuit: (() -> Void)?
    /// Bumped by the pre-open hook; its count keys `focusPicker`'s recent-name reload (review round
    /// 19, R19-S1). `nil` (the placeholder and partial test popovers) keys it on `0` — no per-open
    /// reload, the behaviour before this existed (reworded, review round 21, R21-Q2: this said "a
    /// single load", which is what a plain `.task` does in a reopened `NSPopover` only by reasoning).
    var popoverOpens: PopoverOpenSignal?
    /// The Timer | Today switch and the Today side behind it (today-worklog T12). `nil` — the
    /// placeholder and partial test popovers — renders no switch and the Timer side only, which is
    /// what this view was before the Today side existed.
    var sides: PopoverSideModel?
    /// The global shortcuts' hints on the controls they stand for (global-hotkeys AC-06). `nil` —
    /// the placeholder and partial test popovers — names none.
    var shortcutHints: ShortcutHints?

    /// The same words the app menu's ⌘Q item carries (`AppComposition.makeAppMenu`).
    static let quitButtonTitle = "Quit FocusBar"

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
            // The banner and the note prompt above are outside either side on purpose: that is what
            // keeps them visible and usable on both (spec AC-17). Nothing below this line can
            // hide, dismiss or answer them.
            if let sides {
                Picker("", selection: sideBinding) {
                    ForEach(PopoverSide.allCases, id: \.self) { side in
                        Text(side.title).tag(side)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 12)
                .padding(.top, 10)
                if sides.side == .today {
                    TodayView(model: sides.today)
                } else {
                    timerSide
                }
            } else {
                timerSide
            }
            // One footer row for both controls: quit leading, settings trailing, far enough apart
            // that reaching for one is not a click on the other.
            if onOpenSettings != nil || onQuit != nil {
                Divider()
                HStack {
                    if let onQuit {
                        Button(Self.quitButtonTitle, action: onQuit)
                            .buttonStyle(.borderless)
                            .font(.caption)
                    }
                    Spacer()
                    if let onOpenSettings {
                        Button("Settings…", action: onOpenSettings)
                            .buttonStyle(.borderless)
                            .font(.caption)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
        }
        .frame(minWidth: 260)
    }

    /// The Timer side: the picker when idle, the state-valid controls otherwise — the whole of this
    /// popover's content before the Today side existed.
    @ViewBuilder
    private var timerSide: some View {
        if case .idle = controller.state {
            focusPicker
        } else {
            ControlsView(controller: controller, shortcutHints: shortcutHints)
        }
    }

    /// What the switch is bound to. Not `private`, so a test can drive the same binding the
    /// rendered control is given. Setting it goes through `PopoverSideModel.select`, which is
    /// where the Today model is shown or hidden — the switch changes view state and that model
    /// only, and sends nothing to `controller` (spec AC-18).
    var sideBinding: Binding<PopoverSide> {
        Binding(
            get: { sides?.side ?? .timer },
            set: { sides?.select($0) }
        )
    }

    /// Extracted from `body` for testability (review round 3, H8): a plain, non-`private`
    /// computed property so a test can construct a `PopoverView` and directly inspect the
    /// `FocusPickerView` it would embed — proving the wiring actually reaches
    /// `controller.lastAppliedSettings?.focusDuration`, not just that `SessionController.start`
    /// accepts an override duration when called directly (the pre-existing AC-08 test proved only
    /// that, tautologically, per its own flagged comment — the picker itself never called it).
    ///
    /// With a `PopoverSideModel` the picker is given that model's draft, so what was typed survives
    /// a visit to the Today side (`PopoverSideModel.timerDraft(orMake:)`), and a start that left
    /// idle discards it. A start the controller did not act on leaves the draft in place.
    var focusPicker: FocusPickerView {
        // `sides` is held weakly: the draft model keeps this closure, and the side model keeps the
        // draft, so a strong capture would be a cycle that lasts until a start discards the draft.
        let start: (Duration, String?) -> Void = { [controller, weak sides] duration, title in
            controller.start(focusDuration: duration, title: title)
            if case .idle = controller.state { return }
            sides?.discardTimerDraft()
        }
        return FocusPickerView(
            storedFocusDuration: controller.lastAppliedSettings?.focusDuration,
            onStart: start,
            enrichmentStore: enrichmentStore ?? NoOpSessionEnrichmentStoring(),
            namesReloadID: popoverOpens?.count ?? 0,
            model: sides?.timerDraft { FocusPickerModel(onStart: start) },
            shortcutHints: shortcutHints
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
        onQuit: @escaping () -> Void,
        popoverOpens: PopoverOpenSignal,
        sides: PopoverSideModel,
        shortcutHints: ShortcutHints?
    ) -> PopoverView {
        PopoverView(
            controller: controller, persistence: persistence, notePrompt: notePrompt,
            enrichmentStore: enrichmentStore, onOpenSettings: onOpenSettings, onQuit: onQuit,
            popoverOpens: popoverOpens, sides: sides, shortcutHints: shortcutHints
        )
    }
}

/// The two sides of the popover (today-worklog spec US-06).
enum PopoverSide: Hashable, CaseIterable {
    case timer, today

    var title: String {
        switch self {
        case .timer: return "Timer"
        case .today: return "Today"
        }
    }
}

/// Which side the popover shows, and the one place the Today model is told whether it is visible.
///
/// A model rather than `@State` in `PopoverView` for two reasons. `NSPopover` keeps its hosted
/// content alive across opens, so view-local state would survive a close and the popover would
/// reopen on whichever side it was left on; `wirePersistence`'s pre-open hook calls
/// `resetToTimer()` instead, which makes "always opens on the Timer side" (spec AC-17) a call
/// rather than a hope about view lifecycle. And `.onAppear` / `.onDisappear` on the Today view are
/// not reliable signals inside a reused popover (`MenuBarController.onWillShowPopover`'s doc), so
/// showing and hiding the Today model is done here, on the selection itself.
@MainActor
@Observable
final class PopoverSideModel {
    let today: TodayModel
    private(set) var side: PopoverSide = .timer

    init(today: TodayModel) {
        self.today = today
    }

    func select(_ side: PopoverSide) {
        guard side != self.side else { return }
        self.side = side
        switch side {
        case .today: today.show()
        case .timer: today.hide()
        }
    }

    /// Called before every popover open and after every close. After a close it stops the Today
    /// model reading for a popover nobody is looking at.
    func resetToTimer() {
        select(.timer)
    }

    /// What the Engineer has typed into the focus picker and not yet started: the picker's model,
    /// kept here for as long as the draft is live.
    ///
    /// `FocusPickerView` holds its model in `@State`, and `PopoverView.body` takes the Timer side
    /// out of the hierarchy while Today shows — so Timer → Today → Timer used to rebuild the model
    /// and drop a typed task name and custom minutes (review of 2026-12-17). Handing the picker
    /// the same model on every construction makes the re-inserted view adopt the draft, the way
    /// its `@State` already keeps it across a popover close and reopen.
    ///
    /// `@ObservationIgnored`: `PopoverView.focusPicker` fills this while a view body is being
    /// evaluated, and nothing is drawn from the reference itself.
    @ObservationIgnored private var draft: FocusPickerModel?

    /// The live draft, built with `make` if there is none.
    func timerDraft(orMake make: () -> FocusPickerModel) -> FocusPickerModel {
        if let draft { return draft }
        let made = make()
        draft = made
        return made
    }

    /// The task name typed into the live draft — trimmed, `nil` when blank or when there is no
    /// draft — exactly what the picker's own start button would pass (`FocusPickerModel.titleOrNil`).
    /// A global-shortcut start reads it (global-hotkeys AC-01).
    var draftTitle: String? { draft?.titleOrNil }

    /// The draft became a session. The next idle picker starts empty, as it did when leaving idle
    /// removed the picker view and its state with it.
    func discardTimerDraft() {
        draft = nil
    }
}
