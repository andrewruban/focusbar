# Project Development Roadmap

> **App:** FocusBar — a native macOS menu-bar focus/pomodoro timer for engineers.
> **Cadence:** one tagged, runnable release every month (Approach B — thin vertical slices).
> **Primary goal:** a verifiable ≥15-page monthly technical report backed by real code, git diffs, PRs, tests, and release artifacts. No invented changes.
> **Window:** Month 1 = `2026-07` … Month 12 = `2027-06`.

---

## Assumptions

- The headless engine **`timer-core` is already built and tested** (`Packages/FocusCore`): state machine, overtime, pause/resume, cycle sequencing, deterministic `reconcile`, snapshot emit, 5 ADRs, TDD suites. Month 1 therefore starts at the **menu-bar app**, not a from-scratch scaffold.
- Source of truth for product scope is **`focusbar_v1_plan.md`** (F1–F16, S1, Pro layer) and the SDD artifacts under `docs/features/`.
- Solo/small-team pace; each month is scoped to yield **enough real, verifiable work for a ≥15-page report**.
- Evidence is **textual and reproducible** — git diffs, commit ranges, merged PRs, `swift test` output, coverage, notarization/CI logs. **Screenshots are not required.**
- The app is **local-first, offline, sandboxed** (no backend, no containers, no network — v1 plan §9, N4). "Deployment" = code-sign + notarize + DMG / Mac App Store.
- One-time **Pro unlock** (StoreKit 2) is scaffolded in the v1.x window; no subscriptions, no accounts.

## Product Scope

FocusBar makes the deep-work loop reliable and truthful:

```
Choose focus → Start (menu bar) → Stay visible → Continue in flow (overtime) → Capture one-line result → Review today's worklog
```

The **signature differentiator** is overtime: the timer keeps counting past zero and records **planned vs. actual vs. overtime** as separate values. The 12-month arc: **MVP → trust (persistence/restore) → daily loop (presets, notifications, worklog) → v1 launch → widget → Pro depth → hardening**.

## Repository Structure

macOS-native adaptation (no `frontend/`, `backend/`, `docker-compose.yml`, `.env.example` — this app has no server, containers, or network).

```text
focusbar/
  App/
    FocusBar/                 # thin @main SwiftUI target: MenuBarExtra, controllers, views, assets
  Packages/
    FocusCore/                # headless engine — EXISTS (Engine/ Model/ Ports/ + Tests)
  project.yml                 # XcodeGen — how the app is assembled (ADR-0004)
  docs/
    architecture/             # module map / C4, engine↔app boundary
    adr/                      # global stack ADRs (0001–0004) — EXISTS
    features/                 # SDD per-feature (timer-core) — EXISTS
    deployment/               # signing, notarization, DMG/Sparkle, App Store submission runbook
    user-guide/
    troubleshooting/
  reports/
    partN/                    # exports/full-report.md + 15-patch.md + diffs/code.diff — EXISTS (part1-3), shape superseded, see below
  scripts/
    dev/                      # run / build / format helpers (wraps Makefile)
    release/                  # build-sign-notarize-dmg, appcast
    reports/                  # create-part-report.sh, collect-evidence.sh
  CHANGELOG.md   ROADMAP.md   README.md   Makefile(EXISTS)   .gitignore(EXISTS)
```

## Reports Structure

Each month lives under `reports/YYYY-MM/`. The numbered files structurally guarantee ~15 A4 pages when filled.

```text
reports/YYYY-MM/
  00-executive-summary.md
  01-product-goal.md
  02-feature-overview.md
  03-core-changes.md            # FocusCore / engine changes  (was "backend")
  04-app-changes.md             # SwiftUI app / menu bar / UI  (was "frontend")
  05-persistence-changes.md     # SwiftData model + migrations (was "database")
  06-devops-infrastructure.md   # XcodeGen, GitHub Actions, signing, notarization
  07-testing-qa.md
  08-security-reliability.md
  09-code-changes.md            # annotated git-diff walkthrough (was "screenshots")
  10-technical-decisions.md     # ADR-style
  11-known-issues.md
  12-next-month-roadmap.md
  13-release-notes.md
  14-evidence-index.md
  15-patch.md                   # the month's full code changes as one embedded git diff
  work-log.md
  diffs/                        # generated .diff / .patch per feature or PR  (replaces screenshots/)
  test-results/
  deployment-logs/
  diagrams/
  exports/                      # optional PDF/DOCX
```

---

## 12-Month Roadmap

| Mo | YYYY-MM | Version | Theme |
|----|---------|---------|-------|
| 1 | 2026-07 | `v0.1.0` | Menu-bar MVP |
| 2 | 2026-08 | `v0.2.0` | Persistence & restore (trust gate, N1) |
| 3 | 2026-09 | `v0.3.0` | Presets, intervals, focus intent |
| 4 | 2026-10 | `v0.4.0` | Notifications, sound, session flow |
| 5 | 2026-11 | `v0.5.0` | Today view & worklog |
| 6 | 2026-12 | `v1.0.0` | 🚀 Launch (onboarding, hotkeys, notarize, App Store) |
| 7 | 2027-01 | `v1.1.0` | Floating widget (S1) |
| 8 | 2027-02 | `v1.2.0` | Pro scaffolding + analytics |
| 9 | 2027-03 | `v1.3.0` | Breakdowns + CSV export |
| 10 | 2027-04 | `v1.4.0` | Preset/sequence builder + Recovery |
| 11 | 2027-05 | `v1.5.0` | Reliability & accessibility hardening |
| 12 | 2027-06 | `v1.6.0` | Focus/DnD sync *or* streaks + year-1 retrospective |

Legend for per-month blocks: **Core** = `FocusCore` engine; **App** = SwiftUI/AppKit menu-bar target; **Persistence** = SwiftData.

---

### Month 1 — `v0.1.0` — Menu-bar MVP

- **Status:** ✅ shipped — PR #1 merged, `v0.1.0` tagged & pushed, report consolidated at `reports/part1/exports/full-report.md`. `App/FocusBar` target, 45 app tests, full loop drivable. See `docs/features/menu-bar-mvp/` + `CHANGELOG.md`.
- **Goal:** turn the finished engine into a clickable menu-bar app that runs a full focus→overtime session by hand.
- **Product scope:** menu-bar timer + popover controls. No persistence, presets, or notifications yet.
- **Features:** (1) XcodeGen `project.yml` + `App/FocusBar` target; (2) `MenuBarExtra` status item; (3) host loop (`DispatchSourceTimer` → `engine.tick(now)` @ 1 s); (4) popover Start/Pause/Resume/Reset; (5) menu-bar title formatting per state; (6) distinct overtime indicator `+mm:ss`; (7) invalid-duration guard surfaced in UI (AC-07).
- **Core:** none (engine frozen); consume its public API only.
- **App:** menu-bar controller, popover view, title formatter, view-model bridging engine snapshot → SwiftUI.
- **Persistence:** none (in-memory).
- **DevOps:** XcodeGen setup, `make run`, dev-signed DMG via `scripts/release/`, GitHub Actions build+test.
- **Tests:** host-loop cadence test (injected `Clock`), title-formatter tests, view-model state-mapping tests.
- **Docs:** `docs/architecture/menu-bar-app.md`, update README with build/run.
- **Required report files:** all of `reports/2026-07/` (00–14 + work-log).
- **Evidence to collect:** commit range, merged PR(s), `diffs/app.diff`, `swift test` output, DMG build log, `v0.1.0` tag.
- **Expected report volume:** ✅ ≥15pp — new target + host loop + UI + tests + architecture doc is ample.

### Month 2 — `v0.2.0` — Persistence & restore (trust gate)

- **Goal:** never lose a session (N1). Kill/relaunch and sleep/wake restore the correct state.
- **Product scope:** durable live-session state + completed-session storage.
- **Features:** `SessionStore` (SwiftData) for completed sessions; live-snapshot persistence on every transition; restore-on-launch calling `engine.reconcile(snapshot, now)`; sleep/wake observer; atomic writes.
- **Core:** none (reconcile already exists) — wire it to real persisted snapshots.
- **App:** app-lifecycle hooks (launch/terminate/sleep/wake), restore banner.
- **Persistence:** SwiftData models for `FocusSession` + live snapshot; migration v1; seed none.
- **DevOps:** CI job runs restore-scenario suite.
- **Tests:** restore matrix (idle/focus/overtime/paused/break/awaitingNext × expired/not), clock-backward, long-sleep; relaunch integration test.
- **Docs:** `docs/features/session-persistence/` (SDD), ERD in `diagrams/`.
- **Required report files:** full `reports/part2/` (§4/§8 carry the persistence-change and security/sandbox material this line originally split into separate numbered files — see `docs/conventions/part-reports.md`'s "Note on history" for why those never shipped as separate files).
- **Evidence:** migration files, restore-matrix test report, `diffs/persistence.diff`, relaunch demo log, `v0.2.0` tag.
- **Expected report volume:** ✅ ≥15pp.

### Month 3 — `v0.3.0` — Presets & durable settings

> **Scope narrowed 2026-08-15** (during `specify`): focus intent + recent-tasks autocomplete moved to
> Month 4. It is a second data entity with its own history-capping rule — effectively a second feature
> — and it pairs naturally with Month 4's post-session note, which is also per-session text. Month 2
> shipped one new store and took 22 review rounds; this month deliberately carries one.

- **Goal:** the configurable daily loop.
- **Features:** 3 presets (Deep Work 50/10/30 threshold 3 — default; Classic 25/5/15 threshold 4; Sprint 15/3/15 threshold 4); one-shot per-session duration override; `SettingsStore`. Presets are immutable four-number templates; editing puts the user in a derived `Custom` state. Overtime + auto-start are independent toggles that survive a preset switch.
- **Core:** none — the frozen contract's `AppSettings` / `updateSettings` already exist; wire them (nothing calls `updateSettings` today).
- **App:** separate settings window (⌘,) — the app's first real window — plus preset picker.
- **Persistence:** `AppSettings` (SwiftData); migration v2 — the store's first-ever schema change.
- **Tests:** settings persistence + next-segment application, preset→duration mapping, one-shot override never latching into later segments, migration on a seeded ≥1000-record store.
- **Docs:** `user-guide/presets.md`, `docs/features/settings-presets/`.
- **Evidence:** `diffs/settings.diff`, settings tests, `v0.3.0` tag.
- **Expected report volume:** ✅ ≥15pp.

### Month 4 — additionally carried in from Month 3

- **Focus intent** (F5 / R11): optional single-line task name before start, with autocomplete from a capped local history of recent tasks — pairs with the post-session note already scheduled below.

### Month 4 — `v0.4.0` — Notifications, sound, session flow

- **Status:** ✅ merged: PR #6 merged at `52f8a8b` (2026-09-27), review PASS at round 21, AC-03/05/07/11/12 run against the real app. `v0.4.0` tagged at `c0d3a67` (2026-09-27), without the spec §7 14-day dogfood window: its KPIs are now checked after release. Includes the focus-intent scope carried in from Month 3. See `docs/features/session-flow/` + `docs/features/session-flow/changelog.md`; report `reports/part8/`.
- **Goal:** the timer talks to you and closes the loop.
- **Features:** actionable `UNUserNotification`s (Start Break / Continue Focus / Start Next / Finish) matched to state; calm session/break sounds + global mute; post-session one-line note prompt (skippable).
- **App:** `NotificationManager`, sound player, note-capture sheet.
- **Persistence:** note attached to `FocusSession`; migration v3.
- **Tests:** notification-action → engine-command mapping, mute honored, note attach.
- **Docs:** `user-guide/notifications.md`, `troubleshooting/notifications.md`.
- **Evidence:** `diffs/notifications.diff`, UN tests, System Sounds — no licenses required, `v0.4.0` tag.
- **Expected report volume:** ✅ ≥15pp.

### Month 5 — `v0.5.0` — Today view & worklog

- **Status:** ✅ merged via PR #10 (2026-12-18) and tagged `v0.5.0` on its merge commit. Review
  PASS after three rounds (`docs/features/today-worklog/_review/review-2026-12-17.md`); gate green
  at 89 + 83 + 798 tests; the three spec §6 budgets are closed on the CI runner. **Five runs as a
  real app by the owner on 2026-12-18 found five defects** (no session lines in the popover; no
  way to quit; the settings window collapsed to a strip; the popover opening well below the menu
  bar; the popover staying open after a click outside) — **all fixed before the merge**; after the
  fifth run the owner reported that everything seemed to work, not item by item. Tagged without
  the spec §7 14-day dogfood window: its KPIs are unmeasured. The five fixes are
  `reports/part12/`;
  changelog at `docs/features/today-worklog/changelog.md`, report at `reports/part10/`
  (the gate repair that preceded it is `reports/part9/`; a test-race fix found by CI after it is
  `reports/part11/`). Built
  as a **Timer | Today** switch in the popover (not a tab bar), aggregation in the app layer
  (`WorklogAggregator`, no `StatsService`), reads through a dedicated `WorklogReading` port, and
  one new stored preference (schema v4) for overtime-as-focus. **Breaks are not part of the v0.5.0
  worklog** — the store keeps no break records; the "breaks" figure listed under Features below was
  cut in the spec. See `docs/features/today-worklog/`.
- **Patch release `v0.5.1`** (2026-12-19): four debts carried in the part reports, cleared — a note
  being saved at quit is waited for; the store open at launch is bounded at 10 s; the note prompt
  reads note status in one call per popover open; a failed task name is retried — and the app's
  version string corrected. No feature, no schema change; not seen in the running app, no
  independent review. Reports `reports/part13/` and `reports/part14/`; `CHANGELOG.md` `[v0.5.1]`.
- **Goal:** turn sessions into a lightweight worklog.
- **Features:** `StatsService` today aggregation (focus time, sessions, pomodoros, breaks, overtime); Today view; "Copy today as Markdown" (stable, human-readable).
- **App:** Today popover tab, copy button.
- **Persistence:** read-side queries over `FocusSession`.
- **Tests:** aggregation correctness (incl. overtime-as-focus setting), Markdown format snapshot.
- **Docs:** `user-guide/worklog.md`.
- **Evidence:** `diffs/stats.diff`, sample worklog export in `exports/`, tests, `v0.5.0` tag.
- **Expected report volume:** ✅ ≥15pp.

### Month 6 — `v1.0.0` — 🚀 Launch

- **Goal:** ship a complete, notarized v1 (free core loop) to the Mac App Store / public DMG.
- **Features:** first-run onboarding (pick preset + toggles); global hotkeys (start/pause-resume/finish, no remap UI); launch-at-login (`SMAppService`); App Sandbox; "reset local data"; menu-bar format options.
- **App:** onboarding screen, `HotkeyManager`, complete Settings.
- **DevOps:** code-sign, **notarization**, DMG + appcast, App Store Connect submission, GitHub Actions release pipeline.
- **Tests:** onboarding-once invariant, hotkey register/release, smoke tests on clean account.
- **Docs:** `docs/deployment/` full runbook, `user-guide/` complete, privacy policy + support URL.
- **Evidence:** notarization log, submission record, release pipeline log, `diffs/launch.diff`, `v1.0.0` tag.
- **Expected report volume:** ✅ ≥15pp (largest month — launch + packaging + docs).
- **Status (2026-12-20):** split into four slices, shipped in order — `app-chrome-settings`
  (launch at login, Dock icon, menu-bar format, reset local data) reviewed (two rounds, PASS),
  merged via PR #17 at `59836da` and tagged **`v0.6.0`** on the merge commit of its release PR; not
  yet run as a real app. `v0.6.0` is an interim tag, not the launch — the author's choice under the
  owner's standing instruction. Report `reports/part15/`; `CHANGELOG.md` `[v0.6.0]`.
  `global-hotkeys` (⌃⌥⌘P start/pause/resume, ⌃⌥⌘F twice to finish, no remapping UI, released at
  quit, no permission) has been reviewed in three rounds (PASS) and is shipped on
  `sdd/global-hotkeys` for its PR to `main`. It has not yet been run as a real app. Report
  `reports/part16/`; `CHANGELOG.md` `[Unreleased]`. `first-run-onboarding` (the welcome on a first
  launch: where FocusBar lives, preset, Dock icon, open at login, global shortcuts, notifications;
  never shown on an upgrade; back after a reset) has been reviewed in four rounds (PASS) and is
  shipped on `sdd/first-run-onboarding`, stacked on `sdd/global-hotkeys`, for its PR to `main`. It
  has not yet been run as a real app, and its clean-account checks
  (`docs/user-guide/first-launch.md`) have not been run. Report `reports/part17/`;
  `CHANGELOG.md` `[Unreleased]`. Release packaging (code-sign,
  notarization, App Store — needs the owner's Apple Developer account) has not started; `v1.0.0`
  waits for it.

### Month 7 — `v1.1.0` — Floating widget (S1)

- **Goal:** the always-visible differentiator.
- **Features:** always-on-top draggable `NSPanel`, compact/detailed modes, opacity, per-display remembered position, no focus-stealing.
- **App:** `FloatingWidgetController`, position persistence.
- **Tests:** position round-trip, mode switch, multi-display notes (manual matrix documented).
- **Evidence:** `diffs/widget.diff`, widget demo capture (optional), `v1.1.0` tag.
- **Expected report volume:** ✅ ≥15pp (fiddliest UI component — lots to document).

### Month 8 — `v1.2.0` — Pro scaffolding + analytics

- **Goal:** open the depth/paid layer.
- **Features:** StoreKit 2 one-time unlock + paywall; first paid feature: weekly/monthly analytics.
- **App:** paywall, analytics views; `ExportManager` groundwork.
- **Persistence:** aggregate queries over historical sessions.
- **Tests:** StoreKit sandbox purchase/restore, entitlement gating, analytics math.
- **Evidence:** sandbox receipts, `diffs/pro.diff`, analytics tests, `v1.2.0` tag.
- **Expected report volume:** ✅ ≥15pp.

### Month 9 — `v1.3.0` — Breakdowns + CSV export

- **Features:** task/project/tag breakdowns; date-range CSV export via `NSSavePanel` (sandbox-safe).
- **Tests:** grouping correctness, CSV schema stability, save-panel entitlement.
- **Evidence:** exported CSV samples in `exports/`, `diffs/export.diff`, `v1.3.0` tag.
- **Expected report volume:** ✅ ≥15pp.

### Month 10 — `v1.4.0` — Preset/sequence builder + Recovery

- **Features:** custom preset/sequence builder (deferred v1 feature); Recovery 20/10 preset.
- **Persistence:** user-defined presets; migration.
- **Tests:** builder validation, custom-preset persistence, sequence correctness in engine input.
- **Evidence:** `diffs/builder.diff`, tests, `v1.4.0` tag.
- **Expected report volume:** ✅ ≥15pp.

### Month 11 — `v1.5.0` — Reliability & accessibility hardening

- **Features:** expanded reconcile fuzzing, Instruments perf pass (idle CPU/memory), VoiceOver + full keyboard nav, opt-in crash reporting, localization scaffold.
- **Tests:** enlarged property/fuzz suite, a11y audit checklist, perf baselines.
- **Evidence:** Instruments captures, fuzz report, a11y audit, `diffs/hardening.diff`, `v1.5.0` tag.
- **Expected report volume:** ✅ ≥15pp (heavy on measurement artifacts).

### Month 12 — `v1.6.0` — Focus/DnD sync *or* streaks + year-1 retrospective

- **Features:** feasibility-gated macOS Focus/DnD sync **or** streaks/goals (choose by beta signal); plus a 1-year technical retrospective consolidating all reports.
- **Tests:** feature tests for the chosen path; regression pass across the year's suites.
- **Evidence:** `diffs/*.diff`, retrospective doc, `v1.6.0` tag.
- **Expected report volume:** ✅ ≥15pp (feature + retrospective).

---

## Month 1 Detailed Plan

| Week | Work | Verify |
|------|------|--------|
| **W1** | `project.yml` (XcodeGen), `App/FocusBar` `@main` + `MenuBarExtra`, link `FocusCore`, host loop (`DispatchSourceTimer` → `engine.tick(now)` @ 1 s) | app appears in menu bar, live-ticking time |
| **W2** | Popover: Start/Pause/Resume/Reset → engine commands; title formatting per state; overtime `+mm:ss` | `focus → overtime → reset` runs by hand from the menu bar |
| **W3** | idle/empty state, invalid-duration guard in UI (AC-07), host-loop tests via injected `Clock`, formatter tests | `swift test` green, no crashes, 1 s cadence asserted |
| **W4** | dev-sign + DMG, generate `diffs/`, fill `reports/2026-07/` (00–14 + work-log), `CHANGELOG.md`, release notes, tag `v0.1.0` | DMG runs on a clean account; report ≥15pp complete |

---

## Git Strategy

- **Branches:** `sdd/<feature>` (already in use), `feat/…`, `fix/…`, `docs/…`, `chore/…`, `release/vX.Y.Z`.
- **Commits:** Conventional Commits with scope — `type(scope): subject` (e.g. `feat(menu-bar): add popover controls`). Already the project's style.
- **PRs:** `.github/PULL_REQUEST_TEMPLATE.md` — summary · linked spec/AC/ADR · evidence checklist (tests, diff, tag).
- **Tags:** one annotated `vX.Y.Z` per month; `git tag -a vX.Y.Z -m "…"`.
- **Changelog:** root `CHANGELOG.md` in [Keep a Changelog](https://keepachangelog.com) format; SemVer.

Commit examples:
```text
feat(menu-bar): add popover with start/pause/resume controls
fix(host-loop): stop scheduling ticks while paused
docs(deployment): add notarization runbook
test(app): add title-formatter overtime cases
chore(ci): add build+test workflow
```

## Monthly Report Workflow

> **Superseded.** This section and the two below it (`Monthly Report Template`, `Shell Script:
> create-monthly-report.sh`) describe the original v1 plan's 15-numbered-file report shape, keyed
> to calendar month. Neither shipped that way: both the numbered-file split and the calendar-month
> keying were dropped before Part 1's report was written, and the script this section names was
> renamed and rewritten as part-numbered. The live convention is
> [`docs/conventions/part-reports.md`](docs/conventions/part-reports.md); the live script is
> `scripts/reports/create-part-report.sh`. Left here for the historical record of the original plan,
> not as current instructions — follow the convention doc, not this section.

1. `git log <last-tag>..HEAD --oneline` → commit list → `14-evidence-index.md`.
2. `gh pr list --state merged --search "merged:YYYY-MM"` → PR list.
3. Update `CHANGELOG.md` (Added / Changed / Fixed / Removed).
4. `git diff <last-tag>..HEAD -- <area> > reports/YYYY-MM/diffs/<area>.diff` for each area; annotate the notable hunks in `09-code-changes.md`.
5. `swift test --enable-code-coverage`; copy `.xcresult`/coverage → `test-results/`.
6. Save notarization + GitHub Actions logs → `deployment-logs/`.
7. Refresh `docs/architecture/` + `diagrams/`.
8. Fill `reports/YYYY-MM/*.md` (run `create-monthly-report.sh` first to scaffold).
9. Build + notarize DMG (`scripts/release/`), tag `vX.Y.Z`.
10. *(optional)* `pandoc reports/YYYY-MM/{00..14}-*.md -o exports/report.pdf`.

## Monthly Report Template

Every `reports/YYYY-MM/` is scaffolded by `scripts/reports/create-monthly-report.sh` with the 15 numbered files + `work-log.md`, each pre-seeded with a title header and a checklist. See that script (next section) for the seeded content of each file.

## Shell Script: create-monthly-report.sh

`./scripts/reports/create-monthly-report.sh 2026-07` creates the full `reports/2026-07/` tree (15 files + work-log + `diffs/ test-results/ deployment-logs/ diagrams/ exports/`) with each `.md` pre-seeded. Idempotent: never overwrites an existing file. Full source lives at `scripts/reports/create-monthly-report.sh`.

## Risks

| Risk | Mitigation |
|------|-----------|
| A month runs thin (< 15pp) | Pad only with legitimate work: more tests, diagrams, a11y, perf, docs — never invented changes. Structure floor already ~15pp. |
| Floating widget (M7) eats time | It's a stretch; slip it to a later month rather than shipping it broken. |
| Notarization/signing setup blocks M6 launch | Stand up signing + a dry-run notarize in M2–M3 CI, not at launch. |
| Persistence/restore bugs erode trust | M2 is a dedicated trust gate with a full restore matrix (N1). |
| Report becomes busywork | Generate evidence from git (`diffs/`, `git log`, coverage) so reports are a byproduct of real work, not a separate effort. |
| Pro layer distracts from free loop | Free daily loop is fully shipped by M6 before any paid feature (M8). |

## Recommendations

1. **Automate evidence collection** — add `scripts/reports/collect-evidence.sh` to run workflow steps 1–6 in one command.
2. **Tag every month even for internal builds** — a tag per month is the backbone of each report's traceability.
3. **Keep `timer-core` frozen** — treat the engine as a stable dependency; new behavior goes in new features, preserving its clean SDD record.
4. **Write reports incrementally via `work-log.md`** — fill the weekly log as you go so month-end assembly is collation, not recall.
5. **Stand up CI early (M1)** — build+test on every PR so `test-results/` and pipeline logs exist from month one.
