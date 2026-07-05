# Code Changes (annotated git diff) — 2026-07

> Milestone: v0.0.1 · Commit range `04fb57c..HEAD` (23 commits) · **92 files, +6,545 lines**

The complete patch is in `diffs/full.diff` and embedded in `15-patch.md`. Per-area diffs accompany it. This file is the annotated walkthrough — what changed, where, and why.

## Diffs generated (`reports/2026-07/diffs/`)

| File | Lines | Scope |
|---|---|---|
| `full.diff` | 7,099 | everything (`git diff root..HEAD`) |
| `engine-source.diff` | 763 | `Packages/FocusCore/Sources` |
| `engine-tests.diff` | 1,556 | `Packages/FocusCore/Tests` |
| `timer-core-sdd.diff` | 2,868 | `docs/features/timer-core` |
| `menu-bar-mvp-spec.diff` | 155 | `docs/features/menu-bar-mvp` |
| `diffstat.txt` / `commits.txt` | — | file-level stat + dated commit list |

## Notable changes by area

### Engine source (`Packages/FocusCore/Sources/FocusCore/`)
Built in TDD slices, one commit per behaviour:
- `Model/TimerState.swift` — the state enum with timing-carrying payloads (commit `6243796`). This is the design keystone: observers switch on `state` and read timing from the payload (ADR-0002).
- `Model/FocusSession.swift`, `AppSettings.swift`, `Cycle.swift`, `TimerError.swift` — record/input/error value types (`3a9fa2c`).
- `Model/Snapshot.swift` — engine-owned restore value (`4fe2354`); later gained `capturedAt` + `title` (finding fixes in `60eb5cf`).
- `Ports/Clock.swift` — the injected time port (`c484530`).
- `Engine/TimerEngine.swift` + `Engine/Transitions.swift` — skeleton (`2a9fb65`), then start/cancel (`92eb3ad`), tick (`d6d4820`), pause/resume (`9b61f29`), overtime terminals + early end (`db520eb`), cycle sequencing (`2dcbfde`), reconcile (`c624eda`).

### Engine tests (`.../Tests/`)
Each source slice landed with its test suite in the same or adjacent commit; the KPI suites (transition safety, duration fuzz, reconcile scenarios) landed in `253800f`.

### SDD artifacts (`docs/features/timer-core/`)
The design pipeline that preceded the code: `sad.md` (Arc42 + C4, commits `7c3e5d4`→`5128677`), 6 sequence flows (`ea1c901`), `data-model.md` (`34f58af`), ADRs 0001–0005, `contracts/public-api.md`, `test-plan.md`, `tasks/`.

### Foundation & reporting (repo root + `docs/`)
`focusbar_v1_plan.md`, `docs/adr/0001–0004` (stack), `docs/architecture-map.md`, then `ROADMAP.md` + `reports/` + `scripts/reports/` + `CHANGELOG.md` (`b517590`), and the `menu-bar-mvp` spec (`2ab669b`).

## How to reproduce any hunk

```bash
command git show <hash>                       # a single slice
command git diff 04fb57c..HEAD -- <path>      # an area
less reports/2026-07/diffs/full.diff          # everything
```
