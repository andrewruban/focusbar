# App settings

The **App** section, at the bottom of the settings window, decides how FocusBar sits on your Mac
rather than how a session runs: whether macOS opens it when you log in, whether it also appears in
the Dock, and what its menu-bar item shows. Below them, set apart, is **Reset local data…**.

None of these settings touches a running session. A focus, a break or overtime carries on exactly as
it was when you change any of them.

## Open at login

Turn **Open at login** on and macOS opens FocusBar each time you log in. FocusBar starts quietly: no
window opens and it does not take focus from the app you are using, whether or not its Dock icon is
shown.

This setting lives in macOS, not in FocusBar, and the settings window always shows what macOS
reports — never what you last chose. It is read again each time the window is shown, and each time
you come back to FocusBar from another app, so a change you make in **System Settings › General ›
Login Items** appears here too.

- **On** — macOS will open FocusBar at your next login.
- **Waiting for your approval** — macOS needs you to allow FocusBar before it will open it at login.
  The setting shows as off, with a note saying so and an **Open Login Items Settings…** button that
  takes you to the place in System Settings where you allow it. Once you have, the setting shows on
  the next time the window is shown.
- **Off** — anything else macOS reports is shown as off.

If macOS does not accept a change — turning it on or off — the setting shows what macOS reports and
a line under it says that macOS did not accept the change. Nothing else changes.

**Run FocusBar from Applications.** macOS ties the login item to the copy of FocusBar you turned it
on from. A copy run from somewhere else — a build folder, a download you have not moved yet — or a
copy moved after turning the setting on may leave the setting off where you expected it on. Move
FocusBar to Applications, open it from there, and turn the setting on again.

## Show in the Dock and app switcher

Off by default: FocusBar lives in the menu bar only. Turn **Show in the Dock and app switcher** on
and FocusBar also appears in the Dock and when you press ⌘-Tab. The settings window stays open and
in front while you switch it, either way, and the choice is kept the next time FocusBar opens.

With the Dock icon shown:

- Clicking the Dock icon opens the settings window, or brings it to the front if it is open.
- Switching to FocusBar with ⌘-Tab while no FocusBar window is open opens the settings window —
  except in the first two seconds after FocusBar has finished starting, when the activation is taken
  for the start itself, which never opens a window.
- Clicking the menu-bar item still just opens the popover. Clicking one of FocusBar's notifications
  does what the notification says and does not open the settings window either.

## What the menu bar shows

**Menu bar shows** has three choices:

- **Icon and time** — the phase symbol and the time, as FocusBar has always shown them.
- **Time only** — the time without the symbol. It hides which phase is running; overtime still
  reads as a signed time (`+01:05`), so it never looks like a countdown.
- **Icon only** — the symbol without the time. It hides the time; overtime still has its own
  symbol.

The item changes as soon as you choose, and the choice is kept the next time FocusBar opens.
Whichever you choose, VoiceOver reads the item the same way: the phase — ready, focus, overtime,
break or paused — and the time.

## When you cannot see the menu-bar item

A crowded menu bar, or the notch, can hide FocusBar's item. Open FocusBar again from Finder,
Launchpad or Spotlight while it is running, and the settings window opens — or comes to the front —
whether or not the Dock icon is shown. A running session carries on undisturbed.

In the first moments after FocusBar starts, before its settings window has been built, opening it
again this way does nothing. Do it once more a moment later.

## Reset local data

**Reset local data…** removes everything FocusBar has stored on this Mac and returns it to its first
launch, without quitting. It is offered even when nothing has been recorded, since settings may still
have been changed.

### What it removes

- every recorded session, every note and every recent task name;
- a session in progress' saved state, and the notices waiting for the next launch;
- every setting: the rhythm, notification and sound preferences, whether overtime counts as focus,
  the Dock icon and the menu-bar format.

Open at login is kept by macOS, not by FocusBar, but a reset turns it off too.

It does **not** remove notifications already in Notification Center, text you copied, or what macOS
remembers for FocusBar on its own — where you dragged the menu-bar item, where the settings window
sits, whether notifications are allowed. A reset never moves the menu-bar item.

There is no undo and no backup. A removed record cannot be brought back. The reset removes
FocusBar's records so that FocusBar can no longer show them; it does not overwrite the disk space
they used — your Mac's disk encryption is what protects a Mac that changes hands.

### Confirming

FocusBar first asks you to confirm. The question names the number of recorded sessions, notes and
recent task names it will remove — each shown even when it is zero — says that every setting goes
back to its default, and that this cannot be undone. **Cancel** is the default: pressing Return
alone cancels, and **Reset** has no key of its own. Cancelling removes nothing and changes nothing.

### When it refuses

FocusBar refuses before asking, and says why, when:

- **a session is in progress** — a focus, overtime, a break or a paused segment. Stop the session
  first. Resting between segments, or an idle timer, does not count, and a reset from rest also
  clears your place in the cycle towards the long break.
- **it could not open its stored data in this launch** and is running on this launch's data only.
  It cannot remove what it cannot reach; quitting and opening FocusBar again may let it.
- **it is still opening its stored data**, just after it starts. Try again a moment later.
- **it cannot read how much it would remove** — it will not ask you to confirm numbers it could not
  read. Your data is unchanged.

If a session starts while the question is open — by auto-start, a notification button or the
popover — and is still in progress when you click **Reset**, the reset is refused the same way and
nothing is removed. A session that started and finished while the question was open is removed with
everything else. From the moment you click **Reset** until it is done, no session can start.

### Afterwards

FocusBar is in its first launch: the timer idle, the Deep Work rhythm, every preference at its
default, an empty Today view, no recent task names, no Dock icon, the icon-and-time menu bar, and
open at login off. An open settings window shows the default values straight away; edits you had
made in it before the reset are dropped, and edits you make after it are kept when you close it, as
usual.

If the reset could not remove the data, nothing has changed — every session, note and setting, and
open at login, is as it was — and FocusBar tells you so.

If the data was removed but macOS did not accept turning open at login off, the reset still stands,
and FocusBar tells you separately that it is still set to open at login: turn it off in **System
Settings › General › Login Items**.
