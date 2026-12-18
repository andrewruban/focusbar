---
slug: today-worklog
date: 2026-12-18
triage: regression
acs: [AC-01, AC-06]
commit: (this commit)
recurrence_of: none
---

# Fix: the Today side counted the day's sessions and showed none of them

## Symptom

In the running app, with one completed focus today, the Today side showed the figures
("Focus time: 1m", "Sessions: 1 · Pomodoros: 1", "Overtime: 0m (included in focus time)") and
"Copy as Markdown" directly under them. Expected: one line for that session between the two.
Got: no line. Reported by the owner from the first run of the real app, on a build of `8ed52cf`,
with a screenshot. Scope: every user, every day with at least one session, since the feature was
written — the list was never visible in a popover.

## Root cause

`TodayView.sessionList` was a `ScrollView` with only a maximum height. A scroll view takes whatever
height it is offered, down to none. A shown `NSPopover` sizes its hosted content to the smallest
height that content accepts, so the list was given zero points while everything around it kept its
own height.

Measured outside the app, in a shown popover hosting the same layout: with one session the hosted
view was 146 pt high against a fitting height of 161 pt, and the list's scroll view was 0 pt high;
with `fixedSize` on the vertical axis the view was 161 pt and the list 15 pt, three sessions gave
57 pt, and thirty were capped at 220 pt.

It passed the gate because every hosted test put the view in a 300x400 window, which offers more
height than the view needs, and measured `fittingSize`, which honours the content's ideal height.
Neither is what a popover does. `sad.md` §11 named this risk and said a test could not show it;
that was wrong about the test, and its premise — that the popover's height comes from
`MenuBarController.popoverContentHeight` — was wrong too: that property is read by tests only.

## The pinning test

Two hosted (component-level) tests in `TodayViewTests`, both red before the fix:

- `listIsVisibleAtTheSmallestAcceptedHeight` —
  `Expectation failed: scroll.frame.height >= content.frame.height - 0.5` …
  `the list is 0.0 pt high for a 15.0 pt line`
- `heightIsTheSameWhateverIsOffered` —
  `1 sessions: offered no height the view shrinks to 105.0, below its fitting 120.0 — the list gives its height up`

Both pass after the fix. They pin the property the popover depends on — the view's height does not
depend on the height it is offered — not the popover itself: `NSPopover.show` never reaches
`isShown` in the headless test host (`PopoverNoticeSeamTests` records this).

## The fix

`.fixedSize(horizontal: false, vertical: true)` after the list's `.frame(maxHeight:)`: the list's
height is its content's own, still capped at `TodayView.listMaxHeight`.

## Spec patch

None — the spec was right. AC-01 and AC-06 describe one line per completed focus; the code did not
draw them where the Engineer looks.

## What is verified and what is not

- Verified by tests: the view's height no longer depends on the height offered, for 1, 3 and 60
  sessions; at the smallest accepted height one session's line keeps its 15 pt.
- Verified by measurement outside the app: a shown popover hosting the same modifier chain follows
  its content as sessions appear, on a side change, and on reopening with a long day.
- **Not verified:** the fixed build in the running app. The owner's re-run is the check.

## Follow-ups

- The other popover content is not audited for the same class. Nothing else in the popover is a
  scroll view today, but any view there that takes the height it is offered would collapse the same
  way.
- `sad.md` §11's row is corrected in the same commit; `MenuBarController.popoverContentHeight`'s
  doc already says it exists for tests.
