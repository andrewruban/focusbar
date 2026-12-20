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

<!-- brownfield: scanned 2026-12-17 at 6eb83d7. `docs/architecture-map.md` predates the code and was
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
    Rel(calendar, focusbar, "Day boundary and notices of day, clock and time-zone changes", "Foundation")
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
   together with the reasons, if any, that they may be incomplete. It never reads a store directly
   — the overtime-as-focus preference reaches it through the coordinator as well. → ADR-0002.
3. **A store-revision counter drives live refresh.** Nothing today tells the UI that a note, an
   inherited intent or a preference has been saved. The coordinator's observers do run after a
   transition's write returns (`attach(to:)` fans out after `performTransitionWrite(emitting:)`),
   but they run whether or not that write landed, and not at all for the other three writes. The
   coordinator publishes one observable integer that it increments after every write the Today view
   can show, and after a completed-focus write that failed; a visible Today view re-reads when it
   changes. The day
   boundary is handled separately, by a timer the model owns, because Foundation's day-change
   notification promises no timeliness. → ADR-0003.
4. **The overtime-as-focus preference is one more row in the store, behind a narrow port of its
   own.** It follows the sound-mute preference's storage shape — a fixed-id row added by a
   lightweight `SchemaV4` stage — and is written through the coordinator's enrichment-write path so
   that a failed write is counted and shown like any other. It gets its own two-method port instead
   of two more methods on `SessionEnrichmentStoring`, which has 18 conformers, 17 of them outside
   the adapter. → ADR-0004.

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
├── WorklogPreferenceStoring.swift  the two-method port for the overtime-as-focus preference
├── WorklogStore.swift            actor over the shared ModelContainer; implements both ports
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
├── Popover/PopoverView.swift     + PopoverSide (timer | today), PopoverSideModel and the two-segment switch
├── MenuBar/MenuBarController.swift
│                                 + onDidClosePopover, fired from the popover's did-close notification
├── Session/SessionPersistenceCoordinator.swift
│                                 + readWorklogDay, storeRevision, load/saveOvertimeCountsAsFocus;
│                                   two new dependencies, the worklog store and the Clock — required
│                                   at AppComposition.makePersistence, defaulted on the initializer
├── Settings/                     + WorklogSettingsModel and a Worklog section with one toggle
└── FocusBarApp.swift             composition: WorklogStore, TodayModel, WorklogSettingsModel
```

**Responsibilities and rules.**

- `DayWindow` is the only place that turns "now" into a day. It asks the calendar for the day
  interval containing `Clock.now`, so daylight-saving days of 23 or 25 hours and a changed time zone
  are handled by the calendar rather than by adding 24 hours. Every read and every copy computes a
  fresh window and no window is reused for a later read. The boundary wait keeps the window a read
  used only to sleep until that window's end, and re-reads at once if a read outlived its day.
- `WorklogAggregator` decides everything numeric. Counts use exact stored durations — a session is
  a pomodoro when `actual ≥ planned`. Display values are whole minutes, rounded half up, and each
  total is the sum of the displayed line values (spec §8, rounding). Blank-only intent and note
  become absent; surrounding blank space is trimmed (spec AC-07).
- `WorklogFormatter` produces every string the Today view and the worklog share — the date, the
  time of day, the durations — so the view cannot drift from the copied text (spec AC-06).
- `TodayModel` holds one of three states — not loaded, loaded with a `WorklogDay`, failed — and a
  copy status. It reads only while the Today side is showing. `copy()` re-reads first, so the text
  describes the day and the notes as they stand at that moment (spec AC-05, AC-08). If that read
  fails, or returns no session — the day changed, say — it writes nothing, leaves the pasteboard as
  it was and shows the failed or the empty state (spec AC-03, AC-12). Otherwise it formats and
  writes through `Pasteboarding`, reporting success only if the pasteboard accepted the string.
  Its only dependencies are the coordinator, the worklog core, the `Clock`, a `Pasteboarding` and a
  sleeper; it holds no store and no `SessionController`.
- `PopoverSideModel` owns the side — not `PopoverView`, because `NSPopover` keeps its hosted content
  alive across opens and view-local state would survive a close. `AppComposition.wirePersistence`
  calls `PopoverSideModel.resetToTimer()` from `MenuBarController.onWillShowPopover` before every
  open and from `onDidClosePopover` after every close (spec AC-17); selecting a side is also the one
  place the Today model is shown or hidden. The notice banner and the note prompt stay above the
  switch, outside either side, which is what keeps them visible on both.
- The side is view state and nothing else. Switching it sends no command to `SessionController`,
  and nothing on the Today side can reach the controller, so a running focus or break and the
  menu-bar title are untouched by construction (spec AC-18). A test switches sides during a running
  session and asserts that the controller's state and the title text did not change.
- The session list scrolls inside a fixed maximum height; the summary and the copy action sit
  outside the scroll region (spec AC-06). List text is not selectable (spec AC-10).

**C4 Container (L2):**

```mermaid
C4Container
    title today-worklog — Containers

    Person(engineer, "Engineer")

    Container_Boundary(app, "FocusBar (desktop-app)") {
        Container(popover, "PopoverView + TodayView", "SwiftUI in NSPopover", "Two-segment switch between Timer and Today, with the summary, session list and copy action")
        Container(settings, "Settings window", "SwiftUI in NSWindow", "Worklog section with the overtime-as-focus toggle")
        Container(todayModel, "TodayModel", "Swift, @Observable, main actor", "Loads the day, refreshes on store revision and day change, copies")
        Container(core, "Worklog core", "Swift, pure values and functions", "DayWindow, WorklogAggregator, WorklogFormatter")
        Container(coordinator, "SessionPersistenceCoordinator", "Swift, @Observable, main actor", "Only path to the store, with the day read and its completeness, the revision counter and the preference read and write")
        Container(worklogStore, "WorklogStore", "Swift actor, FocusData", "Day fetch of the sessions in an interval joined with their notes, and the overtime-as-focus preference")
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
    Rel(calendar, todayModel, "Day boundary and notices of day, clock and time-zone changes", "Foundation")
    Rel(settings, coordinator, "Reads and saves the preference")
    Rel(coordinator, worklogStore, "Reads the day", "WorklogReading")
    Rel(coordinator, worklogStore, "Reads and writes the preference", "WorklogPreferenceStoring")
    Rel(worklogStore, store, "Fetches and saves", "ModelContext")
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

    Engineer->>Popover: switches to the Today side
    Popover->>Model: the Today side is showing
    Model->>Core: what is today's window?
    Core-->>Model: start of day, start of next day
    Model->>Coordinator: is overtime counted as focus time?
    Coordinator->>WorklogStore: load the preference
    WorklogStore-->>Coordinator: yes (the default when never saved)
    Coordinator-->>Model: yes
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
    alt the read returns at least one session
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
    else the read returns no session
        Coordinator-->>Model: loaded, empty
        Model-->>Popover: empty day, nothing written to the pasteboard
        Popover-->>Engineer: no sessions today, copy unavailable
    else the read fails
        Coordinator-->>Model: failed
        Model-->>Popover: failed, nothing written to the pasteboard
        Popover-->>Engineer: today's sessions could not be loaded, copy unavailable
    end
```

### Flows added by `sequences`

The two seed flows above stand as written. The flows below use the generic runtime vocabulary and
cover the remaining acceptance criteria. How the generic participants map onto §5:

| Participant | §5 building blocks |
|---|---|
| `user` | the Engineer |
| `ui` | `PopoverView` + `TodayView`, and the Settings window in the setting flow |
| `service` | `TodayModel`, the worklog core and `SessionPersistenceCoordinator` — everything on the main actor between the view and the store |
| `data-store` | `WorklogStore` and the store behind it, plus the existing session and enrichment writes |
| `external-system` | the macOS calendar, clock and time-zone services |

All flows are synchronous in the sense of this stage: the store-revision change and the day-boundary
wait are in-process observations, not queued or delivered events, and each of them only triggers a
read that is safe to repeat. No flow needs an idempotency key, a retry or a dead-letter branch.

### Today shows an empty or an incomplete day

Covers AC-02, AC-03, AC-03b and AC-13 (the view half). The loaded branch of seed flow 1, split by
what the read returned and what the coordinator knows about this launch.

```mermaid
sequenceDiagram
    autonumber
    actor U as user
    participant UI as ui
    participant S as service
    participant D as data-store

    Note over U,S: Precondition: the popover is open on the Timer side
    U->>UI: switches to the Today side
    UI->>S: the Today side is showing
    S->>S: compute today's window, from the start of the local day to the start of the next
    S->>D: read the sessions recorded inside the window, with their notes
    D-->>S: readable sessions and the number of damaged ones skipped inside the window
    Note over S,D: a session recorded before the window starts is not read at all, and one recorded inside it is read whole
    S->>S: judge completeness - damaged session in the window, store not durable this launch, or a completion of today that could not be saved
    alt sessions held and nothing known to be missing
        S-->>UI: the day, complete
        UI-->>U: four figures, one line per session, copy available
    else sessions held and the record is known to be incomplete
        S-->>UI: the day, with the statement
        UI-->>U: the sessions held, and the statement that today's figures may be incomplete
    else no session and nothing known to be missing
        S-->>UI: an empty day
        UI-->>U: no sessions yet today, every figure at zero, copy unavailable
    else no session and the record is known to be incomplete
        S-->>UI: an empty day, with the statement
        UI-->>U: figures at zero with the incomplete statement, no claim that the day is empty, copy unavailable
    end
    Note over U,S: Postcondition: the statement does not depend on any notice banner - dismissing a banner changes nothing here
```

### A visible Today view follows the store

Covers AC-04, AC-08 and the unsaved-completion reason of AC-13.

```mermaid
sequenceDiagram
    autonumber
    actor U as user
    participant UI as ui
    participant S as service
    participant D as data-store

    Note over U,S: Precondition: the Today side is showing and a focus is running - it contributes nothing to any figure yet
    S->>D: record the completed focus when it ends
    Note over S,D: persists the session with its recording time (informs data-model - the day read filters and sorts on recording time)
    alt the record is saved
        D-->>S: saved
        S->>S: advance the store revision
        S->>D: read today's window again
        D-->>S: sessions including the new one
        S-->>UI: the day, updated
        UI-->>U: figures and list include the session within one second
    else the record cannot be saved
        D-->>S: failed
        S->>S: count the failure, remember that a completion of today is unsaved, advance the store revision
        S->>D: read today's window again
        D-->>S: sessions without the new one
        S-->>UI: the day as stored, with the statement
        UI-->>U: no line for the unsaved focus, and the statement that today's figures may be incomplete
    end
    U->>UI: saves a post-session note in the prompt above the switch
    UI->>S: attach the note to its session
    S->>D: save the note
    Note over S,D: persists the note for one session, looked up by session identity (an inherited focus intent is written the same way)
    alt the note is saved
        D-->>S: saved
        S->>S: advance the store revision
        S->>D: read today's window again
        D-->>S: sessions with the note
        S-->>UI: the day, updated
        UI-->>U: the note on that session's line within one second, without switching sides
    else the note cannot be saved
        D-->>S: failed
        S-->>UI: the existing write-failure notice
        UI-->>U: the line unchanged
    end
    Note over U,S: Postcondition: a worklog copied earlier is a snapshot and is not changed by any of this
```

### The day changes while Today is visible

Covers AC-05, the after-midnight half of AC-02, and the "day's end clears it" clause of AC-13.

```mermaid
sequenceDiagram
    autonumber
    actor U as user
    participant UI as ui
    participant S as service
    participant D as data-store
    participant X as external-system

    Note over U,S: Precondition: the Today side has stayed showing towards local midnight
    S->>X: ask for the start of the next local day
    X-->>S: the boundary
    S->>S: wait until the boundary
    alt the boundary is reached
        S->>S: the wait ends
    else the system announces a day, clock or time-zone change first
        X-->>S: change notice
    end
    S->>S: compute today's window afresh
    S->>D: read the sessions recorded inside the new window
    alt the read succeeds
        D-->>S: the new day's sessions, usually none
        S->>S: judge completeness for the new window only
        S-->>UI: the new day
        UI-->>U: the new date's figures within one minute, with none of yesterday's sessions or statements
    else the read fails
        D-->>S: failed
        S-->>UI: failed
        UI-->>U: today's sessions could not be loaded, copy unavailable
    end
    S->>X: ask for the next boundary and wait again
    Note over U,S: Postcondition: a copy always computes its own window first (seed flow 2), so it describes the day current at that moment
```

### The Engineer changes the overtime-as-focus setting

Covers AC-14, AC-15 and AC-16.

```mermaid
sequenceDiagram
    autonumber
    actor U as user
    participant UI as ui
    participant S as service
    participant D as data-store

    Note over U,S: Precondition: the setting has never been saved, so it reads as on - overtime counts as focus time
    U->>UI: opens the settings window
    UI->>S: load the setting
    S->>D: read the preference
    D-->>S: nothing saved, which reads as on
    S-->>UI: on
    U->>UI: turns the setting off
    UI->>S: save the setting as off
    S->>D: write the preference
    Note over S,D: persists the one worklog preference (a single fixed row - no session is written or altered)
    alt the preference is saved
        D-->>S: saved
        S->>S: advance the store revision
        S-->>UI: off
        UI-->>U: the setting shows off
        opt the Today side is showing
            S->>D: read the preference and today's window again
            D-->>S: off, and the same sessions
            S-->>UI: the day under the new setting
            UI-->>U: focus time equals the sum of the focus portions, overtime total unchanged, summary says overtime is not included
        end
    else the preference cannot be saved
        D-->>S: failed
        S->>S: count the failure
        S-->>UI: the stored choice, and the existing write-failure notice
        UI-->>U: the setting still shows on, and totals are unchanged
    end
    Note over U,D: Postcondition: every later Today view and copy reads the preference first, so the choice holds after a relaunch, and turning it back on restores the earlier total exactly
```

### The popover opens and the Engineer switches sides

Covers AC-17 and AC-18, and the "no session read on the Timer side" budget of spec §6.

```mermaid
sequenceDiagram
    autonumber
    actor U as user
    participant UI as ui
    participant S as service
    participant D as data-store

    Note over U,S: Precondition: a focus or a break is running, and a notice banner or a note prompt is pending
    U->>UI: opens the popover
    UI->>UI: reset to the Timer side
    UI-->>U: the Timer side, with the banner and the prompt above the switch
    Note over S,D: nothing of the worklog is read while the Timer side shows
    U->>UI: switches to the Today side
    UI->>S: the Today side is showing
    S->>D: read today's window
    D-->>S: sessions
    S-->>UI: the day
    UI-->>U: the Today side, with the same banner and prompt still above the switch and still usable
    Note over UI,S: the switch sends nothing to the timer - the running session and the menu-bar title carry on
    U->>UI: switches back to the Timer side
    UI->>S: the Today side is hidden
    S->>S: stop following the store and the day boundary
    UI-->>U: the timer, at the time it has reached meanwhile
    Note over U,S: Postcondition: the session was not paused, restarted or ended, and neither the banner nor the prompt was hidden, dismissed or answered
```

### Coverage

| User story | Flows |
|---|---|
| US-01 | seed flow 1 · empty or incomplete day · follows the store · day changes |
| US-02 | seed flow 1 · follows the store |
| US-03 | seed flow 2 |
| US-04 | overtime-as-focus setting |
| US-05 | seed flows 1 and 2 (failed read) · empty or incomplete day · follows the store |
| US-06 | popover opens and switches sides |
| US-07 | seed flow 2 (the format step) — its rule is a property of the text, see AC-11 below |

| AC | Shown by |
|---|---|
| AC-01 | seed flow 1, the loaded branch |
| AC-02 | empty or incomplete day (the window read and its note) · day changes |
| AC-03 | empty or incomplete day, third branch · seed flow 2, the no-session branch |
| AC-03b | empty or incomplete day, fourth branch |
| AC-04 | follows the store, first `alt` |
| AC-05 | day changes · seed flow 2 (the window is computed at the moment of the copy) |
| AC-06 | seed flow 1, the loaded branch. Order, the shared time and duration strings and the scrolling layout are properties of the aggregator, the formatter and the view, not steps — non-runtime, proven by unit and view tests |
| AC-07 | Non-runtime: "Untitled", blank trimming and never dropping a session are rules of the aggregator applied inside the aggregate step of seed flow 1 — proven by unit tests |
| AC-08 | follows the store, second `alt` |
| AC-09 | seed flow 2, the copied and copy-failed branches |
| AC-10 | Non-runtime: an absence. Seed flow 2 is the only flow in §6 that reaches the pasteboard, and no flow writes a file or sends anything. Proven by the non-selectable list and a source check for any other pasteboard, file or network use |
| AC-11 | Non-runtime: escaping and line-break folding are a pure function of the text inside the format step of seed flow 2 (ADR-0006) — proven by snapshot and unit tests |
| AC-12 | seed flow 1 and seed flow 2, the failed-read branches · day changes, the failed-read branch |
| AC-13 | empty or incomplete day (three reasons, banner independence) · follows the store (unsaved completion) · day changes (the day's end clears it) · seed flow 2 (the copy carries the statement) |
| AC-14 | overtime-as-focus setting, the precondition and the first read · seed flow 1 |
| AC-15 | overtime-as-focus setting, the saved branch and the postcondition |
| AC-16 | overtime-as-focus setting, the `opt` block and the postcondition |
| AC-17 | popover opens and switches sides |
| AC-18 | popover opens and switches sides |

**Flagged for later stages — nothing here is decided by this section.**

- For `data-model`: the only read these flows add is "sessions recorded inside a half-open window,
  oldest first, joined with their notes by session identity". It runs on every showing of Today, on
  every store-revision change while Today shows, at the day boundary and before every copy. This is
  the input to the open question on an index on recording time (§11). The only new write is the
  single-row preference.
- AC-13 says a failed save stops raising the statement "once the record is saved". No flow retries a
  failed completed-focus write — the coordinator drops the record — so in these flows that clause is
  never exercised, and the statement lasts until the day ends or the app relaunches (the relaunch
  case is the §11 risk on the in-memory record). No participant was added beyond §5.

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
| Store access | Every write goes through `SessionPersistenceCoordinator`, and so does every read this feature adds — the day and the preference. Three older reads go to a store directly and are left as they are: `NotePromptModel.refresh()`, the focus picker's recent-task names, and `NotificationSoundSettingsModel.refresh()`. This feature adds no fourth | `CLAUDE.md`; ADR-0002 |
| Failure handling | A read that fails is a distinct state, never an empty day. A write failure is counted by the coordinator and raises the existing notice. No `fatalError` on a recoverable path | ADR-0002; `session-persistence` ADR-0004 |
| Incompleteness | Derived by the coordinator from the read and its own state, never from banner state | ADR-0002 |
| Text format | One fixed grammar, independent of language and region, with defined escaping; the view and the clipboard share the formatter's strings | ADR-0006 |
| Rounding | Whole minutes, half up; totals are sums of displayed values; counts use exact durations | spec §8; `WorklogAggregator` |
| Concurrency | Models and the coordinator are main-actor; stores are actors; a day window is computed per read and never reused for a later read; the boundary wait keeps the read's window only to sleep to its end, so a read that outlives its day is followed at once by a read of the new day, and a load applies only if it is still the latest (`TodayModel.reloadAndWaitForBoundary`, the model's generations) | Swift 6 strict concurrency; here |
| Privacy | Session text leaves the app only through `TodayModel.copy()`. Nothing is logged: the feature adds no log statement that contains an intent or a note | spec AC-10; here |
| Internationalisation | Interface strings are English, as in the rest of the app. Worklog text is not localised by design | ADR-0006 |
| Accessibility | Standard SwiftUI controls with their default labels; the copy confirmation and the two statements are text, not colour alone | here |
| Testing | Pure core in unit tests with an injected clock and calendar; `TodayModel` against a coordinator over doubles and a `Pasteboarding` double; no new test counts AppKit controls in a hosted tree | SAD §2 Conventions |

## 9. Architecture decisions

| # | Title | Status | Section |
|---|---|---|---|
| 0001 | Read the day through a dedicated WorklogReading port in FocusData | Accepted | §4 |
| 0002 | Let the coordinator read the day and judge its completeness | Accepted | §4 |
| 0003 | Publish a store-revision counter from the coordinator for live refresh | Accepted | §4 |
| 0004 | Store the overtime-as-focus preference as a SchemaV4 row behind its own WorklogPreferenceStoring port | Accepted | §4 |
| 0005 | Keep aggregation and formatting as pure app-layer types | Accepted | §5 |
| 0006 | Fix the worklog as a locale-independent, escaped Markdown grammar | Accepted | §8 |

ADR files live under `docs/features/today-worklog/adr/NNNN-<title>.md`.

Decided inline, below the ADR gate: the target surface and UI architecture (§4 — no live
alternative); `Pasteboarding` as an app-layer protocol over `NSPasteboard` (the precedent is
`session-flow` ADR-0003); the popover resetting to the Timer side on every open (spec AC-17 fixes the
behaviour); `session-flow`'s debt R2-F16 staying open (§11).

## 10. Quality requirements

Numbers are quoted from spec §6 without change.

**QG-1. Truthful figures**
- **When:** the day holds a mix of early-ended, exact and overtime sessions, under either value of
  the overtime-as-focus setting; sessions fall on both sides of local midnight, of both DST
  transitions and of a time-zone change; and the record is incomplete in each of the three ways
  ADR-0002 names.
- **Then:** 0 discrepancies between each figure, taken before display rounding, and the stored
  durations; 0 misattributed sessions; and the incompleteness statement is present in the view and
  in the worklog for each of the three reasons, and absent when none applies.
- **How verify:** unit tests of `WorklogAggregator` and `DayWindow` with an injected clock and
  calendar over fixed fixtures; `SessionPersistenceCoordinator` tests driving `readWorklogDay` with
  a store double for each reason and for a failed read; a `FocusData` test of
  `WorklogStore` against an on-disk container holding a damaged row inside and outside the interval.

**QG-2. A stable worklog**
- **When:** the same sessions are formatted twice under the same setting, under 3 region settings,
  with intents and notes containing line breaks and each of the escaped characters.
- **Then:** 0 differing bytes between the two copies and across the 3 region settings; every
  session occupies exactly one line.
- **How verify:** a snapshot test of `WorklogFormatter` on a fixed fixture, run under three
  locales; a table-driven test of the escaping function, one case per escaped character and per
  web-address rule in ADR-0006.

**QG-3. No cost to the timer**
- **When:** the store holds 1 500 sessions, 50 of them today.
- **Then:** the Today view is ready ≤ 100 ms p95 after switching to it; the copy action fills the
  clipboard ≤ 100 ms p95; opening the popover on the Timer side makes 0 additional reads of stored
  sessions; the overtime-as-focus setting write completes ≤ 50 ms p95; a visible Today view shows a
  save ≤ 1 s after it and changes day ≤ 60 s after local midnight.
- **How verify:** in-process benchmarks inside the test suite the gate runs, on the CI runner,
  against an on-disk store — one unmeasured warm-up iteration, then p95 over at least 20 (spec §6's
  measurement note); a counting double around the popover-open path for the zero-reads row; an
  injected clock and sleeper for the two refresh rows.

## 11. Risks and technical debt

| Risk / debt | Severity | Mitigation | Owner |
|---|---|---|---|
| Overtime inflated by sleep reaches the headline total: a focus left running when the lid closes is recorded with the whole sleep as overtime (`TimerEngine.reconcile` accrues it without a cap), and the setting counts it by default | Medium | Not corrected here (spec §3, §8). Each line shows its own overtime, so the source is visible; turning the setting off removes it from the total. The cause is on the recording side and needs its own feature | Andrii R |
| A reconciled completion carries the time it was recorded, not the time the focus ended, and can land in the next day | Low | Accepted by the owner in the interview (spec §1). Named in the user guide | Andrii R |
| A completed focus whose record failed to save is remembered only in memory. After a relaunch the day reads as complete although a session is missing | Medium | The durable `writeFailure` notice still tells the Engineer a write failed. Persisting the fact would be a second schema change; not taken | Andrii R |
| The first in-place migration to `SchemaV4` runs on the Engineer's real store | Medium | Additive lightweight stage, the shape that shipped twice. A migration test opens a `SchemaV3` on-disk store with the `SchemaV4` plan and checks that every earlier row survives. Staged by `data-model` | Tech Lead |
| A shown popover sizes its hosted content itself. Switching sides changes the content's height while the popover is open; whether it resizes cleanly was unknown. **Materialised 2026-12-18, first run of the real app:** the popover gives its content the smallest height it accepts, and the session list — a scroll view with only a maximum height — accepted none and was drawn zero points high (`_fixes/2026-12-18-session-list-collapsed.md`). Corrected here: this row said the height is computed from `MenuBarController.popoverContentHeight`, which only tests read, and that a test could not show the problem — `TodayViewTests.listIsVisibleAtTheSmallestAcceptedHeight` does | Medium | The session list has a maximum height and takes its content's own height below it. The fixed build's resizing in the running app is still to be observed | Tech Lead |
| Hosted-view tests that count AppKit controls broke on macOS 27 (the reason `HostedToggleBridging` exists). A new settings toggle raises the checkbox count those tests expect, and a segmented switch is a control whose bridging is unverified on any host | Medium | New UI is tested through its models. The existing settings tests' expected counts are updated through `HostedToggleBridging`, not with literals. The new toggle inherits `settings-presets`' open debt: on a host that does not bridge checkboxes, nothing proves the rendered toggle reflects its binding | Tech Lead |
| `session-flow`'s debt R2-F16 stays open: `NotePromptModel.refresh()` still loads the whole history and asks about each session on every popover open | Low | `WorklogReading` answers a different question and does not close it (ADR-0001). The feature adds no read to that path, which the zero-reads row in §10 pins. Carried forward. **Partly cleared 2026-12-19** outside this feature (`session-flow/_fixes/2026-12-19-note-prompt-refresh-unbounded.md`): the per-session asks are one batched read now; the whole-history load remains | Andrii R |
| `storeRevision` depends on every relevant write path remembering to increment it; a missed one is a silently stale view | Low | One test per increment site (ADR-0003) | Tech Lead |
| The clipboard is a new egress: clipboard-history tools and a clipboard shared between devices can read the worklog | Low | Explicit action only; no marking (spec §8, resolved). Named in the user guide | Andrii R |
| All four KPIs rest on a 14-day dogfood window, and the equivalent window for `v0.4.0` was never run | Medium | The part report states "not run" rather than a met target if the window does not happen (spec §7) | Andrii R |
| The worklog grammar is fixed, but recording a start time later would change the session line | Low | Stated in ADR-0006. A format change would be deliberate and visible in the snapshot test | Andrii R |
| Resolved 2026-12-17 in `data-model`: the day fetch needs no index on the recording time. Measured 0.98 ms p95 for the fetch on an on-disk store of 1 500 sessions against the ≤ 100 ms row, and `#Index` needs macOS 15 | Closed | `data-model.md`, Indexes. The permanent budget test is added in `implement` | Tech Lead |

**Accepted debt (acceptable in `v0.5.0`, plan to fix later):**
- The damaged-row validation is applied by two stores. They share one function; a third reader
  should prompt moving it out of `SessionStore`'s file.
- `WorklogStore` implements both the read port and the preference port. The ports stay separate, so
  the Today read path cannot write; if the actor grows a third job it should be split.
- `docs/architecture-map.md` describes a `StatsService` in `FocusCore` that will not exist. The map
  was already stale before this feature; re-running `survey` is the fix.

## 12. Glossary

Domain terms are canonical in [`CONTEXT.md`](./CONTEXT.md); they are repeated here only where this
document leans on them. The last five rows are technical terms introduced by this design.

| Term | Meaning |
|---|---|
| Engineer | The single local user of FocusBar |
| Session | One completed-session record attributed to today |
| Pomodoro | A completed focus that ran at least its planned duration |
| Focus portion | A session's actual duration minus its overtime |
| Focus-time total | The headline duration: the focus portions, plus the overtime total when the overtime-as-focus setting is on |
| Day attribution | Each session belongs to exactly one local calendar day, the day it was recorded in |
| Today view | The Today side of the popover's two-segment switch between Timer and Today |
| Worklog | The Markdown text the copy action places on the clipboard |
| Worklog line | One session's line: recording time, focus portion, overtime if any, intent, note |
| Overtime-as-focus setting | The persisted preference, on by default, that decides whether overtime is in the focus-time total |
| Worklog entry | `WorklogEntry` — one stored session as the read port returns it: id, recording time, three durations, title, note |
| Day window | `DayWindow` — the half-open interval from the start of the local day to the start of the next, computed from the clock and the calendar |
| Incompleteness reason | One of `damagedRecord`, `storeNotDurable`, `unsavedCompletion` — why today's record may be missing a session (ADR-0002) |
| Store revision | `storeRevision` — the coordinator's observable counter, incremented after each write the Today view can show and after a completed-focus write that failed (ADR-0003) |
| Worklog core | The pure types `DayWindow`, `WorklogAggregator` and `WorklogFormatter` (ADR-0005) |
