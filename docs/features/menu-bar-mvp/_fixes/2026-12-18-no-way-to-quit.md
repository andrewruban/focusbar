---
slug: menu-bar-mvp
date: 2026-12-18
triage: gap
acs: [AC-08]
commit: (this commit)
recurrence_of: none
---

# Fix: the app could not be quit from its own interface

## Symptom

In the running app the popover offered no way to quit, and ⌘Q did nothing. Expected, per
`README.md` and the `Makefile`: "⌘Q with the popover focused". Got: the only way to end the app was
`pkill -x FocusBar`. Reported by the owner from the first run of the real app, on a build of
`cccc2a7`. Scope: every user. ⌘Q has had no menu item to carry it since the app was written; the
README sentence dates from the first monthly report and was never checked against the app.

## Root cause

A key equivalent is routed through `NSApp.mainMenu`. FocusBar had no main menu until
settings-presets added one (`AppComposition.makeAppMenu`), and that menu held a single item,
"Settings…". Nothing answered ⌘Q. The popover had no quit control either.

No test covered it because no acceptance criterion did: the specs say "the Engineer quits" many
times and never say how.

One consequence worth stating: `pkill` ends the process without asking the app delegate, so
`applicationShouldTerminate` — the flush-before-exit path session-persistence built and tests —
had no way to run in the real app except a logout or shutdown.

## The pinning tests

Eight tests red before the fix, on assertions (the inputs were added first, the control and the
menu item after):

- `PopoverViewQuitControlTests.quitControlIsRenderedAndWired` —
  `hosted.buttons → []` … `the quit control must render when its action is wired`
- `PopoverViewQuitControlTests.quitAndSettingsAreSeparateControls` —
  `the footer must host both controls; got 1`
- `PopoverViewQuitControlTests.quitSharesTheSettingsRow` —
  `abs(quitOnly - settingsOnly) → 26.0`
- `placeholderPopoverQuitControlQuits` (composition) —
  `the placeholder popover renders exactly one real NSButton — the quit control; got 0`
- `wiredPopoverQuitControlQuits` (composition) —
  `the wired idle popover renders the footer's two controls; got 1`
- `appMenuCarriesQuit` — `the app menu must carry a ⌘Q item`
- and the two existing settings-affordance tests, whose expectations were updated to the footer's
  two controls first.

## The fix

- `PopoverView` gains `onQuit`; the footer row holds "Quit FocusBar" leading and "Settings…"
  trailing. `PopoverView.persistenceAware` requires it.
- `MenuBarController.quitApp` is what the control calls — `NSApp.terminate(nil)` in production,
  replaceable in a test — handed to both of `wirePersistence`'s popovers and to `makeMenuBar`'s
  placeholder, so the way out exists before the persistence wiring completes.
- The app menu gains "Quit FocusBar" on ⌘Q, `terminate:` with no target.

Existing tests that counted the composed popover's controls by position were updated for the extra
one. `popoverSettingsAffordanceOpensTheRealWindow` compared heights against a popover with no
settings action; with the footer present either way that comparison stopped distinguishing
anything, so it now counts the hosted controls.

## The owner's follow-up, same day: a menu on the icon

After running the fixed build the owner confirmed the popover's control quits the app, and asked
for the control where a menu-bar app's quit is usually looked for — a menu on the icon itself.

- A right click or a control-click on the status item shows a menu: "Open FocusBar", "Settings…"
  once the settings window exists, and "Quit FocusBar". A plain click still opens the popover.
  `MenuBarController.makeContextMenu`, `handleClick(isSecondary:)`, `isSecondaryClick`.
- The menu is popped up under the button and never assigned to `statusItem.menu`: a status item
  that has a menu shows it on every click and stops sending its action.
- The popover's own control stays.

Tests: which event counts as a secondary click; that the button sends its action for a right
mouse-up (red first: `mask.contains(.rightMouseUp)`); that a secondary click presents the menu and
does not open the popover; the menu's items with and without settings, each chosen through its own
target and action; and, through the composition, that the wired menu's "Settings…" opens the
singleton window. The menu's presentation is replaced in every test — showing a real menu runs
AppKit's tracking loop until it is dismissed.

Not verified: the menu on screen — that a right click reaches the controller in the running app,
and where the menu appears.

## Spec patch

A new criterion in `menu-bar-mvp/spec.md` §5, marked `added-by-fix`:

> **AC-08 (US-03) — happy path (leaving the app)**
> **Given** an Engineer with FocusBar running, whichever app they are working in
> **When** they open the popover, or the menu the menu-bar item shows on a secondary click
> **Then** each offers a control that quits FocusBar, and using it ends the app the way the
> system's own quit command does — whatever a graceful quit is required to save is saved first.

The menu half was added with the owner's follow-up; the owner asked for the menu, the wording is
the author's.

Added by the author under the owner's standing instruction to take the recommended option — not an
owner decision; the wording is the owner's to change.

## What is verified and what is not

- Verified by tests: the control renders in both production popovers; a real click on the hosted
  control calls `MenuBarController.quitApp`, read at click time; it does not open settings and the
  settings control does not quit; the menu carries the ⌘Q item with the `terminate:` action.
- **Not verified, and not verifiable in the test host:** that `NSApp.terminate(nil)` ends the real
  app — no test may execute it; that the flush-before-exit path completes in the real app; that ⌘Q
  reaches FocusBar while its popover is open (it is routed only to the active app, and whether a
  status-item popover makes FocusBar active was not observed). The README now promises ⌘Q only
  while FocusBar is the active app.

## Follow-ups

- `README.md` and the `Makefile` said ⌘Q worked; both are corrected in the same commit.
- ROADMAP Month 6 lists global hotkeys and "complete Settings"; a quit shortcut that works from
  any app belongs there, not here.
