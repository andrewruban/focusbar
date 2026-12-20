# Changelog — today-worklog

## today-worklog — a Today side in the popover and "Copy as Markdown" (Month 5)

**What:** the popover gains a **Timer | Today** switch and always opens on Timer. Today shows the
current calendar day in the Mac's time zone: focus time, sessions, pomodoros and overtime, then one
line per completed focus — the time it was recorded, its length, any overtime, its task name (or
"Untitled") and its note. The view follows the store while it is open (a finished focus, a saved
note, a changed setting) and moves to the new day at local midnight. **Copy as Markdown** reads the
day again at the moment of the click and puts it on the clipboard in one fixed grammar that does
not depend on the Mac's language or region; text the Engineer typed is escaped so that it renders
as typed, and a plain web address is written as an angle-bracket link. A new setting, **Settings →
Worklog → Count overtime as focus time** (on by default), changes how the focus total is added up
and nothing that is stored. When the day's record may be missing something — a damaged row, a
store that could not be opened, a completed focus whose record failed to save — Today and the
copied text say "Today's figures may be incomplete."; when the day or the setting cannot be read at
all, Today says so and shows no figures. Switching sides never touches a running session.

**Why:** the Month 5 roadmap milestone — turn recorded sessions into a lightweight worklog
([spec](./spec.md) §1–§2). Key decisions:
[ADR-0001](./adr/0001-read-the-day-through-a-dedicated-worklog-reading-port.md) reads the day
through a new `WorklogReading` port in `FocusData`, leaving the frozen `SessionStoring` contract
and `FocusCore` untouched.
[ADR-0002](./adr/0002-let-the-coordinator-read-the-day-and-judge-its-completeness.md) keeps
`SessionPersistenceCoordinator` the only path to the store for reads too, and makes it — not the
dismissible banner — the judge of whether the day is complete.
[ADR-0003](./adr/0003-publish-a-store-revision-counter-for-live-refresh.md) has the coordinator
publish a revision counter that the Today model follows.
[ADR-0004](./adr/0004-store-the-overtime-preference-as-a-schemav4-row.md) stores the setting as a
`SchemaV4` row behind its own `WorklogPreferenceStoring` port.
[ADR-0005](./adr/0005-keep-aggregation-and-formatting-as-pure-app-layer-types.md) keeps aggregation
and formatting as pure app-layer types, and
[ADR-0006](./adr/0006-fix-the-worklog-as-a-locale-independent-escaped-markdown-grammar.md) fixes
the worklog's grammar and escaping (see its "As built" section: the escaping rules changed in
review).

**How to use:** [`docs/user-guide/worklog.md`](../../user-guide/worklog.md).

**Operational notes:**
- Migration: `SchemaV3` → `SchemaV4` (staged at
  [migrations/01_add_worklogpreference](./migrations/01_add_worklogpreference.up.swift)) adds one
  entity, `StoredWorklogPreference`. It is an additive `.lightweight` stage in
  `SessionSchemaMigrationPlan` and runs automatically on the first launch after upgrade. No existing
  row is touched (`SchemaV4Tests`, "a SchemaV3 store reopens at SchemaV4 with every pre-existing row
  unchanged").
- Entitlements / config: no new App Sandbox entitlement, no network, no feature flag.
- Rollback: SwiftData cannot downgrade a store
  ([01_add_worklogpreference.down.md](./migrations/01_add_worklogpreference.down.md)). Once a
  `SchemaV4` build has opened a store, a build whose plan stops at `SchemaV3` fails to open it; a
  pull-back must keep `SchemaV4` in the plan and leave the entity in place, unread.

**Acceptance criteria delivered:** AC-01 through AC-18 and AC-03b (19 in all), each traced to code
and a test in [the review record](./_review/review-2026-12-17.md).

**Cut from the roadmap's Month 5 list:** break figures ("breaks taken, skipped breaks"). The store
keeps no break records; spec §3 defers them.

**Decisions taken by the author, not by the owner** (under the owner's standing instruction to take
the recommended option; each is recorded in spec §1 or §8 and can be reopened):
- overtime inflated by a sleeping Mac is reported as stored and counts towards the focus total when
  the setting is on (spec §8, first item);
- no index on the recording time (0.98 ms p95 measured for the day fetch);
- the copied text is not marked for clipboard-history tools;
- a plain web address is written as `<address>`, so the raw text gains two brackets (review);
- an overtime setting that cannot be read gives the could-not-load state, not the default (review).

**First run of the real app (2026-12-18, by the owner, a build of `cccc2a7`) found two defects.**
The Today side showed the figures for a day with one session and no line for that session: a shown
popover gives its content the smallest height it accepts, and the session list accepted none
([fix record](./_fixes/2026-12-18-session-list-collapsed.md)). And the app could not be quit from
its own interface — no control, and ⌘Q had no menu item to carry it; that one predates this feature
and is recorded under menu-bar-mvp
([fix record](../menu-bar-mvp/_fixes/2026-12-18-no-way-to-quit.md)). Both are fixed on this
branch. The owner's second run, of that fixed build, confirmed that the popover's quit control
quits the app, and showed a third defect: the settings window opened about a hundred points wide,
its labels gone ([fix record](../settings-presets/_fixes/2026-12-18-settings-window-collapsed.md))
— fixed too, together with a menu on the menu-bar item (right click: Open, Settings…, Quit) that
the owner asked for. The third run showed a fourth: the popover opened some 170 pt below the menu
bar whenever its content had become shorter while it was closed — visible in the first run's
screenshot too, so older than the day's fixes
([fix record](../menu-bar-mvp/_fixes/2026-12-18-popover-opens-below-menu-bar.md)). The fourth run
showed a fifth: the open popover stayed up when the owner clicked anywhere outside it
([fix record](../menu-bar-mvp/_fixes/2026-12-18-popover-stays-open-on-outside-click.md)). The gate
after all of it is 89 + 83 + 798 (797 passed, 1 skipped).

Seen in the first run, from the owner's screenshot: the store opened under the new schema, the
Timer | Today switch, the three figures with the overtime qualifier, the note prompt staying above
the switch on the Today side, the copy control and the footer. Seen in the second: the Timer side
with a running focus and the footer's two controls. Seen in the fourth: the popover directly under
the menu-bar item, with the restore notice and the note prompt both above the switch; and **Copy
as Markdown wrote the day's worklog to the clipboard** — the owner pasted it back: the heading
with the date, the three summary lines, four sessions oldest first, one of them "Untitled".
**Not reported either way: the session lines on screen after their fix, the settings window after
its fix, the icon's menu, how the copied text renders in a Markdown renderer.** The build with the
outside-click fix was run next: **after that fifth run the owner reported that everything seemed
to work**, without going through the list. The feature was merged via PR #10 and tagged `v0.5.0`
on that report. Beyond it,
nothing else on the list below has been reported. The paragraph that follows is the state before
those runs and is kept as written.

**Verified against the real app:** **nothing.** FocusBar was not launched for this feature. The
build would migrate the owner's real store in the sandbox container to schema v4, which a build
from `main` cannot then open, so the run was left to the owner. Not observed in a running app: the
switch and the Today side in a real popover, the popover's height when the side changes (`sad.md`
§11 names it as a risk), the reload after a real close and reopen, the settings toggle, the real
clipboard write, the migration of an existing store, and how the copied text renders in a Markdown
renderer.

**Covered by tests** (`make vet && make test`, exit 0: FocusCore 89, FocusData 83, app bundle 778
tests — 777 passed, 1 skip that predates this feature): every acceptance criterion, including flows
driven through the launch wiring with real clicks on the hosted copy control and segmented switch
(`TodayWorklogFlowTests`), against a pasteboard double.

**CI** (PR #10, `macos-26` runner, macOS 26.7.3, Xcode 26.6). The first run, 50261770897, failed
one test of 778: `wiredSettingsWindowReadsTheRealEnrichmentStore` expected three checkboxes in the
launch-wired settings window, and this feature had added a fourth. The local gate could not show
it — the development machine does not render a checkbox `Toggle` as an `NSButton`, so the count
there is the same before and after. Fixed in `2d67e7b` (a test count and its doc; no production
change); run 50263831840 passed all 778 with none skipped. That fix was verified by CI only.
A later run on a docs-only commit, 50265109429, failed a different test once:
`TodayViewTests.clickDrivesTheConfirmation` fired the test's sleeper double before the model had
parked its wait, so nothing was resumed and the confirmation never expired. A race in the test, not
in the product — reproduced on the development machine by delaying the model's wait by 300 ms,
which fails the old test with the same message and passes the corrected one. That test and one
other with the same race (`TodayModelCopyTests.onlyCopyWritesToThePasteboard`) now wait for the
parked wait before firing.

**Measured** by `TodayWorklogBudgetTests` on an on-disk store of 1 500 sessions with 50 today. Spec
§6 closes these rows on the CI runner, and run 50263831840 closes them: Today ready p95 3.35 ms and
copy p95 3.60 ms against 100 ms; setting write p95 0.89 ms against 50 ms. On the developer machine
(Apple M4 Pro, macOS 27.2.1, debug build) the same rows measured 2.27 ms, 2.11 ms and 0.58 ms.
Drawing time and the real clipboard write are not in any of those figures.

**Known limits, carried as debt** (spec §8 / `sad.md` §11):
- A completed focus whose record failed to save is remembered in memory only; after a relaunch the
  day reads as complete although that session is missing (pinned by
  `relaunchForgetsTheUnsavedCompletion`).
- A session that finishes while the Mac sleeps or the app is closed is dated when it is recorded.
- Headless tests cannot read drawn SwiftUI text, click the settings checkbox, or show a real
  popover; those are asserted through the functions and hooks behind them.
- Spec §7's KPIs need a 14-day dogfood log.
