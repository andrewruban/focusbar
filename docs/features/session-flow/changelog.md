# Changelog — session-flow

## session-flow — the timer talks back: notifications, sound, focus intent, post-session note (Month 4)

**What:** FocusBar stops running silently and anonymously. When a focus or break ends while the app
is running and tracking it, the Engineer gets a system notification carrying the action the popover
would offer right then (Start Break / Start Next / Finish / Convert to Break); tapping it issues the
same command the popover button would. A tap on a notification whose session is no longer current
does nothing. When auto-start has already begun the next segment, the notification is informational
only. At the same moment the app plays one calm built-in system sound, with a single mute switch. The
notification itself never carries a sound, so the two never double up. A focus can carry an optional
task name of up to 200 characters. Typing at least one character offers up to 5 recent names
(case-insensitive prefix match, most-recent first) from a history capped at 20. An untouched field
shows nothing. Each name in the history can be removed individually in Settings. A focus chained
from a named one (auto-start or Start Next, across breaks) inherits the name unedited. After a
completed focus, the next popover open offers a one-line, skippable note, one prompt at a time,
oldest first. A note, once attached, survives any later re-reconcile of the same session. None of
this fires for a session only *discovered* after the fact (the app was asleep or closed): no
notification and no sound, though a reconciled focus still gets its note prompt. Declining
notification permission costs nothing else. The app never asks again on its own, re-checks
authorization before each notification, and resumes if the Engineer later allows it in System
Settings.

**Why:** the Month 4 roadmap milestone, plus the focus-intent scope `settings-presets` explicitly
deferred here ([spec](./spec.md) §1). A session that ended while the Engineer wasn't looking just sat
there, and no block of time recorded what it was *for* or what came of it. Key decisions:
[ADR-0001](./adr/0001-coordinator-owned-state-change-dispatcher.md) makes
`SessionPersistenceCoordinator` the sole owner of the controller's state-change hook. It fans out to
the notifier and the sound player, and passes each one the live-vs-reconciled distinction that
AC-07/AC-08 turn on, so a reconciled completion can never chime.
[ADR-0002](./adr/0002-single-session-enrichment-storing-port.md) puts note, recent-task history and
mute behind one `SessionEnrichmentStoring` port in `FocusData`. The note is a write separate from the
session record, which is what makes AC-13 hold, and the frozen `SessionStoring`/`FocusCore` contract
is untouched. [ADR-0003](./adr/0003-app-layer-protocols-for-notification-sound.md) keeps notification
and sound as app-layer protocols, not `FocusCore` ports, so the engine still imports nothing but
Foundation.

**How to use:** see [`docs/user-guide/notifications.md`](../../user-guide/notifications.md), with
troubleshooting in [`docs/troubleshooting/notifications.md`](../../troubleshooting/notifications.md).
Type a task name in the focus picker, or pick a suggestion, and start. Permission is requested at the
first focus start after upgrading, never mid-session. Mute, notification status and the Recent tasks
list (with per-entry ×) are in the new **Notifications & Sound** section of Settings. Only focuses
completed from the upgrade onward are offered a note; no backlog prompt is queued for older history.

**Operational notes:**
- Migration: `SchemaV2` → `SchemaV3` (staged at
  [migrations/01_add_sessionenrichment](./migrations/01_add_sessionenrichment.up.swift)) adds three
  entities: `StoredSessionNote`, `StoredRecentTask` and `StoredNotificationSoundPreference`. It is a
  purely additive `.lightweight` stage in `SessionSchemaMigrationPlan` and runs automatically on first
  launch after upgrade, with no manual step. No existing row is touched.
- Entitlements / config: no new App Sandbox entitlement. No feature flag: the surface is always on,
  and sound defaults to *on* (unmuted).
- Rollback: SwiftData cannot downgrade a store
  ([01_add_sessionenrichment.down.md](./migrations/01_add_sessionenrichment.down.md)). Before any user
  has run a `SchemaV3` build, reverting the branch is clean. After one has, a build whose plan stops
  at `SchemaV2` **fails to open** that store, so a pull-back must keep `SchemaV3` in the plan and leave
  the three entities in place, unread. This is the same precedent `settings-presets` set for
  `StoredSettings`.

**Acceptance criteria delivered:** AC-01 through AC-15, including AC-07b (16 in all). They cover the
optional, bounded focus intent (AC-01/02), prefix autocomplete and the capped, deduplicated history
that only completed manual focuses feed (AC-03/04), per-entry removal that leaves recorded titles
intact (AC-05), and sandbox-only residency (AC-06). Notification covers the live completion with
state-matched actions, the informational notice after auto-start, silence for reconciled sessions,
stale-tap no-op and graceful degradation without permission (AC-07/07b/08/09/10). Sound covers a
calm app-played sound with a mute and no double-up (AC-11), and the note covers the passive,
oldest-first, skippable prompt that survives re-reconcile (AC-12/13). The last two cover intent
inheritance across a chain and its independence from rhythm edits (AC-14/15).

**Verified against the real app** (Andrii R, 2026-09-27, by hand, signed + sandboxed `make run`
build at `cde09a1`, the user's real store, 1-minute focus, auto-start off):
- **AC-07 + AC-11:** at the planned end a notification arrived with the state-matched action and
  exactly one sound played; tapping the action did what the popover button does.
- **AC-12:** the next popover open showed a note prompt for the completed focus; after Save and a
  reopen, it did not return.
- **AC-11 (mute):** with Mute on, the next completion delivered the notification with no sound.
- **AC-03 / AC-05** were run in review round 21 (suggestion offered across reopens; a removed name
  never reappears).
- **Not observed:** the first-start permission request (AC-10's prompt path) was not confirmed in
  this run, and the declined-permission path was not exercised against the app. Both are covered by
  tests only (`SessionFlowIntegrationTests`). AC-07b, AC-08, AC-09 and AC-14 were likewise not run
  by hand.

**Known limits, carried as debt** (spec §8 / `sad.md` §11, owner Andrii R):
- Notification delivery latency against the ≤1 s tick (spec §6) is **unmeasured**.
- `NotePromptModel.refresh()` scans full history with one actor round-trip per session on each
  popover open. It is bounded in practice today, but grows with use (R2-F16).
- No test presses the focus picker's rendered start buttons (R9-F9). No test runs the bodies of the
  notification-center delegate methods, because `UNNotificationResponse` has no public initializer
  (R10-F1). No test clicks the note prompt's Save button (AC-12).
