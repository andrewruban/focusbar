---
slug: settings-presets
date: 2026-12-18
triage: regression
acs: [AC-01, AC-01b]
commit: (this commit)
recurrence_of: none
---

# Fix: the settings window opened about a hundred points wide

## Symptom

In the running app the settings window opened as a narrow strip: the four duration fields with no
labels beside them, toggle titles cut to "Auto-sta…" and "Mute co…", the section title cut to
"Notifications &…", the window's own title reading "…". Expected: a window in which every field
and toggle can be read. Reported by the owner with a screenshot from the second run of the real
app on 2026-12-18 (a build of `97ed4f9`). Scope: every user. Since when is not known — nothing in
the repository records anyone having looked at this window in the running app, on this or an
earlier macOS.

## Root cause

`SettingsWindowController.show` creates the window with `NSWindow(contentViewController:)`, which
takes the smallest size the hosted content accepts. `SettingsView` set no size of its own, and a
`Text` gives all of its width up, so the smallest accepted width was that of the one thing with a
fixed width — the 80 pt field — plus padding.

Measured: the real content accepts 112 pt of width (the pinning test's red run, below). Outside the app, a real window around a like-shaped layout opened at 112 × 105 pt
against a fitting size of 372 × 151 pt; with a definite width and the content's own height it
opened at 340 × 164 pt, equal to its fitting size.

This is the same class as `today-worklog/_fixes/2026-12-18-session-list-collapsed.md`: content
that takes the size it is offered, hosted by something that offers the least. It passed the gate
for the same reason — every hosted test read `fittingSize`, the size the content asks for.

## The pinning test

`SettingsWindowControllerTests.shownContentDoesNotShrinkBelowItsFittingSize` (component level). It
asks the hosting controller that `show()` itself installed for the smallest size it accepts.

The red run was recorded with the test's first form, which asked the same question of the bare
`SettingsView`:

> `Expectation failed: smallest.width >= SettingsView.contentWidth - 0.5` …
> `offered no width the content shrinks to 112.0 pt, below its 340.0 pt`

The test in its final form was not run against an unfixed `show()`; what it would report there is
that same 112 pt, since an unfixed `show()` hosts the bare view.

A test that read the shown window's own frame was written and dropped: in the headless host
`show()` leaves the content view one point wide whatever the content asks for, so it failed before
and after the fix alike and said nothing.

## The fix

`SettingsWindowController.show` hosts its content through `SettingsWindowController.sized`: laid
out at `contentWidth` (340 pt), taking the content's own height. A fixed width rather than the
ideal one, because the ideal width is that of the longest line and the notes in this view are
sentences.

The first attempt put the same two modifiers inside `SettingsView.body`. The gate refused it:
three render-site tests in `SettingsViewTests` prove that a particular text is drawn by comparing
the view's width or wrapped height across inputs, and a view with a fixed width has one width.
The size belongs to the window in any case — it is the window that offers too little.
`sizedContentStillGrowsWithItsContent` pins that the height is still the content's own.

## Spec patch

None — the spec was right: AC-01 and AC-01b describe a window the Engineer edits the rhythm in.

## What is verified and what is not

- Verified by test: what `show()` hosts accepts no size other than the one it asks for, and still
  grows when an error row appears.
- Verified by measurement outside the app: a real window sizes to such content.
- **Not verified:** the fixed window in the running app, including whether the Worklog section at
  its bottom is in view on a small display — the window does not scroll.

## Follow-ups

- The window is not resizable in any useful way and does not scroll; with every section present it
  is tall. Month 6's "complete Settings" is where that belongs.
- No other window or popover content has been audited for the same class beyond the three found
  on 2026-12-18.
