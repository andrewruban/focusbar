---
slug: menu-bar-mvp
date: 2026-12-18
triage: regression
acs: [AC-04]
commit: (this commit)
recurrence_of: none
---

# Fix: the popover opened well below the menu bar

## Symptom

Clicking the menu-bar item with a focus running opened the popover some 160–190 pt below the menu
bar, its top edge hanging in the middle of whatever was underneath. Expected: the popover directly
under the item, the way a menu-bar app's menu sits. Reported by the owner with a screenshot from
the third run of the real app on 2026-12-18. The owner's first screenshot of the day, from a build
of `8ed52cf`, shows the same gap — the defect is older than any of that day's fixes. Scope: every
user, whenever the popover's content was shorter at this opening than at the previous one.

## Root cause

`NSPopover` places itself for the size it last had. The popover keeps its hosted content between
openings, and that content changes size while the popover is closed: idle, it is the focus form;
with a focus running, three controls. Opened after such a change, the popover was placed for the
old, taller size, then shrank to the content keeping its bottom edge — so its top dropped away
from the menu bar by the difference.

Measured outside the app, with a real status item and a real popover: content shrunk by 190 pt
while closed opened 190 pt lower (gap below the bar −13 pt → 177 pt). With the popover's
`contentSize` set to the content's fitting size before each show the gap was the same −4 pt in
every case tried — shrunk or grown while closed, shrunk or grown in the same run-loop turn as the
show. Resizes while shown kept the top edge with and without the fix.

No test could have caught it as written: `NSPopover.show` never reaches `isShown` in the headless
test host, so no test reads a shown popover's frame.

## The pinning test

`MenuBarControllerTests.clickSizesThePopoverToItsContent` (component level), red before the fix:

> `Expectation failed: abs(menu.popoverContentSize.height - 300) < 0.5` …
> `opened at 0.0 pt for 300 pt of content`

It pins the cause, not the symptom: after a primary click the popover's size is its content's
current fitting size, including when the content changed in the same turn as the click. That a
popover so sized sits under the menu bar is the measurement above, not this test.

## The fix

`MenuBarController.sizePopoverToContent`, called between `onWillShowPopover` and `show`.

## Spec patch

None. AC-04 has the Engineer open the popover and says nothing of where it appears; under the
item it belongs to is what a popover is, and no criterion was added to say so.

## What is verified and what is not

- Verified by test: the popover is sized to its content before each show.
- Verified by measurement outside the app: a popover sized that way opens at a constant gap under
  the menu bar.
- **Not verified:** the fixed build in the running app.

## Follow-ups

- The menu a secondary click shows is popped up at the button's bottom-left corner; its position
  on screen has not been observed either.
