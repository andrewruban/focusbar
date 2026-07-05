# Evidence Index — 2026-07

## Git

- **Branches:** `sdd/timer-core` (engine), `sdd/menu-bar-mvp` (next spec), `docs/monthly-reports` (roadmap + reports — this report lives here, and it aggregates all the above).
- **Commit range:** `04fb57c..HEAD` — **23 commits**, 2026-07-03 → 2026-07-05. Full list: `diffs/commits.txt`.
- **Release tag (proposed):** `v0.0.1` (see `13-release-notes.md`).
- **Pull requests:** none yet (solo branch work; PR template added for future increments).

## Code changes

- **Overall:** 92 files, +6,545 lines. Stat: `diffs/diffstat.txt`.
- **Engine source:** `Packages/FocusCore/Sources/` (703 LOC) → `diffs/engine-source.diff`.
- **Engine tests:** `Packages/FocusCore/Tests/` (1,460 LOC, 82 `@Test`) → `diffs/engine-tests.diff`.
- **timer-core SDD:** `docs/features/timer-core/` → `diffs/timer-core-sdd.diff`.
- **menu-bar-mvp spec:** `docs/features/menu-bar-mvp/` → `diffs/menu-bar-mvp-spec.diff`.
- **Full patch:** `diffs/full.diff` (7,099 lines) + embedded in `15-patch.md`.

## Tests

- **Unit / property / fuzz:** `Packages/FocusCore/Tests/FocusCoreTests/` — 82 tests, 209 assertions.
- **Re-run:** `cd Packages/FocusCore && swift test`.
- **KPIs met:** 100% transition coverage · 0 duration-integrity defects · ≥12 reconcile scenarios (see `07-testing-qa.md`).
- **Integration / e2e / smoke:** none this month (no app/store yet).

## Deployment

- **Environment:** none — not deployable (no app bundle).
- **Logs:** `deployment-logs/` empty this month; runbook stub at `docs/deployment/README.md`.

## Documentation

- **Product/plan:** `focusbar_v1_plan.md`, `ROADMAP.md`, `CHANGELOG.md`.
- **Architecture:** `docs/architecture-map.md`, `docs/adr/0001–0004`.
- **Feature (timer-core):** `spec.md`, `sad.md`, `data-model.md`, `test-plan.md`, `contracts/public-api.md`, `contracts/api-sync-report.md`, `adr/0001–0005`, `tasks/`, `changelog.md`, `_review/`.
- **Feature (menu-bar-mvp):** `spec.md`, `.size`.

## Additional artifacts

- **Diagrams:** C4 (Context/Container) + 6 Mermaid sequence flows are inline in `timer-core/sad.md`; `diagrams/` empty (rendered exports optional).
- **Report scaffolder:** `scripts/reports/create-monthly-report.sh`.
- **Demo video / running app:** none — foundation milestone.
