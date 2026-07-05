# Next-Month Roadmap — 2026-07 → 2026-08

> This month: v0.0.1 (engine + foundation). Next: **v0.1.0 — Menu-bar MVP** (the first runnable app).

## Planned features (v0.1.0)

Build the `menu-bar-mvp` spec that was written this month:
- Thin SwiftUI app target (`App/FocusBar/`) with `project.yml` (XcodeGen).
- `MenuBarExtra` status item — glyph + `mm:ss`, distinct signed `+mm:ss` overtime.
- State-aware popover exposing the valid engine commands (full-loop drivable).
- Host loop (`DispatchSourceTimer`) driving `tick()` at ≤ 1 s while counting, 0 wakeups idle/paused.
- Ephemeral focus-duration picker surfacing the AC-07 guard.

## Immediate next SDD steps

- `sdd:clarify menu-bar-mvp` (resolve the 3 open questions) → `sdd:design` → `sdd:tasks` → `sdd:implement` (TDD).

## Tech debt to address

- **Resolve branch fragmentation** — pick a merge path toward `main` for `sdd/timer-core`, `docs/monthly-reports`, and `sdd/menu-bar-mvp` before the app work compounds it (see `11-known-issues.md`).

## DevOps tasks

- Stand up **GitHub Actions** (`swift test` on every PR) so `test-results/` + pipeline logs exist from the first app increment.
- Add `project.yml`; verify `xcodegen generate` + `xcodebuild test` locally.

## Testing tasks

- Host-loop cadence test (injected `Clock`): ≤ 1 s while counting, stopped when not.
- Title-formatter tests (all states, overtime sign, large-duration no-overflow).
- View-model state-mapping tests (engine `state` → title + control set).
- First app-level smoke test on a clean macOS account.

## Documentation tasks

- `docs/architecture/menu-bar-app.md`; update `README.md` with build/run.
- Fill `reports/2026-08/` via `create-monthly-report.sh 2026-08`.

## Expected release

- **`v0.1.0`** — first clickable, dev-signed DMG that runs the full loop from the menu bar.

## Expected risks

- First app-target plumbing (lifecycle, DI wiring, host-loop start/stop) is fiddlier than pure logic.
- Menu-bar update cadence vs. battery (the "0 wakeups when idle" property) needs care.

## Dependencies / blockers

- None external. The engine is frozen and ready to consume; the spec is written. Only the branch-merge decision should precede heavy app coding.
