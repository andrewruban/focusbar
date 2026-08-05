# API stage — session-persistence — 2026-08-05

**Skipped — no external interface (this skill's own N/A condition).**

`sad.md` frontmatter declares `target_surfaces: [desktop-app]` only — no `backend-service`,
`web-frontend`, `cli`, `worker`, or `library-sdk` surface. Per `_shared/surfaces.md`, a UI surface
*consumes* a backend contract; it does not author one, and there is no backend surface here to
author one for. This is consistent with spec §3's non-goal ("no network") and N4 ("the app is
local-first and offline") — `session-persistence` has no request/response boundary, no RPC surface,
no CLI, and no public library signature this feature introduces. All of its interfaces are the
in-process Swift port (`SessionStoring`, `Packages/FocusCore/Sources/FocusCore/Ports/`) already
specified in full in `sad.md` §5 and `data-model.md` — a compiled Swift protocol, not a contract this
skill's artifact forms (OpenAPI / proto / cli.md / public-api.md / events.md) apply to.

No `contracts/openapi.yaml`, `.proto`, `cli.md`, `public-api.md`, or `events.md` generated.

## Next stage

`/sdd:tasks session-persistence` — proceeding directly per the `standard` route's `api` skip target.
