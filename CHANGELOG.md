# Changelog

All notable changes to FocusBar are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versioning follows [SemVer](https://semver.org/).

## [Unreleased]

- Next: `v0.1.0` — menu-bar MVP (first runnable app). Spec at `docs/features/menu-bar-mvp/`.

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
