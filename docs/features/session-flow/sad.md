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

<!-- Decision overrides (¶4) — populated by the critic resolution loop, empty otherwise. -->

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
entirely inside the existing FocusBar app; it introduces no new public contract or library surface.
The app's underlying native SwiftUI+AppKit choice is inherited from the project's foundational
architecture (`docs/adr/0002`, `docs/adr/0004`) and is not reconsidered here — no legitimate
alternative exists for this feature to weigh, so no new UI-architecture ADR is spawned for it.

**Top strategic choices (the seeds for ADRs):**

1. **State-change fan-out through a coordinator-owned dispatcher (ADR-0001).** `SessionController.onStateChange`
   is a single-assignment closure already claimed by `SessionPersistenceCoordinator`; sound and
   notifications must react to the same transitions without silently displacing persistence. The
   coordinator becomes the one owner of the closure and fans out to registered secondary observers
   after its own persistence work completes.
2. **One new persistence port, `SessionEnrichmentStoring` (ADR-0002).** Note-attach, recent-task
   history, and the sound-mute preference are all app-layer concerns the frozen `SessionStoring` /
   `SettingsStoring` ports must never absorb (spec §3 Non-goal). One new port + one new `FocusData`
   adapter, sharing the existing single physical `ModelContainer` (extending, not duplicating, the
   AC-12 "one container" invariant `settings-presets` already enforces).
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
adds two new app-layer protocol-and-implementation pairs (`ADR-0003`) plus one new port-and-adapter
pair (`ADR-0002`); it modifies zero existing `FocusCore` or `FocusData` types.

**Internal decomposition (new/modified paths only):**

```
App/FocusBar/
├── Notifications/         <NEW — NotificationManager (protocol + UNUserNotificationCenter adapter)>
├── Sound/                 <NEW — SoundPlayer (protocol + NSSound adapter)>
├── Session/
│   └── SessionPersistenceCoordinator.swift   <MODIFIED — sole owner + fan-out (ADR-0001)>
├── Popover/
│   └── FocusPickerView.swift                 <MODIFIED — autocomplete + note-prompt>
└── Settings/
    └── SettingsView.swift                    <MODIFIED — new "Notifications & Sound" section>

Packages/FocusData/Sources/FocusData/
├── SessionEnrichmentStore.swift   <NEW — actor adapter for SessionEnrichmentStoring (ADR-0002)>
└── Schema/SchemaV3.swift          <NEW — 3 new @Model types, additive only (sad §2 hard constraint)>

Packages/FocusCore/Sources/FocusCore/Ports/
└── SessionEnrichmentStoring.swift <NEW — the one new port (ADR-0002)>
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

**Critical flow 1: live completion → notification → action tap (AC-07)**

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
    NotifCenter->>Notifier: delegate callback (action + originating session id)
    Notifier->>Controller: issue the matching command
    Controller-->>Engineer: popover/menu bar reflect the new state
```

**Critical flow 2: stale notification action is a no-op (AC-09)**

```mermaid
sequenceDiagram
    actor Engineer
    participant NotifCenter as macOS Notification Center
    participant Notifier as NotificationManager
    participant Controller as SessionController

    Note over NotifCenter: A notification issued for session A is still showing
    Engineer->>Controller: Meanwhile starts/cancels manually — the engine is now on session B
    Engineer->>NotifCenter: Taps the action on session A's (now stale) notification
    NotifCenter->>Notifier: Delegate callback (action, session A's id)
    Notifier->>Controller: Compare session A's id against the current session
    alt current session ≠ A (stale)
        Notifier->>Notifier: No-op — dismiss the notification only, no command issued
    else current session = A (still valid)
        Notifier->>Controller: Issue the matching command
    end
```

## 7. Deployment view

<!-- 🎯 Why: the TOPOLOGY DevOps must know without reading the deploy charts — how many replicas,
     where the background worker lives, AT WHAT NUMBERS we scale.
     📋 Write: 2–3 sentences on topology + monitoring + concrete threshold numbers.
     📌 e.g. «500 authors → partition by quarter» (not «we'll think about scale later»).
     🎯 N/A allowed for XS/S that reuses an existing deployment unit with no change.
     Deployment-diagram scaffold → templates/deployment.md. -->

<Topology in 2–3 sentences. Where it runs, replicas, scaling thresholds.>

**Monitoring:**
- <Metrics — e.g. `<metric_name>`>
- <Alerts — e.g. «worker lag > 10 min → page on-call»>
- <Tracing — e.g. spans on the request boundary>

**Scaling thresholds:**
- <e.g. comfortable in one table up to N rows/year>
- <e.g. partition by quarter above N rows/year>

<!-- For XS/S with no deployment change: <!-- N/A: reuses existing deployment unit, no infra change --> -->

## 8. Crosscutting concepts

<!-- 🎯 Why: CROSS-CUTTING PATTERNS spanning several modules: logging, errors, authorization, ID
     strategy, events, caching. ⭐ The second-densest section. A pattern inside one module is NOT
     here; a project-wide convention belongs in the convention file.
     📋 Write: a table — concept / convention / where defined. One row per concept.
     📌 e.g. «sortable time-based IDs generated in the app layer» as a default from the convention file. -->

| Concept | Convention | Where defined |
|---|---|---|
| Logging | <e.g. structured, fields `module=<name>`> | <convention file §X or here> |
| Authentication | <e.g. token-based via middleware> | <convention file §X> |
| Error handling | <e.g. domain sentinel → ports error mapping → JSON> | <convention file §X> |
| ID strategy | <e.g. sortable time-based ID in the app layer> | <convention file §X> |
| Internationalisation | <e.g. N/A, single language> | — |
| Observability | <e.g. tracing on the request boundary> | — |
| Events | <module-specific patterns, if any> | <here> |

## 9. Architecture decisions

<!-- 🎯 Why: the REVERSE INDEX onto the adr/ folder. `ls adr/` gives the files; §9 gives the
     semantics — why they exist, which SAD section they attach to, what status.
     📋 Write: a 4-column table, one row per ADR. Mixed status is fine.
     📌 e.g. «0001 | Store content as a table of typed blocks | Accepted | §4». -->

| # | Title | Status | Section |
|---|---|---|---|
| <NNNN> | <imperative — e.g. "Use a sliding-window counter for rate limiting"> | Accepted | §<N> |
| <NNNN> | <imperative — e.g. "Co-locate the worker in the API process"> | Accepted | §<N> |

ADR files live under `docs/features/<slug>/adr/NNNN-<title>.md`.

## 10. Quality requirements

<!-- 🎯 Why: the QUALITY TREE — take a goal from §1 and break it into concrete leaves: tests,
     metrics, configs, drills. ⭐ Without §10, §1 is a manifesto. With §10 each declaration maps
     to something PROVABLE.
     📋 Write: per §1 goal — When / Then / How-verify. Numbers from spec §6 NFR VERBATIM (don't
     round ≤250ms to ≤300ms — that's a critic F6 hit).
     📌 e.g. «p95 ≤ 500 ms on a block update, verified by a 100 req/s load test». -->

Each top-3 goal from §1 expanded into a full scenario:

**QG-1. <quality attribute>**
- **When:** <trigger condition>
- **Then:** <expected behaviour with numbers from spec §6 NFR>
- **How verify:** <test / chaos drill / load test / metric>

**QG-2. <quality attribute>**
- **When:** <trigger>
- **Then:** <expected>
- **How verify:** <how>

**QG-3. <quality attribute>**
- **When:** <trigger>
- **Then:** <expected>
- **How verify:** <how>

## 11. Risks and technical debt

<!-- 🎯 Why: ⭐ collects EVERYTHING that can break — not only the technical. Without §11 risks get
     discussed at standups and lost; debt lives only in the head of whoever accepted it.
     📋 Write: a risk/debt table — severity — mitigation — owner. Accepted debt in its own block.
     📌 The first risk is often a product risk, not a technical one. That's normal. -->

<!-- Severity literals: Low / Medium / High for regular risks; "Open question" for rows created by
     a Save-as-OQ resolution during the Socratic walk (see references/socratic.md). -->

| Risk / debt | Severity | Mitigation | Owner |
|---|---|---|---|
| <e.g. Worker lag may reach hours during a downstream outage> | Medium | <alert >10 min, on-call playbook, retry backoff> | <DevOps> |
| <e.g. No event-schema versioning in v1> | Medium | <ADR-NNNN planned for v2, tolerate unknown fields> | <Backend> |
| Open architectural decision: <decision-headline> | Open question | Resolve before <stage trigger or YYYY-MM-DD>; <inline rationale from the Save-as-OQ> | <owner> |

**Accepted debt (acceptable in v1, plan to fix later):**
- <e.g. the entity is immutable / unversioned — OK for v1, may need audit versioning in v2>

## 12. Glossary

<!-- 🎯 Why: ⭐ the DOMAIN GLOSSARY that ends arguments a year later («checkpoint — weekly or
     biweekly? quarter — calendar or fiscal?»).
     📋 Write: a term / meaning table. Business + technical terms mixed.
     📌 e.g. «Lesson | a unit inside a course made of blocks (text, video)». -->

| Term | Meaning |
|---|---|
| <e.g. domain object A> | <its meaning in this domain> |
| <e.g. domain object B> | <its meaning> |
| <e.g. domain invariant name> | <the rule, in plain language> |
