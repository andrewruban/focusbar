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
