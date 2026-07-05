# Release Notes — v0.0.1

## Version

**v0.0.1 — "Timer Core & Project Foundation"** (internal / pre-release milestone)

> Note: this is a **foundation** release — a tested engine + project substrate, not an installable app. The first runnable build is `v0.1.0` (next month). Tagging `v0.0.1` marks the engine milestone for traceability.

## Release date

2026-07-05

## Added

- **`timer-core` engine** (`FocusCore`): headless state machine — `idle · focus · overtime · breakRunning · paused · awaitingNext`; overtime counts up past zero; pause/resume; cycle sequencing (short/long breaks, auto-start chaining); early-end / finish-overtime / convert-to-break; `cancel`.
- **Deterministic `reconcile(snapshot, now)`** — restore across relaunch + sleep/wake, validity gate, backward-clock clamp, emit-on-restore (N1).
- **Value types**: `TimerState`, `SegmentKind`, `FocusSession`, `AppSettings`, `Cycle`, `Snapshot`, `TimerError`, `Clock` port.
- **82 tests / 209 assertions** incl. transition-safety, duration-integrity fuzz, ≥12 reconcile scenarios.
- **SDD artifacts** for `timer-core` (spec, SAD, sequences, data-model, 5 ADRs, public-API contract, test-plan, tasks).
- **Project foundation**: 4 stack ADRs, architecture map, `focusbar_v1_plan.md`, SPM package + Swift Testing wiring.
- **Roadmap + report system**: `ROADMAP.md`, `CHANGELOG.md`, `create-monthly-report.sh`, PR template, deployment runbook stub.
- **`menu-bar-mvp` spec** (next increment; design-ready).

## Changed

- Nothing — first milestone.

## Fixed

- Pre-release review fixes folded in: title-on-restore preserved through `reconcile`; deterministic reconcile session id (`60eb5cf`).

## Removed

- Nothing.

## Migration notes

- None — no datastore, no persisted schema yet. The migration convention (SwiftData `VersionedSchema`, `SchemaV1`) is fixed for Month 2.

## Deployment notes

- Not deployable — no app bundle. Verify locally: `cd Packages/FocusCore && swift test`.

## Rollback plan

- N/A — nothing deployed. Git revert of the range `04fb57c..HEAD` would remove the milestone if ever needed.
