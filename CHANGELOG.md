# Changelog

All notable changes to FocusBar are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versioning follows [SemVer](https://semver.org/).

## [Unreleased]

- Next: `v0.2.0` — persistence & restore (trust gate, N1). Spec forthcoming under `docs/features/`.

## [v0.1.0] — 2026-07-06 — "Menu-bar MVP" (pending tag)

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

Foundation milestone: a tested headless engine + project substrate, not yet an installable app (see `reports/2026-07/`).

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
