# DevOps / Infrastructure — 2026-07

> Milestone: v0.0.1 — "Timer Core & Project Foundation"

## Summary

Foundational tooling and process were established; a full release pipeline (signing, notarization, DMG) is **not yet wired** because there is no app bundle to sign yet — that lands with `v0.1.0`. What exists is honest and reproducible.

## Build & test

- **SPM package** `Packages/FocusCore` scaffolded with **Swift Testing** wiring (commit `d94bd85`).
- Core logic builds and tests headlessly: `cd Packages/FocusCore && swift test` — **82 tests pass**, no Xcode project or UI required.
- `Makefile` at the repo root provides dev entry points.

## Project generation (decided, not yet materialized)

- **XcodeGen** is the fixed convention (ADR-0004, `docs/adr/0004`): the `.xcodeproj` will be generated from a text `project.yml` and git-ignored. `project.yml` itself arrives with the app target next month.

## CI/CD pipeline

- **Not yet present.** Recommendation carried into Month 2 (`12-next-month-roadmap.md`): a GitHub Actions workflow running `swift test` on every PR, so `test-results/` and pipeline logs exist from the first app increment.

## Code signing / notarization / DMG

- **Not applicable this month** — no app bundle. The runbook is stubbed at `docs/deployment/README.md` (build → sign → notarize → DMG / App Store), ready to execute when `v0.1.0` produces a bundle.

## Environment / secrets

- None. The app is local-first, offline, sandboxed (N4) — no environment variables, no `.env`, no network config. Signing secrets (later) live in the login Keychain + CI encrypted secrets, never in the repo.

## Reporting infrastructure (new this month)

- `scripts/reports/create-monthly-report.sh` — scaffolds `reports/YYYY-MM/` (files 00–15 + work-log + evidence folders), idempotent.
- `ROADMAP.md`, `CHANGELOG.md`, `.github/PULL_REQUEST_TEMPLATE.md`.
- Evidence model is **git-diff based** (no screenshots): `diffs/` + `15-patch.md` per month.

## Deployment / rollback commands

- N/A this month. Documented for later in `docs/deployment/README.md`.

## Infrastructure limitations

- macOS 14.0+ pin (SwiftData / Observation / Swift Testing / `SMAppService`).
- App Sandbox will be on; global hotkeys (later) must use sandbox-safe event monitors.
