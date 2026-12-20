# Changelog — global-hotkeys

## global-hotkeys — system-wide start/pause and finish shortcuts (Month 6, slice 2)

**What:** two global shortcuts control FocusBar from any app. They are on by default.

- **⌃⌥⌘P — start, pause or resume.** It does what the popover's own button for the moment does:
  - starts a focus of the stored length, using the task name typed in the start form, then empties
    the form;
  - pauses or resumes;
  - starts the next segment between segments.

  In overtime it does nothing and says why.
- **⌃⌥⌘F, pressed twice — finish.** The first press changes nothing and asks for a second within
  two seconds. The second press ends a running focus early (recorded as a partial focus) or
  finishes overtime. The request lapses on any of these:
  - the two seconds pass;
  - a pause;
  - the roll into overtime;
  - a new segment, including one entered through a wake;
  - a ⌃⌥⌘P press.

  On a break, a paused focus, or with nothing running, it refuses with the reason.
- **What a press shows:** a short confirmation on the screen holding the pointer. It never takes
  focus or clicks, VoiceOver reads it, and it never shows the task name. A held key acts once.
  - Presses are handled in arrival order.
  - After the Mac wakes, a press waits up to two seconds for the timer to catch up with the time
    asleep, then acts on the caught-up state. If the timer has not caught up by then, the press asks
    for another try.
  - The shortcuts are taken only once a running session has been restored at launch.
- **Settings → Global shortcuts** lists both combinations, in the current keyboard layout's labels.
  It has one switch for both.
  - A combination macOS or another app would not give FocusBar shows as unavailable, with the
    reason.
  - Turning the switch on tries again; turning it off gives both combinations back.
  - The popover's buttons show the matching combination while its shortcut is held.
  - Reset local data turns the switch back on.
- **Quitting releases both combinations at once**, and nothing claims them again for the rest of the
  quit.
- **No permission is asked for.** FocusBar receives no key press except its own two combinations.
  While another app protects typing (a password field, a terminal's secure keyboard entry), the
  shortcuts may not work. Whether they do is unverified.

**Why:** this is the Month 6 roadmap milestone, slice 2 of 4 ([spec](./spec.md) §1–§2). It meets
focusbar_v1_plan.md F15/R21: sensible defaults, no remapping UI in v1, registered cleanly, released
at quit, and no Accessibility permission in the App Sandbox. Key decisions:

- [ADR-0001](./adr/0001-claim-the-two-combinations-from-the-system-hot-key-service-behind-a-registrar-port.md)
  claims the two combinations from the system hot-key service behind a `GlobalShortcutRegistering`
  port, not through an event tap or key monitor.
- [ADR-0002](./adr/0002-interpret-presses-in-a-pure-interpreter-that-can-only-issue-popover-actions.md)
  interprets presses in a pure interpreter that can only issue the popover's own actions.
- [ADR-0003](./adr/0003-mark-shortcut-commands-with-a-third-state-change-origin.md) marks
  shortcut commands with a third state-change origin, so a shortcut start never raises the
  notification-permission request.
- [ADR-0004](./adr/0004-queue-presses-behind-the-launch-restore-and-the-wake-realignment.md)
  queues presses behind the launch restore and the wake realignment.
- [ADR-0005](./adr/0005-keep-the-shortcuts-switch-in-the-preferences-domain-and-re-apply-it-after-a-reset.md)
  keeps the switch in the preferences domain (`global-hotkeys.enabled`; when absent, the shortcuts
  are on) and re-applies it after a reset.

**Operational note:** no migration and no new entitlement. One new preference key,
`global-hotkeys.enabled`.

**Status:** reviewed independently in three rounds (PASS, [review
record](./_review/review-2026-12-20.md)). **Not yet seen in the running app.** Real presses from
another app, the panel over full-screen apps, VoiceOver, secure input, other keyboard layouts and
system-shortcut clash detection are manual checks still to run.

**How to use:** see [`docs/user-guide/global-shortcuts.md`](../../user-guide/global-shortcuts.md).
