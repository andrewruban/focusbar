---
status: Draft
owner: "Architect / Tech Lead"
reviewers: ["Tech Lead", "Security Lead"]
updated_at: "2026-08-04"
feature_size: "M"
target_surfaces: [desktop-app]  # decided in §4. Read (never re-derived) by api/sequences/tasks/plan-tests/review → _shared/surfaces.md
---

# Software Architecture Document — session-persistence

<!-- 12 Arc42 sections. Empty section → <!-- N/A: <one-line reason> -->. -->
<!-- C4 Context (L1) lives inline in §3. C4 Container (L2) lives inline in §5. -->
<!-- Numbers in §10 come VERBATIM from spec.md §6 NFR — no inventing, no rounding. -->

## 1. Introduction and goals

<!-- 🎯 Why: durable memory of «what + the three dominant qualities + who cares». A year from
     now nobody recalls which three qualities were critical for this system.
     📋 Write: 1 ¶ intent + 3 lines of top-3 quality goals + a stakeholders table.
     ¶4 is the override slot — critic `Override` resolutions emit «Decision override: <headline>
     — rationale: <reason>» bullets here so downstream skills see the deliberate choice. -->

**Intent.** Give FocusBar a durable memory. Today the app runs a full focus → overtime → break loop
entirely in RAM: quitting, crashing, or sleeping loses the running session and every focus the
Engineer has completed. This feature stores two things on-device — the **live snapshot** (the one
in-progress session, rewritten on every state transition) and the **completed-session record** history
(append-only, kept indefinitely) — and wires the app-lifecycle plumbing that restores the live session
through the frozen engine's `reconcile` on launch and realigns it silently on wake. It adds no engine
behaviour; `timer-core` stays frozen and is consumed through its public API only.

**Top-3 quality goals (1-liners; full scenarios in §10):**

1. **Durability** — an interrupted session and every completed focus survive quit, crash, and sleep (spec N1).
2. **Record integrity** — a completed focus is recorded exactly once: no duplicates, no losses, no resurrected ghosts.
3. **Invisibility** — durability costs the Engineer nothing perceptible: no work while merely counting, no launch delay.

**Stakeholders.**

| Role | Interest | Sign-off owner? |
|---|---|---|
| Engineer | Runs the sessions; the sole consumer of the restored state and the stored history | No |
| Tech Lead | SAD approval; owns the durability protocol and the open identity question (§11) | Yes |
| Security Lead | Reviews the app's first persisted personal data + its first on-disk boundary (spec §6.1 — review mandatory) | Yes |

<!-- Decision overrides (¶4) — populated by the critic resolution loop, empty otherwise. -->

## 2. Constraints

<!-- 🎯 Why: §4 strategy only works when §2 has fixed WHAT IS ALREADY FIXED — stack, versions,
     deadline, regulatory. This is an input, not an output.
     📋 Write: four blocks — Technical / Organisational / Conventions / Regulatory.
     📌 Pin versions («<datastore> 18», not «<datastore>»); «Q3 deadline — hard», not «ideally».
     Never N/A — every feature inherits at least Conventions + Technical. -->

**Technical.**
- **Swift 6.0**, strict concurrency (`project.yml` `SWIFT_VERSION: "6.0"`).
- **macOS 14.0** minimum (`project.yml` `deploymentTarget.macOS`) — the floor SwiftData, Observation and Swift Testing all require.
- **SwiftUI + AppKit**; the app is a menu-bar agent with no Dock icon and **no window at launch** (`Info.plist` `LSUIElement: true`) — this is a hard constraint on how any notice reaches the Engineer.
- **`timer-core` is frozen** (spec §3): consumed only through `TimerEngine.snapshot() -> Snapshot`, `mutating reconcile(Snapshot) -> FocusSession?`, and the emitting commands. `Snapshot` and `FocusSession` are already `Sendable + Equatable + Codable` and JSON round-trip is covered by an existing test.
- **No network** (spec N4) — no sync, no telemetry, no remote backup.
- **App Sandbox is enabled by this feature** — see ADR-0001. It is *not* on today (no `.entitlements`, no plist keys); AC-08 requires it, so it becomes a fixed constraint before the first byte is written.

**Organisational.**
- Solo developer; one calendar month (2026-08), `v0.2.0` tagged at month end (`ROADMAP.md` Month 2).
- A ≥15-page technical report is a co-deliverable — evidence (diffs, test output, migration files) is produced as a by-product of the work, not retrofitted.
- Dogfooding by the developer is the only field signal (spec §7): ≥7 consecutive days before the tag.

**Conventions** (as actually implemented — see `docs/architecture-map.md`, but note it is stale; the code is authoritative):
- **Ports are protocols in `Packages/FocusCore/Sources/FocusCore/Ports/`**; adapters live outside the core and are constructor-injected at the composition root. The precedent is `Clock` → `SystemClock` → `AppComposition.makeMenuBar(clock:)` (`App/FocusBar/FocusBarApp.swift:43`). A storage port follows exactly this shape.
- **The core never imports AppKit, SwiftUI, or SwiftData** and never calls `Date()` — time comes through the `Clock` port.
- `UUID` for `FocusSession.id` (repo ID convention).
- **SwiftData `VersionedSchema` + `SchemaMigrationPlan`** is the migration convention (`docs/adr/0003-persistence-swiftdata.md`); the initial schema is `SchemaV1`.
- **Swift Testing** (`@Test`/`#expect`) both for the package and the app target; app-level suites live in `App/FocusBarTests/` and drive the real engine with an injected `TestClock`.
- The `.xcodeproj` is **generated by XcodeGen** from `project.yml` and git-ignored — never hand-edited (`docs/adr/0004`).

**Regulatory / external.**
- No external compliance regime applies: single-user, on-device, offline, no accounts, no third-party processors.
- Data is classified **confidential** (spec §6.1) — session timing plus optional free-text titles reveal what and when the Engineer worked. The only access control is process isolation (ADR-0001); the accepted limits of that control are stated in spec AC-08 and are **not** claimed away here.
- Retention: completed-session records are kept **indefinitely** by design (spec §1); no deletion path ships this month.

## 3. Context and scope

<!-- 🎯 Why: draws the SYSTEM BOUNDARY — who talks to it from outside, where the trust zone ends.
     Without §3, §5 and §8 (authorization) blur — unclear what's «inside» vs «outside».
     📋 Write: 2–3 sentences of business context + an external-systems table + a C4Context block.
     📌 «External: none (deliberate, no third-party in v1)» is itself a decision worth stating.
     Trust boundary — the line past which you don't trust data without checking it.
     Never N/A — greenfield still draws the planned actors + external systems. -->

FocusBar is a single-user, offline macOS menu-bar timer. This feature gives it durable memory: the
one in-progress session survives quit, crash and sleep, and every completed focus is kept
indefinitely. The system boundary is unusually tight — there is exactly **one human actor** (the
Engineer) and **no external service of any kind**. That absence is a deliberate decision, not an
omission: spec N4 forbids network, accounts and sync, which is why the store is on-device only and
why the §6.1 threat model reduces to local process isolation.

The only party across the boundary is **macOS itself**, in two distinct roles: it provides the
private sandbox container the store lives in (ADR-0001), and it emits the sleep/wake notifications
that trigger silent realignment (spec AC-02).

<!-- brownfield: existing repo — thin SwiftUI/AppKit app target over a frozen FocusCore SPM package; one port (`Clock`) with constructor injection at `App/FocusBar/FocusBarApp.swift:43`; no persistence, no SwiftData, no lifecycle hooks beyond `applicationDidFinishLaunching`, no sandbox entitlements. `docs/architecture-map.md` is stale (its `reflects_commit` is absent from history) and describes a planned `Packages/FocusData` + four ports that do not exist; the code is authoritative here. -->

**External systems (in / out):**

| Actor or system | Type | Interaction |
|---|---|---|
| Engineer | Person | Starts, pauses, finishes and cancels sessions from the menu bar; sees the restored session and any pending notice |
| macOS | System (external, host platform) | Provides the App Sandbox container the store lives in; emits sleep/wake notifications |
| — | — | **No third-party or network system, by constraint (spec N4).** No sync, no telemetry, no crash reporting, no accounts |

**C4 Context (L1):**

```mermaid
C4Context
    title session-persistence — System Context

    Person(engineer, "Engineer", "The single local user; runs focus sessions from the menu bar")
    System(focusbar, "FocusBar", "macOS menu-bar focus timer. Owns the live session and the completed-focus history")
    System_Ext(macos, "macOS", "Host platform. Provides the private App Sandbox container on local disk and emits sleep/wake notifications")

    Rel(engineer, focusbar, "Starts, pauses and finishes sessions; sees restored state and notices", "Menu bar + popover")
    Rel(focusbar, macos, "Reads and writes the live snapshot and completed records", "File I/O inside the sandbox container")
    Rel(macos, focusbar, "Signals sleep and wake", "NSWorkspace notifications")
```

## 4. Solution strategy

<!-- 🎯 Why: the 3–4 STRATEGIC PILLARS every ADR grows from. Without §4 each ADR looks random —
     there's no umbrella. ⭐ The densest section — the blast-radius gate fires almost always here
     (decisions are irreversible + multi-module).
     📋 Write: 3–4 choices; each a heading + 2–3 sentences of rationale.
     📌 «Store content as a table of typed blocks» is a pillar — ADR-0001 grows from it. -->

**Target surface: `desktop-app` (single).** Derived from spec §1 — the Engineer drives sessions from
the macOS menu bar — and from the shipped reality: FocusBar is already a menu-bar agent
(`LSUIElement: true`). No second surface is introduced; there is no server, no companion app, no CLI.
The choice was **not** ADR-gated because no legitimate alternative exists — an existing constraint
(the app that ships today) rules the others out, which the blast-radius gate explicitly excludes.

**UI architecture for that surface:** unchanged and inherited, not re-decided here. The menu-bar
surface is fixed by `menu-bar-mvp` ADR-0003 (`NSStatusItem` + `NSPopover` hosting SwiftUI content)
and the observation seam by its ADR-0001 (`@Observable @MainActor SessionController`). This feature
adds **no new UI surface** — the restore banner and the two error notices render inside the existing
popover, which is precisely why their delivery had to be re-specified as *queued* rather than timed
(spec AC-01/05/10): a menu-bar agent has no window at launch.

**Top strategic choices (the seeds for ADRs):**

1. **One transactional store holds both the live snapshot and the history** — a single SwiftData
   store persists the one-row live snapshot and the append-only `FocusSession` history, so
   "record the finished focus" and "advance the live snapshot past it" commit in **one** transaction.
   This is what makes the exactly-once guarantee (spec AC-06, quality goal QG-2) structural rather
   than something dedupe logic has to earn — the ambiguous window simply does not exist. → **ADR-0002**.
2. **Persistence is an adapter behind a core-owned port** — `SessionStoring` is declared as a protocol
   in `FocusCore/Ports/`, exactly mirroring the `Clock` precedent, and implemented in a **new
   `Packages/FocusData`** package. The core keeps its no-AppKit/no-SwiftData purity by compiler
   enforcement rather than discipline, and the store stays testable under fast `swift test`. → **ADR-0003**.
3. **Writes are driven by state transitions, never by ticks** — a dedicated coordinator observes the
   session and compares the *case* of `TimerState` (not its payload, which changes every second)
   to decide whether a write is owed. This is what keeps quality goal QG-3 (invisibility) and spec
   §6's "0 writes per tick" true by construction. → **ADR-0004** (§5).
4. **The engine stays the sole authority on restored state** — the app feeds the stored snapshot to
   `reconcile` and applies the result verbatim, including recording whatever `FocusSession` it emits
   (spec AC-09). This feature adds storage, never semantics: no clamping, no capping, no
   second-guessing of restored overtime.
5. **The sandbox boundary exists before the first byte** — the store is born inside the App Sandbox
   container so AC-08 is true at ship time rather than a promise deferred to Month 6. → **ADR-0001** (§2).

Each tactical decision in later sections traces to one of these seeds. Tactical decisions that *contradict* a strategic choice are red flags — surfaced in §11.

## 5. Building block view

<!-- 🎯 Why: INTERNAL DECOMPOSITION — modules, containers, datastores. The static topology: who
     may talk to whom. Without §5, §6 (the flows) has no vocabulary of participants.
     📋 Write: 1 ¶ on the style (layered / hexagonal / clean / event-driven) + a folder tree + a
     C4Container block.
     📌 Draw ONE Container per declared `target_surface` (frontmatter): a fullstack
     [backend-service, web-frontend] = a backend-API container + a web/SPA container; a
     [backend-service, mobile-app] = the API + the mobile app. The Container(web, …) line below is
     just one surface's container — swap/add per what was declared in §4. → _shared/surfaces.md
     📌 e.g. «web app, content API, media worker, datastore, object store, CDN». -->

**Ports and adapters (hexagonal), one direction only.** The frozen `FocusCore` owns the domain and
declares ports as protocols; adapters live outside it and are constructor-injected at the composition
root. The dependency arrow never reverses: `FocusData` depends on `FocusCore`, the app depends on
both, and `FocusCore` depends on nothing. That is what keeps the engine testable in ~0.015 s and free
of AppKit and SwiftData, and it is the same shape the existing `Clock` → `SystemClock` pair already
demonstrates.

This feature adds exactly one new port (`SessionStoring`), one new package implementing it
(`FocusData`, ADR-0003), and one new app-layer type that decides *when* to call it
(`SessionPersistenceCoordinator`, ADR-0004).

**Internal decomposition:**

```
Packages/FocusCore/Sources/FocusCore/      # frozen — no behaviour added by this feature
├── Model/                                  Snapshot, FocusSession, TimerState, …  (already Codable)
├── Engine/                                 TimerEngine.snapshot() / reconcile(_:)
└── Ports/
    ├── Clock.swift                         existing precedent
    └── SessionStoring.swift                NEW — load/save the live snapshot, append + query records

Packages/FocusData/Sources/FocusData/      # NEW package (ADR-0003)
├── Schema/
│   ├── SchemaV1.swift                      VersionedSchema; the @Model types
│   ├── StoredSnapshot.swift                @Model — exactly one row (the live snapshot)
│   └── StoredFocusSession.swift            @Model — append-only history
├── SessionStore.swift                      SessionStoring impl; owns its own ModelContext (off-main)
└── StoreContainer.swift                    ModelContainer construction + migration plan

App/FocusBar/
├── FocusBarApp.swift                       composition root — builds the store, restores, wires
├── Session/
│   ├── SessionController.swift             existing @Observable owner (unchanged in role)
│   └── SessionPersistenceCoordinator.swift NEW — transition detection + write scheduling (ADR-0004)
└── System/
    ├── SystemClock.swift                   existing Clock adapter
    └── SleepWakeObserver.swift             NEW — NSWorkspace sleep/wake → silent realignment
```

**C4 Container (L2):**

> **Notation note (deliberate deviation):** strict C4 reserves *container* for a separately runnable
> or deployable thing. `FocusCore` and `FocusData` are **static libraries linked into the single
> FocusBar process**, not separate deployments — they are drawn here because the package boundary is
> the load-bearing architectural decision of this feature (ADR-0003) and hiding it would make the SAD's
> only structural diagram uninformative. There is exactly one runnable container: the FocusBar app.

```mermaid
C4Container
    title session-persistence — Containers

    Person(engineer, "Engineer", "Runs focus sessions from the menu bar")

    Container_Boundary(focusbar, "FocusBar") {
        Container(app, "FocusBar app", "Swift 6, SwiftUI + AppKit", "Menu bar, popover, SessionController, persistence coordinator, lifecycle hooks")
        Container(core, "FocusCore", "Swift package (frozen)", "Timer engine, domain model, ports (Clock, SessionStoring)")
        Container(data, "FocusData", "Swift package, SwiftData", "SessionStoring implementation, SchemaV1 models, migration plan")
        ContainerDb(store, "Session store", "SwiftData, SQLite-backed", "One live-snapshot row plus the append-only completed-focus history")
    }

    System_Ext(macos, "macOS", "Sandbox container on local disk; sleep and wake notifications")

    Rel(engineer, app, "Drives the session; reads state and notices", "Menu bar + popover")
    Rel(app, core, "Issues commands; takes snapshots; applies reconcile", "In-process calls")
    Rel(app, data, "Saves and loads through the SessionStoring port", "In-process calls")
    Rel(data, core, "Maps to and from the domain types", "In-process calls")
    Rel(data, store, "Reads and writes in one transaction", "SwiftData ModelContext")
    Rel(store, macos, "Persists inside the app's private container", "File I/O")
    Rel(macos, app, "Signals sleep and wake", "NSWorkspace notifications")
```

## 6. Runtime view

<!-- 🎯 Why: the RUNTIME FLOW of 1–2 critical scenarios — who talks to whom, when, in what order.
     Without §6, §5 is just boxes with no life.
     📋 Write: a Mermaid sequenceDiagram. Participants are names from §5 (don't invent new ones).
     Messages are semantic («saves a draft»), NO HTTP verbs / paths / status codes — endpoint-level
     sequences arrive at the `api` stage.
     📌 e.g. «author → web: composes draft → web → content API: save». Seed the primary flow(s) here;
     the `sequences` stage then covers every §5 AC (no cap). Never N/A for M+; XS/S keeps ≥1 happy-path flow. -->

Two seed flows are recorded here — the launch restore and the completion write. They are the two
places the month's guarantees are actually won or lost. The `sequences` stage expands coverage to
every §5 acceptance criterion (wake realignment, cancellation, corrupt-history start, persistent
write failure).

**Critical flow 1: restore on launch** (spec AC-01, AC-04, AC-05, AC-09)

```mermaid
sequenceDiagram
    actor Engineer
    participant App as FocusBar app
    participant Store as SessionStore (FocusData)
    participant Engine as TimerEngine (FocusCore)

    Engineer->>App: Launches FocusBar
    App->>Store: Load the retained live snapshot
    alt A readable snapshot exists
        Store-->>App: The retained live snapshot
        App->>Engine: Reconcile it against the current wall clock
        Engine-->>App: The restored state, plus any focus that completed while closed
        opt A focus completed while the app was closed
            App->>Store: Record that focus and advance the snapshot, in one transaction
        end
        App->>App: Queue the restore banner for the next popover open
    else Nothing retained, or it cannot be read
        Store-->>App: Nothing usable
        App->>Engine: Start idle
        App->>App: Queue the "could not restore" notice
    end
    App-->>Engineer: The menu bar shows the correct current state
```

**Critical flow 2: a focus completes while the app is running** (spec AC-06, AC-06b, §6 write budget)

```mermaid
sequenceDiagram
    actor Engineer
    participant App as FocusBar app
    participant Coord as Persistence coordinator
    participant Engine as TimerEngine (FocusCore)
    participant Store as SessionStore (FocusData)

    loop Every second while a segment is counting
        App->>Engine: Tick
        Engine-->>App: Same state case, less time remaining
        App->>Coord: State changed
        Note over Coord: Same case and no emitted record, so nothing is owed — 0 writes per tick
    end

    App->>Engine: The tick that crosses the planned length
    Engine-->>App: A completed focus, and the next resting state
    App->>Coord: State changed, carrying the emitted record
    Coord->>Store: Append the record and advance the live snapshot
    Store-->>Coord: Committed as a single transaction
    Note over Coord,Store: A crash anywhere here leaves both or neither — never a duplicate, never a loss
    App-->>Engineer: The menu bar shows the resting state
```

## 7. Deployment view

<!-- 🎯 Why: the TOPOLOGY DevOps must know without reading the deploy charts — how many replicas,
     where the background worker lives, AT WHAT NUMBERS we scale.
     📋 Write: 2–3 sentences on topology + monitoring + concrete threshold numbers.
     📌 e.g. «500 authors → partition by quarter» (not «we'll think about scale later»).
     🎯 N/A allowed for XS/S that reuses an existing deployment unit with no change.
     Deployment-diagram scaffold → templates/deployment.md. -->

There is no server topology to describe: FocusBar is a single-process macOS menu-bar agent running on
the Engineer's own Mac, one instance per login session (spec §3 explicitly puts concurrent instances
out of scope). "Deployment" for this feature means two things only: the app now ships with an
**entitlements file enabling App Sandbox** (ADR-0001), so the store is created inside
`~/Library/Containers/com.focusbar.app/Data/…`; and the app now links a **second local SPM package**,
`FocusData`, which `project.yml` must declare and CI must cover.

**Monitoring.** Deliberately none at runtime. Spec N4 forbids network, so there is no telemetry, no
crash reporting and no remote metric — and inventing one here would contradict the constraint. The
substitutes are honest and stated in the spec: the automated suites (restore matrix, crash injection,
write-count assertions) and the ≥7-day dogfood log in `reports/2026-08/work-log.md` (spec §7).
The only runtime signal that reaches a human is the AC-10 notice after two consecutive failed writes —
which is a *user-facing* signal, not an operational one.

**Scaling thresholds.**
- Sized for a single Engineer: ~6–12 completed focuses a day, so ~2 000–4 500 records a year, at ≤ 2 KB each — single-digit MB a year.
- The ≤ 500 ms restore budget is measured at **≥ 1 000 stored records** (spec §6); launch reads only the single live-snapshot row, so restore cost is designed to be independent of history size. If that ever stops holding, it is a defect against §6, not a scaling event.
- SQLite is comfortable well past this feature's lifetime volumes; no partitioning, archival, or retention policy ships this month (records are kept indefinitely by design).
- CI: two SwiftPM package suites (`FocusCore`, `FocusData`) plus the `xcodebuild` app suite; the app job must regenerate the project after `project.yml` changes.

## 8. Crosscutting concepts

<!-- 🎯 Why: CROSS-CUTTING PATTERNS spanning several modules: logging, errors, authorization, ID
     strategy, events, caching. ⭐ The second-densest section. A pattern inside one module is NOT
     here; a project-wide convention belongs in the convention file.
     📋 Write: a table — concept / convention / where defined. One row per concept.
     📌 e.g. «sortable time-based IDs generated in the app layer» as a default from the convention file. -->

| Concept | Convention | Where defined |
|---|---|---|
| Write trigger | Writes are owed on a **state-case transition** or an emitted `FocusSession`, never on a tick. Owned by `SessionPersistenceCoordinator`. | ADR-0004, §5 |
| Transactionality | The completed-record append and the live-snapshot advance are **one** `save()` — one SQLite transaction. Never two writes. | ADR-0002, §4 |
| Concurrency | `SessionController` stays `@MainActor` (engine contract: one actor). The store owns its **own** model context and runs **off** the main actor to meet the ≤ 50 ms budget; results hop back to the main actor to update observable state. | §5, spec §6 |
| Error handling | Typed `throws` from the store port; the coordinator catches, counts **consecutive** failures, and raises the AC-10 notice at 2. A failed write never propagates into the engine and never stops the timer. | spec AC-10, §6.1 |
| Notice delivery | All three notices (restore banner, unrestorable-state, write-failure) are **queued, not timed**: persisted as pending, rendered on the next popover open, cleared when seen or dismissed. A menu-bar agent has no window at launch, so a timed banner could expire unseen. | ADR-0005, spec AC-01/05/10 |
| Authentication / authorization | N/A — single local user, no accounts, no login. The only access control is process isolation via App Sandbox. | ADR-0001, spec §6.1 |
| ID strategy | `UUID` for `FocusSession.id`, minted by the engine. The app **never** re-mints or re-maps an id; because the record and snapshot commit atomically, no cross-path id reconciliation is needed. | ADR-0002, repo convention |
| Migrations | SwiftData `VersionedSchema` + `SchemaMigrationPlan`; this feature establishes `SchemaV1`. Every later schema change adds `SchemaVN` plus a migration stage — never an in-place edit of `SchemaV1`. | `docs/adr/0003`, §2 |
| Title handling | Focus titles are stored and rendered as **opaque plain text**, capped at 200 characters at input and never truncated at save (so a stored record is always exact). | spec §6, §6.1 |
| Observability | None at runtime, by constraint (spec N4 — no network, no telemetry, no crash reporting). Verification is the test suites plus the dogfood log. | §7 |
| Internationalisation | N/A this month — single language, matching the shipped app. | — |
| Events | N/A — no event bus; all communication is direct in-process calls through ports. | §5 |

## 9. Architecture decisions

<!-- 🎯 Why: the REVERSE INDEX onto the adr/ folder. `ls adr/` gives the files; §9 gives the
     semantics — why they exist, which SAD section they attach to, what status.
     📋 Write: a 4-column table, one row per ADR. Mixed status is fine.
     📌 e.g. «0001 | Store content as a table of typed blocks | Accepted | §4». -->

| # | Title | Status | Section |
|---|---|---|---|
| 0001 | Enable App Sandbox before the first persisted write | Accepted | §2 |
| 0002 | Hold the live snapshot and the completed-focus history in one transactional store | Accepted | §4 |
| 0003 | Put the SwiftData adapter in a new FocusData package | Accepted | §4 |
| 0004 | Detect writes in a coordinator that compares the state case | Accepted | §5 |
| 0005 | Persist pending notices in the session store | Accepted | §8 |

Two decisions were made **without** an ADR because the blast-radius gate did not fire, and are
recorded inline instead: the **target surface** (`desktop-app` — no legitimate alternative exists;
§4) and the **UI architecture** for it (inherited unchanged from `menu-bar-mvp` ADR-0001/0003 — this
feature introduces no new UI surface; §4).

ADR files live under `docs/features/<slug>/adr/NNNN-<title>.md`.

## 10. Quality requirements

<!-- 🎯 Why: the QUALITY TREE — take a goal from §1 and break it into concrete leaves: tests,
     metrics, configs, drills. ⭐ Without §10, §1 is a manifesto. With §10 each declaration maps
     to something PROVABLE.
     📋 Write: per §1 goal — When / Then / How-verify. Numbers from spec §6 NFR VERBATIM (don't
     round ≤250ms to ≤300ms — that's a critic F6 hit).
     📌 e.g. «p95 ≤ 500 ms on a block update, verified by a 100 req/s load test». -->

Each top-3 goal from §1 expanded into a full scenario. All numbers are quoted **verbatim** from
spec §6 — none are invented or rounded here.

**QG-1. Durability** (spec N1 — no session is ever silently lost)
- **When:** FocusBar is quit, killed, or crashes in any `TimerState` (idle / focus / overtime / paused / breakRunning / awaitingNext), with the planned length either expired or not, and with the clock moved forward, moved backward, or advanced by a long sleep.
- **Then:** on the next launch the session is restored to exactly the state `reconcile` returns, within **≤ 1 s of true elapsed (one tick cadence)**; **0 lost completed sessions across kill/relaunch**; and after a *graceful* quit **the final snapshot is durable before the process exits**.
- **How verify:** the restore-matrix suite (every state × expired/not × clock-forward / clock-backward / long-sleep) driven by an injected controllable `Clock`; a quit-then-relaunch integration test asserting the last transition survived; the crash-injection suite for the kill path.

**QG-2. Record integrity** (spec AC-06 / AC-06b / AC-07 — exactly once, no ghosts)
- **When:** a focus completes and the process dies at the worst moment — during the write, between the record and the snapshot advance, or immediately after.
- **Then:** the completed focus appears in the history **exactly once**: **0 duplicates and 0 losses across the crash-injection test set** (crash before snapshot update, crash before record write). A cancelled or idle session never resurrects on relaunch.
- **How verify:** the crash-injection suite covering both windows; because ADR-0002 commits both changes in one transaction, the assertion is that no partial state is observable at all — the test proves the window's absence rather than the correctness of a dedupe rule.

**QG-3. Invisibility** (spec §6 — durability costs nothing perceptible)
- **When:** a session counts down for a long stretch, and separately when the Engineer launches the app with a long history already stored.
- **Then:** **0 writes per tick and ≤ 1 write per state transition** while counting; each snapshot write completes in **≤ 50 ms, off the UI thread**; launch reaches the correct visible state in **≤ 500 ms with ≥ 1000 completed sessions stored**; each stored record costs **≤ 2 KB at a title of ≤ 200 characters**.
- **How verify:** a write-count assertion in the tick-loop test (the direct guard on ADR-0004's rule); a unit timing assertion on the store write; a launch-to-first-render timing test seeded with 1000 records; a record-size assertion at the 200-character title bound.

**Verification note (ADR-0001).** CI builds with `CODE_SIGNING_ALLOWED: NO`, so entitlements are not
active there and CI **cannot** prove container confinement. AC-08 is therefore verified by a locally
signed build, confirming the store resolves inside the app's container — a manual step, recorded as
evidence in the monthly report rather than claimed as automated.

## 11. Risks and technical debt

<!-- 🎯 Why: ⭐ collects EVERYTHING that can break — not only the technical. Without §11 risks get
     discussed at standups and lost; debt lives only in the head of whoever accepted it.
     📋 Write: a risk/debt table — severity — mitigation — owner. Accepted debt in its own block.
     📌 The first risk is often a product risk, not a technical one. That's normal. -->

<!-- Severity literals: Low / Medium / High for regular risks; "Open question" for rows created by
     a Save-as-OQ resolution during the Socratic walk (see references/socratic.md). -->

| Risk / debt | Severity | Mitigation | Owner |
|---|---|---|---|
| The ≤ 50 ms per-transition write budget is **unproven** against SwiftData — it was chosen for transactionality (ADR-0002), not for speed | High | Measure it in the first implementation task, not the last. If it misses, the documented fallback is the split store rejected in ADR-0002 — which reopens the identity question, so the measurement must happen early enough to change course | Tech Lead |
| Corruption of the database **file** takes the live snapshot and the history down together; AC-05's "history remains intact" holds at row granularity, not file granularity | Medium | Accept for v1 and state the limit honestly (ADR-0002). AC-05b's guarantee is scoped to record-level damage; a store-level integrity check is deferred | Tech Lead |
| Enabling App Sandbox may surface unrelated entitlement needs in the already-shipped app | Medium | Enable it in the **first** week of the month, not the last, so breakage surfaces with time to react (ADR-0001) | Tech Lead |
| CI cannot verify real sandbox confinement (`CODE_SIGNING_ALLOWED: NO`) — AC-08 has no automated proof | Medium | A locally signed build is the verification step, with its output captured as report evidence (§10) | Tech Lead |
| `docs/architecture-map.md` is **stale** — its `reflects_commit` is absent from history and it describes a `FocusData` package and four ports that do not exist | Medium | Re-run `survey` after this feature lands; until then the code is authoritative and this SAD says so (§2, §3) | Tech Lead |
| A pending notice cannot be persisted if creating the store itself fails | Low | Degrade to in-memory for that session; in that state the AC-10 write-failure notice is the louder and more relevant signal (ADR-0005) | Tech Lead |
| The dogfood window is 7 days, not the month originally specified — weaker evidence for rare restore bugs | Low | Treat the restore matrix and crash-injection suites as the primary evidence; the dogfood log is corroboration, not proof (spec §7) | PM |

No open architectural decisions remain: the spec's single §8 open question — the durable identity a
restore uses to recognise an already-recorded focus — was **closed** by ADR-0002, which removes the
window that made identity matching necessary at all.

**Accepted debt (acceptable in v0.2.0, plan to fix later):**
- **No retention or deletion path** — records are kept indefinitely by design (spec §1). A "reset local data" control is already scheduled for Month 6; until then the Engineer cannot remove stored history from within the app.
- **No store integrity check or repair tool** — the app detects unreadable data and degrades gracefully (AC-05/05b), but cannot diagnose or repair a damaged store.
- **Settings are still not persisted** — an explicit spec non-goal this month; `AppSettings` remains the fixed MVP defaults until Month 3.
- **A small amount of UI state lives in the domain schema** — the pending-notice record (ADR-0005). Accepted deliberately in exchange for a single durable-state mechanism.

## 12. Glossary

<!-- 🎯 Why: ⭐ the DOMAIN GLOSSARY that ends arguments a year later («checkpoint — weekly or
     biweekly? quarter — calendar or fiscal?»).
     📋 Write: a term / meaning table. Business + technical terms mixed.
     📌 e.g. «Lesson | a unit inside a course made of blocks (text, video)». -->

Domain terms are canonical in [`CONTEXT.md`](./CONTEXT.md) (feature-scoped) and in the frozen engine's
[public-API contract](../timer-core/contracts/public-api.md). Repeated here only as far as this SAD
uses them, plus the structural terms this document introduces.

| Term | Meaning |
|---|---|
| Engineer | The single local human user of FocusBar. Not an authenticated account — there is no login and no second role. |
| Live session | The one in-progress timer at any moment (running or paused focus, overtime, break, or awaiting-next rest). At most one exists. |
| Live snapshot | The serialized `Snapshot` of the live session, held as exactly one durable row and rewritten on every state **transition**. Not the history. |
| Completed-session record | A durably stored `FocusSession` (planned / actual / overtime / optional title) emitted when a **focus** finishes. Append-only, kept indefinitely. Break completions emit nothing, so they are never recorded. |
| Restore | The app-level act performed **on launch**: read the live snapshot → `reconcile` → apply → record anything it emits → queue the restore banner. |
| Wake alignment | The same read → reconcile → apply → record sequence run on sleep/wake, but **silent** — no banner, however often the Mac wakes. |
| State transition | A change in the *case* of `TimerState` (focus / overtime / paused / breakRunning / awaitingNext / idle), or the emission of a completed focus. **Not** the per-second change of the value inside `.focus(remaining:)` — that is a tick, and it owes no write. |
| Pending notice | A durably recorded, not-yet-seen message (restore banner, unrestorable-state notice, or write-failure warning). Rendered at the next popover open; survives relaunch until seen or dismissed. |
| Unrestorable state | A retained live snapshot that fails the engine's validity gate (corrupt, or an incompatible schema version). The live session resets to idle; the history is a separate concern and is unaffected. |
| Durable / durability | A write that survives process termination and OS sleep. Achieved here by committing inside a single transaction — never by a half-written file being read back. |
| Exactly once | The AC-06 invariant: a completed focus appears in the history one time. Guaranteed structurally by ADR-0002 (one transaction), not by comparing identifiers. |
