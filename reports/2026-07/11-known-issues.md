# Known Issues — 2026-07

> Milestone: v0.0.1 — "Timer Core & Project Foundation"

## Current limitations (all by design, not defects)

| # | Limitation | Priority | Resolution |
|---|---|---|---|
| L-1 | **No runnable app / UI** — the engine is a headless library; nothing to click. | High | `v0.1.0` menu-bar app (Month 1 build) |
| L-2 | **No persistence** — the engine emits a snapshot but nothing stores it; quitting loses the session. | High | Month 2 (persistence & restore) |
| L-3 | **No settings/preset UI** — the engine consumes an `AppSettings` value nobody edits yet. | Medium | Month 3 |
| L-4 | **No notifications/sounds/hotkeys/widget/worklog.** | Medium/Low | Months 4–7 per `ROADMAP.md` |
| L-5 | **No CI** — tests run locally only; no automated PR gate yet. | Medium | Month 2 (GitHub Actions) |

## Open questions carried forward (from specs)

- **Extreme-sleep overtime cap** — should overtime be capped/flagged after e.g. > 2 h past zero? Default now: no cap. (timer-core spec §8, owner PM, due after beta.)
- **Pause during overtime** — resolved: no (overtime ends via finish/convert only).
- **`menu-bar-mvp` open questions** — seconds-level demo duration? Dock-icon toggle? right-click quick actions? All defaulted, due before design/tasks (menu-bar-mvp spec §8).

## Tech debt introduced

- **Branch fragmentation** — the month's work is split across `sdd/timer-core`, `sdd/menu-bar-mvp`, and `docs/monthly-reports`; no single branch had everything until this report consolidated onto `docs/monthly-reports`. **Action:** decide a merge strategy toward `main` (see `12-next-month-roadmap.md`). Priority: medium.
- **Nothing else** — the engine is frozen, clean, zero-dependency, fully tested.

## Known bugs

**None known.** No failing tests; no reported defects. The engine is the most-tested code in the repo (82 tests / 209 assertions, KPIs met).

## Workarounds

- To exercise the engine before the app exists: `cd Packages/FocusCore && swift test`, or read the reconcile-scenario tests as executable documentation.
