# API contract — session-flow — skipped (no external interface)

**Decision:** No contract artifact produced. `sad.md` frontmatter declares `target_surfaces:
[desktop-app]` only — no `backend-service`, `cli`, `worker`, or `library-sdk` alongside it. A UI
surface *consumes* a backend contract; it does not author one (`_shared/surfaces.md`'s gating
table). This feature adds no new external interface of any kind:

- `TimerEngine`'s frozen public API is untouched — spec §3 Non-goal holds literally.
- No new CLI command, no new event/worker surface, no new library entry point.
- The one new persistence port (`SessionEnrichmentStoring`, sad.md ADR-0002) is an **internal**
  `FocusData`-to-`App` seam, not an external contract any other process or consumer talks to — the
  same reason `SessionStoring`/`SettingsStoring` never had an `api` contract either.

**Corrected (review round 6, R6-F11):** this artifact previously read "No new public signature",
conflating the (true) `TimerEngine` claim above with the whole `Packages/FocusCore` public surface.
It is false at that broader scope: this feature adds `SessionStoring.updateSessionTitle(_:for:)` —
a new requirement on `FocusCore`'s public `SessionStoring` protocol — and a new public
`PendingNotice` case, `.enrichmentWriteFailure` (`git show a5f56084` has 8 cases; the shipped port
has 9). Both are narrow, in-repo-only extensions of an existing port — every conformer and consumer
lives in this repo, though both are `public` API of the `FocusCore` package, not of the app target
(corrected, review round 7, R7-F7: this read "internal-to-the-app-target") — not the kind of
external interface this report's skip decision is about — `sad.md` §5's Correction is canonical for
the extension itself. Rounds 3 and 5 corrected the same over-broad claim in `sad.md` §5 and
ADR-0002; this is the fourth site the claim survived at, because it is the one artifact actually
about the public surface.

This is `api`'s own N/A self-skip condition ("no external interface — pure internal logic"), not a
route-level skip. Proceeding straight to `tasks`.
