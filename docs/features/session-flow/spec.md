---
status: Draft
owner: "Andrii R"
reviewers: ["Tech Lead", "Security Lead"]
updated_at: "2026-09-16"
feature_size: "M"
---

# Spec — session-flow

> **Glossary:** [CONTEXT](./CONTEXT.md) — feature-scoped; project-wide engine terms are canonical in
> `docs/features/timer-core/contracts/public-api.md`, persistence terms in
> `docs/features/session-persistence/CONTEXT.md`, settings terms in
> `docs/features/settings-presets/CONTEXT.md`.
> **Reference module / docs / channels used:** `focusbar_v1_plan.md` §5 (F5, F7, F10, F11, R11, R12,
> R15, R16) · `ROADMAP.md` Month 4 · `docs/features/timer-core/contracts/public-api.md` (the frozen
> engine contract) · `docs/features/settings-presets/spec.md` §3 (the Non-goal that deferred this
> scope here) · `docs/features/session-persistence/spec.md` (the restore/reconcile boundary) ·
> `App/FocusBar/Popover/FocusPickerView.swift` + `App/FocusBar/Session/SessionController.swift`
> (the existing title-capture UI and command surface) ·
> `Packages/FocusCore/Sources/FocusCore/Ports/SessionStoring.swift` (the persistence port and its
> established `PendingNotice` extension precedent).

## 1. Context

**What we're solving.** FocusBar's timer runs silently and anonymously. A session that ends while
the Engineer isn't staring at the menu bar simply sits there — overtime accruing, or a break already
over — until they happen to look. Every focus is also unlabeled: the app has no memory of what a
block of time was actually *for*, and no way to capture, a minute later, what came of it. The
Engineer who wants their day to read back as anything more than a stack of anonymous durations has
to keep that context in their own head or a separate tool.

**Why now.** Month 3 (`settings-presets`) explicitly deferred this exact territory — its own §3
Non-goal states focus-intent capture and recent-task autocomplete "moves to Month 4 alongside the
post-session note, which is its natural pair," both being per-session text with the same shape of
capped-history concern. The engine has been ready for half of this since before either shipped:
`TimerEngine.start(settings:title:)` and `FocusSession.title` (AC-19 of the frozen contract) have
carried an optional task title end-to-end since `timer-core`, and `App/FocusBar/Popover/FocusPickerView.swift`
already has a working "Task (optional)" field wired to it — nothing has ever populated it with
history, and nothing downstream (notification, sound, note) exists yet. This is the first feature to
close that gap and give the engine's oldest unused seam a reason to exist.

**The committed approach.** Ship all four pieces — focus-intent autocomplete, an actionable
end-of-session notification, calm system sound with a mute, and a skippable post-session note — as
one coherent "the timer talks back" feature, each scoped narrowly enough to avoid the failure modes a
devil's-advocate pass surfaced against the raw idea: notifications and sound fire only for a **live
completion**, never a reconciled one, so the app never chimes about a session that ended hours ago
while asleep; the post-session note prompt is strictly passive (no stolen window focus), and
attaching a note is a distinct write from recording the session, so a later re-reconcile of the same
session can never lose it; a chained focus inherits its intent at the app layer rather than reopening
the frozen engine API. Competitive research on adjacent macOS focus-timer apps found no confirmed
native actionable-notification implementation in the set surveyed — "the biggest open wedge is the
native actionable end-of-session notification with matching action buttons" — which is exactly the
piece this spec commits to, alongside the intent/note pairing settings-presets already promised for
this month.

**Traceability.** `focusbar_v1_plan.md` R11 ("optional single-line task field with autocomplete from
recent tasks, local history, capped list"), R12 ("optional one-line note prompt, skippable in one
keystroke"), R15 ("actions matching the state: Start Break / Continue Focus / Start Next Focus /
Finish"), R16 ("sounds are calm; a global mute exists; notifications respect the user's system
settings"). This spec fixes R11's unstated cap at 20 (decided in interview) and R16's unstated sound
source at built-in macOS System Sounds (no licensing exposure).

**Decision override:** `feature_size` stays `M`, not `L`, despite bundling four sub-features
(intent/autocomplete, notification, sound, note) plus one new schema stage — rationale: classified
explicitly via the `classify-size` protocol with the user (not inferred), and all four independent
signals (5–15 PR, 1–2 sprints, module+migration, internal-only) landed on `M` on their own, not
by a borderline call rounded up. If `sdd:tasks` later finds the breakdown genuinely exceeds 15 PRs,
re-run `classify-size` to promote it.

## 2. Goals

- The Engineer always finds out a focus or break ended, even away from the screen, and can act on it
  (start the break, continue focusing, move on, or stop) without first opening the app.
- Every manually-started focus — and every focus chained from it — can carry the task it was actually
  about, without the Engineer retyping a name they've already used that day.
- What a completed session was for, and what came of it, survives being captured in the moment
  instead of being reconstructed later from memory.

## 3. Non-goals

- **No custom or bundled sound assets, no per-event sound choice.** Session/break-end sounds use
  built-in macOS System Sounds only — no audio licensing question to carry, matching R16's "calm"
  requirement without adding a new asset-rights surface.
- **No first-run onboarding screen for notification/sound preferences.** Onboarding (R22) is Month 6
  (`v1.0.0`) scope. This feature requests notification permission lazily, at the first focus start
  after it ships, not at launch.
- **No cross-device sync of recent-task history or notes.** Both are purely local, consistent with
  the app's no-network stance (N4); nothing here opens a second storage location beyond the existing
  App-Sandbox-confined store.
- **No engine API changes.** `TimerEngine`'s frozen public contract is untouched. Intent-carry-forward
  for a chained focus and note-attachment both live at the app/persistence layer, using the same
  kind of persistent-store extension `settings-presets` already established, never a new
  `TimerEngine` command or a new `FocusSession` field on the engine side.

## 4. User stories

### US-01: Name a focus before starting

**As an** Engineer
**I want** to optionally type what I'm about to work on when I start a focus
**So that** the session I run is tied to a real task, not an anonymous block of time

### US-02: Reuse a recent task name

**As an** Engineer
**I want** the task field to suggest names I've used recently
**So that** I don't retype "Review PR #482" five times in a day

### US-03: Get told the session ended, even away from the screen

**As an** Engineer
**I want** an actionable system notification when a live focus or break ends
**So that** I can start the next step, or stop for the day, without staring at the menu bar

### US-04: Keep the sound calm and optional

**As an** Engineer
**I want** a single mute switch for session/break sounds
**So that** FocusBar never sounds jarring or interrupts a call

### US-05: Capture what actually got done

**As an** Engineer
**I want** a one-line, skippable prompt to note what I completed right after a focus ends
**So that** the worklog Month 5 builds has real content instead of a bare duration

### US-06: Keep the recent-task list clean

**As an** Engineer
**I want** to remove a task name from the autocomplete history
**So that** a one-off or sensitive task name doesn't keep resurfacing — including on a shared screen

### US-07: Keep working even without notification permission

**As an** Engineer who declined the system notification permission
**I want** sound, notes, and focus intent to keep working normally
**So that** saying no to one system prompt doesn't cost me the rest of the feature

## 5. Acceptance criteria

### AC-01 (US-01) — happy path

**Given** an Engineer at idle who types a task name of ≤200 characters into the focus picker
**When** they start the focus
**Then** the session runs carrying that name, and the name is visible for the session's duration

### AC-02 (US-01) — domain invariant

**Given** an Engineer typing a focus intent
**When** the text would exceed 200 characters, or is left blank
**Then** input beyond the 200th character is never accepted, and a focus is never blocked from
starting for having a long or an empty intent — intent is always optional

### AC-03 (US-02) — happy path

**Given** an Engineer who has started at least one manually-titled focus before
**When** they begin typing a new focus's task name
**Then** the field offers matching entries from the recent-task history, most-recently-used first,
and selecting one fills the field with that exact name

### AC-04 (US-02) — domain invariant

**Given** the recent-task history already holds 20 unique names (case-insensitive) and an Engineer
starts a focus with a 21st, distinct name
**When** that focus is recorded
**Then** the least-recently-used entry is evicted so the history never exceeds 20 entries, and
starting a focus whose name matches an existing entry case-insensitively moves that entry to
most-recent rather than creating a duplicate

### AC-05 (US-06) — error / actor-initiated correction

**Given** a name sitting in the recent-task history that the Engineer no longer wants surfaced (for
example, it names a confidential project)
**When** the Engineer asks to remove it
**Then** it is removed from the history and never appears in autocomplete again, while every
already-recorded session that used that name keeps its own title unchanged

### AC-06 (US-06) — authorization / access boundary

**Given** an Engineer's recent-task history and post-session notes stored on their Mac
**When** any other sandboxed application on the machine attempts to read them
**Then** they are unreadable to it — both live in the same App-Sandbox-confined store that already
holds the Engineer's session history and settings, with no second storage location and no separate
access boundary of its own. As with that existing store, a process running as the same Engineer
outside the sandbox (e.g. a terminal script) can still read the container, and the container is
still included in normal system backups — this feature introduces no new exposure beyond those two
already-accepted limits

### AC-07 (US-03) — happy path

**Given** an Engineer with a focus or break that completes while FocusBar is running and actively
tracking it (a live completion)
**When** the segment ends
**Then** the Engineer receives a system notification carrying the action matching the new state
(Start Break / Continue Focus / Start Next / Finish), and tapping that action issues the same command
the equivalent popover button would

### AC-08 (US-03) — cross-context

**Given** a focus or break that finished while FocusBar was asleep or not running, and is only
discovered when the app relaunches or wakes (a reconciled completion, per `session-persistence`'s
restore path)
**When** that reconciliation happens
**Then** no end-of-session notification or sound fires for it — the session is still recorded
normally and still becomes eligible for the post-session note prompt the next time the Engineer opens
the popover

### AC-09 (US-03) — domain invariant

**Given** a notification the Engineer received for one focus or break
**When** the Engineer taps its action after FocusBar has already moved on to a different,
currently-active session (the notification has gone stale)
**Then** the action is not applied to that new, unrelated session — it has no effect on any session
other than the one it was issued for

### AC-10 (US-07) — error / degraded-permission handling

**Given** an Engineer who is asked for notification permission at their first focus start and
declines it
**When** any later focus or break completes
**Then** no notification fires and the Engineer is not asked again; sound, the note prompt, and focus
intent continue to work exactly as if permission had never been requested; and a persistent,
discoverable place in the app states that notifications are off and how to turn them on

### AC-11 (US-04) — happy path

**Given** an Engineer with the sound setting on (the default)
**When** a live focus or break completes
**Then** a calm, built-in system sound plays once; turning the mute setting on silences it for every
future completion until turned off again

### AC-12 (US-05) — happy path

**Given** an Engineer who just finished a live focus
**When** they next open the popover
**Then** they are offered a one-line prompt to note what they completed, can type up to 200
characters or skip it in one action, and a submitted note attaches to that specific completed session

### AC-13 (US-05) — domain invariant

**Given** an Engineer has attached a note to a completed focus
**When** that same focus is later reconciled again (for example, a sleep/wake cycle that revisits a
session already recorded)
**Then** the previously attached note is neither lost nor silently overwritten

### AC-14 (US-01, US-05) — cross-context

**Given** an Engineer running a chained focus (started via auto-start or "Start Next," not a manual
start from idle) that inherited its intent from the immediately preceding focus
**When** the Engineer edits the stored rhythm while that chained focus is running
(`settings-presets` AC-06's "applies from the next segment" rule)
**Then** the inherited intent is unaffected by the rhythm edit — intent and rhythm are independent
per-segment properties, and the rhythm change is still stated as applying only from the next segment

## 6. Non-functional requirements

| Aspect | Target | Measurement |
|---|---|---|
| Recent-task history write (record + evict/dedup) | ≤ 50 ms p95 | in-process benchmark, matching `SettingsStore`/`SessionStore`'s existing ≤50 ms budget convention |
| Autocomplete suggestion latency | ≤ 50 ms p95 from keystroke to offered list | in-process benchmark |
| Note-attach write | ≤ 50 ms p95 | in-process benchmark |
| Live-completion notification delivery | fired within the existing ≤1 s tick cadence (N2) of the triggering completion | host-loop test with injected `Clock` |
| Per-session on-disk footprint with a 200-char note | ≤ 2 KB (existing `session-persistence` budget) | storage-budget test at the title/note length bound |

## 6.1 Security / privacy

- **Data classification:** Confidential — matching `session-persistence`'s own classification for
  the same kind of data (optional free-text focus titles). Recent-task history entries and
  post-session notes are free-text the Engineer types and may name confidential projects or clients.
- **Personal data touched:** Recent-task history (≤20 short strings) and post-session notes
  (≤200 chars each), both on-device only, never transmitted (N4).
- **AuthZ/AuthN impact:** None new. Same single-user, same App Sandbox container as the existing
  session/settings store (AC-06).
- **Abuse cases:**
  - Sensitive text lingering in autocomplete after the Engineer no longer wants it there: covered by
    AC-05 (removable history entries).
  - A stale notification action silently altering the wrong, currently-active session: covered by
    AC-09 (stale actions are no-ops outside their own session).
  - The notification-permission system prompt appearing mid-focus and stealing window focus: avoided
    structurally — permission is requested only at a focus **start** (AC-10), never mid-session.
  - Sound firing through macOS Focus/Do Not Disturb: the app's own mute is additive to, never a
    override of, the system's notification/sound settings (R16 — "notifications respect the user's
    system settings").
- **Security review:** N/A — no new authorization boundary and no new external interface; the one new
  consideration (free-text fields that may carry sensitive content) is covered by AC-05 and AC-06
  above.

## 7. Metrics / KPIs

- **Missed live-completion notifications** — baseline: 0 (feature doesn't exist yet); target: 0
  dogfood-log entries of "a session ended and I wasn't told," logged across 14 consecutive days of
  daily use before this ships.
- **Focus-intent adoption** — baseline: 0% (no history to draw on today); target: ≥50% of
  manually-started focuses carry an intent, measured over the same 14-day dogfood window.
- **Note-loss incidents** — baseline: unmeasured; target: 0 dogfood-log entries of "I typed a note and
  it didn't save," directly closing the failure mode the devil's-advocate pass found in the
  session-record's atomic-upsert path.
- **Stale-notification misfires** — baseline: unmeasured; target: 0 dogfood-log entries of a
  notification action affecting a session other than the one it was issued for.

## 8. Open questions

- [ ] Exact `SwiftData` migration shape for the note + recent-task-history schema addition (new
  `SchemaV3` stage — columns on existing entities vs. a new one). Default now: additive
  `VersionedSchema` stage, same pattern as `SchemaV1 → V2`. — owner: Tech Lead, due: before
  `sdd:data-model`.
- [ ] Whether note-attachment needs a new `SessionStoring` port method or a different persistence
  shape entirely, so a later re-reconcile of the same session can never overwrite an attached note
  (AC-13). Default now: extend the `SessionStoring` port, following the precedent `settings-presets`
  set when it added four `PendingNotice` cases. — owner: Tech Lead, due: before `sdd:design`.
- [ ] Whether removing a history entry (AC-05) ships as per-item delete or only a clear-all-history
  action in v1. Default now: clear-all only — simplest to ship; per-item delete is a candidate
  follow-up if dogfooding shows a single unwanted entry needs removing without losing the rest. —
  owner: PM, due: before `sdd:tasks`.
- [ ] Which two built-in macOS System Sounds to use for focus-end vs. break-end (R16's "calm... sounds
  matching the state"). Default now: `Glass` for focus-end, `Pop` for break-end. — owner: PM, due:
  before `sdd:design`.
