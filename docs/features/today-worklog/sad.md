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
├── Popover/PopoverView.swift     + PopoverSide (timer | today) and the two-segment switch
├── Session/SessionPersistenceCoordinator.swift
│                                 + readWorklogDay, storeRevision, load/saveOvertimeCountsAsFocus;
│                                   two new required dependencies: the worklog store and the Clock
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
  describes the day and the notes as they stand at that moment (spec AC-05, AC-08). If that read
  fails, or returns no session — the day changed, say — it writes nothing, leaves the pasteboard as
  it was and shows the failed or the empty state (spec AC-03, AC-12). Otherwise it formats and
  writes through `Pasteboarding`, reporting success only if the pasteboard accepted the string.
  Its only dependencies are the coordinator, the worklog core, the `Clock`, a `Pasteboarding` and a
  sleeper; it holds no store and no `SessionController`.
- `PopoverView` owns the side. It resets to the Timer side each time `PopoverOpenSignal` fires
  (spec AC-17). The notice banner and the note prompt stay above the switch, outside either side,
  which is what keeps them visible on both.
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
| Concurrency | Models and the coordinator are main-actor; stores are actors; a window or a setting read before an `await` is re-read after it rather than trusted | Swift 6 strict concurrency; here |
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
| The popover's height is computed from the hosted view's fitting size (`MenuBarController.popoverContentHeight`). Switching sides changes the content's height while the popover is open; whether it resizes cleanly is unknown | Medium | Give the session list a fixed maximum height so the Today side has a bounded size. Verify by running the app — a test cannot show it | Tech Lead |
| Hosted-view tests that count AppKit controls broke on macOS 27 (the reason `HostedToggleBridging` exists). A new settings toggle raises the checkbox count those tests expect, and a segmented switch is a control whose bridging is unverified on any host | Medium | New UI is tested through its models. The existing settings tests' expected counts are updated through `HostedToggleBridging`, not with literals. The new toggle inherits `settings-presets`' open debt: on a host that does not bridge checkboxes, nothing proves the rendered toggle reflects its binding | Tech Lead |
| `session-flow`'s debt R2-F16 stays open: `NotePromptModel.refresh()` still loads the whole history and asks about each session on every popover open | Low | `WorklogReading` answers a different question and does not close it (ADR-0001). The feature adds no read to that path, which the zero-reads row in §10 pins. Carried forward | Andrii R |
| `storeRevision` depends on every relevant write path remembering to increment it; a missed one is a silently stale view | Low | One test per increment site (ADR-0003) | Tech Lead |
| The clipboard is a new egress: clipboard-history tools and a clipboard shared between devices can read the worklog | Low | Explicit action only; no marking (spec §8, resolved). Named in the user guide | Andrii R |
| All four KPIs rest on a 14-day dogfood window, and the equivalent window for `v0.4.0` was never run | Medium | The part report states "not run" rather than a met target if the window does not happen (spec §7) | Andrii R |
| The worklog grammar is fixed, but recording a start time later would change the session line | Low | Stated in ADR-0006. A format change would be deliberate and visible in the snapshot test | Andrii R |
| Open architectural decision: whether the day fetch needs an index on the recording time to meet the ≤ 100 ms row at 1 500 sessions | Open question | Resolve before `sdd:data-model` completes; default is no index, decided by measuring the fetch on an on-disk store of that size | Tech Lead |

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
