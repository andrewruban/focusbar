# FocusBar — Technical Report — Part 2

> **Milestone:** `v0.2.0` — **"Session persistence"** · **Status:** merged to `main`, untagged (see §9)
> **Feature:** `session-persistence` · **Size:** M · **Surface:** `desktop-app`
> **Head:** `77a1293` (branch `sdd/session-persistence`), merged via PR #2 at `ff2bb85`
> **Feature range:** `429b64c..77a1293`
> This single file **is** this part's report — narrative + the curated key source code inline. Parts
> are numbered per shipped feature/release, not keyed to calendar time — see
> `docs/conventions/part-reports.md`.

---

## 1. Executive summary

August closed FocusBar's **trust gate**. `v0.1.0` shipped a clickable menu-bar app whose entire state lived in RAM: quit it, crash it, or close the lid, and the running session — plus every focus ever completed — was gone. `v0.2.0` makes the session **durable**, which the roadmap names requirement **N1: "never lose a session."**

- **What shipped:** a second SwiftPM package (`FocusData`, 309 LOC) holding a SwiftData store, a `SessionStoring` port in the core (75 LOC), and an 823-LOC `SessionPersistenceCoordinator` in the app that is the single gateway to every write — transition, restore, wake, and exit.
- **The guarantee:** a completed focus is recorded **exactly once**, structurally rather than by dedupe logic — the completion record and the live-snapshot advance are one `context.save()`, so a crash between them is impossible (ADR-0002).
- **How it's proven:** 263 tests total (86 `FocusCore` + 24 `FocusData` + 153 app), driving **real SwiftData containers** and the **real engine** through an injected `Clock` — the restore matrix covers every `TimerState` × expired/not × clock-forward/backward/long-sleep, plus a crash-injection set.
- **Quality gate:** **22 independent review rounds**, 21 of them CHANGES REQUESTED, findings numbered to **F178**, before the first PASS. §7 is the honest account of why it took that many.
- **NFRs:** every spec §6 budget measured, all far inside — restore **14 ms** against a 500 ms budget at 1000 stored records; write p95 **0.26 ms** against 50 ms; **413 bytes** per record against 2 KB.

The feature is reviewed, gate-green, and **merged to `main`** (PR #2 at `ff2bb85`) — **not yet tagged**, held on the dogfood KPI window (§9). Two Month-1 debts also remain open (§11).

---

## 2. Product goal & the problem

**Goal.** Make an interrupted session survive — so that quitting, crashing, or sleeping never costs the Engineer their running timer or their record of work done.

**Problem.** FocusBar was amnesiac. For a deep-work tool whose whole promise is *a truthful record of the work you did*, silent loss is the one failure that breaks trust outright — and it happened on every quit. This is the roadmap's Month-2 gate because **everything downstream assumes a durable history exists**: presets (M3), the notification loop (M4), the Today worklog (M5), v1 (M6), paid analytics (M8). Building those on an amnesiac core would mean reworking them all later.

**Committed approach.** Persist two things, each on write, atomically:

1. The **live session** → one JSON-encoded `Snapshot` in a **singleton row**, rewritten on every state *transition* (start / pause / resume / completion / cancellation — **never on a tick**). On launch it is fed back through the frozen engine's `reconcile`, which rebuilds the correct state from wall-clock elapsed.
2. Every **completed focus** → appended to an indefinitely-retained history.

The critical constraint: **the engine is frozen.** `reconcile`, `snapshot`, overtime, and the state machine were specified and tested in `timer-core` and are not touched. This feature is storage plus app-lifecycle wiring around them — it adds no engine behaviour, and AC-09 forbids the app from ever second-guessing what `reconcile` returns. Restored overtime is therefore **never capped**: sleep for three days mid-overtime and the app shows exactly the accrued overtime the engine reports.

---

## 3. Feature overview — acceptance criteria delivered

All 13 ACs trace end-to-end to a discriminating test on the `desktop-app` surface.

| AC | Outcome | Where |
|----|---------|-------|
| **AC-01** | Quit/crash mid-session → relaunch restores the correct current state; a dismissable "resumed" confirmation waits for the next popover open, surviving a further relaunch if unseen | `SessionPersistenceCoordinator.restore`, `NoticeBannerView` |
| **AC-02** | Sleep/wake realigns to real elapsed time **silently** — no confirmation, however many wakes; a focus that finished while asleep is recorded as a launch restore would | `realignAfterWake`, `AppLifecycleObserver` |
| **AC-03** | A completed focus survives quit/relaunch with planned/actual/overtime/title intact | `SessionStore.recordCompletedFocus`, `StoredFocusSession` |
| **AC-04** | A focus whose planned length passed while the app was closed (overtime off) is recorded as if it finished live; app opens post-completion | `restore` → `reconcile`-emitted record |
| **AC-05** | An unreadable snapshot → clean idle start + exactly one non-alarming notice, **once per snapshot, not per launch**; history untouched | `SessionStoreError.unreadableSnapshot`, unrestorable-reset path |
| **AC-05b** | A damaged history row is excluded alone — every other record still readable and counted, plus a plain notice | `StoredFocusSession.asDomainRecord`, `HistoryLoadResult` |
| **AC-06** | Exactly-once: a snapshot still describing an already-recorded completion does not produce a second copy | ADR-0002 single-transaction write |
| **AC-06b** | The record is durable **before** the live session advances past it — a crash costs at most a duplicate, never a record | `recordCompletedFocus(_:advancingTo:)` as one `save()` |
| **AC-07** | At most one live snapshot ever; a cancelled/idle state is **itself persisted**, so no stale session resurrects | `SessionStoreIdentifiers.liveSnapshot` singleton upsert |
| **AC-08** | Session data lives only in FocusBar's App Sandbox container; never a shared path, never transmitted | `ADR-0001`, entitlement + `reports/part2/ac-08-sandbox-container-evidence.md` |
| **AC-09** | The app applies exactly what `reconcile` returns and never recomputes or overrides it | `restore`, `previewReconcile` |
| **AC-09b** | A backward system clock clamps elapsed to zero and **keeps** the session — never a reason to lose it | restore matrix (clock-backward row) |
| **AC-10** | After **two consecutive** failed saves the Engineer is told plainly; the timer keeps running in memory | `consecutiveFailures`, `recordWriteFailure` |

---

## 4. Architecture & key decisions

Five feature ADRs (`docs/features/session-persistence/adr/`), all Accepted:

- **ADR-0001 — App Sandbox enabled before the first persisted write.** The AC-08 access boundary exists from the moment there is data to protect, not bolted on later. Consequence: the entitlement is live from this feature onward, and verifying it needs a *signed* build (dev builds set `CODE_SIGNING_ALLOWED: NO`).
- **ADR-0002 — One transactional store for both the live snapshot and the history.** The completion record and the snapshot advance commit in a **single `context.save()`**. This is what makes AC-06/AC-06b structural: there is no window between "recorded" and "advanced" for a crash to land in, so exactly-once needs no dedupe logic and no session-identity bridge. (The spec's §8 open question about *how* to recognise an already-recorded focus is answered by making the ambiguous window not exist.)
- **ADR-0003 — The SwiftData adapter lives in a new `FocusData` package.** `FocusCore` keeps zero storage dependencies; the port (`SessionStoring`) is in the core, the adapter outside it, constructor-injected at the composition root — mirroring the existing `Clock` port.
- **ADR-0004 — A coordinator decides writes by comparing the state *case*.** Not by trusting call sites. `.focus(remaining:)` changes its associated value every tick with no case change owed, so comparing cases yields **0 writes per tick, ≤1 per real transition** (spec §6) — and it makes the coordinator the one place that can count *consecutive* failures for AC-10.
- **ADR-0005 — Pending notices live in the session store, in the same write as the state they announce.** Not `UserDefaults`. A restore that advanced the snapshot and *then* wrote the banner separately could lose the banner to a hard kill between the two writes — leaving the session restored but unannounced, violating AC-01's "never discarded unseen."

**Module boundary held:** `FocusCore` gained only the port + a `previewReconcile` helper (12 lines in `TimerEngine`); the state machine was not modified.

```
        ┌──────────────── App/FocusBar ────────────────┐
        │                                              │
NSStatusItem ◀── MenuBarController                     │
        │              │ onWillShowPopover             │
   NSPopover ── PopoverView ── NoticeBannerView        │
        │              │                               │
        │      SessionController ──▶ TimerEngine (frozen)
        │              │ onStateChange(state, session, origin)
        │              ▼
        │   SessionPersistenceCoordinator  ◀── AppLifecycleObserver (wake)
        │      · case-compare → write owed?            │
        │      · serialized write chain (pendingWrite) │
        │      · wake chain (pendingWake)              │
        │      · consecutiveFailures → AC-10           │
        └──────────────│───────────────────────────────┘
                       ▼  SessionStoring (port, in FocusCore)
                  SessionStore  (actor, FocusData)
                       │  one ModelContext per op
                       ▼
        SwiftData · SchemaV1 · App Sandbox container
        ├── StoredLiveSnapshot   (singleton row + 4 notice flags)
        └── StoredFocusSession   (append-only history)
```

---

## 5. Code — curated key sources

> **Coverage — read this before assuming you're seeing everything.** This section embeds **637 of
> this part's 6 306 changed source lines (~10 %)** — the hunks that carry a decision. Every changed
> *production file* is represented at least in outline; the bulk of what is not shown is test code
> (3 883 lines) and the repetitive parts of `SessionPersistenceCoordinator`.
>
> **The complete diff is archived** at [`../diffs/code.diff`](../diffs/code.diff) (6 751 lines,
> every source change in this part), mapped hunk-by-hunk in [`../15-patch.md`](../15-patch.md).

### 5.1 The sandbox boundary, made concrete (ADR-0001)

The month's first commit, before any code that could write anything. Three lines of entitlement plus one line of build wiring — and the reason it comes first is that retrofitting a container boundary after data exists means migrating that data.

```xml
<!-- App/FocusBar/FocusBar.entitlements -->
<dict>
	<key>com.apple.security.app-sandbox</key>
	<true/>
</dict>
```

```yaml
# project.yml — the new package, and the entitlement that activates the container
packages:
  FocusData:
    path: Packages/FocusData
targets:
  FocusBar:
    settings:
      base:
        CODE_SIGN_ENTITLEMENTS: App/FocusBar/FocusBar.entitlements
```

Note what is *absent* and deliberately so: no `com.apple.security.network.*`, no `files.user-selected`, no `files.downloads`. Spec §6.1 commits to N4 (no network) and to "never written to a shared or user-visible location"; the absence of those keys is what makes that enforceable rather than merely intended.

### 5.2 `SessionStoring` — the port, and why the write is one call (ADR-0002/0003)

The signature that carries the whole exactly-once guarantee. Note `recordCompletedFocus(_:advancingTo:)` is deliberately **not** two calls.

```swift
// Packages/FocusCore/Sources/FocusCore/Ports/SessionStoring.swift
/// The persistence port (sad.md §5, ADR-0002/0003). Mirrors the `Clock` port's shape: a protocol
/// here, an adapter (`FocusData`'s `SessionStore`) outside the core, constructor-injected at the
/// composition root. Only `FocusCore` domain types and primitives appear in the signature — no
/// SwiftData, no Foundation persistence types.
///
/// `recordCompletedFocus(_:advancingTo:)` is deliberately a single call, not two — splitting it
/// into a separate "append" and "advance" would reopen the race window ADR-0002 exists to close.
public protocol SessionStoring: Sendable {
    /// The retained live snapshot, or `nil` if none was ever stored (a fresh install — distinct
    /// from a stored-but-unreadable snapshot, which throws).
    func loadLiveSnapshot() async throws -> Snapshot?

    /// Upsert the live snapshot — a plain state-transition write. Never inserts a second row.
    ///
    /// `markingPending` sets one notice flag **in the same commit** as the snapshot. That is
    /// ADR-0005's reason for keeping notices in the store rather than `UserDefaults`: a restore
    /// that advanced the snapshot and then wrote the banner separately could lose the banner to a
    /// hard kill landing between the two writes, leaving the session restored but unannounced
    /// (AC-01: the confirmation "is never discarded unseen"). Pass `nil` for a plain write.
    func saveLiveSnapshot(_ snapshot: Snapshot, markingPending notice: PendingNotice?) async throws

    /// Append a completed focus and advance the live snapshot past it, atomically — the one
    /// operation ADR-0002 relies on to make "exactly once" structural rather than earned by
    /// dedupe logic. `markingPending` joins that same commit, per `saveLiveSnapshot`.
    func recordCompletedFocus(
        _ session: FocusSession,
        advancingTo snapshot: Snapshot,
        markingPending notice: PendingNotice?
    ) async throws

    /// The completed-focus history, plus whether any row failed to decode (AC-05b) — a damaged
    /// row is excluded from `sessions`, never surfaced as a thrown error that would abort restore.
    func loadHistory() async throws -> HistoryLoadResult

    /// Set or clear one of the four pending-notice flags (ADR-0005).
    func setNoticePending(_ notice: PendingNotice, _ isPending: Bool) async throws

    /// The currently pending notices.
    func pendingNotices() async throws -> Set<PendingNotice>
}

/// The four notice kinds a `SessionPersistenceCoordinator` can queue (ADR-0005, spec
/// AC-01/05/05b/10). Queued, not timed — each waits for the next popover open.
public enum PendingNotice: Sendable, Hashable, CaseIterable {
    case restoreBanner
    case unrestorableState
    case damagedHistory
    case writeFailure
}
```

### 5.3 `SchemaV1` and the two models — the whole data layer

The schema is deliberately two tables and nothing else, with an empty migration stage list: this is the first version, so there is nothing to migrate *from*, and `SchemaV1` is never edited in place once shipped.

```swift
// Packages/FocusData/Sources/FocusData/Schema/SchemaV1.swift
/// The feature's first and only schema version — there is nothing to migrate FROM. Promoted
/// verbatim from docs/features/session-persistence/migrations/01_create_schemav1.up.swift (T2).
public enum SchemaV1: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    public static var models: [any PersistentModel.Type] {
        [StoredLiveSnapshot.self, StoredFocusSession.self]
    }
}

/// The migration plan. SchemaV1 is the first version, so the stage list is empty. A future
/// SchemaV2 adds itself here as a new stage; SchemaV1 is never edited in place
/// (docs/adr/0003, sad.md §8).
public enum SessionSchemaMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
    public static var stages: [MigrationStage] { [] }
}
```

The history row — flat `Double` columns rather than an encoded blob, because unlike the live snapshot these are queried and aggregated by Month 5's worklog:

```swift
// Packages/FocusData/Sources/FocusData/Schema/StoredFocusSession.swift
/// One completed focus, appended and never mutated. The three durations are stored as separate
/// flat columns (not an encoded blob) because the Month-5 worklog aggregates over them.
@Model
public final class StoredFocusSession {
    @Attribute(.unique) public var id: UUID
    public var plannedSeconds: Double
    public var actualSeconds: Double
    public var overtimeSeconds: Double
    public var title: String?
    public var completedAt: Date
}
```

`@Attribute(.unique)` on `id` is load-bearing for AC-06: it is what makes re-recording an already-stored completion an upsert rather than a second row, so exactly-once survives even the path ADR-0002's single transaction does not cover.

And the live-session row — SwiftData has no singleton-table constraint, so AC-07 is enforced by a **fixed UUID** every write upserts onto:

```swift
// Packages/FocusData/Sources/FocusData/Schema/StoredLiveSnapshot.swift
/// Fixed identity for the live-snapshot singleton row (sad.md §8: "at most one row ever").
public enum SessionStoreIdentifiers {
    /// The one and only StoredLiveSnapshot row. Never generated, never a second value — every
    /// write is an upsert onto this id. This constant is what makes AC-07 ("at most one live
    /// snapshot is ever retained") true; SwiftData has no native singleton-table constraint.
    public static let liveSnapshot = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
}

@Model
public final class StoredLiveSnapshot {
    @Attribute(.unique) public var id: UUID
    public var schemaVersion: Int
    /// The whole `Snapshot` struct, JSON-encoded. Decode failure IS the AC-05 corruption signal —
    /// no separate validity check is needed on top of this.
    public var snapshotData: Data

    // Pending notices (ADR-0005) — co-located with the snapshot row so each is set in the SAME
    // transaction as the event it describes (spec AC-01/05/05b/10).
    public var restoreBannerPending: Bool
    public var unrestorableStatePending: Bool
    public var damagedHistoryPending: Bool
    public var writeFailurePending: Bool

    /// The notice flags and the snapshot share one row, so a notice can be pending before any
    /// session has ever been stored. That case is represented by an **empty payload** — it means
    /// "this row exists to carry notice flags", NOT "the stored snapshot is corrupt". Conflating
    /// the two made a fresh store tell the Engineer their previous session couldn't be restored
    /// (review 2026-08-05, F05).
    public var carriesSnapshot: Bool { !snapshotData.isEmpty }
}
```

### 5.4 `SessionStore` — the atomic write, and damaged-row isolation (AC-05b/AC-06b)

The `recordCompletedFocus` body is the whole ADR-0002 guarantee in six lines: insert, upsert, **one** `save()`.

```swift
// Packages/FocusData/Sources/FocusData/SessionStore.swift
/// The `SessionStoring` implementation (ADR-0002/0003). Owns its own `ModelContext` per
/// operation and is not `@MainActor` — callers (`SessionPersistenceCoordinator`) already run off
/// the main actor when awaiting these calls, meeting the ≤ 50 ms budget T3 measured.
public actor SessionStore: SessionStoring {
    private let container: ModelContainer

    public func loadLiveSnapshot() throws -> Snapshot? {
        let context = ModelContext(container)
        guard let row = try fetchSnapshotRow(in: context) else { return nil }
        // A notice-only row means no session was ever stored — the same "fresh install" outcome as
        // no row at all, and emphatically NOT the AC-05 corruption signal (review F05).
        guard row.carriesSnapshot else { return nil }
        do {
            return try JSONDecoder().decode(Snapshot.self, from: row.snapshotData)
        } catch {
            throw SessionStoreError.unreadableSnapshot
        }
    }

    public func recordCompletedFocus(
        _ session: FocusSession,
        advancingTo snapshot: Snapshot,
        markingPending notice: PendingNotice?
    ) throws {
        let context = ModelContext(container)
        let record = StoredFocusSession(
            id: session.id,
            plannedSeconds: session.planned.asSeconds,
            actualSeconds: session.actual.asSeconds,
            overtimeSeconds: session.overtime.asSeconds,
            title: session.title,
            completedAt: Date()
        )
        context.insert(record)
        let row = try upsertSnapshotRow(snapshot, in: context)
        if let notice { Self.apply(notice, true, to: row) }
        // One save() — the atomic unit ADR-0002 relies on. Either both the record and the
        // snapshot advance land (together with any notice ADR-0005 wants announced alongside
        // them), or (if this throws / the process dies first) none of it does.
        try context.save()
    }

    public func loadHistory() throws -> HistoryLoadResult {
        let context = ModelContext(container)
        let rows = try context.fetch(FetchDescriptor<StoredFocusSession>())
        var sessions: [FocusSession] = []
        var damaged = false
        for row in rows {
            if let session = row.asDomainRecord() {
                sessions.append(session)
            } else {
                damaged = true      // AC-05b: isolate the row, never abort the whole load
            }
        }
        return HistoryLoadResult(sessions: sessions, hadDamagedRecords: damaged)
    }

    /// Upsert onto the fixed singleton id — never inserts a second row (AC-07). The notice flags
    /// on an existing row are preserved; only the snapshot payload fields are overwritten.
    /// Returns the row so a caller can set a notice flag on it *within the same transaction*.
    @discardableResult
    private func upsertSnapshotRow(_ snapshot: Snapshot, in context: ModelContext) throws -> StoredLiveSnapshot {
        let data = try JSONEncoder().encode(snapshot)
        if let existing = try fetchSnapshotRow(in: context) {
            existing.schemaVersion = snapshot.schemaVersion
            existing.snapshotData = data
            return existing
        }
        let fresh = StoredLiveSnapshot(schemaVersion: snapshot.schemaVersion, snapshotData: data)
        context.insert(fresh)
        return fresh
    }
}
```

The domain-validity gate for AC-05b — and the comment recording a review finding where over-strict validation *caused* the loss it was meant to prevent:

```swift
extension StoredFocusSession {
    /// Maps a stored row back to the domain `FocusSession` — or `nil` if the row violates a
    /// domain invariant the engine guarantees can never happen (AC-05b's damaged-row case: three
    /// non-negative durations; `actual == planned + overtime` on the overtime path, or
    /// `actual < planned && overtime == 0` on an early end). A row failing this check is treated
    /// as corrupted and excluded, never surfaced as a fetch-aborting error.
    func asDomainRecord() -> FocusSession? {
        guard plannedSeconds >= 0, actualSeconds >= 0, overtimeSeconds >= 0 else { return nil }
        let onOvertimePath = overtimeSeconds > 0
        let onEarlyEndPath = actualSeconds < plannedSeconds && overtimeSeconds == 0
        let onExactCompletion = actualSeconds == plannedSeconds && overtimeSeconds == 0
        guard onOvertimePath || onEarlyEndPath || onExactCompletion else { return nil }
        if onOvertimePath {
            guard abs(actualSeconds - (plannedSeconds + overtimeSeconds)) < 0.001 else { return nil }
        }
        // NOTE: title length is deliberately NOT checked here. Spec §6 puts the 200-char bound at
        // *input* ("enforced at input; never truncated at save"), and FocusPickerModel enforces it.
        // Treating an over-long title as corruption turned an input-validation miss into the loss
        // of a completed focus — the exact silent loss N1 forbids (review 2026-08-05, F01).
        return FocusSession(
            id: id, planned: .seconds(plannedSeconds), actual: .seconds(actualSeconds),
            overtime: .seconds(overtimeSeconds), title: title
        )
    }
}
```

### 5.5 The engine's only change — `previewReconcile` (12 lines)

§4 claims the frozen state machine was not modified. This is the entirety of what *was* added to it, and it is worth reading precisely because it touches the core:

```swift
// Packages/FocusCore/Sources/FocusCore/Engine/TimerEngine.swift
    /// Reports what `reconcile` WOULD emit for `snapshot`, without applying it to `self` — runs the
    /// real `reconcile` against a scratch copy (a struct copy keeps the same `clock` reference, so
    /// the elapsed-time math is identical) and discards the copy. AC-09 still holds: this is the
    /// engine's own answer, not a re-derivation of it — it is simply never applied to the live state.
    /// Lets a caller recover a retained snapshot's own completed-focus record (AC-04) without
    /// clobbering a live session that has since moved on for an unrelated reason (session-persistence
    /// review round 11, F127).
    public func previewReconcile(_ snapshot: Snapshot) -> FocusSession? {
        var scratch = self
        return scratch.reconcile(snapshot)
    }
```

`TimerEngine` being a **struct** is what makes this safe: `var scratch = self` is a value copy, so running the real `reconcile` on it cannot touch live state. No new reconciliation logic was written — which is the only way to add this without violating AC-09.

### 5.6 `SessionController` — the observation seam, and one counter that had to become two

Small diff, load-bearing. The coordinator needs to distinguish *the Engineer acted* from *a timer tick fired*, because its two callers ask different questions of the same event:

```swift
// App/FocusBar/Session/SessionController.swift
    /// Where a state change originated. The persistence coordinator has to tell an Engineer-issued
    /// command from a routine timer tick, because its two callers ask two DIFFERENT questions of
    /// the same event: `performWakeRealignment` asks "was a write owed during my read?" (a
    /// case-crossing tick owes one) while `restore()` asks "did the Engineer act during my read?"
    /// (a tick is not the Engineer). One counter answering both produced six rounds of findings —
    /// see `SessionPersistenceCoordinator.owedWriteGeneration` / `userCommandGeneration`
    /// (review 2026-08-06 round 10, F112).
    enum StateChangeOrigin {
        /// An Engineer-issued command — every `SessionController` method except `tick()`.
        case command
        /// The tick loop firing. Advances state truthfully, but nobody asked it to.
        case timer
    }

    /// The persistence observation seam (session-persistence, T6): called after every `refresh()`
    /// with the new state, any record the triggering command emitted, and where the change came
    /// from. `nil` by default so existing call sites/tests need no change;
    /// `SessionPersistenceCoordinator.attach(to:)` sets it.
    @ObservationIgnored var onStateChange: ((TimerState, FocusSession?, StateChangeOrigin) -> Void)?

    /// The one timer-driven entry point — `origin: .timer`, so the persistence coordinator does not
    /// mistake a tick for Engineer input (F112). Every other command defaults to `.command`.
    @discardableResult func tick() -> FocusSession? { let e = engine.tick(); refresh(emitting: e, origin: .timer); return e }
    @discardableResult func endFocus() -> FocusSession? { let e = engine.endFocus(); refresh(emitting: e); return e }

    /// Apply a retained snapshot through the engine's `reconcile` — the sole restore/wake-alignment
    /// entry point (AC-09: the engine is the authority; the app never recomputes or overrides).
    @discardableResult func reconcile(_ snapshot: Snapshot) -> FocusSession? {
        let emitted = engine.reconcile(snapshot)
        refresh(emitting: emitted)
        return emitted
    }

    private func refresh(emitting session: FocusSession? = nil, origin: StateChangeOrigin = .command) {
        state = engine.state
        syncTickLoop()
        onStateChange?(state, session, origin)
    }
```

Note the `tick()` rewrite: `v0.1.0`'s version was `defer { refresh() }; return engine.tick()`, which discarded the emitted record. Persistence needs that record — it is the completed focus — so every command now captures it and forwards it to the seam.

### 5.7 `SessionPersistenceCoordinator` — write detection (ADR-0004) and the 0-writes-per-tick rule

The synchronous decision at the top of the state-change closure is what keeps the serialized chain made of **real writes only**.

```swift
// App/FocusBar/Session/SessionPersistenceCoordinator.swift
/// The **only** path to the `SessionStoring` store (ADR-0004, sad.md §5) — every write, whether
/// triggered by a transition, restore, wake, or exit, goes through this type. That is not
/// tidiness: it is the component that counts *consecutive* write failures for AC-10, so a write
/// that bypassed it would be a failure nothing counts.
@MainActor
@Observable
final class SessionPersistenceCoordinator {

    /// The last state *case* observed — compared by case, never by payload, since
    /// `.focus(remaining:)` changes its associated value every tick with no case change owed.
    @ObservationIgnored private var lastCase: TimerStateCase?

    /// Consecutive failed writes across **every** write path (transition, restore, wake, exit) —
    /// the AC-10 counter. Reset to zero on any success.
    @ObservationIgnored private(set) var consecutiveFailures = 0

    func attach(to controller: SessionController) {
        self.controller = controller
        self.lastCase = TimerStateCase(controller.state)
        controller.onStateChange = { [weak self] state, session, origin in
            guard let self, !self.isApplyingControlledReconcile else { return }
            // Decide synchronously whether anything is owed. A same-case tick with no emitted
            // record owes nothing (spec §6: 0 writes per tick), and settling that here keeps the
            // serialized chain below made of real writes only.
            let currentCase = TimerStateCase(state)
            let isTransition = currentCase != self.lastCase
            self.lastCase = currentCase
            guard isTransition || session != nil else { return }

            self.owedWriteGeneration += 1
            // ...but only a COMMAND is the Engineer acting. A case-crossing tick owes a write while
            // being nobody's action, and `restore()` must not read it as "the Engineer already
            // acted" (round 10, F112).
            if origin == .command { self.userCommandGeneration += 1 }

            // Writes are chained rather than fired independently, so they land in the order the
            // transitions happened and so `flushBeforeExit()` has a single handle to await
            // (review F17). Without this, the durability of a focus completed moments before ⌘Q
            // rested on unspecified task ordering.
            let previous = self.pendingWrite
            self.pendingWrite = Task { @MainActor [weak self] in
                await previous?.value
                guard let self else { return }
                await self.performTransitionWrite(emitting: session)
            }
        }
    }

    /// The write half of the transition path, once something is known to be owed.
    private func performTransitionWrite(emitting session: FocusSession?) async {
        guard let controller else { return }
        // Stamped once and reused for both the write and the wake anchor, so the anchor records
        // exactly what we tried to persist (F06).
        let snapshot = controller.snapshot()
        lastAttemptedSnapshot = snapshot
        do {
            if let session {
                try await store.recordCompletedFocus(session, advancingTo: snapshot)
            } else {
                try await store.saveLiveSnapshot(snapshot)
            }
            consecutiveFailures = 0
        } catch {
            await recordWriteFailure()
        }
    }
```

The wake anchor — a subtle correctness point found in review (F06). Wake cannot reconcile `controller.snapshot()` (it stamps `capturedAt = now`, computing zero elapsed), and it cannot blindly trust the stored row either:

```swift
    /// Which snapshot wake should reconcile. The stored row is the normal answer — its `capturedAt`
    /// predates the sleep, which is what makes the elapsed math right. But when writes have been
    /// failing the store is known to be behind the engine, and applying it would silently revert a
    /// running session (F06); in that case the last snapshot we *attempted* is the freshest
    /// truthful anchor we hold.
    private func freshestSnapshotForWake() async throws -> Snapshot? {
        if consecutiveFailures > 0, let pending = lastAttemptedSnapshot {
            return pending
        }
        return try await store.loadLiveSnapshot()
    }
```

### 5.8 `restore()` — the engine is the authority (AC-09), and the launch race (AC-04)

The status item is live while the launch read is in flight, so the Engineer can start a focus in that window. The fix keeps their command *and* still records what `reconcile` says happened while the app was closed:

```swift
    func restore() async {
        guard let controller else { return }
        // Enforced, not just documented (round 14, F148 — three rounds of stating this as a
        // precondition let it stay unenforced).
        guard !hasCompletedRestore else { return }
        defer { hasCompletedRestore = true }
        do {
            guard let snapshot = try await store.loadLiveSnapshot() else {
                // Fresh install — nothing retained. Already idle by construction; unremarkable.
                lastCase = TimerStateCase(controller.state)
                await checkHistoryForDamage()
                return
            }

            if userCommandGeneration > 0 {
                lastCase = TimerStateCase(controller.state)
                // The snapshot just read may itself describe a focus that finished while the app
                // was closed (AC-04: overtime off, planned length passed) — the Engineer's own
                // command still wins the live session, but that completed focus is not covered by
                // any other write path. `previewReconcile` runs the engine's real `reconcile`
                // against a scratch copy — the live controller is untouched — so this records
                // exactly what `reconcile` says happened, per AC-09, without resurrecting it
                // (review round 11, F127; a prior version returned unconditionally here, silently
                // discarding that record forever).
                if let emitted = controller.previewReconcile(snapshot) {
                    let advanced = controller.snapshot()
                    lastAttemptedSnapshot = advanced
                    do {
                        try await chainedThrowing {
                            try await self.store.recordCompletedFocus(emitted, advancingTo: advanced)
                        }
                        consecutiveFailures = 0
                    } catch { await recordWriteFailure() }
                }
                ...
```

### 5.9 `flushBeforeExit()` — durability at ⌘Q

The single hardest piece in the feature, and the one that consumed the most review rounds. A quit must not return before every in-flight write *and* any wake that started during them has landed:

```swift
    func flushBeforeExit() async {
        guard let controller else { return }
        // Drains any in-flight WAKE (its whole read+reconcile+write, F73) and any in-flight
        // TRANSITION write (F17), looping until neither has anything new to await (F72, F80).
        //
        // The write below is ALSO a real `await`, so it opens the identical window one statement
        // later ... So the whole drain-then-write is looped: after the write, if either chain moved
        // DURING it, the write's own result is stale and must be superseded — drain again (folding
        // in whatever just arrived) and issue a fresh write against the now-settled state.
        await drainPendingOperations()

        // Guard 2 of F45's fix: a flush landing before `restore()` has completed AND before any
        // real transition has happened has no grounds to believe `.idle` is true.
        guard hasCompletedRestore || lastAttemptedSnapshot != nil else { return }

        while true {
            let wakeBeforeWrite = pendingWake
            let writeBeforeWrite = pendingWrite
            do {
                let snapshot = controller.snapshot()
                lastAttemptedSnapshot = snapshot
                try await store.saveLiveSnapshot(snapshot)
                consecutiveFailures = 0
            } catch {
                await recordWriteFailure()
            }
            if pendingWake == wakeBeforeWrite && pendingWrite == writeBeforeWrite { return }
            // Either chain moved during the write, so its result is stale: fold in whatever arrived
            // and write again against the settled state.
            await drainPendingOperations()
        }
    }
```

The termination argument for that unbounded loop is documented in-file and rests on two parts: the supply of chain-moving events is finite **conditional on `autoStartEnabled: false`** (round 11, F131 — with auto-start on, focus↔break chains indefinitely), and independently, `AppComposition.terminate` races the whole call against a 5 s timeout that **abandons** the loser rather than joining it, so the app always stays quittable.

### 5.10 `AppLifecycleObserver` — the wake hook (AC-02), and a test-isolation bug

AC-02's entire entry point is 40 lines. Two details are review scar tissue:

```swift
// App/FocusBar/System/AppLifecycleObserver.swift
/// Turns macOS lifecycle notifications into calls on the persistence coordinator (sad.md §5).
/// Wake only — there is no sleep hook. Launch and terminate are wired in
/// `AppComposition.wirePersistence` / `AppComposition.terminate`, not here (review round 18, F160).
@MainActor
final class AppLifecycleObserver {
    private let coordinator: SessionPersistenceCoordinator
    /// Safe to touch from `deinit` (nonisolated by Swift's rules): both are only ever read there,
    /// at teardown, never written concurrently with the `@MainActor` init path.
    nonisolated(unsafe) private let notificationCenter: NotificationCenter
    nonisolated(unsafe) private var wakeObserver: NSObjectProtocol?

    /// `notificationCenter` defaults to the real system channel wake notifications arrive on in
    /// production. It exists as a parameter so a test can inject a private `NotificationCenter()`
    /// instead: `NSWorkspace.shared.notificationCenter` is process-global, and two suites posting a
    /// wake notification to simulate one meant one suite's post could fire `realignAfterWake()` on
    /// another suite's live coordinator (review 2026-08-05 round 4, F51).
    init(
        coordinator: SessionPersistenceCoordinator,
        notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter
    ) {
        self.coordinator = coordinator
        self.notificationCenter = notificationCenter
        wakeObserver = notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in await self.coordinator.realignAfterWake() }
        }
    }

    deinit {
        if let wakeObserver { notificationCenter.removeObserver(wakeObserver) }
    }
}
```

**There is no sleep hook, deliberately.** Sleep needs no work: the last transition already persisted the session, and wake reconciles from wall-clock elapsed regardless of how the machine got there. A sleep hook would be a write with nothing new to write.

### 5.11 `NoticeBannerView` — what the Engineer actually sees

Four acceptance criteria (AC-01, AC-05, AC-05b, AC-10) terminate in this 39-line view. The copy is the deliverable — the spec asks for notices that are *plain and non-alarming*:

```swift
// App/FocusBar/Popover/NoticeBannerView.swift
/// Renders one queued pending notice (ADR-0005) with a dismiss action. Reuses the popover's
/// existing SwiftUI style (`ControlsView`'s bordered-button convention) — no new component
/// library or design language introduced (architecture-map.md §Frontend).
struct NoticeBannerView: View {
    let notice: PendingNotice
    let onDismiss: () -> Void

    /// The copy for each notice kind (spec AC-01/05/05b/10) — a pure function, unit-tested
    /// directly, mirroring `TitleFormatter`'s state-to-text convention.
    static func text(for notice: PendingNotice) -> String {
        switch notice {
        case .restoreBanner:
            return "Resumed your focus session."
        case .unrestorableState:
            return "Your previous session couldn't be restored and was reset."
        case .damagedHistory:
            return "Some records in your history couldn't be read."
        case .writeFailure:
            return "This session currently can't be saved."
        }
    }
}
```

Four sentences, no exclamation marks, no error codes, no "Oops". The unrestorable-state copy says what happened *and* what the app did about it ("and was reset"), which is AC-05's requirement that the Engineer is "never left silently wondering."

Getting it on screen at the right moment needs two more small pieces. The popover renders the banner only when a coordinator is supplied, so the persistence-unaware popover built at launch still works:

```swift
// App/FocusBar/Popover/PopoverView.swift
/// session-persistence (T12): when a `persistence` coordinator is supplied, renders its
/// `pendingNotice` if set — refreshed by `MenuBarController.onWillShowPopover` just before each
/// popover open, per spec AC-01/05/05b/10's "the next popover open".
    var persistence: SessionPersistenceCoordinator?
    ...
            if let persistence, let notice = persistence.pendingNotice {
                NoticeBannerView(notice: notice) {
                    Task { await persistence.dismissNotice() }
                }
            }
```

…and the "just before each open" signal turns out not to be available from SwiftUI at all:

```swift
// App/FocusBar/MenuBar/MenuBarController.swift
    /// Called just before the popover opens (session-persistence, T12). `NSPopover` keeps its
    /// hosted SwiftUI content alive across show/close cycles, so `.task`/`.onAppear` on that
    /// content is not a reliable "the popover is about to open" signal for anything after the
    /// first open — this explicit hook is. Fire-and-forget is acceptable: the pending-notice read
    /// is ~0.2 ms (T3's benchmark) and the banner updates reactively via `@Observable` the moment
    /// it resolves, well before the Engineer can react to the popover appearing.
    var onWillShowPopover: (() -> Void)?
```

### 5.12 The title bound — enforced at input, deliberately not at save

The §6 NFR reads *"≤ 200 characters, enforced at input; never truncated at save."* That wording is not stylistic; it is the direct consequence of F01, where the store treated a long title as a corrupt record and **lost a completed focus**. The enforcement therefore lives here and nowhere else:

```swift
// App/FocusBar/Popover/FocusPickerView.swift
    /// spec §6 — "Focus-title length: ≤ 200 characters, **enforced at input**; never truncated at
    /// save". Input is the only enforcement point: the store deliberately does not police length,
    /// because doing so turned a long title into a *lost* completed focus (review 2026-08-05, F01).
    static let maxTitleLength = 200

    /// The optional task title. Capped on assignment so the bound holds however the field is
    /// driven — typing, paste, or a programmatic set. Assigning inside `didSet` does not re-enter
    /// it, so this settles in one pass.
    var title: String = "" {
        didSet {
            if title.count > Self.maxTitleLength {
                title = String(title.prefix(Self.maxTitleLength))
            }
        }
    }
```

Capping in `didSet` rather than on the `TextField` binding is what makes paste and programmatic assignment obey the bound too — a `TextField`-only guard would let both straight through.

### 5.13 Composition root — bounded lifecycle, and why the wiring is extracted

```swift
// App/FocusBar/FocusBarApp.swift
    /// Extracted from `AppDelegate.applicationDidFinishLaunching` because nothing could reach it
    /// there. Once the delegate began skipping that block under the test harness, this wiring was
    /// executed by no test at all — deleting the wake observer, the popover swap, the hook or the
    /// restore left the entire gate green (review 2026-08-05 round 3, F34). The delegate now keeps
    /// only its guard and one call to this.
    @MainActor
    static func wirePersistence(
        controller: SessionController, menuBar: MenuBarController,
        store: any SessionStoring, storeIsDurable: Bool,
        notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter
    ) -> PersistenceWiring {
        let coordinator = makePersistence(controller: controller, store: store, storeIsDurable: storeIsDurable)
        let observer = AppLifecycleObserver(coordinator: coordinator, notificationCenter: notificationCenter)

        // Swap in the notice-aware popover content now that the coordinator exists.
        menuBar.setPopoverContent(PopoverView(controller: controller, persistence: coordinator))
        menuBar.onWillShowPopover = { [weak coordinator] in
            guard let coordinator else { return }
            Task { @MainActor in await coordinator.refreshPendingNotice() }
        }

        // Restore before the Engineer can interact with the popover.
        let restored = Task { @MainActor in await coordinator.restore() }
        return PersistenceWiring(coordinator: coordinator, lifecycleObserver: observer, restored: restored)
    }

    /// SwiftData's underlying read is a blocking I/O call Swift's cooperative cancellation cannot
    /// interrupt, so a locked or stalled volume can leave `restore()` suspended indefinitely.
    /// Before this bound, `terminate` awaited it unconditionally — a stuck read made the app
    /// unquittable, and macOS would report "cancelled logout" at shutdown (review round 5, F56).
    static let terminateRestoreTimeout: Duration = .seconds(5)

    /// **The two bounds are sequential, not shared** (round 7, F78): `terminate` awaits
    /// `restoreTimeout` fully, THEN separately awaits `flushTimeout`, so a volume stuck at both
    /// steps delays `reply(true)` by up to their SUM — 10 s at the current values, not 5 s.
    static let terminateFlushTimeout: Duration = .seconds(5)
```

### 5.14 Tests — the one that took four rounds

3 883 lines of app tests shipped in this part; this is the 106-line suite that matters most, because rounds 19, 20, 21 and 22 all turned on it. Read the comments rather than the assertions — each one records a way this test was previously *green and worthless*:

```swift
// App/FocusBarTests/SessionPersistenceCancelExitTests.swift
@Test("cancelling overwrites the single live-snapshot row to idle; a real relaunch reads it back with no resurrected timer (AC-07)")
func cancelThenRelaunchReadsIdleBack() async throws {
    let container = try makeTestContainer()
    let store = SessionStore(container: container)

    // "Session 1": start a focus, then cancel it.
    let clock1 = TestClock()
    let controller1 = SessionController(clock: clock1)
    let coordinator1 = SessionPersistenceCoordinator(store: store)
    coordinator1.attach(to: controller1)
    controller1.start(focusDuration: .seconds(1500), title: nil)
    // Drain BEFORE cancelling and assert the row is `.focus`. `start` and `cancel` run
    // back-to-back with no suspension point between them, so without this drain the start's
    // chained write does not execute until later — and `performTransitionWrite` stamps
    // `controller.snapshot()` *live*, by which time the engine is already idle. Undrained, the
    // transition path would write idle twice and `.focus` never, so the row the assertions
    // below read would not be an overwrite of anything — the "cancelled state is itself
    // persisted" clause would hold vacuously (review round 21, F171).
    await coordinator1.drainPendingOperations()
    let afterStart = try await store.loadLiveSnapshot()
    if case .focus = afterStart?.state {} else {
        Issue.record("expected the start to have persisted .focus before cancelling, got \(String(describing: afterStart?.state))")
    }

    controller1.cancel()
    // Drain deterministically instead of sleeping: the cancel's write is issued by `attach`'s
    // chained Task, which nothing here awaits, so a bare sleep only *hopes* the idle row has
    // landed before the fetch and the relaunch below read it. Under the parallel suite run a
    // slow 20 ms would read the stale `.focus` row and report "a stale session resurrected" —
    // a false red against correct code (review round 19, F167).
    //
    // `drainPendingOperations()`, not `flushBeforeExit()`: the latter issues a write of its own
    // once anything has ever been persisted (see `flushBeforeExit`'s own guard comment), so a
    // test that drains via `flushBeforeExit` cannot tell whether the idle row it reads came
    // from the cancel or from that follow-up write — this test would stay green even if the
    // cancel itself persisted nothing (review round 20, F168). Draining alone isolates the
    // cancel's own write, which is what AC-07's "a cancelled state is itself persisted" clause
    // is about — and only isolates it because the row was already proven `.focus` above, so
    // this drain's idle read is a genuine overwrite, not a manufactured one (review round 21,
    // F171).
    await coordinator1.drainPendingOperations()

    // Exactly one live-snapshot row must exist — never a second, whatever the state — and it
    // must already read idle from the cancel's own write, before any exit flush runs.
    let context = ModelContext(container)
    let rows = try context.fetch(FetchDescriptor<StoredLiveSnapshot>())
    #expect(rows.count == 1)
    let persisted = try await store.loadLiveSnapshot()
    if case .idle = persisted?.state {} else {
        Issue.record("expected the cancel to persist idle by itself, got \(String(describing: persisted?.state))")
    }

    // "Relaunch": a fresh controller + coordinator sharing the same real store.
    let clock2 = TestClock()
    let controller2 = SessionController(clock: clock2)
    let coordinator2 = SessionPersistenceCoordinator(store: store)
    coordinator2.attach(to: controller2)
    await coordinator2.restore()

    if case .idle = controller2.state {} else {
        Issue.record("expected idle after relaunch, got \(controller2.state) — a stale session resurrected")
    }
}
```

Three separate ways this test was previously green without proving anything:

1. **Vacuously** — the row was never `.focus` to begin with, so "cancel overwrote it to idle" described an overwrite that never happened (F171).
2. **By someone else's write** — draining via `flushBeforeExit()` meant the idle row could have come from the flush's own follow-up write rather than the cancel (F168).
3. **Flakily** — a bare `sleep` raced the chained write, producing a false red against correct code under parallel runs (F167).

And the companion test, which shows the same discipline applied to ordering — note *why* it requires two writes rather than one:

```swift
@Test("flushBeforeExit awaits the write's completion before returning")
func flushBeforeExitAwaitsCompletion() async throws {
    let controller = SessionController(clock: TestClock())
    // Only the transition write lingers; a possible follow-up write from the flush itself is
    // instant, so the flush cannot pass this test simply by being slow itself.
    let store = DelayedSessionStoring(writeDelay: .milliseconds(80), slowWrites: 1)
    let coordinator = SessionPersistenceCoordinator(store: store)
    coordinator.attach(to: controller)
    controller.start(focusDuration: .seconds(1500), title: nil)

    // Act once the transition write is genuinely in flight — no sleep-and-hope.
    await store.waitUntilWriteBegins()

    await coordinator.flushBeforeExit()

    // Two, not one: flush always issues its own follow-up write once the transition write's
    // `lastAttemptedSnapshot` clears its guard, and that second write is fast regardless of
    // whether the FIRST (the one this test is actually about) was awaited — so "at least one
    // write landed" is satisfied by flush's own write alone and proves nothing about ordering.
    // Requiring both is what a dropped `await pendingWrite?.value` fails.
    let completedWrites = await store.completedWrites
    #expect(completedWrites >= 2,
            "flushBeforeExit must not return until the PRIOR outstanding write has actually landed")
}
```

`waitUntilWriteBegins()` replacing a sleep is the general fix: **every timing-sensitive test in this feature synchronises on an explicit handshake, never on a duration.** The `onDrainBegan` hook on the coordinator exists for exactly this reason.

---

## 6. Testing / QA

- **Suites:** 263 tests total — 86 `FocusCore` (15 suites) + 24 `FocusData` (4 suites) + **153 app-level** (32 suites).
- **Test LOC:** 4 553 (`App/FocusBarTests/`) + 588 (`FocusDataTests/`) against 1 420 app + 309 package production LOC — roughly **3.3 : 1 test-to-production**.
- **Levels:** unit (schema, store mapping, validity gate); integration against **real SwiftData containers** (in-memory and on-disk temp stores — no mocked persistence); app-level integration driving the real engine + real coordinator + real store through an injected `Clock`.
- **The restore matrix** (`SessionPersistenceRestoreMatrixTests`, 239 LOC): every `TimerState` × expired/not × clock-forward / clock-backward / long-sleep — the spec §7 KPI target of 100 % scenario pass.
- **Crash injection** (`SessionPersistenceWriteFailureTests`, `CompositionDegradedStoreTests`): a real failure injected *into the write*, not into SwiftData, asserting AC-06b's "at most a duplicate, never a record."
- **Lifecycle races** (`SessionPersistenceLifecycleRaceTests`, 1 264 LOC — the largest suite): ⌘Q-during-restore, ⌘Q-during-wake, wake-during-flush, and the drain-ordering guarantees.
- **Gate command:** `make vet && make test` (packages **and** the app bundle — the app suite is where the coordinator, composition root and popover seam live, and a package-only gate silently ignores all of them).

**Measured NFRs — all inside budget (spec §6):**

| Aspect | Target | Measured |
|---|---|---|
| Restore latency @ ≥1000 records | ≤ 500 ms | **14 ms** |
| Snapshot write latency (benchmark, p95/100 iters) | ≤ 50 ms | **0.26 ms** (p50 0.21 ms) |
| `SessionStore.recordCompletedFocus` | ≤ 50 ms | **p95 0.59 ms** (p50 0.37 ms) |
| Per-record storage @ 200-char title | ≤ 2 KB | **413 bytes** retained |
| Writes per tick | 0 | 0 (case-compare early-out, asserted) |
| Focus-title bound | ≤ 200 chars at input, never truncated at save | enforced + round-trip asserted |

---

## 7. Independent review — 22 rounds

A clean-context reviewer traced the AC set end-to-end each round. **21 rounds returned CHANGES REQUESTED; round 22 was the first PASS.** Findings are numbered to **F178**. This is far beyond Month 1's single round + 5 findings, and the reason is worth recording honestly.

**Substantive defects found (a representative sample):**

| # | What it was |
|---|---|
| **F01** | An over-long title was treated as a *corrupt record* — turning an input-validation miss into the loss of a completed focus, the exact silent loss N1 forbids |
| **F05** | A notice-only row on a fresh store was read as a corrupt snapshot — a brand-new install was told its previous session couldn't be restored |
| **F06** | Wake reconciled the stored row even while writes were failing, silently **rolling a running session backwards** |
| **F34** | The whole persistence wiring was executed by **no test at all** — deleting the wake observer, the restore, or the popover hook left the entire gate green |
| **F45/F56/F68/F78** | Unbounded blocking SwiftData reads at quit → the app was **unquittable** on a stalled volume ("cancelled logout" at shutdown). Fixed with two sequential 5 s bounds that *abandon* rather than join the loser |
| **F72/F73/F80/F100** | Four distinct variants of the same bug class: a single read of a chain missed work that arrived while awaiting the other, costing AC-06b's durability guarantee at ⌘Q |
| **F127** | A focus completed while the app was closed was **silently discarded forever** if the Engineer started a new focus during the launch read |
| **F171** | AC-07's cancel path had no test proving the cancel's *own* write persisted idle — three rounds of mutation evidence were reported as valid and were not |

**Why 22 rounds.** Two patterns dominated the tail:

1. **Rounds 19–22 all turned on one question** — *does this test still fail if the behaviour is removed?* Three times the answer was reported as yes and was no. Each round did run a mutation and watch a test go red; what differed was **what the mutation removed**. Round 19 mutated the engine (proving the controller reaches idle, not that the write persists it); round 20 mutated too coarsely (killing a neighbouring behaviour, so the test died for the wrong reason); round 21 identified the correct scope; round 22 executed it. The rule the sequence converges on: *a mutation is valid evidence only when it removes exactly the behaviour under test and leaves every neighbouring behaviour intact — and you can only know that by enumerating every producer of the state the assertion reads.*

2. **Documentation drift became its own defect class.** A large share of late findings (F141, F158, F161, F173, F178) were *comments and evidence records that had gone false* — most often line-number citations that shifted when the surrounding comment was edited. The resolution adopted repo-wide: **cite by symbol or assertion message, never by line number.** The code above reflects that convention.

Both patterns are visible in the source comments quoted in §5, which deliberately record *why* a shape is what it is and which finding forced it — the intent being that the next person to touch `flushBeforeExit` inherits the reasoning rather than rediscovering it.

---

## 8. Verification — it actually runs

Beyond green tests, the real app was built **signed and sandboxed** (dev builds set `CODE_SIGNING_ALLOWED: NO`, and App Sandbox only takes effect on a signed binary) and exercised directly:

- **AC-08 — confirmed live.** `codesign -d --entitlements -` shows `com.apple.security.app-sandbox: true`, with **no** network entitlement and no user-selected-files entitlement. The SwiftData store resolves to `~/Library/Containers/com.focusbar.app/Data/Library/Application Support/default.store` — inside the private container, never a shared or user-visible path. Full evidence: `reports/part2/ac-08-sandbox-container-evidence.md`.
- **AC-07 + "durability at graceful quit" NFR — confirmed live.** Launched the signed app, quit it, then read the container's SQLite store directly: a `StoredLiveSnapshot` row containing `"state":{"idle":{}}` had been written **before the process exited**. Relaunched: the row was read back cleanly, the app opened idle, no crash, no resurrected timer.
- **Store isolation — confirmed live.** Exactly one `StoredLiveSnapshot` row after multiple launch/quit cycles (AC-07's "at most one"), and `ZSTOREDFOCUSSESSION` correctly empty with no focus ever completed in the harness run.

**Deferred (honest).** AC-01/02/03/04/05/05b/06/06b/09/09b/10 were **not** driven through the popover UI in this pass. Doing so requires clicking the menu-bar item and its controls, and this environment has no Accessibility permission for UI automation — `osascript`/System Events refused with *"not allowed assistive access"*, and granting it is a system-level change outside the session's scope. Those ACs rest on the app-level integration suite, which runs the real coordinator against real SwiftData containers, and which round 22 additionally mutation-tested to confirm the tests discriminate the behaviour they claim to. **The on-screen click-through smoke run remains owed** — the same debt Month 1 recorded and did not clear.

---

## 9. Release status — **merged, untagged**

Updated 2026-08-30 (report restructuring into parts) — the dogfood-window state below is
re-confirmed as still true, not re-derived. What actually happened:

| Step | State |
|---|---|
| Implementation | ✅ complete, 51 `SDD-Task` commits |
| Review | ✅ PASS at round 22 |
| Gate (`make vet && make test`) | ✅ green, exit 0 |
| Changelog | ✅ `docs/features/session-persistence/changelog.md` + root `CHANGELOG.md` `[v0.2.0]` |
| PR | ✅ opened and merged — **PR #2**, `andrewruban/sdd/session-persistence` → `main` |
| Merge to `main` | ✅ done — `ff2bb85`, 2026-08-09; `main` is even with `origin/main` |
| Tag `v0.2.0` | ⏳ **still not done — intentionally held** |

**Why the tag is still open.** Spec §7's KPI is *0 self-reported lost or duplicated sessions across
≥7 consecutive days of daily use immediately before the `v0.2.0` tag, logged as it happens*. That
window has still not been run — no dogfood log exists in the repo as of this writing, **21 days**
after the merge (up from 6 days when this section was first written — the debt has not shrunk). The
original blocking detail (`main` unpushed relative to `origin/main`) resolved itself at
merge time and no longer applies. Tagging `v0.2.0` before the window closes, or logging nothing and
tagging anyway, would both make this report's own §11 KPI claim false; the honest state is: **shipped
to `main`, KPI window not started, tag pending it.**

- **Migration:** none to run — `SchemaV1` creates its tables on first launch; there is no prior schema.
- **Rollback:** revert the branch. The store is additive and per-device (App Sandbox container) — no
  shared or server-side state to unwind.

---

## 10. Evidence index

| Item | Value |
|------|-------|
| Milestone | `v0.2.0` — Session persistence (**merged, untagged** — held on the dogfood KPI window, §9) |
| Feature branch | `sdd/session-persistence`, head `77a1293`, merged via PR #2 at `ff2bb85` (2026-08-09) |
| Feature commit range | `429b64c..77a1293` — 102 commits vs `main`; 51 `SDD-Task` trailers |
| Code diff since `v0.1.0` | 43 files, **+6 306 / −19** (`App`, `Packages`, `project.yml`, `Makefile`) |
| **Archived patch** | [`../diffs/code.diff`](../diffs/code.diff) (6 751 lines) · mapped in [`../15-patch.md`](../15-patch.md) |
| Regenerate all of the above | `./scripts/reports/create-part-report.sh 2 v0.1.0 77a1293` |
| New package | `Packages/FocusData` — 309 LOC production, 588 LOC tests |
| Core addition | `SessionStoring` port (75 LOC) + `previewReconcile` (12 LOC in `TimerEngine`) — state machine untouched |
| App additions | `SessionPersistenceCoordinator` 823 LOC, `AppLifecycleObserver` 40, `NoticeBannerView` 39 |
| App tests | 4 553 LOC, 153 tests / 32 suites |
| Total tests | 263 (86 core + 24 data + 153 app) |
| ADRs | 5 Accepted (`docs/features/session-persistence/adr/`) |
| Review records | 22 rounds (`docs/features/session-persistence/_review/`), findings to F178 |
| AC-08 evidence | `reports/part2/ac-08-sandbox-container-evidence.md` |
| SDD artifacts | `docs/features/session-persistence/` — spec, sad, 5 ADRs, sequences, data-model, staged migrations, test-plan, tasks, changelog |
| Gate | `make vet && make test` → exit 0, zero failures |

---

## 11. Known issues & what's next

**Owed / open — carried into Part 3 (`settings-presets`, see `reports/part3/`):**

- **The on-screen e2e click-through smoke run** (§8) — owed since Month 1, still not cleared. This is now the longest-standing debt in the project.
- **The dogfood KPI is unmet.** Spec §7 targets *0 self-reported lost or duplicated sessions across ≥ 7 consecutive days of daily use immediately before the `v0.2.0` tag*, logged as it happens. **The window has not been run** — the feature was built and reviewed over roughly one week and has not yet been lived with. The tag should not go out until 7 consecutive days are logged; merging the PR first is fine, since the window can run against `main`. This is the one KPI that tests the feature the way the Engineer will actually meet it — real sleeps, real quits, real crashes, across real days — and it is the only one the test suite structurally cannot stand in for.
- **Spec §8 open questions, all still open:**
  - **F18** — launch decodes and validates the **entire** history just to compute the AC-05b damaged-records `Bool`, contradicting `sad.md` §7's claim that restore cost is independent of history size. At 1000 records the measured cost is 14 ms, so it is not urgent — but the claim in the SAD is currently false.
  - **F19** — a notice dismissal whose durable clear fails is invisible: the banner re-renders and Dismiss appears to do nothing. Likely fix: clear in memory even when the durable write fails.
  - **F20/F63** — `AppLifecycleObserver` owns only the wake hook while `sad.md` §5 assigns it launch, terminate, sleep and wake. Either it absorbs them or the SAD is amended to match the shipped `AppComposition` split.
  - **F161** — `ModelContainer` construction and migration-plan resolution are paid on the real launch path but sit **outside** the measured restore budget. A schema change that makes opening a 1000-record store expensive would blow the §6 budget in production without failing any test.
- **Two FocusBar instances at once** remains explicitly undefined (spec §3 non-goal) — the app assumes exactly one.

**Next — Part 3, `v0.3.0` — presets & durable settings** (shipped; see `reports/part3/`). Settings persistence was deliberately excluded from this part (spec §3) to keep the trust gate scoped: default durations, the overtime toggle, and presets were still in-memory defaults here. The `FocusData` package, the `SessionStoring` port shape, and the coordinator's write-detection pattern shipped in this part are the foundation Part 3 builds on — a second `@Model` and a second port, following the same adapter boundary.
