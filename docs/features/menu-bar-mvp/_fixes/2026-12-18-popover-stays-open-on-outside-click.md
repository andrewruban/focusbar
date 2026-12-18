---
slug: menu-bar-mvp
date: 2026-12-18
triage: regression
acs: [AC-04]
commit: (this commit)
recurrence_of: none
---

# Fix: the open popover stayed up when the Engineer clicked somewhere else

## Symptom

With the popover open, a click anywhere outside it — in another app's window, on the desktop —
left it open. Expected: it closes, as other menu-bar apps' popovers do. Reported by the owner from
the fourth run of the real app on 2026-12-18. Scope: every user. Since when is not known; nothing
in the repository records the behaviour ever having been looked at in the running app.

## Root cause

The popover is `.transient`, which closes it for a click its own app sees. FocusBar has no Dock
icon and is not the active app while the Engineer works elsewhere, so a click in another app never
reaches it.

No test covered it: the test host cannot show a popover at all.

## The pinning test

`MenuBarControllerTests.outsideClickEndsTheWatch` (component level), red before the fix:

> `Expectation failed: watch.started == 1` … `watch.started → 0`

With `closingByOtherMeansStopsTheWatch` and `secondaryClickStartsNoWatch` it pins the watch: one
runs exactly while the popover is open, a press outside ends it, a close by any other means ends
it, the menu starts none. The system-wide monitor is replaced in these tests by a stand-in the
test fires by hand.

## The fix

While the popover is open, `MenuBarController` watches for a mouse press outside the app
(`watchOutsideClicks`, in production `NSEvent.addGlobalMonitorForEvents`) and closes the popover
on one. The watch starts after `show` and ends on the press it catches or on
`NSPopover.didCloseNotification`, whichever comes first.

A global monitor is told of events that go to other apps only, so a press on FocusBar's own status
item or inside the popover does not close it this way — the first still toggles, the second is use.

Not chosen: making FocusBar the active app on every opening, which would let `.transient` do the
work but takes keyboard focus from the app the Engineer was in each time they glance at the timer.

## Spec patch

None. AC-04 has the Engineer open the popover and does not say how it goes away.

## What is verified and what is not

- Verified by tests: the watch's lifetime, as above.
- **Not verified, and not verifiable in the test host:** that the production monitor is told of
  presses in other apps under the app sandbox, that the popover then closes, and that nothing else
  is closed by it. The owner's next run is the check.

## Follow-ups

- A click inside FocusBar's own Settings window while the popover is open is not an outside-app
  event; whether `.transient` closes the popover then was not observed.
- Escape closing the popover was not observed either.
