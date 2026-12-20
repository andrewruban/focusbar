---
status: Draft
owner: "Andrii R"
reviewers: ["Tech Lead", "Security Lead"]
updated_at: "2026-09-17"
feature_size: "M"
target_surfaces: [desktop-app]  # filled in §4 — subset of: backend-service | web-frontend | mobile-app | desktop-app | cli | worker | library-sdk. Read (never re-derived) by api/sequences/tasks/plan-tests/review → _shared/surfaces.md
---

# Software Architecture Document — session-flow

<!-- 12 Arc42 sections. Empty section → <!-- N/A: <one-line reason> -->. -->
<!-- C4 Context (L1) lives inline in §3. C4 Container (L2) lives inline in §5. -->
<!-- Numbers in §10 come VERBATIM from spec.md §6 NFR — no inventing, no rounding. -->

## 1. Introduction and goals

**Intent.** FocusBar's timer currently runs silently and anonymously: a completed session goes
unannounced unless the Engineer is watching the menu bar, and no session carries any memory of what
it was for or what came of it. This feature closes that loop — actionable end-of-session
notifications, a calm app-played sound with a mute, focus-intent capture with autocomplete over a
capped local history, and a skippable post-session note — all built on the frozen `TimerEngine`
without touching its public API (spec §3 Non-goals).

**Top-3 quality goals (1-liners; full scenarios in §10):**

1. **Live-only signalling** — notifications and sound fire only for a live completion, never a
   reconciled one (spec AC-08); a stale notification action is a no-op outside its own session
   (AC-09).
2. **Durability without loss** — a note or a history write survives a later re-reconcile of the same
   session without being lost or overwritten (AC-13), within the existing ≤50ms write / ≤2KB
   footprint budgets (spec §6).
3. **Non-intrusiveness** — autocomplete suggestions render within ≤50ms of a keystroke (spec §6);
   the note prompt is strictly passive and never steals window focus (spec §1 committed approach).

**Stakeholders.**

| Role | Interest | Sign-off owner? |
|---|---|---|
| Engineer (spec CONTEXT glossary) | Uses focus intent, notifications, sound, notes daily | No |
| Tech Lead | SAD approval, owns the persistence + composition-root decisions | Yes |
| Security Lead | Confidential data classification (spec §6.1) — recent-task history + notes | No |

**Decision override:** spec §8 OQ2 defaulted to extending the `SessionStoring` port for
note-attachment. ADR-0002 overrides that default — a new `SessionEnrichmentStoring` port instead —
because `SessionStoring` is narrowly named for the completed-session log, and note/history/mute
would widen it past what its name describes. See ADR-0002 for the full rationale.

## 2. Constraints

**Technical.**
- Swift 6, macOS 14.0+ minimum (SwiftData / Observation / Swift Testing requirement, unchanged).
- SwiftUI + AppKit (menu bar / popover / settings window); no web views, no third-party dependencies.
- SwiftData (`ModelContainer`), App Sandbox enabled, no network access (spec §3 Non-goal, N4).
- Three-layer architecture, unchanged: `Packages/FocusCore` (frozen engine, no I/O) → `Packages/FocusData`
  (SwiftData adapters implementing `FocusCore`'s ports) → `App/FocusBar` (composition root + UI). No
  new dependency from `FocusCore` on SwiftData/AppKit/SwiftUI is permitted (CLAUDE.md).
- **Hard schema constraint (verified against the running code, not assumed):** `SchemaV1.models` and
  `SchemaV2.models` both reference the *same live* `StoredLiveSnapshot` / `StoredFocusSession` class —
  not frozen per-version snapshots. This has been safe only because neither version has ever changed
  an existing model's structure (`SchemaV1 → SchemaV2` added one wholly new type, `StoredSettings`,
  with zero property changes to either pre-existing model). **`SchemaV3` must preserve this discipline:
  every new need (note storage, recent-task history, the sound-mute preference) becomes a new `@Model`
  type added to `SchemaV3.models`; none of it is added as a new column on `StoredSettings`,
  `StoredFocusSession`, or `StoredLiveSnapshot`.** Violating this reopens the aliasing hazard for a
  hash/version mismatch on every existing installed database.
- All store writes go through `SessionPersistenceCoordinator` — the only path to either store
  (CLAUDE.md); a write that bypasses it is a failure nothing counts.

**Organisational.**
- Solo/small-team pace (ROADMAP.md); this is the Month 4 (`v0.4.0`) milestone, no hard calendar
  deadline beyond the monthly release cadence.
- Tech Lead + Architect role held by the same person driving this SAD.

**Conventions.**
- `CLAUDE.md` (module boundaries, the `make test` gate, cite-by-symbol rule).
- `docs/architecture-map.md` §Module inventory / §Conventions (stale on target-state details, but its
  layering + ports/adapters convention still holds and is confirmed directly against source above).
- The established "new capability = new port + new `FocusData` adapter, wired at
  `AppComposition`" pattern (`Clock` → `SystemClock`; `SessionStoring` → `SessionStore`;
  `SettingsStoring` → `SettingsStore`).
- Single-assignment closure properties are a known sharp edge: `SessionController.onStateChange`,
  `MenuBarController.onWillShowPopover` are each set exactly once today; a second unconditional
  assignment silently overwrites the first (flagged by the brownfield scan — this constrains §4's
  integration decision).

**Regulatory / external.**
- Spec §6.1: data classification **Confidential** (free-text task names + notes, on-device only,
  never transmitted). Security review: N/A — no new authorization boundary, no new external
  interface (spec §6.1).

## 3. Context and scope

FocusBar is a native macOS menu-bar focus timer used by one Engineer on one Mac. This feature adds
the pieces that make a session's end and its content visible outside the app itself — a system
notification with actions, an app-played sound, and locally-remembered task names — while staying
fully offline (spec §3 Non-goal, N4: no network).

<!-- brownfield: verified against source — 3-layer stack (FocusCore engine / FocusData SwiftData
     adapters / App composition root); no existing notification or sound subsystem; the only
     external-facing surface this feature adds is macOS's own Notification Center. -->

**External systems (in / out):**

| Actor or system | Type | Interaction |
|---|---|---|
| Engineer | Person | Starts/runs focus sessions, types an optional intent, taps notification actions, types post-session notes |
| macOS Notification Center | System (external — a separate OS process/service, not a library call) | FocusBar requests delivery of an actionable notification; the Engineer's tap on an action routes back into FocusBar |
| macOS System Sounds | *Not modeled as a System* — a synchronous framework call (`NSSound`) within FocusBar's own process, not a separate system with its own lifecycle |

**C4 Context (L1):**

```mermaid
C4Context
    title session-flow — System Context

    Person(engineer, "Engineer", "Runs focus sessions; reads/acts on notifications; types intent and notes")

    System(focusbar, "FocusBar", "macOS menu-bar focus timer — this feature adds notifications, sound, intent history, and post-session notes")
    System_Ext(notifCenter, "macOS Notification Center", "Delivers the actionable end-of-session notification; routes the Engineer's tapped action back to FocusBar")

    Rel(engineer, focusbar, "Starts/runs sessions, types intent/notes, opens the popover", "local UI")
    Rel(focusbar, notifCenter, "Requests delivery of an actionable notification", "UNUserNotificationCenter")
    Rel(notifCenter, engineer, "Displays the notification", "system UI")
    Rel(notifCenter, focusbar, "Delivers the tapped action", "UNUserNotificationCenter delegate callback")
```

## 4. Solution strategy

**Target surface:** `desktop-app` only — this feature adds UI, persistence, and system-integration
entirely inside the existing FocusBar app; it introduces no new external interface (no process or
consumer outside this repo talks to it). **Corrected (review round 7, R7-F7):** this sentence used to
read "no new public contract or library surface", the same over-broad claim R6-F11 corrected in
`contracts/api-sync-report.md` and rounds 3/5 corrected in §5 and ADR-0002. `FocusCore` is a library
package, and this feature does extend its public surface — a new `SessionStoring` requirement,
`updateSessionTitle(_:for:)`, and a new public `PendingNotice` case, `.enrichmentWriteFailure`. §5's
Correction is canonical for both. (`_audit/data-model-2026-09-17.md` quotes the old wording; it is a
dated audit record and is left as written.)
The app's underlying native SwiftUI+AppKit choice is inherited from the project's foundational
architecture (`docs/adr/0002`, `docs/adr/0004`) and is not reconsidered here — no legitimate
alternative exists for this feature to weigh, so no new UI-architecture ADR is spawned for it.

**Top strategic choices (the seeds for ADRs):**

1. **State-change fan-out through a coordinator-owned dispatcher (ADR-0001).** `SessionController.onStateChange`
   is a single-assignment closure already claimed by `SessionPersistenceCoordinator`; sound and
   notifications must react to the same transitions without silently displacing persistence. The
   coordinator becomes the one owner of the closure and fans out to registered secondary observers
   after its own persistence work completes.
2. **One new persistence port, `SessionEnrichmentStoring` (ADR-0002) — overriding spec §8 OQ2's
   stated default.** Note-attach, recent-task history, and the sound-mute preference don't fit
   `SessionStoring`'s narrowly-named scope (the completed-session log); a new, cohesively-scoped port
   keeps that name honest instead. Both the protocol and its one new `FocusData` adapter live in
   `Packages/FocusData/` — not `FocusCore/Ports/`, since the engine never consults it — sharing the
   existing single physical `ModelContainer` (extending, not duplicating, the AC-12 "one container"
   invariant `settings-presets` already enforces).
3. **Notification and sound live as app-layer protocols, not `FocusCore` ports (ADR-0003).** Unlike
   `Clock` — which the engine actively consults every tick — nothing in `TimerEngine` ever reads or
   calls through a notification/sound abstraction; they are pure downstream side effects of state
   changes. Elevating them to `FocusCore` ports would widen the engine's port surface for something
   it never consumes.
4. **No new caching or concurrency tier.** The recent-task history is a ≤20-row table read in full on
   each keystroke (well within the ≤50ms NFR without a cache); the new adapter is an `actor`, matching
   `SessionStore`/`SettingsStore`'s existing concurrency model — no optimistic/pessimistic scheme
   needed since there is exactly one writer (the Engineer's own app instance).

Each tactical decision in later sections traces to one of these seeds.

## 5. Building block view

Unchanged three-layer style (ports/adapters, ADR-0002/0004 project-wide): `FocusCore` (frozen,
no I/O) → `FocusData` (SwiftData adapters) → `App/FocusBar` (composition root + UI). This feature
adds two new app-layer protocol-and-implementation pairs (`ADR-0003`) plus one new protocol+adapter
pair co-located in `FocusData` (`ADR-0002`); it also modifies two existing `FocusData` files (the
migration plan gaining a stage) and the composition root (wiring the new observers in).

**Correction (review round 3, R3-F9/S2-F7):** this section previously stated "it modifies zero
`FocusCore` types" — true when written, no longer true as of the round-2 fix commit (`dddace4`),
which added `SessionStoring.updateSessionTitle(_:for:)` — one new protocol method on the frozen
`SessionStoring` port in `Packages/FocusCore`. **Updated (review round 5, R5-F6):** that method
shipped with a default no-op extension, and this sentence still described it after batch 4 of round
4 deleted that default. The default is gone, deliberately and permanently — it had won witness
selection over `SessionStore`'s own implementation, so every production title write went to `{}` and
AC-14 never persisted (round 4, R4-F14). There is now no default, and a conformer that omits the
method fails to compile. This is a narrow,
additive extension of an existing port, not a new `FocusCore` type and not a change to
`TimerEngine`/`FocusSession`'s own contract — spec §3's "No engine API changes" still holds, and
spec §8 OQ2 explicitly sanctions extending `SessionStoring` as the default resolution for
chained-intent persistence. `ADR-0002`'s own Decision outcome is amended to record this narrow
carve-out (see that ADR's Consequences section) rather than left contradicting the shipped code.

**Exception, noted explicitly (review round 2, R2-F2):** `NotePromptModel`'s upgrade-eligibility
boundary (which historical sessions predate this feature, so an upgrader with existing history isn't
flooded with one note prompt per popover-open) is tracked in
`UserDefaults` (`NotePromptBoundaryStoring`, `App/FocusBar/Popover/NotePromptModel.swift`) — the
FIRST use of `UserDefaults` anywhere in this codebase. `CLAUDE.md`'s "the coordinator is the only
path to the store" rule governs durable SESSION/SETTINGS data, which this is not: it is one Bool +
one optional session id, established exactly once and never revised, closer to a feature flag than
session data. Recorded here rather than silently, since every other piece of app-layer state so far
has lived behind `SessionPersistenceCoordinator`/SwiftData.

**Internal decomposition (new/modified paths only):**

```
App/FocusBar/
├── Notifications/         <NEW — NotificationManager (protocol + UNUserNotificationCenter adapter)>
├── Sound/                 <NEW — SoundPlayer (protocol + NSSound adapter)>
├── FocusBarApp.swift                          <MODIFIED — wirePersistence() registers notifier+sound
│                                                  as coordinator observers (ADR-0001); bumps the
│                                                  resolved schema from SchemaV2 to SchemaV3>
├── Session/
│   └── SessionPersistenceCoordinator.swift   <MODIFIED — sole owner + fan-out (ADR-0001)>
├── Popover/
│   └── FocusPickerView.swift                 <MODIFIED — autocomplete + note-prompt>
└── Settings/
    └── SettingsView.swift                    <MODIFIED — new "Notifications & Sound" section>

Packages/FocusData/Sources/FocusData/
├── SessionEnrichmentStoring.swift <NEW — the one new protocol (ADR-0002); lives here, not
│                                     FocusCore/Ports/, since the engine never consults it (same
│                                     reasoning as ADR-0003)>
├── SessionEnrichmentStore.swift   <NEW — actor adapter implementing it, sharing the existing
│                                     physical ModelContainer>
└── Schema/
    ├── SchemaV1.swift             <MODIFIED — SessionSchemaMigrationPlan.schemas/.stages gains
    │                                 a SchemaV2 → SchemaV3 lightweight stage>
    └── SchemaV3.swift             <NEW — 3 new @Model types, additive only (sad §2 hard constraint)>
```

**C4 Container (L2):**

```mermaid
C4Container
    title session-flow — Containers

    Person(engineer, "Engineer")

    Container_Boundary(app, "FocusBar") {
        Container(popover, "Popover / FocusPicker", "SwiftUI", "Intent capture + autocomplete; passive note-prompt")
        Container(settings, "SettingsView", "SwiftUI", "Existing settings window + new Notifications & Sound section")
        Container(controller, "SessionController", "Swift", "Owns TimerEngine; the single source of state changes")
        Container(coordinator, "SessionPersistenceCoordinator", "Swift", "Sole owner of onStateChange; persists, then fans out to registered observers (ADR-0001)")
        Container(notifier, "NotificationManager", "UserNotifications", "Requests/delivers actionable notifications; app-layer protocol (ADR-0003)")
        Container(sound, "SoundPlayer", "NSSound", "Plays a calm completion sound; app-layer protocol (ADR-0003)")
        Container(enrichStore, "SessionEnrichmentStore", "SwiftData actor", "Note/history/mute adapter for SessionEnrichmentStoring (ADR-0002)")
    }

    ContainerDb(db, "SwiftData store", "SQLite-backed", "One shared physical container: sessions, settings, + new note/history/mute tables (SchemaV3)")
    System_Ext(notifCenter, "macOS Notification Center", "Delivers the notification; routes the tapped action back")

    Rel(engineer, popover, "Types intent, reads/answers the note prompt", "local UI")
    Rel(engineer, settings, "Toggles mute", "local UI")
    Rel(popover, controller, "Issues start/command", "in-process call")
    Rel(controller, coordinator, "onStateChange (sole owner)", "closure callback")
    Rel(coordinator, db, "Existing session/settings read-write (unchanged)", "SwiftData")
    Rel(coordinator, enrichStore, "Attach note / record task name", "in-process call")
    Rel(coordinator, notifier, "Forwards a live completion (registered observer)", "in-process call")
    Rel(coordinator, sound, "Forwards a live completion (registered observer)", "in-process call")
    Rel(enrichStore, db, "Reads/writes note, history, mute", "SwiftData")
    Rel(notifier, notifCenter, "Requests delivery", "UNUserNotificationCenter")
    Rel(notifCenter, notifier, "Delegate callback on tapped action", "UNUserNotificationCenter")
    Rel(notifier, controller, "Issues the tapped action's command", "in-process call")
```

## 6. Runtime view

Flows are ordered to match spec §4's US-01 → US-07 sequence.

### Flow D (US-01): manual start with an optional intent (AC-01, AC-02)

```mermaid
sequenceDiagram
    actor User as Engineer
    participant UI as <ui>
    participant Service as <service>
    participant DataStore as <data-store>

    User->>UI: Opens the focus picker at idle
    User->>UI: Types a task name (an intent)
    alt intent is up to 200 characters
        UI->>UI: Accepts every typed character
    else intent would exceed 200 characters
        UI->>UI: Refuses input past the 200th character — never blocks starting
    end
    User->>UI: Starts the focus, with or without an intent — always optional
    UI->>Service: Starts the focus, carrying the typed intent
    Service->>DataStore: The session runs, carrying that intent for its duration
    Service-->>UI: The intent is shown in the popover for the session's duration
```

### Flow F (US-01, US-05): a chained focus inherits its intent (AC-14, AC-15)

```mermaid
sequenceDiagram
    actor User as Engineer
    participant Service as <service>
    participant DataStore as <data-store>

    Note over Service: A manually-started focus is running, carrying a typed intent
    Service->>Service: The focus completes; auto-start (or "Start Next") chains into the next focus
    Note over Service: The chained focus starts with no user interaction — its intent is never shown for editing
    Service->>DataStore: The chained focus inherits the immediately preceding focus's intent, unchanged
    Note over Service,DataStore: Inheriting does not move that name's position in the recent-task history — only a manual entry does
    alt the Engineer edits the stored rhythm while the chained focus is running
        Service-->>Service: The inherited intent is unaffected — intent and rhythm are independent per-segment properties
    end
```

### Flow E (US-02): autocomplete from recent-task history (AC-03, AC-04)

```mermaid
sequenceDiagram
    actor User as Engineer
    participant UI as <ui>
    participant Service as <service>
    participant DataStore as <data-store>

    Note over DataStore: The recent-task history already holds up to 20 unique names
    User->>UI: Types the first character into the intent field
    UI->>Service: Requests matching suggestions
    Service->>DataStore: Reads case-insensitive prefix matches (up to 5), most-recent-first
    DataStore-->>UI: Returns the matching entries
    User->>UI: Selects a suggestion or keeps typing
    User->>UI: Completes the focus with the chosen (or typed) name
    alt the name already exists in history (case-insensitive)
        DataStore->>DataStore: Moves that entry to most-recent — no duplicate created
    else the name is new and history already holds 20 entries
        DataStore->>DataStore: Evicts the least-recently-used entry, then adds the new one
    else the name is new and history has room
        DataStore->>DataStore: Adds the new entry
    end
```

### Flow 1 (US-03): live completion → notification → action tap (AC-07)

```mermaid
sequenceDiagram
    actor Engineer
    participant Controller as SessionController
    participant Coordinator as SessionPersistenceCoordinator
    participant Notifier as NotificationManager
    participant Sound as SoundPlayer
    participant NotifCenter as macOS Notification Center

    Controller->>Coordinator: onStateChange (planned duration reached, live)
    Coordinator->>Coordinator: persist to the existing session/settings store
    Coordinator->>Notifier: forward the live completion
    Coordinator->>Sound: forward the live completion
    Sound->>Sound: play the calm completion sound
    Notifier->>NotifCenter: request delivery (actions matching the resulting state)
    NotifCenter->>Engineer: displays the notification
    Engineer->>NotifCenter: taps an action
    NotifCenter->>Notifier: delegate callback (action + the notification's id)
    Notifier->>Controller: issue the matching command (if still current — Flow 2)
    Controller-->>Engineer: popover/menu bar reflect the new state
```

**Corrected (review round 6, R6-F12):** "request delivery (actions matching the resulting state)"
above is the CURRENT-generation case only. Round 5 (R5-F12) added a second informational path this
diagram did not yet describe: if the observation generation this completion was issued for has
already been superseded by the time delivery is prepared — `NotificationManager.handleLiveCompletion`
sees `!isCurrent`, which since review round 12 (R12-F8) also covers a later transition still awaiting
its fan-out (Flow 2's note) — the request is downgraded to informational, no action buttons, the same
shape Flow J below describes for the auto-start-already-chained case. Delivering buttons
`handleTappedAction` is guaranteed to reject (Flow 2's own no-op) was judged a worse outcome than
simply saying so. Both informational triggers share the informational CATEGORY (no action
buttons), not the copy: `informationalRequest(like:)` keeps the superseded actionable request's own
title and body and swaps only its category, while Flow J's text comes from `makeRequest`'s
`.focus`/`.breakRunning` branches. So a superseded notification can read, say, "Ready for a break."
with no button under it. (Corrected, review round 7, R7-F7 — this sentence said the two "converge on
the same … copy".) This note exists so a reader of this flow finds the second path, rather than only
Flow J.

### Flow 2 (US-03): stale notification action is a no-op (AC-09)

```mermaid
sequenceDiagram
    actor Engineer
    participant NotifCenter as macOS Notification Center
    participant Notifier as NotificationManager
    participant Controller as SessionController

    Note over NotifCenter: A notification issued for session A is still showing
    Engineer->>Controller: Meanwhile starts/cancels manually — the engine is now on session B
    Engineer->>NotifCenter: Taps the action on session A's (now stale) notification
    NotifCenter->>Notifier: Delegate callback (action, A's notification id)
    Notifier->>Notifier: Is A's id the current staleness token, with no transition still in flight?
    alt a later transition superseded A (stale)
        Notifier->>Notifier: No-op — dismiss the notification only, no command issued
    else A is still the current notification (valid)
        Notifier->>Controller: Issue the matching command
    end
```

What the check compares (review round 11, R11-F5). Not a session id: `NotificationManager` keeps one
staleness token, the id of the one notification currently allowed to issue a command. It arms the
token when it delivers an actionable notification for the current transition. It clears the token
when it observes any later transition, of any origin (`observe` → `run(_:generation:)` →
`clearStaleTokenIfCurrent`). The token alone was not enough. The coordinator fans a transition out
only after its store write lands, and `observe` clears only once its `Task` runs. In either gap
`controller.state` had already moved on while A's id still matched, and the tap dispatched against
session B. So `handleTappedAction` also treats the tap as stale in two cases:
`transitionFanOut.hasTransitionAwaitingFanOut` (the coordinator's owed-vs-fanned-out write
counters), or an `observe` whose `Task` has not started. Both gaps end in a clear, so this changes
when a tap becomes a no-op, not which taps count. Pinned by
`SessionFlowIntegrationTests.staleTapDuringAnInFlightWriteIsANoOp` (held writes, tapped through the
installed delegate) and `NotificationManagerStalenessTests.tapBeforeTheObservationsClearHasRunIsANoOp`.
The same window has a delivery side (review round 12, R12-F8). A completion whose own fan-out lands
while a later transition still awaits its fan-out is delivered informational, and no token is armed:
`handleLiveCompletion` treats a pending fan-out as superseded, as it does a newer `observe`.
Otherwise the notification would offer a button the tap side is guaranteed to reject. Pinned by
`completionDeliveredBehindAPendingTransitionIsInformational`. Both conditions are read after
`handleLiveCompletion`'s authorization check, so a transition the Engineer makes while that check is
in flight also counts (review round 13, R13-T1:
`NotificationManagerStalenessTests.fanOutPendingDuringTheAuthorizationCheckDowngrades`). The two
integration tests pinned above also assert which guard fired, not only the outcome (R13-T2/S2): the
stale-tap test requires A's token untouched after the tap (no fan-out had cleared it, so the id
check could not have been what rejected it), and the delivery test requires that no later write had
finished when A was delivered (so no newer `observe` had run, and the generation check could not
have downgraded it). The token is armed before the notification is posted, not after, so a
transition observed while the post is in flight clears it (review round 14, R14-T2:
`NotificationManagerStalenessTests.transitionDuringTheAddLeavesNoStaleToken`). That notification
was current when checked, so it is posted with its buttons; with its token cleared, their tap is a
no-op (review round 15, R15-S1; the same test taps the posted button and requires the controller
unchanged, review round 16, R16-S2). Likewise, a manual focus start clears the token before its
permission request, not after that call returns (review round 15, R15-T1:
`NotificationManagerStalenessTests.tokenIsClearedWhileThePermissionRequestIsHeld`), and the
permission request's one-shot is spent before that call, so a second manual start while the first
request is still open does not ask again (review round 16, R16-T1:
`NotificationManagerStalenessTests.secondManualStartDuringAHeldPermissionRequestDoesNotRequestAgain`). The invariants this
rests on also have tests: `currentTapWorksWhileTheStoreIsFailing` shows the gate reopens whatever a
write's outcome, and `tapOnACompletionFannedOutBehindLaterCommandsIsANoOp` shows the fan-out
generation is captured when the transition happens (R12-F1/F2).

### Flow J (US-03): auto-start already chained by notification time (AC-07b)

```mermaid
sequenceDiagram
    actor User as Engineer
    participant Service as <service>
    participant External as <external-system>

    Note over Service: A focus or break's planned duration is reached; auto-start is enabled
    Service->>Service: The engine immediately chains into the next segment
    Service->>External: Requests notification delivery for the completion that just happened
    Note over Service: By the time the notification is prepared, the next segment is already running
    External-->>User: Displays an informational notification — no action buttons, since there is nothing left to start
```

### Flow C (US-03, US-05): reconciled completion — no notification, note still eligible (AC-08, AC-13)

```mermaid
sequenceDiagram
    actor User as Engineer
    participant UI as <ui>
    participant Service as <service>
    participant DataStore as <data-store>

    Note over User,DataStore: A focus or break finished while the app was asleep or not running
    User->>UI: Relaunches or wakes the Mac
    UI->>Service: Triggers restore/reconcile
    Service->>DataStore: Reconciles and persists the completed segment normally
    alt reconciled segment is a focus that already carries a note from an earlier session
        DataStore-->>Service: The previously attached note is preserved, not overwritten
    end
    alt reconciled segment is a focus
        Service-->>UI: Becomes eligible for the post-session note prompt (next popover open)
    else reconciled segment is a break
        Service-->>UI: No note prompt — notes are a focus-only concept
    end
    Note over Service: No notification and no sound fire for this reconciliation — only a live completion does
```

### Flow G (US-05): post-session note prompt (AC-12)

```mermaid
sequenceDiagram
    actor User as Engineer
    participant UI as <ui>
    participant Service as <service>
    participant DataStore as <data-store>

    Note over DataStore: One or more completed live focuses are not yet noted
    User->>UI: Opens the popover
    UI->>Service: Asks whether a note prompt is owed
    Service->>DataStore: Finds the oldest unnoted focus
    DataStore-->>UI: Offers a one-line note prompt for that focus
    alt Engineer types up to 200 characters and submits
        UI->>DataStore: Attaches the note to that specific session
    else Engineer skips
        UI->>DataStore: Marks that session resolved with no note — permanently, never re-asked
    end
    Note over UI: The next-oldest unnoted focus's prompt, if any, becomes available next time the popover opens
```

### Flow H (US-06): remove a history entry (AC-05)

```mermaid
sequenceDiagram
    actor User as Engineer
    participant UI as <ui>
    participant Service as <service>
    participant DataStore as <data-store>

    User->>UI: Opens the recent-task history list (in Settings)
    User->>UI: Taps the trailing "×" on one specific entry
    UI->>Service: Requests removal of that one name
    Service->>DataStore: Removes only that entry
    DataStore-->>UI: Every other entry is unaffected; already-recorded sessions keep their own titles unchanged
```

"Never appears in autocomplete again" also covers a popover already open once: its hosted content
outlives each open, and the picker used to load the names only on its first appearance, so a name
removed in Settings could stay suggested until the picker was rebuilt (review round 19, R19-S1 —
shown in a test window that is never closed; for the real `NSPopover` reasoned from
`MenuBarController.onWillShowPopover`'s doc, not reproduced in the app). The pre-open hook now bumps
a `PopoverOpenSignal`, `FocusPickerView` reloads the names on each bump, and it offers suggestions
only from names loaded for the current bump, so the previous open's names are never shown while the
new read is in flight, and a cancelled older load never writes (round 20, R20-S1/R20-T2:
`CompositionEnrichmentSurfaceTests.removedNameIsNoLongerSuggestedAfterTheNextPopoverOpen`, checked on
the first layout after the hook; `FocusPickerAutocompleteTests.cancelledLoadNeverOverwritesANewerOne`).
**Run against the real app** (review round 21, R21-S1; 2026-09-27, by hand, signed + sandboxed
`make run` build at `47c8f66`, by Andrii R): with a recorded name and "cl" typed, the suggestion
was still offered after closing and reopening the popover twice (so SwiftUI does re-run the
`.task(id:)` reload inside a reopened `NSPopover` — the gate never left the list empty); after
removing the name in Settings and reopening, it was not suggested at any point, and did not return
on a further reopen. Observed by eye, so "not at any point" means no visible frame; frame-level
timing inside the real popover remains unmeasured.

### Flow I (US-07): notification permission declined — the rest keeps working (AC-10)

```mermaid
sequenceDiagram
    actor User as Engineer
    participant UI as <ui>
    participant Service as <service>
    participant External as <external-system>

    User->>UI: Starts the first focus after this feature ships
    Service->>External: Requests notification permission (lazy, first-use only)
    User->>External: Declines
    Note over Service: The app never asks again through its own prompting
    loop Every later focus/break completion
        Service->>External: Checks the current authorization status before attempting delivery
        External-->>Service: Still declined — no notification is delivered
        Service->>Service: Sound, the note prompt, and focus intent continue working normally
    end
    Note over UI: A "Notifications & Sound" Settings section states notifications are off and how to turn them on
    alt Engineer later grants permission via System Settings
        Service->>External: The next check succeeds — notifications resume, no app-side reset needed
    end
```

**Non-runtime AC:** AC-06 (authorization/access boundary) is a static App Sandbox property — no
dynamic runtime steps beyond the sandbox itself; no flow needed. AC-11 (sound + mute) is already
shown as a parallel step inside Flow 1 (the design-seeded live-completion flow above).

**Coverage check.**

| US | Flow(s) |
|---|---|
| US-01 | D, F |
| US-02 | E |
| US-03 | 1, 2, J, C |
| US-04 | 1 (parallel sound step; no dedicated flow needed) |
| US-05 | F, C, G |
| US-06 | H |
| US-07 | I |

| AC | Shown by |
|---|---|
| AC-01, AC-02 | Flow D |
| AC-03, AC-04 | Flow E |
| AC-05 | Flow H |
| AC-06 | Non-runtime N/A — static App Sandbox property |
| AC-07 | Flow 1 |
| AC-07b | Flow J |
| AC-08, AC-13 | Flow C |
| AC-09 | Flow 2 |
| AC-10 | Flow I |
| AC-11 | Flow 1 (parallel step) |
| AC-12 | Flow G |
| AC-14, AC-15 | Flow F |

Every §4 user story maps to ≥1 flow; every §5 AC maps to a flow, a branch, or an explicit N/A. No
gaps.

## 7. Deployment view

<!-- N/A: this feature adds zero new deployment units — it ships inside the same signed, sandboxed
     FocusBar.app bundle as every prior feature, with no new process, no server, and no scaling
     concern (single Engineer, single Mac, no network per spec N4). "Monitoring" in the conventional
     sense doesn't apply either — there is no telemetry (N4); the spec's own §7 KPIs are measured via
     manual dogfood-log entries, not an automated metrics pipeline, so there is nothing for this
     section to instrument. Not lazily N/A: `sdd:classify-size`'s M rating came from PR count / new
     module+migration count / breaking-change signals, none of which imply a deployment change. -->

## 8. Crosscutting concepts

| Concept | Convention | Where defined |
|---|---|---|
| Concurrency | `@MainActor` for all UI/controller-touching code (`NotificationManager`'s delegate callback re-enters main before issuing a command); `actor` for `SessionEnrichmentStore`, matching `SessionStore`/`SettingsStore` | brownfield scan; here |
| Error handling | Typed `throws` + a per-adapter sentinel `enum ...Error: Error`; no `fatalError` on a recoverable path | CLAUDE.md; existing `TimerError`/store error patterns |
| ID strategy | `UUID` for any new row identity, matching `FocusSession.id` | `focusbar_v1_plan.md` §7 |
| Sendability | All new app-layer DTOs crossing an actor/task boundary conform to `Sendable`, matching every existing `FocusCore` type | brownfield scan |
| Internationalisation | N/A — single language (English UI strings), unchanged | — |
| Observability | N/A — no telemetry (N4); spec §7 KPIs are dogfood-log entries, not metrics | spec §7 |
| Events | None — no event bus in v1 (`docs/architecture-map.md`); the coordinator's synchronous fan-out (ADR-0001) is the only propagation mechanism this feature adds | ADR-0001 |
| Notification permission | `NotificationManager` checks `UNUserNotificationCenter`'s current authorization status immediately before every delivery attempt — never cached — so a later grant via System Settings resumes notifying without any app-side reset (spec AC-10) | spec AC-10 |
| Citation style | Cite by symbol name, not line number, in all new doc comments and this SAD | CLAUDE.md |

## 9. Architecture decisions

| # | Title | Status | Section |
|---|---|---|---|
| 0001 | Coordinator-owned state-change dispatcher | Accepted | §4 |
| 0002 | Single `SessionEnrichmentStoring` port for note, history, and mute | Accepted | §4 |
| 0003 | App-layer protocols for notification and sound, not `FocusCore` ports | Accepted | §4 |

ADR files live under `docs/features/session-flow/adr/NNNN-<title>.md`.

## 10. Quality requirements

**QG-1. Live-only signalling**
- **When:** a focus or break's planned duration is reached while FocusBar is actively running (a
  live completion) — vs. a segment discovered already-complete via `reconcile()` on relaunch/wake
  (a reconciled completion).
- **Then:** the live case fires notification + sound "within the existing ≤1s tick cadence (N2) of
  the triggering completion" (spec §6, verbatim); the reconciled case fires neither, ever.
- **How verify:** host-loop test with an injected `Clock` asserting delivery latency for the live
  case; a `reconcile()`-path test asserting zero `NotificationManager`/`SoundPlayer` invocations for
  the reconciled case.

**QG-2. Durability without loss**
- **When:** a note is attached to a completed focus, and that same session is later reconciled again
  (e.g. a sleep/wake cycle revisiting an already-recorded session).
- **Then:** the previously attached note is neither lost nor silently overwritten (AC-13); the
  note-attach write itself meets "Note-attach write | ≤ 50 ms p95" (spec §6, verbatim).
- **How verify:** a persistence test attaching a note, re-invoking `reconcile()` for the same session
  id, and asserting the note field is unchanged; a benchmark asserting ≤50ms p95 over 100 iterations,
  matching `SettingsStore`/`SessionStore`'s existing benchmark convention.

**QG-3. Non-intrusiveness**
- **When:** the Engineer types a character into the focus-intent field with an existing recent-task
  history; separately, a focus completes and a note prompt becomes eligible.
- **Then:** suggestions render within "Autocomplete suggestion latency | ≤ 50 ms p95 from keystroke
  to offered list" (spec §6, verbatim); the note prompt never activates the app or steals window
  focus — it only appears the next time the Engineer opens the popover on their own.
- **How verify:** an in-process benchmark for the latency number; a behavioral test asserting no
  `NSApp.activate` (or equivalent) call occurs when a note becomes eligible.

## 11. Risks and technical debt

| Risk / debt | Severity | Mitigation | Owner |
|---|---|---|---|
| Whether `UNUserNotifications`/`NSSound` need a new App Sandbox entitlement in `project.yml` — the brownfield scan's "likely not" is inferred from Apple docs, not verified in this repo | Medium | Verify empirically against a signed build (`make run`) at the start of implementation, before any task assumes no entitlement change | Tech Lead |
| `SessionPersistenceCoordinator`'s registered-observer array (ADR-0001) has no unregister path in v1 | Low | Acceptable — the composition root creates exactly one `NotificationManager` and one `SoundPlayer` for the app's lifetime; revisit only if a future feature needs dynamic registration | Tech Lead |
| The coordinator's responsibility widens from pure persistence to persistence-then-dispatch (ADR-0001) | Low | Keep the two concerns structurally separate in code (a distinct dispatch method, not interleaved logic); revisit if a third observer type emerges | Tech Lead |
**Resolved spec §8 Open Questions (both were due "before `sdd:design`" — resolved now, not
re-deferred):**
- **OQ3 (history-entry removal widget):** a trailing "×" button on each row, matching the
  `.borderless` button convention `SettingsView`'s existing preset picker already uses — no new UI
  pattern introduced.
- **OQ4 (System Sounds):** confirmed as spec's stated default — `Glass` for focus-end, `Pop` for
  break-end.
- **OQ2 (note-attachment persistence shape):** superseded by ADR-0002 — note/history/mute
  persistence lives in a new, separate `SessionEnrichmentStoring` port. **Corrected (review round 4,
  R4-F13):** this entry used to end "not an extension of the frozen `SessionStoring` port", which
  contradicted the Correction recorded in §5 of this same document. `SessionStoring` *was* narrowly
  extended, by exactly one method (`updateSessionTitle`), for chained-intent persistence — spec §8
  OQ2 explicitly sanctions that, and ADR-0002 carries the amendment. NOTE persistence remains
  entirely on the separate port, which is what ADR-0002's decision was actually about. See §5's
  Correction paragraph, which is canonical.
- **OQ1 (SchemaV3 migration shape):** resolved by sad §2's hard constraint (additive-only, new
  `@Model` types, one `.lightweight` stage on `SessionSchemaMigrationPlan`).

**Accepted debt (acceptable in v1, plan to fix later):**
- The single-slot, oldest-first note-prompt queue (spec AC-12) can lag behind reality if the Engineer
  goes several days without opening the popover — acceptable, since notes are explicitly low-friction
  and skippable, not a guaranteed capture mechanism.
- **The note prompt's Save button is wired by no test; Skip's own headless coverage was added round 6**
  (review round 5, R5-F4; round 6, R6-F7). `NotePromptView`'s Save is `.borderedProminent`, which does
  not bridge to a discoverable `NSButton` in a headless `NSHostingView` — only the `.borderless` Skip
  does. Measured: deleting the entire `Button("Save")` leaves the **full app bundle green**. Round 4
  shipped a test over this gap that invoked its own `onSubmit` and asserted the value it had just
  written; round 5 deleted it rather than keep a test that cannot fail. Round 5 also left Skip and
  `PopoverView`'s own `onSubmit`/`onSkip` closures pinned by nothing — deleting Skip, or swapping the
  closures at the `PopoverView` call site, shipped green (R6-F7). Round 6 closed the Skip half: a real
  `performClick(nil)` on the hosted button proves `NotePromptView`'s own wiring
  (`NotePromptViewTextSurvivalTests.hostedSkipButtonInvokesOnSkip`), and a second test constructs
  `PopoverView` itself with a pending prompt and clicks the button IT renders
  (`PopoverViewNotePromptTests.hostedSkipButtonThroughPopoverViewReachesTheModel`) — both
  mutation-verified: severing `onSkip`'s wiring turns both red. That second test cannot additionally
  prove the closures were not swapped with `submit`'s: `onSkip`'s own type, `() -> Void`, has no access
  to the typed note text, so a swap that routes Skip's click into `submit("")` is behaviourally
  identical to `skip()` for an untyped note — a genuine equivalence at this call site, not a test gap.
  What remains uncovered is Save alone: the field's two-way binding
  (`NotePromptViewTextSurvivalTests.hostedNoteFieldIsGenuinelyBound`) and every failed-save branch at
  the model layer (`NotePromptModelTests`) are covered, but no test clicks a real Save button because
  none is headlessly discoverable. Exit condition: if a SwiftUI release makes the button discoverable,
  `findAllButtons(in:)` on that view returns 2 instead of 1 — click the real button and close this.
  Owner: Andrii R.
- **The launch delegate's choice of `makeLaunchRestoreTask` is unreachable by the app-bundle suite**
  (review round 5, R5-F13). `AppDelegate.applicationDidFinishLaunching` is skipped wholesale under
  `isRunningUnitTests`, so replacing its call with a bare `Task { await coordinator.restore() }`
  leaves the gate green. The ordering *inside* `makeLaunchRestoreTask` is pinned
  (`LaunchRestoreBoundaryOrderingTests`). The delegate's tail is `completeLaunchWiring`, which two
  tests call directly (`completeLaunchWiringMenuTargetOpensTheSameWindowController`,
  `concurrentLaunchEstablishmentsEstablishTheBoundaryOnce`). Since review round 7 (R7-F1/R7-F2)
  every parameter on the delegate's path through `makeLaunchRestoreTask`, `completeLaunchWiring`,
  `wirePersistence` and `makePersistence` is required, since round 8 (R8-F1/R8-F2) so are the
  view inputs `wirePersistence` hands on — `PopoverView.persistenceAware` and
  `SettingsView.init(model:...)` — and since round 9 so are `wireNotificationAndSound`'s
  `soundPlayer:` (R9-F1) and `FocusPickerView.init`'s `enrichmentStore:` (R9-F9), so leaving one of
  those arguments out is a compile error. Three hops are pinned by tests instead, because an
  argument can be dropped there and still compile (corrected, round 9, R9-F8 — this said one):
  `makePersistence` forwards into `SessionPersistenceCoordinator.init`'s still-defaulted
  `settingsStore:`/`enrichmentStore:` (spec §8, R2-F17's residual;
  `SessionFlowIntegrationTests.enrichmentStoreSharesOnePhysicalContainer`,
  `CompositionSettingsWiringTests.launchProductionStoreWiringThreadsDurabilityAndSettingsStoreIntoTheCoordinator`);
  `PopoverView.persistenceAware`'s own body is a memberwise call into optionals
  (`PopoverViewTests.persistenceAwareForwardsEveryInput`); and `PopoverView.focusPicker` passes
  `enrichmentStore ?? NoOpSessionEnrichmentStoring()`, so a popover built without a store falls back
  silently (`PopoverViewTests.injectedEnrichmentStoreReachesTheFocusPicker`,
  `CompositionEnrichmentSurfaceTests.wiredPopoverOffersAutocompleteFromTheRealStore`). What remains
  unobservable is the delegate's choice of WHICH function to call, and WHICH VALUES it passes
  (`UserDefaults.standard`, `stores.enrichment`), since no test runs the delegate — only whether it
  passes each argument is enforced. Corrected twice: round 6's version said the rest of the tail was
  "covered via `completeLaunchWiring`" while `wirePersistence`, one hop below, still took defaulted
  `notePrompt:`/`restoreTask:`/`coordinator:` optionals (mutation-proven, round 7); round 7's said
  what remained was "not what it passes", which overstated what a required parameter enforces
  (round 8, R8-F6). Same class as the residuals `resolveLaunchStores` already records for itself.
  Owner: Andrii R.
- **The focus picker's start buttons are pressed by no test: whether each invokes its model action,
  with its own duration, is unobserved** (review round 9, R9-F9 — accepted debt, decided by Andrii R
  in the round-9 review, 2026-09-25; recorded in `_review/review-2026-09-25-round9.md`; confirmed by
  the owner when asked directly in round 10, `_review/review-2026-09-25-round10.md`). The title is
  NOT part of this debt. Round 8 moved title supply into the model (R8-F3), and round 9 moved
  `onStart` there too: `FocusPickerModel` captures it at `FocusPickerView.init`, and the buttons call
  parameterless `model.commit()` / `model.startQuickPick(_:)`, so `body` holds no closure that sees
  the title. The one site that could drop it, `FocusPickerView.init`, is pinned by
  `PopoverViewTests.popoverStartActionCarriesTheTitle` (mutation CPv-init RED, round 9). An earlier
  version of this entry recorded a title-dropping button rewrite (mutation CPv) as accepted debt
  "decided by Andrii R"; no such decision had been made, and asked in round 9 the owner reopened it
  — it was fixed rather than accepted. What remains: the buttons are
  `.borderedProminent`/`.bordered`, which do not bridge to an `NSButton` headlessly (measured, round
  9: an idle popover renders none but "Settings…"), so a button that calls nothing (mutation BA-drop)
  or a quick-pick that starts the wrong duration (BA-dur) passes the full bundle. Restyling them to
  `.borderless` (how the settings preset buttons were closed, round 14) would change the primary
  call-to-action's look, and data-driving them would still leave BA-drop; the owner chose to record
  the debt. Exit condition: if a SwiftUI release makes these buttons discoverable,
  `findAllButtons(in:)` over an idle popover returns more than the "Settings…" button —
  `popoverRenderedSettingsButtonOpensTheRealWindow`'s `buttons.count == 1` then fails and says so —
  click each start button and assert the started duration and `controller.displayedIntent`.
  Owner: Andrii R.
- **The two notification-center delegate methods' bodies run in no test** (review round 10, R10-F1
  — accepted debt, decided by Andrii R in the round-10 review, 2026-09-25; recorded in
  `_review/review-2026-09-25-round10.md`; wording corrected in round 11, R11-F6, which found the
  earlier text listing the forward as covered). `UNNotificationResponse` and `UNNotification` have
  no usable public initializer, so neither
  `NotificationManager.userNotificationCenter(_:didReceive:withCompletionHandler:)` nor
  `userNotificationCenter(_:willPresent:withCompletionHandler:)` can be driven from a test.
  **`didReceive`:** its one statement — reading `response.notification.request.identifier` and
  `response.actionIdentifier` and forwarding them to
  `receiveTappedAction(notificationID:actionIdentifier:completion:)` — is untested; deleting that
  call, or swapping its two arguments, would leave every notification button dead with the gate
  green (mutations TAP-delegateNoForward, TAP-delegateSwap, round 11). Tests cover
  `receiveTappedAction` onward — the main-actor hop, `handleTappedAction`'s dispatch, the completion
  handler — entered through `fakeCenter.delegate as? NotificationManager`, the delegate
  `wireNotificationAndSound` installs, by `SessionFlowIntegrationTests.delegateEntryTapIssuesItsOwnCommand(tap:)`
  and `wireNotificationAndSoundWiresBothObserversTheControllerAndTheMuteStore`.
  **`willPresent`:** its one statement passes `presentationOptionsWhileAppIsActive` to the
  completion handler; the constant is asserted (`willPresentOptionsAllowBannerWithoutSound`), the
  forward is not (WP-willPresentEmpty, round 11). Exit condition: if a UserNotifications release
  gives either type a usable initializer, drive the delegate methods directly and close this.
  Owner: Andrii R.
- **`declinedPermissionGuidanceRenders` has a 2 pt measurement window** (review round 5, R5-F3). The
  guidance string cannot be asserted directly: measured twice over, a static SwiftUI `Text` is
  invisible both to `NSTextField` discovery and to the AppKit accessibility tree (which exposes only
  the four editable rhythm fields). The test therefore asserts a rendered-row height delta, with
  reject at 15.0 pt (three `Divider()`s) and accept at 17.0 pt (one caption row). If a future OS
  changes caption metrics enough to close that window, delete the test rather than re-tune it a third
  time. Owner: Andrii R.

## 12. Glossary

| Term | Meaning |
|---|---|
| Focus intent | The optional single-line task name captured before a focus starts; already flows through the frozen `FocusCore` contract as `FocusSession.title` |
| Post-session note | The optional one-line "what did you complete?" text captured after a focus ends; app+persistence-layer only, never touches the frozen `FocusSession` |
| Recent-task history | The local, 20-entry-capped, case-insensitive-deduped list of past focus-intent names powering autocomplete |
| Live completion | A `FocusSession` emitted while FocusBar was actively running and ticking — the only kind that triggers a notification or sound |
| Reconciled completion | A `FocusSession` materialized after the fact via `TimerEngine.reconcile()` on relaunch/wake — never triggers a notification or sound |
| Chained focus | A focus entered via `startNext()` or auto-start, as opposed to a manual `start()` from `.idle`; inherits its intent at the app layer (spec AC-14) |
| Stale notification action | A notification action tapped after the engine has moved on to a different, currently-active session — resolved as a silent no-op (spec AC-09, sad §6 Flow 2) |
