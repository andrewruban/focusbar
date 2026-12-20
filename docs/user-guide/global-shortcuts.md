# Global shortcuts

Two keyboard shortcuts control FocusBar from any app, without opening the popover and without
leaving the app you are typing in. They are on by default.

| Shortcut | What it does |
|---|---|
| **⌃⌥⌘P** (Control-Option-Command-P) | Start, pause or resume |
| **⌃⌥⌘F** (Control-Option-Command-F), pressed twice | Finish the focus |

Each press shows a short confirmation on the display your pointer is on. It does not take focus or
accept clicks, it disappears on its own after two seconds, and VoiceOver reads it. It never shows
the task name. In a launch where FocusBar could not open its history, a press that leaves a focus
running also carries the notice the popover shows for that launch, and stays four seconds.

## Start, pause or resume — ⌃⌥⌘P

It does what the popover's own button for the moment does:

- **Nothing running** — starts a focus of your stored focus length, with the task name you typed in
  the popover's start form, if any. The form is emptied afterwards, as after its **Start** button.
- **A focus or a break running** — pauses it.
- **Paused** — resumes it.
- **Between segments** — starts the next one.
- **Overtime** — does nothing, and says so: overtime is ended with **Finish** or **Convert to
  Break** in the popover, or with the finish shortcut.

## Finish — ⌃⌥⌘F, twice

The first press changes nothing and asks you to press again. A second press within two seconds:

- during a focus, **ends it early** — it is recorded as a partial focus, as with **End Early**;
- during overtime, **finishes the focus** with its overtime, as with **Finish**.

The request lapses — and its confirmation goes — if two seconds pass, if the timer is paused, if the
focus runs into overtime, if a new segment starts, or if you press ⌃⌥⌘P in between. The next finish
press then simply asks again. A held key acts once, however long you hold it.

Finish does nothing, and says why, while nothing is running, between segments, on a paused focus
(resume it first), or on a break (a break is paused, resumed or stopped, not finished).

## When a press does nothing

- **During a reset of local data** — starting waits until the reset has finished.
- **Just after the Mac wakes** — a press waits up to two seconds for the timer to catch up with the
  time spent asleep, then acts on the caught-up state. If it is still catching up, the confirmation
  asks you to press again.
- **While FocusBar is opening** — the shortcuts are taken only once a running session has been
  restored, so a press in the first moments reaches whichever app had it before.
- **During protected typing** — while a password field or a terminal's secure keyboard entry is
  active, macOS delivers no shortcut to FocusBar, and FocusBar does not try to get round that.

## The setting

**Settings → Global shortcuts** lists both shortcuts and has one switch, **Use global shortcuts**,
for both. Turning it off gives the combinations back to whichever other app uses them; turning it on
takes them again. The choice is saved the moment you make it. **Reset local data…** turns the
shortcuts back on.

If macOS will not let FocusBar have a combination — another app holds it, or one of macOS's own
shortcuts uses it — the section names that shortcut as unavailable and says why. The other one keeps
working, and every control is still in the popover. FocusBar tries again each time you turn the
switch on and each time it opens. There is no way to change the combinations in this version; if one
clashes with something you need, turn the shortcuts off.

The popover's buttons that a shortcut stands for — Start for your stored length, Pause, Resume and
Start Next for ⌃⌥⌘P; End Early and Finish for ⌃⌥⌘F — name the combination in their help text and in
what VoiceOver reads, while the shortcut is on and available.

## Other keyboard layouts

The shortcuts stay on the same physical keys whatever your input source, including one without
Latin letters. The settings window and the help text name each key by the character it types in
your Latin keyboard layout — **L** and **U** on Dvorak, for example — and by **P** and **F** when you
have no Latin layout.

## Privacy

The shortcuts need no permission and nothing in System Settings. FocusBar asks macOS for its two
combinations only, so it never sees any other key you type. Starting a focus with ⌃⌥⌘P does not
raise the notification-permission request over the app you are typing in; it waits for the next time
you start a focus from the popover.

Design and decisions: [`docs/features/global-hotkeys/`](../features/global-hotkeys/).
