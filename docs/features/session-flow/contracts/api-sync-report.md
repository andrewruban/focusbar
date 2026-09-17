# API contract — session-flow — skipped (no external interface)

**Decision:** No contract artifact produced. `sad.md` frontmatter declares `target_surfaces:
[desktop-app]` only — no `backend-service`, `cli`, `worker`, or `library-sdk` alongside it. A UI
surface *consumes* a backend contract; it does not author one (`_shared/surfaces.md`'s gating
table). This feature adds no new external interface of any kind:

- No new public signature — spec §3 Non-goal: `TimerEngine`'s frozen public API is untouched.
- No new CLI command, no new event/worker surface, no new library entry point.
- The one new persistence port (`SessionEnrichmentStoring`, sad.md ADR-0002) is an **internal**
  `FocusData`-to-`App` seam, not an external contract any other process or consumer talks to — the
  same reason `SessionStoring`/`SettingsStoring` never had an `api` contract either.

This is `api`'s own N/A self-skip condition ("no external interface — pure internal logic"), not a
route-level skip. Proceeding straight to `tasks`.
