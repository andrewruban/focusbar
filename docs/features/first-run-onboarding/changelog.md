# Changelog — first-run-onboarding

## first-run-onboarding — the welcome on a first launch (Month 6, slice 3)

**What:** one short window, shown only on a first launch.

- **Where FocusBar lives** — the menu bar — and the three ways back when its item is hidden: the
  Dock icon, the global shortcuts, or opening FocusBar again from Finder, Launchpad or Spotlight.
- **Choices**, each the same setting the settings window shows:
  - the rhythm preset (Classic, Deep Work, Sprint, with their lengths; the one in effect selected);
  - the Dock icon;
  - open at login, as macOS reports it, approval needed named as such;
  - the global shortcuts, with an unavailable combination named as in the settings window;
  - notifications, with a button that asks macOS while it has not been asked.
- **Start** (Return) applies exactly the choices changed in the welcome, measured against what it
  showed when it opened — so a change made meanwhile in the settings window or System Settings is
  never written back over. A preset applies from the next segment, and the welcome says so while a
  session is running. A choice that did not take effect (open at login refused or waiting for
  approval, the rhythm not saved) opens the settings window, which says which.
- **Skip**, Escape or closing the window changes nothing and asks macOS for nothing. Every ending
  records the welcome as finished; quitting with it open records nothing.
- **When it opens:** only on a launch with no trace of the Engineer — no recorded session, note,
  recent task name, restored session, saved setting or preference (even one saved at its default),
  and no welcome record — in a launch whose stored data could be read. An upgrade from an earlier
  version therefore shows nothing and changes nothing. Open at login decides nothing.
- **After a successful reset of local data**, it opens again once the done message is dismissed.
- **While it is open**, reopening FocusBar (and, with the Dock icon shown, the Dock icon or the app
  switcher) brings it forward instead of the settings window; the popover and ⌘, work as usual.

**Why:** the Month 6 roadmap milestone, slice 3 of 4 ([spec](./spec.md) §1–§2): focusbar_v1_plan.md
F16 — pick a preset and the main toggles on first launch, shown once. Key decisions:

- [ADR-0001](./adr/0001-decide-a-first-launch-after-the-restore-from-records-the-restored-state-and-engineer-preferences.md)
  decides a first launch after the restore, from the store's records, the restored state and the
  Engineer's preferences — the cheap facts first, the store read only when they leave it open.
- [ADR-0002](./adr/0002-keep-the-welcome-record-in-the-preferences-domain-cleared-by-the-reset.md)
  keeps the welcome record in the preferences domain, cleared by the reset.
- [ADR-0003](./adr/0003-apply-only-changed-choices-against-the-opening-snapshot-through-the-settings-owners.md)
  applies only the changed choices, against the opening snapshot, through the settings owners.
- [ADR-0004](./adr/0004-one-presenter-shows-the-welcome-and-routes-activations-to-it-while-open.md)
  makes one presenter show the welcome and route activations to it while it is open.
- [ADR-0005](./adr/0005-ask-for-notification-permission-through-the-shared-one-shot-request.md)
  asks for notification permission through the launch's shared one-shot request.

**Operational note:** no migration and no new entitlement. One new preference key,
`first-run-onboarding.welcomeFinished`, cleared by **Reset local data…**.

**Status:** reviewed independently in four rounds (PASS, [review record](./_review/review-2026-12-20.md)).
**Not yet seen in the running app.** The user guide's
[clean-account checks](../../user-guide/first-launch.md#checks-still-to-run-on-a-clean-account) —
the welcome key and in front on a real first launch, keyboard reach and VoiceOver, the Dock and
app-switcher routes, real macOS services behind Start, the upgrade from `v0.6.0` — are still to run.

**How to use:** see [`docs/user-guide/first-launch.md`](../../user-guide/first-launch.md).
