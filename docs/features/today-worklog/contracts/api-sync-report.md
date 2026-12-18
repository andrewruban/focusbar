# API contract — today-worklog — skipped (no external interface)

**Decision:** no contract artifact produced. `sad.md` frontmatter declares `target_surfaces:
[desktop-app]` only. A UI surface consumes a contract; it does not author one. This feature adds
no interface that another process or another consumer talks to: no network endpoint, no command
line, no event, no library entry point for anyone outside this repository.

**What it does add, stated at its real scope** (earlier features' versions of this report
over-claimed "no new public signature" and were corrected four times — `session-flow`, R6-F11):

- `Packages/FocusCore` — **no change.** The frozen engine API and the ports `Clock` and
  `SessionStoring` are untouched (`sad.md` §2; `timer-core/contracts/public-api.md` stays valid as
  written).
- `Packages/FocusData` — **new `public` declarations**, all consumed only by the app target in this
  repository: the ports `WorklogReading` and `WorklogPreferenceStoring`, the values `WorklogEntry`
  and `WorklogDayRead`, the actor `WorklogStore`, and `SchemaV4`, `StoredWorklogPreference` and
  `WorklogStoreIdentifiers`. `SessionSchemaMigrationPlan` gains a schema and a stage. No existing
  `public` declaration of `FocusData` changes its signature; in particular
  `SessionEnrichmentStoring` gains no requirement (`adr/0004`).
- `App/FocusBar` — `SessionPersistenceCoordinator`'s initialiser gains two defaulted parameters (the
  worklog store, default `nil`, and the `Clock`, default `SystemClock()`), and
  `AppComposition.makePersistence` gains the same two as required parameters (ADR-0002, "As
  built"). `SessionPersistenceCoordinator.loadOvertimeCountsAsFocus()` returns `Bool?`, `nil`
  meaning the preference could not be read. `AppComposition.wirePersistence` and `completeLaunchWiring` gain a required `todayModel`.
  All are internal to the app target; every call site is in this repository.

The one outward data flow of the feature — worklog text to the general pasteboard on the copy
action — is not an API but a text format, and it is specified: `adr/0006` fixes the grammar and a
snapshot test pins it.

This is `api`'s own N/A condition (no external interface), on route `standard`. The declarations
above are written before the code exists; `review` checks them against the diff.
