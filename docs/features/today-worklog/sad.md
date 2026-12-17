---
status: Draft
owner: "Andrii R"
reviewers: ["Tech Lead", "Security Lead"]
updated_at: "2026-12-17"
feature_size: "M"
target_surfaces: [desktop-app]
---

# Software Architecture Document — today-worklog

## 1. Introduction and goals

**Intent.** Give the Engineer a Today side in the popover — today's focus-time total, session count,
pomodoro count and overtime total, with the day's sessions listed beneath — and one action that
copies the same content to the clipboard as a Markdown worklog. The feature reads what the app
already records and reports it honestly: where the record is known to be incomplete it says so, and
it never fills a gap with a derived value (spec §1, §2).

**Top-3 quality goals (1-liners; full scenarios in §10):**

1. **Truthful figures** — every number and line traces to a stored session, each session lands in
   exactly one day, and an incomplete record is announced rather than presented as a whole day.
2. **A stable worklog** — the same sessions under the same setting always produce the same bytes,
   whatever the Mac's language or region and whatever characters the Engineer typed.
3. **No cost to the timer** — the Today side is ready within its latency budget, and opening the
   popover on the Timer side reads nothing it did not read before.

**Stakeholders.**

| Role | Interest | Sign-off owner? |
|---|---|---|
| Engineer | Sees the day's totals and sessions; pastes the worklog into a stand-up, a time-sheet or notes | No |
| Tech Lead | SAD approval; keeps the frozen engine contract and the single-path-to-the-store rule intact | Yes |

**Who decided what.** The owner's standing instruction of 2026-12-17 was to take the recommended
option at every decision in this pipeline. Every decision in this document and its ADRs was therefore
taken by the document's author as the recommended option and has **not** been individually reviewed
by the owner. The ADRs name "the author, under the owner's standing instruction" as decider for that
reason. The five scope decisions the owner did make personally are listed in spec §1.

## 2. Constraints

**Technical.**
- Swift 6 language mode; macOS 14.0 minimum (`project.yml` `deploymentTarget`, `Package.swift`
  `.macOS(.v14)`); SwiftUI with AppKit where SwiftUI cannot reach; SwiftData for persistence. No
  third-party dependencies.
- `Packages/FocusCore` is frozen: its public API is the contract in
  `docs/features/timer-core/contracts/public-api.md`, and it imports no storage framework.
  `FocusSession` carries no timestamp and no note, and that does not change here.
- `Packages/FocusData` is the only place SwiftData appears outside the app target. Schema changes
  are a new `VersionedSchema` plus a stage in `SessionSchemaMigrationPlan`; both existing stages
  (V1 to V2, V2 to V3) are lightweight.
- All store access from the app goes through `SessionPersistenceCoordinator`. It is `@MainActor`
  and `@Observable`; the stores are actors, so every read and write is asynchronous.
- The gate is `make vet && make test` — packages and the app bundle. `FocusBar.xcodeproj` is
  generated from `project.yml`.

**Organisational.**
- One owner working with coding agents; no second reviewer. The roadmap placed this in Month 5 and
  the project is about two months behind it; there is no hard deadline.
- Size M, route standard (`.size`, `.route`).

**Conventions.**
- `CLAUDE.md` — architecture boundaries and writing rules: cite by symbol, never by line number;
  never claim verified when only compiled; a comment explains why.
- Ports that the engine never consults are declared in `FocusData`, not `FocusCore`
  (`session-flow` ADR-0002). A port has no default implementations: a missing method must be a
  compile error (`SessionStoring.updateSessionTitle`'s history, `session-flow` spec §8).
- A dependency of the coordinator that production always supplies is a required parameter at
  `makePersistence`, not a defaulted optional (`session-flow` review R7-F2).
- Time comes from the `Clock` port (`FocusCore/Ports/Clock.swift`); `SystemClock` is injected at the
  composition root. Core logic never calls `Date()`.
- Tests use Swift Testing. Hosted-view tests that count AppKit controls broke on a macOS update
  (the `HostedToggleBridging` probe exists because of it); new UI is tested at the model level.

**Regulatory / external.**
- No network and no telemetry (N4). App Sandbox stays on; this feature needs no new entitlement —
  writing to the general pasteboard is permitted inside the sandbox.
- Security review: N/A, per spec §6.1 — no new authorization boundary; the one new egress, the
  clipboard, is user-initiated.

## 3. Context and scope

FocusBar is a single-user, local-only menu-bar timer. This feature adds a read side to data the app
already stores — completed-session records with their recording time, focus intent and post-session
note — and one new way for that data to leave the app: the system clipboard, on the Engineer's
explicit action. Nothing else crosses the app's boundary; there is still no network, no account and
no file export.

<!-- brownfield: scanned 2026-12-17 at b9ed59d. `docs/architecture-map.md` predates the code and was
     not used. Findings that shape this design: `FocusSession` drops the stored timestamp on read;
     notes live in a separate `StoredSessionNote` row joined by id; the coordinator wraps writes but
     no reads; no signal exists for "a session was saved" or for a day change; `NotePromptModel`
     reads the whole history on every popover open. -->

**External systems (in / out):**

| Actor or system | Type | Interaction |
|---|---|---|
| Engineer | Person | Opens the popover, switches to Today, uses the copy action, changes the overtime-as-focus setting |
| macOS general pasteboard | System (external) | Receives the worklog as plain text when the Engineer copies. Clipboard-history tools and a clipboard shared between the Engineer's devices can read it from there |
| Paste target (stand-up tool, time-sheet, notes) | System (external) | Where the Engineer pastes. The app never talks to it; it is the reason the text must be stable and well-formed |
| macOS calendar and time-zone services | System (external) | Supply the local day boundary and announce day, clock and time-zone changes |

**C4 Context (L1):**

```mermaid
C4Context
    title today-worklog — System Context

    Person(engineer, "Engineer", "Runs focus sessions; reads the day's totals; copies the worklog")

    System(focusbar, "FocusBar", "macOS menu-bar focus timer — this feature adds the Today view and the Markdown worklog")
    System_Ext(pasteboard, "macOS general pasteboard", "Holds the copied worklog as plain text")
    System_Ext(target, "Paste target", "Stand-up tool, time-sheet or notes where the Engineer pastes")
    System_Ext(calendar, "macOS calendar and time zone", "Defines the local day and announces its changes")

    Rel(engineer, focusbar, "Switches to Today, copies, changes the setting", "local UI")
    Rel(focusbar, pasteboard, "Writes the worklog on the copy action", "NSPasteboard")
    Rel(engineer, target, "Pastes the worklog", "system paste")
    Rel(pasteboard, target, "Supplies the text", "system paste")
    Rel(calendar, focusbar, "Day boundary; day, clock and time-zone change notices", "Foundation")
```

## 4. Solution strategy

**Target surface.** `desktop-app` only — the existing menu-bar app; the feature introduces no new
runnable unit. **UI architecture:** native SwiftUI inside the existing `NSPopover`, an
`@Observable` main-actor model per screen, as every earlier feature did
(`menu-bar-mvp` ADR-0001, ADR-0003). Neither choice had a live alternative, so neither is an ADR.

**Top strategic choices (the seeds for ADRs):**

1. **Read the day through its own read-only port in `FocusData`.** The existing read,
   `SessionStoring.loadHistory()`, returns `FocusSession` values, which have no timestamp and no
   note, and returns all of them. Rather than widen the frozen engine port or the write-oriented
   enrichment port, a new `WorklogReading` port returns exactly what the Today view needs — the
   sessions recorded inside an interval, each with its recording time, durations, intent and note
   text — from one fetch, so the lines and the notes cannot come from two different moments.
   → ADR-0001.
2. **The coordinator performs the read and decides whether the day is complete.** Truthful figures
   (quality goal 1) need three facts that only `SessionPersistenceCoordinator` holds together:
   whether the store is durable this launch, whether a completed focus failed to save, and what the
   read itself skipped. The Today model asks the coordinator for the day and receives the entries
   together with the reasons, if any, that they may be incomplete. It never reads a store directly.
   → ADR-0002.
3. **A store-revision counter drives live refresh.** Nothing today tells the UI that a session or a
   note has been saved — the coordinator's observers fire on state transitions, before and
   regardless of the write. The coordinator publishes one observable integer that it increments
   after every write the Today view can show; a visible Today view re-reads when it changes. The day
   boundary is handled separately, by a timer the model owns, because Foundation's day-change
   notification promises no timeliness. → ADR-0003.
4. **The overtime-as-focus preference is one more row in the store, behind the existing enrichment
   port.** It follows the sound-mute preference exactly — a fixed-id row added by a lightweight
   `SchemaV4` stage, written through the coordinator's enrichment-write path so that a failed write
   is counted and shown like any other. → ADR-0004.

Two further choices are made where they apply: aggregation and formatting are pure app-layer types
rather than engine services (§5, ADR-0005), and the worklog text is a fixed, locale-independent
grammar with defined escaping (§8, ADR-0006).

Each tactical decision in later sections traces to one of these seeds. Tactical decisions that
contradict a strategic choice are red flags and belong in §11.

## 5. Building block view

The app keeps its existing shape — a thin SwiftUI and AppKit surface over ports, with the engine and
the storage adapter in their own packages. This feature adds one read-only adapter to `FocusData`
and one folder of app-layer types. The types that compute and format are pure values and functions:
they take entries, a setting and a calendar and return figures and text, with no store, no clock
and no view inside them (ADR-0005). That is where the spec's aggregation, day-attribution and
determinism rows are proven, without hosting a view.

**Internal decomposition:**

```
Packages/FocusData/Sources/FocusData/
├── WorklogReading.swift          WorklogEntry, WorklogDayRead, the WorklogReading port
├── WorklogStore.swift            actor over the shared ModelContainer; the day fetch and note join
├── SessionEnrichmentStoring.swift  + loadOvertimeCountsAsFocus / saveOvertimeCountsAsFocus
└── Schema/SchemaV4.swift         + StoredWorklogPreference; a lightweight stage in the migration plan

App/FocusBar/
├── Today/
│   ├── DayWindow.swift           today's half-open interval and the next boundary, from Clock + Calendar
│   ├── WorklogDay.swift          WorklogLine, WorklogSummary, WorklogDay — whole-minute display values
│   ├── WorklogAggregator.swift   entries + setting + incompleteness → WorklogDay (rounding, counts, totals)
│   ├── WorklogFormatter.swift    WorklogDay → Markdown text; the fixed date, time and duration strings
│   ├── Pasteboarding.swift       protocol + SystemPasteboard (NSPasteboard.general)
│   ├── TodayModel.swift          @MainActor @Observable: load, live refresh, day change, copy
│   └── TodayView.swift           summary, scrolling session list, copy action, statements
├── Popover/PopoverView.swift     + PopoverSide (timer | today) and the two-segment switch
├── Session/SessionPersistenceCoordinator.swift
│                                 + readWorklogDay, storeRevision, saveOvertimeCountsAsFocus
├── Settings/                     + WorklogSettingsModel and a Worklog section with one toggle
└── FocusBarApp.swift             composition: WorklogStore, TodayModel, WorklogSettingsModel
```

**Responsibilities and rules.**

- `DayWindow` is the only place that turns "now" into a day. It asks the calendar for the day
  interval containing `Clock.now`, so daylight-saving days of 23 or 25 hours and a changed time zone
  are handled by the calendar rather than by adding 24 hours. Every read and every copy computes a
  fresh window; none is cached across a suspension point.
- `WorklogAggregator` decides everything numeric. Counts use exact stored durations — a session is
  a pomodoro when `actual ≥ planned`. Display values are whole minutes, rounded half up, and each
  total is the sum of the displayed line values (spec §8, rounding). Blank-only intent and note
  become absent; surrounding blank space is trimmed (spec AC-07).
- `WorklogFormatter` produces every string the Today view and the worklog share — the date, the
  time of day, the durations — so the view cannot drift from the copied text (spec AC-06).
- `TodayModel` holds one of three states — not loaded, loaded with a `WorklogDay`, failed — and a
  copy status. It reads only while the Today side is showing. `copy()` re-reads first, so the text
  describes the day and the notes as they stand at that moment (spec AC-05, AC-08), then formats and
  writes through `Pasteboarding`, reporting success only if the pasteboard accepted the string.
- `PopoverView` owns the side. It resets to the Timer side each time `PopoverOpenSignal` fires
  (spec AC-17). The notice banner and the note prompt stay above the switch, outside either side,
  which is what keeps them visible on both.
- The session list scrolls inside a fixed maximum height; the summary and the copy action sit
  outside the scroll region (spec AC-06). List text is not selectable (spec AC-10).

**C4 Container (L2):**

```mermaid
C4Container
    title today-worklog — Containers

    Person(engineer, "Engineer")

    Container_Boundary(app, "FocusBar (desktop-app)") {
        Container(popover, "PopoverView + TodayView", "SwiftUI in NSPopover", "Timer | Today switch; summary, session list, copy action")
        Container(settings, "Settings window", "SwiftUI in NSWindow", "Worklog section with the overtime-as-focus toggle")
        Container(todayModel, "TodayModel", "Swift, @Observable, main actor", "Loads the day, refreshes on store revision and day change, copies")
        Container(core, "Worklog core", "Swift, pure values and functions", "DayWindow, WorklogAggregator, WorklogFormatter")
        Container(coordinator, "SessionPersistenceCoordinator", "Swift, @Observable, main actor", "Only path to the store: day read with completeness, revision counter, preference write")
        Container(worklogStore, "WorklogStore", "Swift actor, FocusData", "Read-only day fetch: sessions in an interval joined with their notes")
        Container(enrichment, "SessionEnrichmentStore", "Swift actor, FocusData", "Notes, task history, sound mute and the overtime-as-focus preference")
        ContainerDb(store, "SwiftData store", "SwiftData, SchemaV4", "Sessions, notes, settings and preferences, on device")
    }

    System_Ext(pasteboard, "macOS general pasteboard", "Holds the copied worklog")
    System_Ext(calendar, "macOS calendar and time zone", "Local day boundary and change notices")

    Rel(engineer, popover, "Switches to Today, copies")
    Rel(engineer, settings, "Changes the overtime-as-focus setting")
    Rel(popover, todayModel, "Observes state, sends show, hide and copy")
    Rel(todayModel, coordinator, "Asks for the day; observes storeRevision")
    Rel(todayModel, core, "Computes the window, aggregates, formats")
    Rel(todayModel, pasteboard, "Writes the worklog text", "NSPasteboard via Pasteboarding")
    Rel(calendar, todayModel, "Day boundary; day, clock and time-zone notices", "Foundation")
    Rel(settings, coordinator, "Saves the preference")
    Rel(coordinator, worklogStore, "Reads the day", "WorklogReading")
    Rel(coordinator, enrichment, "Writes the preference", "SessionEnrichmentStoring")
    Rel(todayModel, enrichment, "Reads the preference", "SessionEnrichmentStoring")
    Rel(worklogStore, store, "Fetches", "ModelContext")
    Rel(enrichment, store, "Reads and writes", "ModelContext")
```

## 6. Runtime view

Two seed flows. The `sequences` stage covers every acceptance criterion; these fix the participants
and the order of the two flows everything else varies.

**Critical flow 1: the Engineer switches to Today**

```mermaid
sequenceDiagram
    actor Engineer
    participant Popover as PopoverView + TodayView
    participant Model as TodayModel
    participant Core as Worklog core
    participant Coordinator as SessionPersistenceCoordinator
    participant WorklogStore
    participant Enrichment as SessionEnrichmentStore

    Engineer->>Popover: switches to the Today side
    Popover->>Model: the Today side is showing
    Model->>Core: what is today's window?
    Core-->>Model: start of day, start of next day
    Model->>Enrichment: is overtime counted as focus time?
    Enrichment-->>Model: yes (the default when never saved)
    Model->>Coordinator: read the day in this window
    Coordinator->>WorklogStore: entries recorded in the window
    alt the read succeeds
        WorklogStore-->>Coordinator: entries and damaged-row count
        Coordinator-->>Model: loaded, with incompleteness reasons if any
        Model->>Core: aggregate entries under the setting
        Core-->>Model: the day — lines, figures, statements
        Model-->>Popover: loaded
        Popover-->>Engineer: figures, session list, copy action
    else the read fails
        WorklogStore-->>Coordinator: error
        Coordinator-->>Model: failed
        Model-->>Popover: failed
        Popover-->>Engineer: today's sessions could not be loaded, copy unavailable
    end
    Note over Model,Coordinator: while the Today side shows, a change of storeRevision or the day boundary repeats this flow
```

**Critical flow 2: the Engineer copies the worklog**

```mermaid
sequenceDiagram
    actor Engineer
    participant Popover as PopoverView + TodayView
    participant Model as TodayModel
    participant Core as Worklog core
    participant Coordinator as SessionPersistenceCoordinator
    participant Pasteboard as macOS general pasteboard

    Engineer->>Popover: uses the copy action
    Popover->>Model: copy
    Model->>Core: what is today's window now?
    Core-->>Model: the window at this moment
    Model->>Coordinator: read the day in this window
    Coordinator-->>Model: loaded, with incompleteness reasons if any
    Model->>Core: aggregate, then format as Markdown
    Core-->>Model: the worklog text
    Model->>Pasteboard: replace contents with the text
    alt the pasteboard holds the text
        Pasteboard-->>Model: accepted
        Model-->>Popover: copied
        Popover-->>Engineer: confirmation for two seconds
    else the write is refused
        Pasteboard-->>Model: refused
        Model-->>Popover: copy failed
        Popover-->>Engineer: copying failed
    end
```

## 7. Deployment view

<!-- N/A: the feature ships inside the existing app bundle — no new process, service or
     infrastructure. -->

One deployment-relevant fact: the first launch of a build containing this feature migrates the
on-disk store from `SchemaV3` to `SchemaV4` in place (ADR-0004). The stage is additive and
lightweight, like the two before it. A build older than this feature cannot open the migrated store,
so a downgrade loses access to it — the same property every earlier schema stage had.

## 8. Crosscutting concepts

| Concept | Convention | Where defined |
|---|---|---|
| Time | "Now" comes from the `Clock` port; the day from `DayWindow` using the autoupdating current calendar. No `Date()` in the worklog core | `FocusCore/Ports/Clock.swift`; here |
| Store access | Reads and writes go through `SessionPersistenceCoordinator`. The one exception that already exists — a settings model reading its own preference directly, as `NotificationSoundSettingsModel.refresh()` does — is followed for the overtime-as-focus preference and for nothing else | `CLAUDE.md`; ADR-0002 |
| Failure handling | A read that fails is a distinct state, never an empty day. A write failure is counted by the coordinator and raises the existing notice. No `fatalError` on a recoverable path | ADR-0002; `session-persistence` ADR-0004 |
| Incompleteness | Derived by the coordinator from the read and its own state, never from banner state | ADR-0002 |
| Text format | One fixed grammar, independent of language and region, with defined escaping; the view and the clipboard share the formatter's strings | ADR-0006 |
| Rounding | Whole minutes, half up; totals are sums of displayed values; counts use exact durations | spec §8; `WorklogAggregator` |
| Concurrency | Models and the coordinator are main-actor; stores are actors; a window or a setting read before an `await` is re-read after it rather than trusted | Swift 6 strict concurrency; here |
| Privacy | Session text leaves the app only through `TodayModel.copy()`. Nothing is logged: the feature adds no log statement that contains an intent or a note | spec AC-10; here |
| Internationalisation | Interface strings are English, as in the rest of the app. Worklog text is not localised by design | ADR-0006 |
| Accessibility | Standard SwiftUI controls with their default labels; the copy confirmation and the two statements are text, not colour alone | here |
| Testing | Pure core in unit tests with an injected clock and calendar; `TodayModel` against a coordinator over doubles and a `Pasteboarding` double; no new test counts AppKit controls in a hosted tree | SAD §2 Conventions |
