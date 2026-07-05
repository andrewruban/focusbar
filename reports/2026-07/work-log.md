# Work Log — 2026-07

> The project began 2026-07-03; the engine + foundation landed in a concentrated build 2026-07-03 → 07-05. Logged here by phase (the calendar month is early; later weeks continue with the v0.1.0 app).

## Phase 1 — Foundation & design (2026-07-03 → 07-05)

### Done
- Authored `focusbar_v1_plan.md` (v1 product spec: 16 features, overtime differentiator, monetization, App Store readiness).
- Fixed the stack + structure: ADRs 0001–0004 (Swift/SwiftUI/SwiftData, SPM core + thin app, SwiftData migrations, XcodeGen); `docs/architecture-map.md`.
- Ran the SDD design pipeline for `timer-core`: `sad.md` (Arc42 + C4), 6 runtime sequence flows, `data-model.md`, feature ADRs 0001–0005, `contracts/public-api.md`, `test-plan.md`, task breakdown.

### Decisions
- Build the **engine first, in isolation, headlessly testable** (highest risk = trust core).
- Host-driven pure reducer (ADR-0001); overtime a distinct state (ADR-0002); snapshot embeds latched settings + engine-owned (ADR-0003/0004); illegal transition = no-op, invalid input = typed error (ADR-0005).

### Commits / PRs
- `04fb57c` … `34f58af` (initial + design + sequences + data-model).

## Phase 2 — Engine implementation, TDD (2026-07-05)

### Done
- Built `FocusCore` in TDD slices: value types → Clock port + `TestClock` → engine skeleton → start/cancel → tick/overtime/completion → pause/resume → overtime terminals + early end → cycle sequencing → reconcile.
- Added KPI suites: transition safety, duration-integrity fuzz, reconcile scenarios (≥12).
- Review fixes: title-on-restore, deterministic reconcile id.

### Problems
- Latching subtlety: 5 settings latched at segment entry vs. `autoStartEnabled` read live at each boundary — resolved in design (spec §1¶3) before coding, avoided a reconcile bug.

### Decisions
- Reconcile never re-reads live settings nor consults auto-start — pure function of `(snapshot, now)`.

### Commits / PRs
- `d94bd85` … `60eb5cf` (13 feat/test commits). Result: 82 tests green.

## Phase 3 — Roadmap, reporting & next spec (2026-07-05)

### Done
- 12-month `ROADMAP.md` (Approach B: a tagged release every month), macOS-adapted repo/reports structure, `create-monthly-report.sh`, `CHANGELOG.md`, PR template, deployment runbook.
- `menu-bar-mvp` spec (5 US, 7 AC, size S) — next month's app, design-ready.
- Assembled this report (`reports/2026-07/`) from real git evidence.

### Decisions
- Evidence model is git-diff based (no screenshots): `diffs/` + `15-patch.md` per month.
- Report this month honestly as **v0.0.1 foundation**, not the runnable v0.1.0.

### Commits / PRs
- `b517590` (roadmap/reports), `2ab669b` (menu-bar-mvp spec).
