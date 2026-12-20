# Changelog

All notable changes to FocusBar are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versioning follows [SemVer](https://semver.org/).

## [Unreleased]

### Added — Global shortcuts (Month 6, slice 2 of 4: `global-hotkeys`)

Two system-wide shortcuts, on by default. **Not yet seen in the running app**: every behaviour is
pinned by tests in the test host, and what only a real run can show is listed in the feature's
[changelog](docs/features/global-hotkeys/changelog.md) and
[review record](docs/features/global-hotkeys/_review/review-2026-12-20.md) (three rounds, PASS).

- **⌃⌥⌘P** starts, pauses or resumes, exactly as the popover's button for the moment would.
- **⌃⌥⌘F, pressed twice within two seconds,** ends a focus early or finishes overtime.
- Each press shows a short confirmation that takes no focus and is read by VoiceOver.
- After a wake, presses wait for the timer to catch up. At launch, the shortcuts are taken only
  after a running session is restored.
- **Settings → Global shortcuts** has one switch for both, shows which combinations are
  unavailable and why, and labels them in the current keyboard layout. The popover's buttons show
  the matching combination.
- Both combinations are released at quit. No permission is asked for, and FocusBar receives no other
  key press. During protected typing (password fields, secure keyboard entry) the shortcuts may not
  work.

### Added — Welcome on first launch (Month 6, slice 3 of 4: `first-run-onboarding`)

One short window on a first launch. **Not yet seen in the running app**: its behaviour is pinned by
tests in the test host, except reaching each control from the keyboard, what VoiceOver reads, and
the routes through the Dock icon and the app switcher — those, with the other checks only a real
launch on a clean macOS user account can make, are listed in the
[user guide](docs/user-guide/first-launch.md#checks-still-to-run-on-a-clean-account).

- Says where FocusBar lives and the three ways back when its menu-bar item is hidden: the Dock icon,
  the global shortcuts, or opening it again from Finder, Launchpad or Spotlight.
- Offers the rhythm preset, the Dock icon, open at login, the global shortcuts and a button to allow
  notifications. **Start** (Return) applies only what was changed; **Skip** (Escape, or closing the
  window) changes nothing and asks macOS for nothing. A choice that did not take effect opens the
  settings window, which says why.
- Opens only on a first launch: never once finished, never when FocusBar holds any data or setting
  from before — so upgrading shows nothing and changes nothing — and never in a launch whose stored
  data could not be opened. A successful **Reset local data…** brings it back at once.
- While it is open, reopening FocusBar brings it forward in place of the settings window.

No schema change: the welcome's record is one preference, cleared by a reset. Reviewed
independently in four rounds (PASS, [review record](docs/features/first-run-onboarding/_review/review-2026-12-20.md));
feature changelog `docs/features/first-run-onboarding/changelog.md`; user guide
`docs/user-guide/first-launch.md`.

## [v0.6.0] — 2026-12-20 — "App settings"

The first of Month 6's four slices, released on its own. It is not `v1.0.0`: that tag is the
launch, and it needs global hotkeys, first-run onboarding and signed, notarized packaging, none of
which has started. Numbering this `v0.6.0` is the author's choice under the owner's standing
instruction, not an owner decision. **Not seen in the running app**; reviewed independently in two
rounds (PASS), the second round's fixes not re-reviewed. Merged via PR #17; technical report and
patch `reports/part15/`; tagged on the merge commit of the release PR.

### Added — App settings (Month 6, slice 1 of 4: `app-chrome-settings`)

The settings window gains an **App** section. **Not yet seen in the running app**: every behaviour
is pinned by tests in the test host, and what only a real run can show is listed in the feature's
changelog and review record.

- **Open at login**, always showing what macOS reports, including "waiting for your approval" with
  a button that opens System Settings › General › Login Items.
- **Show in the Dock and app switcher** (off by default), switched at once without a relaunch. With
  it on, clicking the Dock icon or switching in with ⌘-Tab opens the settings window.
- **Menu bar shows**: icon and time, time only, or icon only.
- **Reset local data…** removes every session, note, recent task name, the live snapshot and every
  setting, turns open at login off, and returns FocusBar to its first launch without a relaunch,
  after a confirmation that names each count and defaults to Cancel. It is refused while a session
  is in progress or the stored data is unreachable; a failed removal changes nothing.

No schema change. Feature changelog: `docs/features/app-chrome-settings/changelog.md`; user guide:
`docs/user-guide/app-settings.md`.

## [v0.5.1] — 2026-12-19 — "Carried debts"

A patch release on top of `v0.5.0`: four debts the part reports had carried for several parts,
cleared, and the app's version string corrected. No new feature, no schema change. **None of the
four code fixes was seen in the running app, and none had an independent review**; each is pinned
by a test that failed before its fix. Merged via PRs #12 and #14 (reports via #13 and #15); tagged
on the merge commit of the release PR.

Three debts carried in every recent part report's §11, cleared. Neither code fix was seen in the
running app; each is pinned by a test that failed before it.

- **A note being saved when the app quits is no longer lost.** The exit flush now waits for it
  (`docs/features/session-flow/_fixes/2026-12-19-note-lost-on-quit.md`).
- **A store open that hangs at launch no longer freezes the app.** After 10 s the app carries on
  without history for that launch and says the history could not be opened
  (`docs/features/settings-presets/_fixes/2026-12-19-store-open-unbounded.md`). The 2000 ms
  upgrade budget is still checked by the benchmark only.
- **The app reports its version** — 0.5.0 when this was merged, not 0.1.0; raised to 0.5.1 with
  this release's tag.

Technical report and patch: `reports/part13/`.

Two more carried debts. Neither was seen in the running app. Each is pinned by a test that failed
before its fix.

- **Opening the popover no longer asks the store about every session.** The note prompt checks
  all sessions in one read instead of one read per session. Measured at 1000 sessions: 92 ms → 23 ms
  per open
  (`docs/features/session-flow/_fixes/2026-12-19-note-prompt-refresh-unbounded.md`). The whole
  history is still read on each open, so the cost still grows with use, more slowly.
- **A task name that failed to save is tried again** on the next popover open. The "couldn't be
  saved" banner goes away once the name saves
  (`docs/features/session-flow/_fixes/2026-12-19-task-name-never-retried.md`).

Technical report and patch for these two: `reports/part14/`.

## [v0.5.0] — 2026-12-18 — "Today view & worklog"

The Month 5 roadmap milestone. Spec at `docs/features/today-worklog/`, full changelog at
`docs/features/today-worklog/changelog.md`, technical reports at `reports/part10/` (the feature)
and `reports/part11/` (a test repair CI found). Review PASS
(`docs/features/today-worklog/_review/review-2026-12-17.md`). Merged via PR #10; tagged on its
merge commit.

**Run as a real app before the merge, by the owner, on 2026-12-18 — five runs, five defects, all
fixed in this release.** The gate had been green throughout; none of the five can be seen in the
test host, which cannot show a popover or size a window.

- The Today side drew no session lines in the popover
  (`docs/features/today-worklog/_fixes/2026-12-18-session-list-collapsed.md`).
- The app could not be quit from its own interface — a gap older than this feature
  (`docs/features/menu-bar-mvp/_fixes/2026-12-18-no-way-to-quit.md`). The popover now has
  **Quit FocusBar**, the app menu carries ⌘Q, and a right click on the menu-bar item shows a menu
  with Open, Settings… and Quit.
- The settings window opened about a hundred points wide
  (`docs/features/settings-presets/_fixes/2026-12-18-settings-window-collapsed.md`).
- The popover opened well below the menu bar
  (`docs/features/menu-bar-mvp/_fixes/2026-12-18-popover-opens-below-menu-bar.md`).
- The popover stayed open after a click outside it
  (`docs/features/menu-bar-mvp/_fixes/2026-12-18-popover-stays-open-on-outside-click.md`).

After the fifth run the owner reported that everything seemed to work, without going through it
item by item. Reported working one by one in earlier runs: the popover's quit control, the
popover's position, Copy as Markdown. The five fixes are `reports/part12/`. The spec §7 KPIs are
unmeasured: the 14-day dogfood window was not run before the tag.

**What:** the popover gains a Timer | Today switch. Today shows the current calendar day — focus
time, sessions, pomodoros, overtime and one line per completed focus — and follows the store while
open. "Copy as Markdown" puts the day on the clipboard in a fixed, locale-independent, escaped
format; it is the only way worklog data leaves the app. A new setting chooses whether overtime
counts towards the focus total. A day whose record may be missing something says so, in the view
and in the copied text. Break figures are not included.

**Operational:** `SchemaV3` → `SchemaV4`, one additive lightweight stage, automatic on first
launch; no downgrade once a v4 build has opened the store.

## [v0.4.0] — 2026-09-27 — "Session flow"

The timer talks back: the Month 4 roadmap milestone, plus the focus-intent scope deferred from
v0.3.0. Spec at `docs/features/session-flow/`, full changelog at
`docs/features/session-flow/changelog.md`, technical report at `reports/part8/`. Merged via PR #6 (`52f8a8b`);
tagged at `c0d3a67`.

**What:** a focus or break that ends while FocusBar is tracking it sends an actionable notification
matching the moment (Start Break / Start Next / Finish / Convert to Break). The notification is
informational when auto-start has already moved on, and a stale tap does nothing. The app plays one
calm built-in sound, with a mute. An optional ≤200-character focus intent offers prefix
autocomplete from a 20-entry recent-task history; entries can be removed one at a time, and chained
focuses inherit the intent. A passive, skippable one-line note is offered after each completed
focus. A session only discovered after sleep or quit gets no notification and no sound, but keeps
its note prompt. Declining notification permission costs nothing else.

**Why:** see [spec](docs/features/session-flow/spec.md) §1–§2. Key decisions:
[ADR-0001](docs/features/session-flow/adr/0001-coordinator-owned-state-change-dispatcher.md)
(the persistence coordinator fans live transitions out to the notifier and the sound player, only
after the write lands, never for a reconcile),
[ADR-0002](docs/features/session-flow/adr/0002-single-session-enrichment-storing-port.md) (one
`FocusData` port for note, history and mute, with notes in their own table so a re-reconcile can't
lose them),
[ADR-0003](docs/features/session-flow/adr/0003-app-layer-protocols-for-notification-sound.md)
(notification and sound as app-layer protocols, not engine ports).

### Added
- `App/FocusBar/Notifications/NotificationManager`, `Sound/SoundPlayer`, `Popover/NotePromptModel`
  + `NotePromptView`, recent-task autocomplete in `FocusPickerView`, and a "Notifications & Sound"
  Settings section with a mute toggle and the Recent tasks list.
- `FocusData` `SchemaV3`: `StoredSessionNote`, `StoredRecentTask`,
  `StoredNotificationSoundPreference`; `SessionEnrichmentStoring` / `SessionEnrichmentStore`.
- `FocusCore`: `SessionStoring.updateSessionTitle(_:for:)` (required, no default) and
  `PendingNotice.enrichmentWriteFailure`. The engine API is unchanged.
- `make test-app` fails a run whose test host crashed and restarted (`scripts/check-test-run.sh`),
  also wired into CI.
- 3 ADRs; 667 tests (89 `FocusCore`, 63 `FocusData`, 515 app), 21 review rounds.

### Migration Notes
- `SchemaV2` → `SchemaV3` is a purely additive lightweight stage. It runs automatically on first
  launch after upgrade and touches no existing row. SwiftData cannot downgrade: once a store has
  opened at `SchemaV3`, a build without it fails to open that store (see
  `docs/features/session-flow/migrations/01_add_sessionenrichment.down.md`).

## [v0.3.0] — 2026-08-30 — "Settings presets"

FocusBar's rhythm stops being hardcoded: the Month 3 roadmap milestone. Spec at
`docs/features/settings-presets/`, full changelog at
`docs/features/settings-presets/changelog.md`.

**What:** three named rhythm presets (Deep Work default, Classic, Sprint) plus durable, tunable
rhythm settings and two independent behaviour toggles, edited in the app's first real window. A
change never alters a segment already running — it takes effect at the next segment (auto-start
sooner, at the next boundary) — and the app states that timing rather than leaving it silent. A
pre-start duration override applies to one focus only. Invalid input is refused inline naming the
rule violated; a corrupted stored field falls back to Deep Work's default independently of its
siblings; a settings-write failure and a history-open failure are reported with distinct messages
that can never be mistaken for each other.

**Why:** Month 2 made sessions durable; settings were the last piece of state that still evaporated
on quit. See [spec](docs/features/settings-presets/spec.md) §1–§2. Key decisions:
[ADR-0001](docs/features/settings-presets/adr/0001-host-swiftui-content-in-nswindow.md) (SwiftUI
content hosted in a plain `NSWindow`, reusing the popover's hosting pattern),
[ADR-0002](docs/features/settings-presets/adr/0002-extend-session-persistence-coordinator-for-settings.md)
(settings writes extend the existing `SessionPersistenceCoordinator` with their own failure counter),
[ADR-0003](docs/features/settings-presets/adr/0003-typed-columns-for-stored-settings.md) (typed
columns, not a JSON blob, for per-field fallback).

### Added
- `App/FocusBar/Settings/`: `SettingsWindowController` (AppKit `NSWindow` hosting SwiftUI, single
  instance, keyboard focus, commit-on-close), `SettingsView`, `SettingsController`,
  `RhythmValidation.swift` (inline validation + crash-safety ceilings), `Presets.swift` (the three
  named rhythms).
- `FocusData` `SchemaV2`: `StoredSettings` (typed columns), the store's first-ever schema migration
  (`docs/features/settings-presets/migrations/01_add_storedsettings`).
- `SessionPersistenceCoordinator` extended with an independent settings-write failure counter (AC-10)
  and a distinct history-cannot-open notice (AC-11).
- 3 ADRs; 480 tests total across the branch (89 `FocusCore`, 40 `FocusData`, 351 app-level), 17 review
  rounds against three reviewer lenses.

### Fixed
- N/A — first ship of this feature.

### Migration Notes
- `SchemaV1` → `SchemaV2` runs automatically on first launch after upgrade via
  `SessionSchemaMigrationPlan.stages` — no manual step. Reverts cleanly, touching none of `SchemaV1`'s
  existing data.

### Deployment Notes
- Runnable app. Verify: `make vet && make test` (green — packages + app bundle, 480 tests). The app
  was built signed + sandboxed via `make run` and confirmed as a live, quittable process in this
  session; full interactive AC walkthroughs (clicking presets, editing fields, relaunching) were
  deferred — this session has no Accessibility/UI-scripting permission for `osascript`/System Events,
  which only the user can grant. All spec ACs are covered by the 480 automated tests.

### Rollback Plan
- Revert the branch. `SchemaV2`'s migration is additive; rolling back leaves `SchemaV1` (live
  snapshot, session history) untouched.

**Acceptance criteria delivered:** AC-01, AC-01b, AC-02, AC-03, AC-04, AC-04b, AC-05, AC-06, AC-07,
AC-08, AC-09, AC-10, AC-11, AC-12.

## [v0.2.0] — 2026-08-09 — "Session persistence"

FocusBar stops being amnesiac: the trust gate (roadmap Month 2, N1 — "never lose a session"). Spec
at `docs/features/session-persistence/`, full changelog at
`docs/features/session-persistence/changelog.md`.

**What:** a running or paused session survives quit, crash, and sleep/wake, restored via the frozen
`timer-core` engine's `reconcile`; every completed focus is appended exactly once to a durable,
indefinitely-retained history. Unreadable snapshots, damaged history records, and persistently
failing writes surface as plain, dismissable notices rather than silent loss.

### Added
- `FocusData` SwiftPM package: SwiftData `SchemaV1` (`StoredLiveSnapshot`, `StoredFocusSession`),
  `SessionStore` (atomic upsert + append, damaged-record isolation, notice-flag round-trip).
- App-lifecycle wiring: launch/terminate/sleep/wake hooks, a write-detecting persistence coordinator
  (0 writes/tick, ≤1 per real transition), and the four Engineer-facing notices (AC-01, AC-05,
  AC-05b, AC-10).
- 5 ADRs (App Sandbox first, one transactional store, `FocusData` package boundary,
  case-comparison write detection, notices ride the state write); App Sandbox entitlement live from
  this feature onward.
- 86 + 24 `FocusCore`/`FocusData` unit/integration tests, 153 app-level tests across the full
  restore-matrix (every `TimerState` × expired/not × clock-forward/backward × long-sleep) and
  crash-injection set.

### Fixed
- N/A — first ship of this feature.

### Migration Notes
- None to run — `SchemaV1` creates its tables on first launch; there is no prior schema.

### Deployment Notes
- Runnable app, unchanged entrypoint. Verify: `make vet && make test`; a signed, sandboxed build
  confirms AC-08 (`reports/part2/ac-08-sandbox-container-evidence.md`).

### Rollback Plan
- Revert the branch. The store is additive and lives only in the per-device App Sandbox container —
  no shared or server-side state to unwind.

**Acceptance criteria delivered:** AC-01, AC-02, AC-03, AC-04, AC-05, AC-05b, AC-06, AC-06b, AC-07,
AC-08, AC-09, AC-09b, AC-10.

## [v0.1.0] — 2026-07-06 — "Menu-bar MVP"

The first runnable, clickable FocusBar: a menu-bar surface over the frozen `timer-core` engine, drivable by hand through a full `focus → overtime → break → next` loop. Spec at `docs/features/menu-bar-mvp/`.

**What:** a macOS menu-bar agent (no Dock icon) that renders the current timer state as an always-visible title (per-state glyph + `mm:ss`, overtime as a distinct signed `+mm:ss`) and exposes, in a left-click popover, exactly the commands valid in the current state plus an ephemeral focus-duration picker (quick-picks + custom minutes).

**Why:** the engine was headless and unusable — this is the MVP gate (roadmap Month 1). See [spec](docs/features/menu-bar-mvp/spec.md) §1–§2. Key decisions: [ADR-0001](docs/features/menu-bar-mvp/adr/0001-observable-session-controller.md) (`@Observable` `SessionController` seam), [ADR-0002](docs/features/menu-bar-mvp/adr/0002-async-task-tick-loop.md) (async-`Task` tick loop, cancelled in non-counting states — 0 idle wakeups), [ADR-0003](docs/features/menu-bar-mvp/adr/0003-nsstatusitem-popover-menu-bar.md) (`NSStatusItem` + popover).

**How to use:** launch FocusBar → click the menu-bar item → pick a focus length (quick-pick or custom minutes) → Start; drive pause/resume/end-early/finish/convert/start-next from the popover as the session advances.

### Added
- `App/FocusBar` menu-bar target (XcodeGen `project.yml`): composition root, `MenuBarController` (`NSStatusItem` + popover), `TitleFormatter` (unbounded `mm:ss`, signed `+mm:ss` overtime), `SessionController` (observable engine wrapper + async tick loop), `FocusPickerView` (AC-03 input guard), `ControlsView`/`PopoverView` (state-valid controls).
- App-layer test suites (unit + in-process integration via an injected `Clock`, real engine — no mocks): 45 tests across the state→action map, title formatting, tick-loop cadence/quiescence, full loop-closure, and the `perform` dispatch seam.

### Fixed
- Focus-duration validator rejects non-finite input (`inf`/`1e400`) instead of trapping in `Duration.seconds` (spec §6.1 robustness).
- Quick-pick start clears any stale AC-03 validation error before starting.

### Migration Notes
- None — session state is in memory only (durability is Month 2, N1).

### Deployment Notes
- Runnable app. Verify: `xcodebuild test -project FocusBar.xcodeproj -scheme FocusBar -destination 'platform=macOS'`; launch `FocusBar.app` and drive the loop from the menu bar.

### Rollback Plan
- N/A — no persisted state, no migration; revert the PR to remove the app target.

**Acceptance criteria delivered:** AC-01 (start focus), AC-02 (overtime visible), AC-03 (invalid-input guard), AC-04 (state-validity controls), AC-05 (truthful ≤1 s display), AC-06 (engine dependency + host cadence, 0 idle wakeups), AC-07 (by-hand loop traversal).

## [v0.0.1] — 2026-07-05 — "Timer Core & Project Foundation"

Foundation milestone: a tested headless engine + project substrate, not yet an installable app (see `reports/part1/`).

### Added
- `timer-core` headless engine (`FocusCore`): state machine (`idle`/`focus`/`overtime`/`breakRunning`/`paused`/`awaitingNext`), overtime-as-state, pause/resume, cycle sequencing, early-end/finish/convert, deterministic `reconcile(snapshot, now)`, snapshot emit.
- 82 tests / 209 assertions (transition-safety, duration-integrity fuzz, ≥12 reconcile scenarios).
- SDD artifacts for `timer-core` (spec, SAD, sequences, data-model, 5 ADRs, public-API contract, test-plan, tasks).
- Project foundation: 4 stack ADRs, architecture map, `focusbar_v1_plan.md`, SPM package + Swift Testing wiring.
- 12-month roadmap (`ROADMAP.md`) + monthly report system (`reports/`, `scripts/reports/`, PR template, deployment runbook).
- `menu-bar-mvp` spec (next increment).

### Fixed
- Title preserved through `reconcile`; deterministic reconcile session id.

### Migration Notes
- None — no datastore yet. SwiftData `VersionedSchema` (`SchemaV1`) convention fixed for Month 2.

### Deployment Notes
- Not deployable (no app bundle). Verify: `cd Packages/FocusCore && swift test`.

### Rollback Plan
- N/A — nothing deployed.

<!--
Per release, add a section:

## [vX.Y.Z] — YYYY-MM-DD
### Added
### Changed
### Fixed
### Removed
### Migration Notes
### Deployment Notes
### Rollback Plan
-->
