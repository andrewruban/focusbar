# Changelog — app-chrome-settings

## app-chrome-settings — open at login, Dock icon, menu-bar format and "Reset local data" (Month 6, slice 1)

**What:** the settings window gains an **App** section.

- **Open at login** has macOS open FocusBar when the Engineer logs in. It always shows what macOS
  reports — read again on every showing of the window and every return to FocusBar while it is
  open — including the
  state where macOS waits for the Engineer's approval, which comes with its own text and an action
  that opens System Settings › General › Login Items. A change macOS refuses shows macOS's state and
  says so.
- **Show in the Dock and app switcher** (off by default) switches FocusBar between a menu-bar-only
  app and one that also has a Dock icon, at once and without a relaunch; the settings window stays
  in front. With it on, clicking the Dock icon, or switching in with ⌘-Tab while no window is open,
  opens the settings window; clicking the menu-bar item or a FocusBar notification does not.
  Starting FocusBar never opens a window or takes focus; an activation within two seconds of the
  start finishing is taken as the start's own.
- **Menu bar shows**: icon and time, time only, or icon only. Each narrower format says what it
  hides; overtime stays distinguishable without colour in all three; VoiceOver reads the phase and
  the time the same way in each.
- Opening FocusBar again from Finder, Launchpad or Spotlight while it runs brings the settings
  window forward, whatever the Dock setting — the way back when the menu-bar item is hidden.
- **Reset local data…** removes every recorded session, note and recent task name, the live
  snapshot and every setting, and returns FocusBar to its first launch without a relaunch; open at
  login is turned off too. A confirmation names each count (zeros included), says it cannot be
  undone, and defaults to Cancel (Return cancels; Escape in the confirmation cancels too). Quitting during
  a reset waits for it to finish. It is refused while a session is in progress, when the stored
  data could not be opened this launch, and while the launch is still opening it. A failed removal
  changes nothing; macOS refusing to turn open at login off does not undo the reset and is reported
  separately.

**Why:** the Month 6 roadmap milestone, first of four slices — the app-chrome settings the
settings-presets spec deferred ([spec](./spec.md) §1–§2). Key decisions:
[ADR-0001](./adr/0001-keep-presentation-preferences-in-the-preferences-domain.md) keeps the Dock
and format choices in the preferences domain, readable before the store opens.
[ADR-0002](./adr/0002-remove-every-stored-kind-in-one-transaction-through-a-reset-port.md) removes
every stored kind in one transaction through a new `LocalDataResetting` port in `FocusData`.
[ADR-0003](./adr/0003-reset-in-a-fixed-order-behind-a-session-start-latch.md) fixes the order —
the store first, open at login last — behind a latch that stops any session starting, while the
coordinator holds the writes that arrive meanwhile and replays them only if the removal fails.
[ADR-0004](./adr/0004-re-seed-the-first-launch-state-in-place.md) re-seeds every live owner of
state in place rather than rebuilding the launch.
[ADR-0005](./adr/0005-read-open-at-login-from-the-system-on-every-showing.md) reads open at login
from macOS on every showing.
[ADR-0006](./adr/0006-switch-the-dock-presentation-at-runtime-and-keep-the-bundle-an-agent.md)
switches the activation policy at runtime and keeps the bundle an agent, so a launch never flashes
a Dock icon.

**How to use:** see [`docs/user-guide/app-settings.md`](../../user-guide/app-settings.md).

**Operational notes:**
- Migration: none — no schema change; the reset uses `SchemaV4` as it is.
- Preferences: two new keys in FocusBar's preferences domain, `app-chrome.showsDockIcon` and
  `app-chrome.menuBarTitleFormat`; a reset also clears the two note-prompt keys.
- Login item: `SMAppService.mainApp` registers the copy FocusBar runs from — run it from
  Applications.
- Rollback: revert the merge. A stored format or Dock choice left by this version is ignored by an
  earlier one.

**Measured:** the whole reset (`LocalDataReset.confirm()`) on an on-disk store of 10 000 sessions,
10 000 notes and 500 recent task names — p95 1252.3 ms on the CI runner (budget 2 s; run
50539496246), 642.8 ms on a developer machine.

**Not run against the real app** (the test host cannot): the Dock icon appearing, a real login
opening FocusBar, the approval-needed path, VoiceOver on the real item, a real notification click
with the Dock icon shown, Escape on the reset confirmation, the two-second launch-activation window
against a real Finder launch.

**Reviewed:** two independent rounds ([review record](./_review/review-2026-12-19.md), PASS):
nine findings in round 1 and five in round 2, all fixed, each pinned by a test that fails with the
fix reverted, except the launch-instant fix in `AppDelegate`, which no test can reach. Among them:
a settings edit discarded by the reset no longer comes back on the engine, a quit during a reset
waits for it, and the launch's own activation opens no window.

**Acceptance criteria delivered:** AC-01 – AC-17 and AC-06b.
