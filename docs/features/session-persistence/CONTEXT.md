# CONTEXT — session-persistence (feature-scoped glossary)

> Feature-scoped terms for `session-persistence`. Project-wide engine terms
> (`TimerEngine`, `Snapshot`, `FocusSession`, `reconcile`, `overtime`, `TimerState`) are
> canonical in `docs/features/timer-core/contracts/public-api.md` — this file only adds the
> persistence-layer terms and the roles the spec uses. Per-feature entries win on conflict.

## Glossary

- **Engineer** — the single local human user of FocusBar who runs focus sessions from the menu
  bar. The only human role (local, single-user, offline app). NOT an authenticated account —
  there is no login, no multi-tenant identity. Confused-with: a multi-user "user/admin" — there
  is none.
- **Live session** — the one in-progress timer at any moment (a running/paused focus, overtime,
  break, or an awaiting-next rest). Represented by the engine's `Snapshot`. At most one exists.
  NOT a completed record.
- **Live snapshot** — a serialized `Snapshot` of the live session, written to durable storage so
  the live session survives quit / crash / sleep. Exactly one is retained (the latest). NOT the
  history of finished sessions.
- **Restore** — on launch or wake, reading the retained live snapshot and passing it through
  `engine.reconcile(snapshot)` to rebuild the correct current `TimerState` from wall-clock
  elapsed. Confused-with: `reconcile` — restore is the app-level act (read → reconcile → apply →
  record any emitted record → show the banner); `reconcile` is the engine's pure function restore
  calls.
- **Completed-session record** — a durably stored `FocusSession` (planned / actual / overtime /
  optional title) emitted when a focus finishes. Append-only history; kept indefinitely. NOT the
  live snapshot. Break completions emit nothing, so they are never recorded.
- **Restore banner** — a brief, dismissable in-popover confirmation shown after a successful
  restore of an in-progress session ("Resumed your focus session"). NOT an alert/modal; it does
  not block interaction and auto-clears.
- **Unrestorable state** — a retained live snapshot that fails the engine's validity gate
  (corrupt, or an incompatible schema version). Restore resets the live session to idle and shows
  a one-time notice. Completed-session history is a separate store and is unaffected.
- **Durable / durability** — a write survives process termination and OS sleep; achieved with
  atomic writes (no half-written file is ever read back). NOT crash-proof against disk failure.
