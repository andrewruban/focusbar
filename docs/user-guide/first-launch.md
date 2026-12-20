# The welcome on first launch

The first time FocusBar opens, it shows one short window — the welcome — so you know where FocusBar
lives, how to find it again, and can make the few choices most people want on day one. It takes a
few seconds; **Skip** closes it and changes nothing.

> **Not yet seen in the running app.** Most of what follows is pinned by tests in the test host.
> Reaching each control from the keyboard, what VoiceOver reads, and the routes through the Dock
> icon and the app switcher are not: only a real launch on a clean macOS user account can check
> them. Those checks are listed at the end of this page and have not been run yet.

## What the welcome shows

- **Where FocusBar lives** — the menu bar at the top of the screen — and what to do if you cannot
  see its item there (a crowded menu bar, or a notch, can hide it): turn on the Dock icon, use the
  global shortcuts, or open FocusBar again from Finder, Launchpad or Spotlight, which brings its
  window to the front.
- **Rhythm** — Classic, Deep Work and Sprint, each with its focus and break lengths. The one in
  effect is selected: Deep Work on a first launch.
- **Show in the Dock and app switcher** — off.
- **Open at login** — as macOS reports it when the welcome opens: off on a clean install. After a
  reset it may be on, or waiting for your approval, which the row says; waiting counts as on, since
  you asked for it.
- **Use global shortcuts** — on, with ⌃⌥⌘P and ⌃⌥⌘F named as the settings window names them, and
  marked unavailable if macOS will not let FocusBar have one (see [Global shortcuts](global-shortcuts.md)).
- **Notifications** — whether FocusBar may notify you, with an **Allow Notifications…** button while
  macOS has not been asked yet.
- **Start** (Return) and **Skip** (Escape).

Return starts and Escape skips wherever the focus is. Each control is meant to be reachable with Tab
(with *Keyboard navigation* turned on in System Settings › Keyboard) and to be read by VoiceOver by
what it does and its value — checked on a real launch only, see the end of this page. The welcome
fits on a 1280 × 800 display.

## Start and Skip

**Start** applies only what you changed in the welcome, and closes it:

- a preset sets the rhythm to that preset's four lengths and leaves *Overtime* and *Auto-start next
  segment* as they are. If a session is running, the welcome says so next to the presets: the running segment
  keeps its length and the preset applies from the next one, as in the settings window;
- the Dock icon appears or disappears at once;
- the global shortcuts are taken or released;
- open at login is turned on or off with macOS — and only if your choice differs from what macOS
  reports at that moment, so a change made meanwhile in System Settings is never undone.

If everything took effect, nothing else opens. If something did not — macOS refused open at login,
needs your approval first, or the rhythm could not be saved — the settings window opens and says
which, where that setting is shown. The rest of your choices still apply.

**Skip**, **Escape** or closing the window changes nothing: the rhythm, the Dock icon, open at login
and the global shortcuts stay exactly as they were, and macOS is not asked for anything.

Either way the welcome is recorded as finished and does not open again — unless you reset local data
(below).

## Notifications

The welcome never asks macOS by itself. Choose **Allow Notifications…** and macOS's own request
appears; once you answer, the row shows the answer — on, or off and where in System Settings to turn
them on. FocusBar does not ask again. If you leave the button alone, the first focus you start asks,
as it always has (a focus started with a global shortcut does not ask). If macOS already has an
answer — after a reset, for example — the row shows it and offers no button.

## While the welcome is open

- The popover and the settings window (⌘,) work as usual. A setting you change in the settings
  window keeps its value at Start, unless you changed the same choice in the welcome too — then the
  welcome's applies.
- If you switch to another app, opening FocusBar again from Finder, Launchpad or Spotlight — or, with
  the Dock icon shown, clicking it or choosing FocusBar in the app switcher — brings the welcome back
  to the front with your choices kept, even if the settings window is open too. With the Dock icon shown,
  this happens on any switch back to FocusBar — also by clicking its settings window — until the
  welcome is finished.
- If you quit with the welcome open, it is not recorded as finished. It opens again at the next
  launch only if you recorded or changed nothing meanwhile.

## When the welcome does not open

The welcome opens only on a first launch. It does not open:

- once it has been finished — by Start, Skip, Escape or closing it;
- when FocusBar holds anything from before, by this version or an earlier one: a recorded session, a
  note, a recent task name, a session to restore, or any setting saved before — even one saved back
  to its default. Upgrading from an earlier version therefore shows no welcome and changes nothing.
  What FocusBar writes on its own (the note prompt's starting point, the idle timer state it keeps at
  quit) does not count;
- in a launch where FocusBar could not open its stored history. It is not recorded as finished
  either, so it can open at a later launch that is still a first one.

Open at login is held by macOS, not by FocusBar, so it decides nothing here.

## After a reset

**Settings → App → Reset local data…** returns FocusBar to its first launch. Once you dismiss the
message that the reset is done, the welcome opens at once — no relaunch — in front of the settings
window, over the defaults now in effect and open at login as macOS reports it (which may still be on
if macOS did not accept turning it off). A reset that fails or is refused does not open it.

## Checks still to run on a clean account

These need a real launch, which the test host cannot make. They are run on a clean macOS user
account before `v1.0.0` and reported in the part report as "not run" until then:

1. The welcome opens in front of other apps with the keyboard focus on a real first launch;
   with *Keyboard navigation* on, Tab reaches every control; VoiceOver reads each control by what it
   does and its value.
2. Start with Classic, the Dock icon on and open at login on applies all three; the settings window
   opened afterwards shows them. Open at login appears in System Settings › General › Login Items.
3. Skip, Escape and closing the window each change nothing, and macOS asks for nothing.
4. Allow Notifications… shows macOS's request; the row shows the answer.
5. With the welcome behind another app, reopening FocusBar from Spotlight brings the welcome forward;
   with the Dock icon on, so do clicking the Dock icon and choosing FocusBar in the app switcher.
6. With the welcome open and the settings window key, Return in a minutes field commits the field
   and does not start the welcome.
7. Relaunching after finishing the welcome shows nothing; relaunching after quitting with it open,
   having changed nothing, shows it again.
8. A reset brings the welcome back once its message is dismissed.
9. On the dogfood Mac, upgrading from `v0.6.0` shows no welcome and changes no setting.

The measured targets for those runs — time to get past the welcome, a first focus within two
minutes, no "lost app" — are in the feature's [spec](../features/first-run-onboarding/spec.md) §7.

## Privacy

The welcome sends nothing anywhere. Its record — that the welcome was finished — is one preference
in FocusBar's own preferences, cleared with everything else by **Reset local data…**.
