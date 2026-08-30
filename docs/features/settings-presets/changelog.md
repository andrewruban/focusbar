# Changelog — settings-presets

## settings-presets — durable working rhythms, chosen or tuned (Month 3)

**What:** FocusBar's rhythm is no longer hardcoded and no longer amnesiac. The Engineer opens a
settings window and picks one of three named presets — Deep Work (default), Classic, Sprint — or
tunes any of the four durations and the long-break threshold to their own numbers, plus two
independent behaviour toggles (overtime, auto-start). The chosen rhythm survives quitting and
reopening the app. A change never rewrites a segment already running: it takes effect at the next
segment (auto-start lands sooner, at the next boundary), and the app says so out loud rather than
leaving the Engineer to infer it. A pre-start duration override applies to that one focus only and
never touches the stored rhythm. Invalid input — non-positive, non-finite, past the crash-safety
ceiling — is refused inline with a message naming the actual rule violated, never a generic error.

**Why:** the Month 3 roadmap milestone — the last piece of state that still evaporated after Month 2
made sessions durable ([spec](./spec.md) §1). See spec §1 "Traceability" for the failure-mode review
against the shipped code that shaped AC-06/AC-07/AC-10/AC-11. Key decisions:
[ADR-0001](./adr/0001-host-swiftui-content-in-nswindow.md) (the settings window hosts SwiftUI content
in a plain `NSWindow`, reusing the popover's proven hosting pattern rather than hand-rolling AppKit
controls or requiring a SwiftUI `App`/`Scene` lifecycle rewrite),
[ADR-0002](./adr/0002-extend-session-persistence-coordinator-for-settings.md) (settings writes extend
the existing `SessionPersistenceCoordinator` — the architecture's one path to the store — with their
own independent consecutive-failure counter, so a settings failure can never be misread as session
loss, per AC-10),
[ADR-0003](./adr/0003-typed-columns-for-stored-settings.md) (the new `StoredSettings` model uses typed
columns, one per field, so a corrupted field falls back to Deep Work's default independently of its
siblings — AC-04b — rather than decode-patch-reencode of a JSON blob).

**How to use:** invoke the settings command to open the window (AC-01b); pick a named preset or edit
a duration/threshold/toggle directly. Selecting a preset while a focus is running is allowed — it's
the same "next segment" rule as hand-editing (AC-06). The window states plainly which values a
restored, interrupted session is still running on if they differ from the current stored rhythm
(AC-09). A rhythm that fails to save, or a session history that fails to open on launch, is reported
with a message that names which of the two happened — never one misattributed to the other
(AC-10/AC-11).

**Operational notes:**
- Migration: `SchemaV1` → `SchemaV2` (staged at
  [migrations/01_add_storedsettings](./migrations/01_add_storedsettings.up.swift)), adding the
  `StoredSettings` model — the store's first-ever schema change. Runs automatically via
  `SessionSchemaMigrationPlan.stages` on first launch after upgrade; no manual step. Reverts cleanly
  (`01_add_storedsettings.down.md`) by dropping the added model — no data from `SchemaV1`'s existing
  models is touched.
- Feature flag / config: none — the rhythm settings surface is always available; there is no opt-out.
- Rollback: revert the branch. The migration only adds a model; a rollback leaves `SchemaV1` data
  (live snapshot, session history) untouched.

**Acceptance criteria delivered:** AC-01, AC-01b, AC-02, AC-03, AC-04, AC-04b, AC-05, AC-06, AC-07,
AC-08, AC-09, AC-10, AC-11, AC-12 — preset selection, the settings window's open/focus/single-instance
behaviour, cross-restart durability, inline validation (including the crash-safety-ceiling and
whole-number edge cases), per-field corrupted-value fallback, Custom-to-preset snap-back, the
running-segment freeze (including preset selection as a same-class change), the distinctly-timed
auto-start boundary, the one-shot pre-start override, restored-session value disclosure, the
settings-write failure notice distinct from session-loss, the history-cannot-open notice distinct
from settings failure, and App-Sandbox-only data residency (no new storage location).
