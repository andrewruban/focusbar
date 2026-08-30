# FocusBar — Monthly Technical Report — 2026-08

> **Milestones:** `v0.2.0` — **"Session persistence"** *and* `v0.3.0` — **"Settings presets"** · both
> **merged to `main`, neither tagged** (see §9) — two features shipped inside the same calendar
> month, so per `docs/conventions/monthly-reports.md` ("if a month ships more than one feature,
> they share one report") they are documented together below rather than in separate reports.
> **Features:** `session-persistence` (M) and `settings-presets` (M) · **Surface:** `desktop-app`
> **Head:** `6090722` (merge of `sdd/settings-presets` into `main`) · **Month range:** `v0.1.0..6090722`
> (`session-persistence`: `429b64c..77a1293`, merged `ff2bb85`; `settings-presets`: `70b784c..8b3a98c`, merged `6090722`)
> This single file **is** the month's report — narrative + the curated key source code inline, for
> both features.

---

## 1. Executive summary

August shipped **two** features, back to back, both landing inside the same calendar month.

**Part A — `v0.2.0`, "Session persistence."** August closed FocusBar's **trust gate**. `v0.1.0` shipped a clickable menu-bar app whose entire state lived in RAM: quit it, crash it, or close the lid, and the running session — plus every focus ever completed — was gone. `v0.2.0` makes the session **durable**, which the roadmap names requirement **N1: "never lose a session."**

- **What shipped:** a second SwiftPM package (`FocusData`, 309 LOC) holding a SwiftData store, a `SessionStoring` port in the core (75 LOC), and an 823-LOC `SessionPersistenceCoordinator` in the app that is the single gateway to every write — transition, restore, wake, and exit.
- **The guarantee:** a completed focus is recorded **exactly once**, structurally rather than by dedupe logic — the completion record and the live-snapshot advance are one `context.save()`, so a crash between them is impossible (ADR-0002).
- **How it's proven:** 263 tests total (86 `FocusCore` + 24 `FocusData` + 153 app), driving **real SwiftData containers** and the **real engine** through an injected `Clock` — the restore matrix covers every `TimerState` × expired/not × clock-forward/backward/long-sleep, plus a crash-injection set.
- **Quality gate:** **22 independent review rounds**, 21 of them CHANGES REQUESTED, findings numbered to **F178**, before the first PASS. §7 is the honest account of why it took that many.
- **NFRs:** every spec §6 budget measured, all far inside — restore **14 ms** against a 500 ms budget at 1000 stored records; write p95 **0.26 ms** against 50 ms; **413 bytes** per record against 2 KB.

**Part B — `v0.3.0`, "Settings presets."** With sessions durable, the rhythm that runs them was the last piece of state still evaporating on quit. `v0.3.0` (the Month 3 roadmap milestone) gives the Engineer three named presets (Deep Work, Classic, Sprint), durable tunable rhythm settings, and two independent behaviour toggles, edited in the app's **first real window**.

- **What shipped:** the store's **first-ever schema change** (`SchemaV2`, adding `StoredSettings` — typed columns, ADR-0003), a `SettingsStoring` port mirroring `SessionStoring`'s shape, a `SettingsWindowController` hosting SwiftUI in a plain `NSWindow` (ADR-0001, the app's first non-popover UI surface), and an extension of the **same** `SessionPersistenceCoordinator` from Part A with a second, independent failure counter (ADR-0002 of this feature) so a settings-write failure can never be misread as session loss.
- **The guarantee:** a change never rewrites a segment already running — it applies at the next segment (auto-start sooner, at the next boundary) — and the app states that timing rather than leaving the Engineer to infer it; a corrupted stored field falls back to Deep Work's default **independently of its siblings** (AC-04b).
- **How it's proven:** 480 tests total in the repo as of this merge (89 `FocusCore` + 40 `FocusData` + 351 app — settings-presets alone added 3 + 16 + 198 = **217** of those), against real SwiftData containers.
- **Quality gate:** **17 independent review rounds** before the first clean PASS, including a mid-feature architectural pivot: a shell-script guard for AC-12 (App-Sandbox-only data residency) was found bypassable eight separate ways across rounds 8–14 and was replaced outright with a behavioral composition-root test. §7 covers it.
- **NFRs:** every spec §6 budget measured, all inside — settings save p95 **0.44 ms**, settings load p95 **0.07 ms** (both against 50 ms); launch-to-correct-state including store open **35 ms** against 500 ms at 1000 records; the `SchemaV1→SchemaV2` upgrade itself **123 ms** against a 2000 ms budget.

**Where things stand.** Both features are reviewed, gate-green, and **merged to `main`** (`v0.2.0` via PR #2 at `ff2bb85`, `v0.3.0` via PR #4 at `6090722`) — **neither tag has been cut yet** (§9). Two Month-1 debts remain open, joined by settings-presets' own honestly-documented residuals (§11).

---

## 2. Product goal & the problem

### 2.A `v0.2.0` — session persistence

**Goal.** Make an interrupted session survive — so that quitting, crashing, or sleeping never costs the Engineer their running timer or their record of work done.

**Problem.** FocusBar was amnesiac. For a deep-work tool whose whole promise is *a truthful record of the work you did*, silent loss is the one failure that breaks trust outright — and it happened on every quit. This is the roadmap's Month-2 gate because **everything downstream assumes a durable history exists**: presets (M3), the notification loop (M4), the Today worklog (M5), v1 (M6), paid analytics (M8). Building those on an amnesiac core would mean reworking them all later.

**Committed approach.** Persist two things, each on write, atomically:

1. The **live session** → one JSON-encoded `Snapshot` in a **singleton row**, rewritten on every state *transition* (start / pause / resume / completion / cancellation — **never on a tick**). On launch it is fed back through the frozen engine's `reconcile`, which rebuilds the correct state from wall-clock elapsed.
2. Every **completed focus** → appended to an indefinitely-retained history.

The critical constraint: **the engine is frozen.** `reconcile`, `snapshot`, overtime, and the state machine were specified and tested in `timer-core` and are not touched. This feature is storage plus app-lifecycle wiring around them — it adds no engine behaviour, and AC-09 forbids the app from ever second-guessing what `reconcile` returns. Restored overtime is therefore **never capped**: sleep for three days mid-overtime and the app shows exactly the accrued overtime the engine reports.

### 2.B `v0.3.0` — settings presets

**Goal.** Let the Engineer move between working rhythms in one action, tune any rhythm to their own numbers, and have that choice survive quitting — with no ambiguity about which session a change actually affects.

**Problem.** FocusBar's working rhythm was hardcoded and amnesiac in exactly the way sessions used to be: every launch offered the same fixed shape (5-minute short break, 15-minute long break, long break after four focuses, overtime on, auto-start off), assembled fresh in memory, with only the focus length pickable and even that discarded the moment the session ended. Month 2 made *sessions* durable; settings were the one piece of state still evaporating, and the engine's own `AppSettings`/`updateSettings` had been documented as *consumed, not owned* from the start, with editing/validating/persisting it explicitly deferred to "a separate settings module" — this is that module.

**Committed approach.** Three immutable, named rhythm presets (Deep Work default, Classic, Sprint) plus durable, tunable rhythm settings, with two behaviour toggles that stay independent of any preset. The constraint the spec calls out explicitly: **a change never alters a segment already running** — it takes effect at the next segment, and the app says so out loud, rather than the industry-standard silent version of the same rule (spec §1 Traceability: no competitor surveyed marks that a running session differs from the saved configuration). A pre-start duration override applies to that one focus only and never rewrites the stored rhythm (AC-08).

**The refinement the spec makes explicit.** The v1 plan asked that settings "apply live"; because the engine freezes five of the six values at segment entry (public-api.md), doing that without reopening the frozen engine contract is not possible. The spec reads "apply live" as **taking effect at the next segment without a restart**, with auto-start landing sooner (the one value the engine reads live), and makes that timing visible instead of leaving the Engineer to infer it.

---

## 3. Feature overview — acceptance criteria delivered

### 3.A `v0.2.0` — session persistence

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
| **AC-08** | Session data lives only in FocusBar's App Sandbox container; never a shared path, never transmitted | `ADR-0001`, entitlement + `reports/2026-08/ac-08-sandbox-container-evidence.md` |
| **AC-09** | The app applies exactly what `reconcile` returns and never recomputes or overrides it | `restore`, `previewReconcile` |
| **AC-09b** | A backward system clock clamps elapsed to zero and **keeps** the session — never a reason to lose it | restore matrix (clock-backward row) |
| **AC-10** | After **two consecutive** failed saves the Engineer is told plainly; the timer keeps running in memory | `consecutiveFailures`, `recordWriteFailure` |

### 3.B `v0.3.0` — settings presets

14 ACs, all traced to a discriminating test; AC numbers here are **feature-scoped**, distinct from 3.A's — both features number ACs from AC-01, so read each table against its own feature name.

| AC | Outcome | Where |
|----|---------|-------|
| **AC-01** | Selecting a named preset adopts its four rhythm numbers immediately and shows it as active, whether idle or mid-session (AC-06 governs the mid-session case) | `SettingsController.selectPreset` |
| **AC-01b** | The settings command opens a single window, taking keyboard focus; a second invocation brings the same window forward; closing commits staged edits | `SettingsWindowController.show`/`windowShouldClose` |
| **AC-02** | The chosen rhythm and both toggles survive quit/relaunch with no re-entry | `SessionPersistenceCoordinator.loadSettingsAtLaunch`, `StoredSettings` |
| **AC-03** | Empty/zero/negative/non-numeric/non-finite input refused inline naming the rule; fractional minutes accepted; a distinct message past the crash-safety ceiling | `RhythmDurationValidator.validate` |
| **AC-04** | A long-break threshold below 1 is blocked and named; whole numbers only, no upper bound; distinct messages for the overflow ceiling and for a non-whole value | `LongBreakThresholdValidator.validate` |
| **AC-04b** | A stored value failing the same floor rule falls back to Deep Work's number for just that field — every other field and both toggles offered back exactly as stored | `SessionPersistenceCoordinator.loadSettingsAtLaunch`, `PendingNotice.corruptedSettings`/`.settingsUnreadable` |
| **AC-05** | Selecting a preset while shown as Custom replaces all four numbers and the label switches to that preset | `ActiveRhythm.init` (derived, never stored) |
| **AC-06** | A running focus finishes on the values it started with; the change is stated as applying next segment; the completed-session record reflects what actually ran | `SessionController` frozen-group latch (engine `public-api.md` §1.7) |
| **AC-07** | Auto-start applies at the next boundary the timer would carry itself forward — sooner than a duration change — described distinctly in the settings window | spec §5 AC-07 boundary set (engine reads auto-start live) |
| **AC-08** | A pre-start duration override applies to one focus only; the stored rhythm and every later segment are untouched | pre-start picker override path |
| **AC-09** | A session restored across a rhythm change continues on the durations/threshold it began with; the window discloses which stored values it differs from (auto-start excluded — never frozen) | restored-session value disclosure |
| **AC-10** | A settings write that cannot be made durable is reported distinctly from a session-loss warning, on the **first** failure (not the second) | `consecutiveSettingsWriteFailures`, `PendingNotice.settingsWriteFailure` |
| **AC-11** | A history that cannot be opened on launch is reported as such — not discarded, not misattributed to a settings failure — and the app does not block | `PendingNotice.historyUnavailable`, `markStoreNotDurable` |
| **AC-12** | The rhythm lives in the same App-Sandbox-container store session history already uses — no second location, no shared or user-visible path | `AppComposition.resolveLaunchStores`, `CompositionSettingsWiringTests.launchProductionStoreWiringSharesOnePhysicalContainer` |

---

## 4. Architecture & key decisions

### 4.A `v0.2.0` — session persistence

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

### 4.B `v0.3.0` — settings presets

Three feature ADRs (`docs/features/settings-presets/adr/`), all Accepted:

- **ADR-0001 — SwiftUI content hosted in a plain `NSWindow`.** The settings window is the app's first real window (it has otherwise run with no Dock icon and no main window since Month 1). Reuses the exact `NSHostingController` pattern the popover already proved, rather than hand-building six AppKit controls or requiring a SwiftUI `App`/`Scene` lifecycle rewrite the app's bare `AppDelegate.main()` bootstrap has no attachment point for.
- **ADR-0002 — Settings writes extend the existing `SessionPersistenceCoordinator`.** CLAUDE.md's rule — "all store access goes through `SessionPersistenceCoordinator`, which is the only path to the store" — stays literally true: the coordinator gains a second, fully independent consecutive-failure counter (`consecutiveSettingsWriteFailures`) rather than a second coordinator type being wired in beside it. This is what makes AC-10 possible: a settings failure and a session failure are counted, and reported, without either masking the other.
- **ADR-0003 — Typed columns for `StoredSettings`, not a JSON blob.** `StoredLiveSnapshot`'s blob approach exists because `Snapshot` is a complex, nested, enum-based value; none of that applies to six scalar fields. Typed columns are what make AC-04b's per-field, independent fallback a direct column read rather than a decode-patch-reencode of a whole blob.

**Module boundary held, again:** `FocusCore` gained one port (`SettingsStoring`, 16 lines, deliberately "plainer" than `SessionStoring` — a single durable row, no events, no notice queue) and zero engine changes. The frozen `public-api.md` contract for `AppSettings`/`updateSettings` was consumed, never renegotiated.

```
        ┌──────────────────────── App/FocusBar ─────────────────────────┐
        │                                                                │
NSStatusItem ◀── MenuBarController          ⌘,  SettingsMenuTarget       │
        │              │                          │                     │
   NSPopover ── PopoverView                  SettingsWindowController    │
        │                                      (NSWindow, singleton)    │
        │                                          │ hosts              │
        │                                    SettingsView (SwiftUI)     │
        │                                          │ stages edits into  │
        │      SessionController ◀───────── SettingsController          │
        │              │                       │ commitOnClose()        │
        │              ▼                       ▼                        │
        │   SessionPersistenceCoordinator  ◀── (extended, T6/T7/T8)      │
        │      · consecutiveFailures       → AC-10 (session)            │
        │      · consecutiveSettingsWriteFailures → AC-10 (settings)    │
        │      · loadSettingsAtLaunch()    → AC-02/AC-04b               │
        └──────────────│──────────────────────│────────────────────────┘
                       ▼ SessionStoring        ▼ SettingsStoring (new port, FocusCore)
                  SessionStore             SettingsStore  (actor, FocusData)
                       │                        │  one ModelContext per op
                       ▼                        ▼
        SwiftData · SchemaV2 (was SchemaV1) · SAME App Sandbox container, SAME physical file (AC-12)
        ├── StoredLiveSnapshot   (unchanged)
        ├── StoredFocusSession   (unchanged)
        └── StoredSettings       (NEW — singleton row, typed columns)
```

The diagram's load-bearing detail is the bottom line: `SessionStore` and `SettingsStore` are two actors over **one** `ModelContainer`/one physical SQLite file — never two containers, which is exactly what AC-12's saga (§7) was about proving structurally rather than asserting in prose.

---

## 5. Code — curated key sources

> **Coverage — read this before assuming you're seeing everything, measured by counting lines inside
> fenced code blocks, not estimated.** Combined across both features this section embeds **1 005 of
> the month's ~14 600 changed source lines (~6.9 %)** — 5.A (`session-persistence`) embeds 637 of
> 6 306 (~10 %); 5.B (`settings-presets`) embeds **368 of ~8 300 (~4.4 %)**, a lower ratio than 5.A's
> because this feature's diff is weighted even more heavily toward test code (5 452 of 8 314 lines,
> vs. `session-persistence`'s 3 883 of 6 306) and toward one very large render-site suite
> (`SettingsViewTests.swift`, 1 433 lines) that is represented here only by the pattern it tests
> (§7.B), not by its own assertions. Every changed *production file* is represented at least in
> outline in its own part; what is not shown is mostly test code and the repetitive branches of
> `SessionPersistenceCoordinator`'s two extensions.
>
> **The complete diff is archived** at [`../diffs/code.diff`](../diffs/code.diff) (15 186 lines, the
> whole month, `v0.1.0..HEAD`), mapped hunk-by-hunk in [`../15-patch.md`](../15-patch.md).

### 5.A `v0.2.0` — session persistence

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

3 883 lines of app tests shipped this month; this is the 106-line suite that matters most, because rounds 19, 20, 21 and 22 all turned on it. Read the comments rather than the assertions — each one records a way this test was previously *green and worthless*:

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

### 5.B `v0.3.0` — settings presets

> Every new production file is represented at least in outline; what is not shown is most of the
> 5 452 lines of app tests and the repetitive branches of `SessionPersistenceCoordinator`'s settings
> extension (see the combined coverage note at the top of §5).

### 5.15 `SettingsStoring` — the port, deliberately "plainer" than `SessionStoring`

```swift
// Packages/FocusCore/Sources/FocusCore/Ports/SettingsStoring.swift
/// The settings persistence port (sad.md §4 point 4, ADR-0002/0003). Mirrors `SessionStoring`'s
/// shape — a protocol here, an adapter (`FocusData`'s `SettingsStore`) outside the core,
/// constructor-injected at the composition root — but plainer: a single durable row, no events,
/// no notice queue. Only `FocusCore` domain types appear in the signature — no SwiftData, no
/// AppKit. Read-back values are returned exactly as stored, unvalidated: floor-only validation
/// (AC-03/AC-04/AC-04b) is enforced at the app/domain boundary, not here (data-model.md).
public protocol SettingsStoring: Sendable {
    /// The stored rhythm, or `nil` if none was ever stored (a fresh install — distinct from a
    /// stored-but-invalid rhythm, which loads fine and is validated by the caller, AC-04b).
    func loadSettings() async throws -> AppSettings?

    /// Upsert the stored rhythm. Never inserts a second row.
    func saveSettings(_ settings: AppSettings) async throws
}
```

The eight-case notice enum this feature grew into — four new memory-only kinds beside `session-persistence`'s original four, with an `isDurable` flag added specifically so a future caller cannot assume "not throwing" means "was actually saved":

```swift
// Packages/FocusCore/Sources/FocusCore/Ports/SessionStoring.swift (extended)
public enum PendingNotice: Sendable, Hashable, CaseIterable {
    case restoreBanner
    case unrestorableState
    case damagedHistory
    case writeFailure
    /// settings-presets T6, AC-10 (settings variant): a settings write that could not be made
    /// durable — distinct from `writeFailure` (the session one) so a broken settings write is
    /// never read as, and never masks, a session-loss warning.
    case settingsWriteFailure
    /// settings-presets T7, AC-04b: one or more FIELDS of the stored rhythm failed the same floor
    /// rule the settings window enforces on input — every other field, and both toggles, are left
    /// exactly as stored; only the invalid field(s) fall back to Deep Work's number. Distinct from
    /// `settingsUnreadable` below (nothing at all could be read) — collapsing the two under one
    /// copy made the per-field branch claim a total reset that never happened (review round 3, H4).
    case corruptedSettings
    /// settings-presets T7, AC-04b: the stored rhythm could not be READ AT ALL at launch — nothing
    /// was read, so nothing was preserved; Deep Work's full rhythm is offered outright.
    case settingsUnreadable
    /// settings-presets T8, AC-11: the stored HISTORY could not be opened or brought up to date on
    /// launch, and has NOT been discarded. Replaces the pre-existing misattribution that reused
    /// `writeFailure`'s "current session may not be saved" text for this case — a different
    /// failure with a different truth (spec §1: "the gap is misattribution, not silence").
    case historyUnavailable

    /// Whether a `SessionStoring` conformer is expected to durably record this flag across a
    /// relaunch (review round 17, stage-2). `SessionStore` durably backs only the first four cases;
    /// the settings-presets four are memory-only for this launch by design — there is no column
    /// for them on the stored row. A caller must not treat a non-throwing `setNoticePending` as
    /// proof of durability for a notice where this is `false`; `queueNotice` checks it first.
    public var isDurable: Bool {
        switch self {
        case .restoreBanner, .unrestorableState, .damagedHistory, .writeFailure: return true
        case .settingsWriteFailure, .corruptedSettings, .settingsUnreadable, .historyUnavailable: return false
        }
    }
}
```

### 5.16 `SchemaV2` — the store's first-ever schema change, and why it's typed columns (ADR-0003)

```swift
// Packages/FocusData/Sources/FocusData/Schema/SchemaV2.swift
public enum SettingsStoreIdentifiers {
    /// The one and only StoredSettings row — mirrors `SessionStoreIdentifiers.liveSnapshot`, a
    /// DISTINCT constant so the two singleton rows can never collide across `@Model` types.
    public static let settings = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
}

/// Typed columns, one per `AppSettings` field (ADR-0003) — chosen over a JSON blob so AC-04b's
/// per-field fallback is a direct column read, not a decode-then-patch-then-reencode of a blob.
/// Durations are stored in SECONDS as `Double`, matching the conversion `StoredFocusSession`
/// already established — not "minutes" as an earlier ADR draft named them illustratively.
@Model
public final class StoredSettings {
    @Attribute(.unique) public var id: UUID
    public var focusSeconds: Double
    public var shortBreakSeconds: Double
    public var longBreakSeconds: Double
    public var focusesBeforeLongBreak: Int
    public var overtimeEnabled: Bool
    public var autoStartEnabled: Bool
    // (init omitted — six-argument memberwise, id defaults to SettingsStoreIdentifiers.settings)
}

/// Purely additive — one new `@Model`, zero property changes to either existing model — so the
/// migration stage is `.lightweight`, not custom; nothing in `StoredLiveSnapshot` or
/// `StoredFocusSession` moves versions.
public enum SchemaV2: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }
    public static var models: [any PersistentModel.Type] {
        [StoredLiveSnapshot.self, StoredFocusSession.self, StoredSettings.self]
    }
}
```

### 5.17 `SettingsStore` — the adapter, and the one place a crash-safety substitution happens silently

```swift
// Packages/FocusData/Sources/FocusData/SettingsStore.swift
/// Actor-isolated like `SessionStore`. Read-back values are returned exactly as stored, per-field,
/// with one crash-safety exception: a non-finite or absurdly large seconds value would trap
/// converting to `Duration`, so it is substituted with `.zero` instead — itself non-positive, so
/// AC-04b's floor validation at the app/domain boundary still rejects it. This store never
/// interprets "corrupted" itself; it only guarantees it never crashes on one.
public actor SettingsStore: SettingsStoring {
    private let container: ModelContainer

    public func loadSettings() throws -> AppSettings? {
        let context = ModelContext(container)
        guard let row = try fetchSettingsRow(in: context) else { return nil }
        return AppSettings(
            focusDuration: Self.safeDuration(fromSeconds: row.focusSeconds),
            shortBreakDuration: Self.safeDuration(fromSeconds: row.shortBreakSeconds),
            longBreakDuration: Self.safeDuration(fromSeconds: row.longBreakSeconds),
            focusesBeforeLongBreak: row.focusesBeforeLongBreak,
            overtimeEnabled: row.overtimeEnabled, autoStartEnabled: row.autoStartEnabled
        )
    }

    public func saveSettings(_ settings: AppSettings) throws {
        let context = ModelContext(container)
        if let existing = try fetchSettingsRow(in: context) {
            existing.focusSeconds = settings.focusDuration.asSeconds
            // ...every field reassigned (review round 4, F5's sibling class: the second write
            // over an existing row must replace EVERY field, not only the one that changed).
        } else {
            context.insert(StoredSettings(/* six fields, from settings */))
        }
        try context.save()
    }

    /// Exposed so the app-level input validator can read the SAME value instead of duplicating the
    /// literal (review round 4, F22): two independent `1e15` copies once carried a comment claiming
    /// they "mirror" each other, but nothing enforced that — a value passing input validation could
    /// come back `.zero` after a round-trip, reported as a corruption the Engineer never caused.
    public static let maxFiniteSeconds: Double = 1e15

    /// Never traps: NaN/±infinity/out-of-range become `.zero` instead of crashing `Duration.seconds`.
    private static func safeDuration(fromSeconds seconds: Double) -> Duration {
        guard seconds.isFinite, abs(seconds) < maxFiniteSeconds else { return .zero }
        return .seconds(seconds)
    }
}
```

### 5.18 The three presets, and "Custom" as a derived label, never a stored one (AC-05)

```swift
// App/FocusBar/Settings/Presets.swift
/// One of exactly three immutable, named rhythm templates. Carries four numbers only — never
/// overtime/auto-start (US-08's toggles are independent of any preset) — and is never stored;
/// selecting one copies its numbers into the durable rhythm.
enum RhythmPreset: CaseIterable, Equatable {
    case deepWork, classic, sprint
    // displayName, focusDuration, shortBreakDuration, longBreakDuration, focusesBeforeLongBreak —
    // Deep Work 50/10/30 threshold 3 (default); Classic 25/5/15 threshold 4; Sprint 15/3/15 threshold 4.
}

/// The active preset or Custom — derived by comparing the four numbers, NEVER stored as a choice,
/// so a label can never disagree with the numbers behind it (AC-05).
enum ActiveRhythm: Equatable {
    case preset(RhythmPreset)
    case custom

    init(focusDuration: Duration, shortBreakDuration: Duration, longBreakDuration: Duration, focusesBeforeLongBreak: Int) {
        if let match = RhythmPreset.allCases.first(where: {
            $0.focusDuration == focusDuration && $0.shortBreakDuration == shortBreakDuration &&
            $0.longBreakDuration == longBreakDuration && $0.focusesBeforeLongBreak == focusesBeforeLongBreak
        }) {
            self = .preset(match)
        } else {
            self = .custom
        }
    }
}
```

### 5.19 Validation — three distinct messages per field, none of them generic (AC-03/AC-04)

The comments below are the record of an eight-round argument about what a message is allowed to claim:

```swift
// App/FocusBar/Settings/RhythmValidation.swift
enum RhythmDurationValidator {
    static let errorMessage = "a positive length is required"
    /// A DISTINCT message (review round 2, G9) — "a positive length is required" is untrue of an
    /// input this large (it IS positive); only the crash-safety ceiling is the reason for rejection.
    static let overflowErrorMessage = "that length is too large to store"
    private static let maxSeconds: Double = SettingsStore.maxFiniteSeconds  // shared, not duplicated (F22)

    static func validate(_ text: String) -> ValidatedDuration {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let minutes = Double(trimmed), minutes.isFinite, minutes > 0 else { return .invalid(errorMessage) }
        let seconds = minutes * 60
        guard seconds.isFinite, seconds < maxSeconds else { return .invalid(overflowErrorMessage) }
        let duration = Duration.seconds(seconds)
        // A subnormal value (e.g. 5e-324) is positive and finite, but Duration's fixed-point
        // representation rounds it to `.zero` — accepted here, it would be rejected as corrupted
        // on the very next launch by the read-back validator (review round 12, R12-5).
        guard duration > .zero else { return .invalid(errorMessage) }
        return .valid(duration)
    }
}

/// AC-04: a whole number, >= 1, no upper bound — blocked and NAMED rather than silently clamped,
/// because a threshold of zero would make every break a long one.
enum LongBreakThresholdValidator {
    static let errorMessage = "at least one focus must precede a long break"
    static let overflowErrorMessage = "that count is too large to store"
    static let notWholeNumberErrorMessage = "that must be a whole number"

    static func validate(_ text: String) -> ValidatedThreshold {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if let value = Int(trimmed) { return value >= 1 ? .valid(value) : .invalid(errorMessage) }
        // Int(trimmed) fails for non-numeric text AND for whole numbers Int.init(String) doesn't
        // accept ("1e3", "3.0") — Double distinguishes floor violation / overflow / non-whole so
        // each gets its own honest message (review rounds 8–11, R8-6/R9-3/R10-1/R11-3).
        guard let asDouble = Double(trimmed), !asDouble.isNaN else { return .invalid(errorMessage) }
        guard asDouble >= 1 else { return .invalid(errorMessage) }          // sign checked FIRST (R11-3)
        guard asDouble.isFinite, asDouble < Double(Int.max) else { return .invalid(overflowErrorMessage) }
        guard asDouble.rounded(.towardZero) == asDouble else { return .invalid(notWholeNumberErrorMessage) }
        return .valid(Int(asDouble))
    }
}
```

Four rounds (8, 9, 10, 11) each found the *previous* round's fix true of the case it targeted and false of a neighbour — the same "a mutation is only valid evidence for the exact behaviour it removes" discipline `session-persistence`'s §7 derived independently.

### 5.20 `SettingsController` — the staging seam, commit-on-close, and a returned `Bool` that keeps a window open

```swift
// App/FocusBar/Settings/SettingsController.swift
@Observable @MainActor
final class SettingsController {
    private(set) var focusDuration: Duration
    private(set) var shortBreakDuration: Duration
    // ...four more staged fields (shortBreak/longBreak/focusesBeforeLongBreak/overtime/autoStart)

    /// Fires exactly once per `commitOnClose()`. Returns whether the write landed durably (review
    /// round 3, H15) — `SettingsWindowController` keeps the window open on `false` so AC-10's
    /// failure notice is shown at the moment it happens, not deferred to the next popover open.
    @ObservationIgnored var onCommit: ((AppSettings) async -> Bool)?

    /// AC-01/AC-05: adopts the preset's four numbers immediately, in memory. The two behaviour
    /// toggles are untouched — a preset never carries them (US-08).
    func selectPreset(_ preset: RhythmPreset) {
        focusDuration = preset.focusDuration
        shortBreakDuration = preset.shortBreakDuration
        longBreakDuration = preset.longBreakDuration
        focusesBeforeLongBreak = preset.focusesBeforeLongBreak
    }

    /// Called once when the settings window closes. Fires `onCommit` unconditionally — dedup and
    /// failure accounting are the coordinator's job, not this controller's.
    @discardableResult
    func commitOnClose() async -> Bool { await onCommit?(stagedSettings) ?? true }
}
```

### 5.21 The launch-restore and commit paths in `SessionPersistenceCoordinator` (T6/T7, AC-02/AC-04b/AC-10)

Extending the *same* coordinator `session-persistence` shipped, per ADR-0002 of this feature — not a second gateway to the store:

```swift
// App/FocusBar/Session/SessionPersistenceCoordinator.swift (extended)
/// Consecutive failed SETTINGS writes — fully independent of `consecutiveFailures` (the session
/// one): neither counter resets or increments the other, so a broken settings write can never mask
/// session-loss accounting and vice versa.
private(set) var consecutiveSettingsWriteFailures = 0

/// Settings launch-restore (AC-02/AC-04b). No row (fresh install) offers Deep Work's numbers with
/// no notice. A row present but failing the floor rule on one or more of the four numbers falls
/// back to Deep Work's number for just those fields — everything else is untouched — and queues
/// `.corruptedSettings`. A THROW here (the store itself is broken) is distinct from `loaded == nil`
/// (ordinary fresh install) — collapsing both into one `try?` would silently present a broken read
/// exactly as a working, empty app (review 2026-08-22, F4).
func loadSettingsAtLaunch() async -> AppSettings {
    guard let settingsStore else { return Self.deepWorkFallback }
    let loaded: AppSettings?
    do {
        loaded = try await settingsStore.loadSettings()
    } catch {
        loaded = nil
        offerNoticeCandidate(.settingsUnreadable)
    }
    guard let loaded else { return Self.deepWorkFallback }
    var anyFieldInvalid = false
    let focusDuration = Self.validatedOrDeepWorkFallback(loaded.focusDuration, deepWork: RhythmPreset.deepWork.focusDuration, invalid: &anyFieldInvalid)
    // ...same per-field pattern for shortBreak/longBreak/focusesBeforeLongBreak
    if anyFieldInvalid { offerNoticeCandidate(.corruptedSettings) }
    return AppSettings(focusDuration: focusDuration, /* ...other five fields, `loaded`'s where valid */)
}

/// The settings write path (T6). Unlike the session counter, notifies the Engineer on the very
/// FIRST failure, not the second: a commit-on-close write is rare (once per visit), so waiting for
/// a second failure could let a silently-lost edit go unremarked for an entire visit.
@discardableResult
func commitSettings(_ settings: AppSettings) async -> Bool {
    guard let settingsStore else { return true }
    do {
        try await settingsStore.saveSettings(settings)
        if isStoreDurable {
            consecutiveSettingsWriteFailures = 0
            return true
        }
        // Falls through: the write "succeeded" against a non-durable (in-memory-fallback) store,
        // which discards the rhythm just as surely as a thrown error (review round 3, H14).
        consecutiveSettingsWriteFailures += 1
    } catch {
        consecutiveSettingsWriteFailures += 1
    }
    // Both land on `.settingsWriteFailure`, never `.historyUnavailable` — reusing the history
    // notice here would re-commit the exact misattribution AC-10 exists to prevent (F14/G4).
    offerNoticeCandidate(.settingsWriteFailure)
    return false
}
```

### 5.22 `SettingsWindowController` — the app's first real window (ADR-0001, AC-01b), and its close race

```swift
// App/FocusBar/Settings/SettingsWindowController.swift
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private(set) var window: NSWindow?

    /// Opens the window, or brings the existing one forward — never a second window (AC-01b).
    func show() {
        if let window {
            resyncContent?()                 // clears a stale never-committed field (round 6, RD6-11)
            window.makeKeyAndOrderFront(nil)
            activateApp()
            return
        }
        let newWindow = NSWindow(contentViewController: NSHostingController(rootView: makeContent()))
        newWindow.delegate = self
        newWindow.isReleasedWhenClosed = false   // reused, never recreated — defeats the singleton otherwise
        window = newWindow
        newWindow.makeKeyAndOrderFront(nil)
        activateApp()
    }

    /// Commit-on-close (AC-01b), gated on the write's own outcome (review round 3, H15):
    /// `windowWillClose` fires too late to keep the window open on failure, so this uses the QUERY
    /// form and answers `false` synchronously on the first attempt, deciding via `window.close()`
    /// once the async commit resolves. A SECOND attempt after a shown failure answers `true`
    /// immediately without retrying against a store already known to be failing (AC-11, review
    /// round 4, F1) — UNLESS the staged settings changed since, which re-arms a fresh attempt
    /// (review round 5, NEW-1: otherwise a second, genuinely different edit was silently discarded).
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if hasSurfacedCommitFailureSinceOpen {
            if settingsController.stagedSettings == lastAttemptedStagedSettings { return true }
            hasSurfacedCommitFailureSinceOpen = false
        }
        guard !isCommittingClose else { return false }
        isCommittingClose = true
        pendingCloseCommit = Task { @MainActor [settingsController, commitTimeout, weak self] in
            let succeeded = await Self.commitOrTimeout(settingsController, timeout: commitTimeout)
            self?.isCommittingClose = false
            if succeeded { self?.window?.close() } else { self?.hasSurfacedCommitFailureSinceOpen = true }
        }
        return false
    }

    /// Races the commit against `AppComposition.terminateRestoreTimeout` (review round 7, R7-6):
    /// without a bound, a settings write that never resolves left `windowShouldClose` waiting
    /// forever — a hang-shaped sibling of F1. A timeout is treated exactly like a `false` result.
    private static func commitOrTimeout(_ settingsController: SettingsController, timeout: Duration) async -> Bool {
        await withCheckedContinuation { continuation in
            let winner = FirstResumeWins(continuation: continuation)
            Task { @MainActor in await winner.resume(with: await settingsController.commitOnClose()) }
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                if await winner.resume(with: false) { settingsController.onCommitTimeout?() }
            }
        }
    }
}
```

### 5.23 The AC-12 saga's ending — a behavioral test replacing a 170-line shell script

The most consequential single decision of this feature (§7 tells the full story): after eight independent bypasses were found across rounds 8–14 against a text-scanning guard script, the user chose a structural fix. `applicationDidFinishLaunching` now calls exactly one function for all store construction, and the test calls that SAME function — not a duplicate:

```swift
// App/FocusBar/FocusBarApp.swift
static func resolveLaunchStores(
    controller: SessionController, url: URL? = nil
) -> (resolved: ResolvedStore, stores: (session: SessionStore, settings: SettingsStore), coordinator: SessionPersistenceCoordinator)? {
    guard let resolved = try? makeStoreContainer(url: url) else { return nil }
    let stores = makeStores(from: resolved)
    let coordinator = makePersistence(controller: controller, store: stores.session, settingsStore: stores.settings, storeIsDurable: resolved.isDurable)
    return (resolved, stores, coordinator)
}
```

```swift
// App/FocusBarTests/CompositionPersistenceTests.swift
@Test("AppComposition.resolveLaunchStores — the exact function applicationDidFinishLaunching calls — shares ONE physical container between the session and settings stores, not a second location (AC-12, review round 4 F7; superseding the check-single-settings-container.sh text scan, review round 14, R14-AC12)")
func launchProductionStoreWiringSharesOnePhysicalContainer() async throws {
    let url = /* scratch on-disk URL */
    // The REAL production entry point — not a container the test builds and hands in, which is
    // what every other test in this suite does, and why a second-container mutation in production
    // wiring was previously undetected by anything. This is BEHAVIORAL, not a source-text pattern
    // match: it cannot be defeated by type inference, aliasing, or any other syntactic bypass,
    // because it never reads source at all — only whether the write actually round-trips through
    // one physical file.
    guard let (_, stores, _) = AppComposition.resolveLaunchStores(controller: controller, url: url) else {
        Issue.record("resolveLaunchStores must succeed against a writable scratch URL"); return
    }
    try await stores.session.saveLiveSnapshot(/* ... */)
    try await stores.settings.saveSettings(/* ... */)

    // Reopen the SAME url from scratch, through wholly independent store instances. If
    // resolveLaunchStores ever constructed a second container for settings, this read would come
    // back nil while the session read still succeeds — exactly the drift a mutation would introduce
    // with the gate otherwise green.
    let reopened = try AppComposition.makeStoreContainer(url: url)
    let liveSnapshot = try await SessionStore(container: reopened.container).loadLiveSnapshot()
    let persistedSettings = try await SettingsStore(container: reopened.container).loadSettings()
    #expect(liveSnapshot != nil, "the session write must be visible through the one physical container")
    #expect(persistedSettings != nil, "the settings write must be visible through the SAME physical container, not a second one")
}
```

Mutation-verified against both bypasses that defeated the retired shell script (leading-dot type inference, `typealias` aliasing) — both correctly fail this test, because neither can hide from "did the byte actually round-trip."

---

## 6. Testing / QA

### 6.A `v0.2.0` — session persistence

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

### 6.B `v0.3.0` — settings presets

- **Suites:** settings-presets added **217** tests to the repo — 3 `FocusCore` (1 suite: `SettingsStoringTests`), 16 `FocusData` (3 suites: `SchemaV2Tests`, `SettingsStoreTests`, `SettingsWriteLatencyBenchmarkTests`), **198 app-level** (20 suites) — against 1 089 lines of new production code (Settings/ + SchemaV2 + SettingsStore + the port). Repo total after this merge: **480 tests** (89 + 40 + 351).
- **Test LOC:** 2 888 lines across the 12 wholly new test files alone (largest: `SettingsViewTests.swift`, 1 433 lines — the render-site verification the review's "Group B" findings kept finding gaps in), plus 1 160 lines added to two existing suites (`CompositionPersistenceTests.swift` +884 for the AC-12 behavioral test and its siblings; `RestoreLatencyTests.swift` +149 for the two new launch/migration benchmarks).
- **Levels:** unit (validators, schema, store mapping); integration against real SwiftData containers (both schema versions, the migration stage); app-level integration driving the real `SettingsController`/`SettingsWindowController`/`SessionPersistenceCoordinator` through a hosted `NSWindow` — render-site tests that walk the actual `NSView` tree (`ViewTreeSearch.swift`) rather than asserting on view-model state alone, specifically to catch a control that renders but does nothing when clicked (the Group B defect class, §7).
- **`SettingsRestoreMatrixTests`** (109 LOC): the AC-09 restored-session-across-a-rhythm-change matrix — which stored values a resumed session discloses as different from the current rhythm, and confirms auto-start is never listed among them.
- **Gate command:** the same `make vet && make test` — this feature's own tests are exactly the app-bundle suites CLAUDE.md's gate warning names as easy to silently skip with a packages-only run.

**Measured NFRs — all inside budget (spec §6):**

| Aspect | Target | Measured |
|---|---|---|
| Save a rhythm change (p95, 100 iters) | ≤ 50 ms | **0.44–0.51 ms** (p50 ~0.27 ms) |
| Load the rhythm at launch (p95, 100 iters) | ≤ 50 ms | **0.07 ms** (p50 0.06 ms) |
| Launch to correct menu-bar state @ ≥1000 records, incl. store open | ≤ 500 ms | **35 ms** |
| `SchemaV1 → SchemaV2` upgrade @ 1000 existing records | ≤ 2000 ms | **123 ms** — enforced by the benchmark only, not a code-level timeout (review round 3, H10; tracked as debt, §11) |
| Writes caused by a timer tick | 0 | 0 (unchanged from `session-persistence`) |
| Settings window first paint | ≤ 200 ms from invocation | **unmeasured** — neither "the reference machine" nor "invocation" is pinned in the spec (§11) |
| Accessibility (keyboard + VoiceOver) | every control reachable/operable/labelled | **unmeasured** — no pass checklist exists yet (§11) |

---

## 7. Independent review — 22 + 17 rounds

### 7.A `v0.2.0` — session persistence, 22 rounds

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

### 7.B `v0.3.0` — settings presets, 17 rounds

Three independent, clean-context reviewers ran in parallel each round (stage 1 AC traceability, stage 2 quality/conventions, plus a dedicated test-adequacy mandate to mutation-test the previous round's own new tests). **16 rounds returned CHANGES REQUESTED; round 17 was the first clean PASS**, though rounds 14–16 had each already claimed PASS on stage 1 before a fresh reviewer found a new stage-2 or test-adequacy gap — a pattern worth naming honestly rather than smoothing over (below).

**Substantive defects found (a representative sample):**

| # | What it was |
|---|---|
| **F1** (round 4) | The settings window could become **permanently unclosable** once the store was known to be failing — `windowShouldClose` refused every subsequent attempt, violating AC-11 ("the app does not block") on the exact launch AC-11 exists to describe. Found independently by three reviewers the same round |
| **H1/H2/H3** (round 3) | AC-06 and AC-07 (the running-segment freeze and the auto-start boundary) were **not observably met** — three regressions introduced by that same round's own preceding fixes |
| **F4** (2026-08-22) | A genuinely broken settings read at launch (`loadSettings()` throwing) was collapsed into the ordinary "no row yet" case by one `try?` — a broken read presented exactly as a working, empty app, the outcome spec §2 forbids |
| **F5 / NEW-1** (round 5) | A second, genuinely different edit made after a shown commit-failure was **silently discarded** — no write, no in-memory apply, no notice — because the window's retry-suppression logic didn't distinguish "same failed edit" from "new edit since" |
| **F7 / R14-AC12** | The AC-12 (App-Sandbox-only residency) guard, a 170-line shell script scanning source for `ModelContainer` construction, was defeated **eight separate ways** across rounds 8–14 (type inference, `typealias` aliasing, an unscanned third directory, a comment-hiding trick, a bashism that silently no-opped the whole guard under `/bin/dash`, and more) — replaced with a behavioral composition-root test (§5.23) |
| **R8-6/R9-3/R10-1/R11-3** | Four consecutive rounds of the long-break-threshold validator, each fixing the case the previous round targeted while introducing a new one false of a neighbour — the sign-vs-overflow-vs-non-whole-number message ordering took four rounds to get exhaustively right |
| **NEW-5** | `StoredSettings`'s ADR named its columns `*Minutes` illustratively; the shipped code stores seconds, matching `StoredFocusSession`'s existing convention — a documentation/code mismatch on the store's first-ever schema change |

**Why 17 rounds, with a shape distinct from `session-persistence`'s 22.** Two patterns dominate here:

1. **The AC-12 guard was patched, not replaced, for six rounds before the trigger fired.** Round 13's own gate note stated the rule explicitly in advance — *"if an eighth bypass mechanism is found after this round's four-mechanism fix, that should be treated as a conclusive signal to stop patching the text-scan guard and invest in a structural check instead."* Round 14 found that eighth mechanism (and four more alongside it) in one pass. The lesson: a text-scanning guard over source code is trying to enumerate an open set (every syntactic way to spell "construct this type") with a closed list, and no amount of patching converges — only a behavioral check (does the write actually land in one physical file?) closes the class, because it doesn't read source at all.
2. **A "PASS" on stage 1 (AC compliance) is not the same claim as "nothing left to find."** Rounds 14, 15, and 16 each closed with "Verdict: PASS" and *also* triggered another round, because the review's own stage-2/test-adequacy mandate is deliberately broader than AC traceability — mutation-testing the *previous* round's new tests kept surfacing tests that passed for the wrong reason (order-dependent flakiness in `SettingsWindowControllerTests.windowBecomesKeyOnShow`, resolved by removing the flaky assertion rather than chasing the flake, round 14) even after the acceptance criteria themselves were genuinely met.

Round 17's own gate note records something `session-persistence`'s report didn't get to say: three residuals (toggle write-direction/label-pairing, duration-field label/preset-button-title coverage, error positional pairing) were investigated with real measurements and **deliberately left open** rather than chased with a fragile fix — recorded honestly in §11 rather than silently assumed closed.

---

## 8. Verification — it actually runs

### 8.A `v0.2.0` — session persistence

Beyond green tests, the real app was built **signed and sandboxed** (dev builds set `CODE_SIGNING_ALLOWED: NO`, and App Sandbox only takes effect on a signed binary) and exercised directly:

- **AC-08 — confirmed live.** `codesign -d --entitlements -` shows `com.apple.security.app-sandbox: true`, with **no** network entitlement and no user-selected-files entitlement. The SwiftData store resolves to `~/Library/Containers/com.focusbar.app/Data/Library/Application Support/default.store` — inside the private container, never a shared or user-visible path. Full evidence: `reports/2026-08/ac-08-sandbox-container-evidence.md`.
- **AC-07 + "durability at graceful quit" NFR — confirmed live.** Launched the signed app, quit it, then read the container's SQLite store directly: a `StoredLiveSnapshot` row containing `"state":{"idle":{}}` had been written **before the process exited**. Relaunched: the row was read back cleanly, the app opened idle, no crash, no resurrected timer.
- **Store isolation — confirmed live.** Exactly one `StoredLiveSnapshot` row after multiple launch/quit cycles (AC-07's "at most one"), and `ZSTOREDFOCUSSESSION` correctly empty with no focus ever completed in the harness run.

**Deferred (honest).** AC-01/02/03/04/05/05b/06/06b/09/09b/10 were **not** driven through the popover UI in this pass. Doing so requires clicking the menu-bar item and its controls, and this environment has no Accessibility permission for UI automation — `osascript`/System Events refused with *"not allowed assistive access"*, and granting it is a system-level change outside the session's scope. Those ACs rest on the app-level integration suite, which runs the real coordinator against real SwiftData containers, and which round 22 additionally mutation-tested to confirm the tests discriminate the behaviour they claim to. **The on-screen click-through smoke run remains owed** — the same debt Month 1 recorded and did not clear.

### 8.B `v0.3.0` — settings presets

At ship time, `make vet && make test` was re-run fresh and green (packages + app bundle, exit 0, 480 tests). The real app was then built **signed and sandboxed** via `make run` and exercised directly:

- **Process lifecycle — confirmed live.** The signed, sandboxed `FocusBar.app` was launched (`open .../FocusBar.app`); `osascript -e 'tell application "System Events" to get name of every process whose name contains "FocusBar"'` confirmed the process running; `quit app "FocusBar"` then terminated it cleanly, confirmed by the same process check returning empty. This is more than a compile check — the signed binary launched, ran, and exited under App Sandbox.
- **AC-12 (data residency) — confirmed structurally, not just observed.** §5.23/§7 cover this in depth: rather than a one-off manual check, the shipped fix is itself a standing behavioral test (`CompositionSettingsWiringTests.launchProductionStoreWiringSharesOnePhysicalContainer`) that opens the real production entry point against a scratch on-disk file and proves both stores round-trip through the one physical container — the same guarantee AC-08 needed in `session-persistence`, here enforced continuously by the gate rather than by a one-time manual capture.

**Deferred (honest).** AC-01/01b/02/03/04/04b/05/06/07/08/09/10/11 were **not** driven through the settings window's UI in this pass — clicking a preset button, typing an invalid duration, closing the window to trigger commit-on-close, and relaunching to confirm persistence all require the same Accessibility/UI-scripting permission `session-persistence`'s report already recorded as unavailable: `osascript`/System Events refused with *"not allowed assistive access"* when this session attempted to enumerate the app's menu-bar items and windows, and granting it is a system-level change outside the session's scope, not something this session can do for itself. Those 13 ACs rest on the 217 automated tests added this feature — including the render-site suites (`SettingsViewTests`, `SettingsWindowControllerTests`) that walk the real hosted `NSView`/`NSWindow` tree rather than asserting on view-model state alone, and the 17 rounds of mutation-testing against them. **The on-screen click-through smoke run is now owed for a second consecutive feature** — see §11.

---

## 9. Release status — **both merged, both untagged**

### 9.A `v0.2.0` — session persistence

Updated 2026-08-30 (this report's settings-presets extension) — the dogfood-window state below was
last true 2026-08-15 and is re-confirmed, not re-derived, as still true today.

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
after the merge (up from 6 days at this section's last update — the debt has not shrunk). Tagging
`v0.2.0` before the window closes, or logging nothing and tagging anyway, would both make this
report's own §11 KPI claim false; the honest state is: **shipped to `main`, KPI window not started,
tag pending it, now three weeks overdue against the "immediately before the tag" framing.**

- **Migration:** none to run — `SchemaV1` creates its tables on first launch; there is no prior schema.
- **Rollback:** revert the branch. The store is additive and per-device (App Sandbox container) — no
  shared or server-side state to unwind.

### 9.B `v0.3.0` — settings presets

| Step | State |
|---|---|
| Implementation | ✅ complete, 16 `SDD-Task` commits (of 70 total commits on the branch — the rest are review-fix, docs, and pipeline-stage commits from the spec → clarify → design → tasks → implement → review sequence) |
| Review | ✅ PASS at round 17 |
| Gate (`make vet && make test`) | ✅ green, exit 0, re-confirmed at ship time (480 tests) |
| Changelog | ✅ `docs/features/settings-presets/changelog.md` + root `CHANGELOG.md` `[v0.3.0]` |
| PR | ✅ opened and merged — **PR #4**, `andrewruban/sdd/settings-presets` → `main` |
| Merge to `main` | ✅ done — `6090722`, 2026-08-30; `main` is even with `origin/main` |
| Tag `v0.3.0` | ⏳ **not done** |

**Why the tag is open.** Unlike `v0.2.0`, spec §7 sets no dogfood-window KPI for this feature — there
is no equivalent gate blocking the tag on its own terms. The tag is simply not yet cut; nothing in
this feature's spec makes that a deliberate hold the way the session-persistence KPI does. Recorded
as owed in §11 rather than implied as intentional.

- **Migration:** `SchemaV1 → SchemaV2` runs automatically on first launch after upgrade via
  `SessionSchemaMigrationPlan.stages` (staged migration:
  `docs/features/settings-presets/migrations/01_add_storedsettings`) — no manual step. Reverts
  cleanly, touching none of `SchemaV1`'s existing data (measured: 123 ms at 1000 existing records,
  §6.B).
- **Rollback:** revert the branch. The migration only adds a model; a rollback leaves `SchemaV1`
  data (live snapshot, session history) untouched.

---

## 10. Evidence index

### 10.A `v0.2.0` — session persistence

| Item | Value |
|------|-------|
| Milestone | `v0.2.0` — Session persistence (**merged, untagged** — held on the dogfood KPI window, §9.A) |
| Feature branch | `sdd/session-persistence`, head `77a1293`, merged via PR #2 at `ff2bb85` (2026-08-09) |
| Feature commit range | `429b64c..77a1293` — 102 commits vs `main`; 51 `SDD-Task` trailers |
| Code diff since `v0.1.0` (this feature alone) | 43 files, **+6 306 / −19** (`App`, `Packages`, `project.yml`, `Makefile`) |
| New package | `Packages/FocusData` — 309 LOC production, 588 LOC tests |
| Core addition | `SessionStoring` port (75 LOC) + `previewReconcile` (12 LOC in `TimerEngine`) — state machine untouched |
| App additions | `SessionPersistenceCoordinator` 823 LOC, `AppLifecycleObserver` 40, `NoticeBannerView` 39 |
| App tests | 4 553 LOC, 153 tests / 32 suites |
| Total tests (this feature) | 263 (86 core + 24 data + 153 app) |
| ADRs | 5 Accepted (`docs/features/session-persistence/adr/`) |
| Review records | 22 rounds (`docs/features/session-persistence/_review/`), findings to F178 |
| AC-08 evidence | `reports/2026-08/ac-08-sandbox-container-evidence.md` |
| SDD artifacts | `docs/features/session-persistence/` — spec, sad, 5 ADRs, sequences, data-model, staged migrations, test-plan, tasks, changelog |

### 10.B `v0.3.0` — settings presets

| Item | Value |
|------|-------|
| Milestone | `v0.3.0` — Settings presets (**merged, untagged** — no KPI hold; simply not yet cut, §9.B) |
| Feature branch | `sdd/settings-presets`, pre-merge head `8b3a98c`, merged via PR #4 at `6090722` (2026-08-30) |
| Feature commit range | `70b784c..8b3a98c` — 70 commits vs `main` at branch time; 16 `SDD-Task` trailers |
| Code diff since the `v0.2.0` merge (this feature alone) | 43 files, **+8 314 / −113** (`App`, `Packages`, `project.yml`, `Makefile`) |
| New schema version | `SchemaV2` (`FocusData`) — `StoredSettings`, the store's first-ever migration (+543 LOC incl. tests across the package, this feature alone; `Packages/FocusData` measured 77 production LOC for `SchemaV2` + `StoredSettings` itself, 77 for `SettingsStore`) |
| Core addition | `SettingsStoring` port (16 LOC) + 4 new `PendingNotice` cases — engine untouched |
| App additions | `App/FocusBar/Settings/` (5 files, 919 LOC: `SettingsWindowController` 241, `SettingsView` 358, `SettingsController` 101, `RhythmValidation` 145, `Presets` 74) + `SessionPersistenceCoordinator` extension |
| App tests | 5 452 LOC added/changed, 198 new tests / 20 new suites (largest: `SettingsViewTests.swift`, 1 433 lines) |
| Total tests (this feature) | 217 (3 core + 16 data + 198 app) |
| ADRs | 3 Accepted (`docs/features/settings-presets/adr/`) |
| Review records | 17 rounds (`docs/features/settings-presets/_review/`) — the AC-12 guard replaced architecturally at round 14 (R14-AC12) |
| SDD artifacts | `docs/features/settings-presets/` — spec, sad, 3 ADRs, data-model, staged migration, test-plan, tasks, changelog |

### 10.C Combined — the whole month

| Item | Value |
|------|-------|
| Code diff, whole month, `v0.1.0..HEAD` | 65 files, **+14 533 / −31** (`App`, `Packages`, `project.yml`, `Makefile`) — not a simple sum of 10.A + 10.B's per-segment diffs, since files touched in both features net differently across the full range than across each segment alone (measured, not derived) |
| **Archived patch** | [`../diffs/code.diff`](../diffs/code.diff) (15 186 lines, `v0.1.0..HEAD`) · mapped in [`../15-patch.md`](../15-patch.md) |
| Regenerate all of the above | `./scripts/reports/create-monthly-report.sh 2026-08 v0.1.0 HEAD` |
| Total tests, repo, after both merges | **480** (89 `FocusCore` / 16 suites + 40 `FocusData` / 7 suites + 351 app / 52 suites) |
| Gate | `make vet && make test` → exit 0, zero failures — re-run fresh for this report |

---

## 11. Known issues & next month

### 11.A `v0.2.0` debts — carried forward, still open

- **The on-screen e2e click-through smoke run** (§8.A) — owed since Month 1, **still not cleared through Month 3 either** (§8.B's settings-window equivalent joins it below). This is now the longest-standing debt in the project, spanning three consecutive months.
- **The dogfood KPI is unmet, and the window has grown, not shrunk.** Spec §7 targets *0 self-reported lost or duplicated sessions across ≥ 7 consecutive days of daily use immediately before the `v0.2.0` tag*, logged as it happens. **The window has still not been run** — 21 days after the merge, no dogfood log exists in the repo (§9.A). The tag should not go out until 7 consecutive days are logged.
- **Spec §8 open questions, all still open:**
  - **F18** — launch decodes and validates the **entire** history just to compute the AC-05b damaged-records `Bool`, contradicting `sad.md` §7's claim that restore cost is independent of history size. At 1000 records the measured cost is 14 ms, so it is not urgent — but the claim in the SAD is currently false.
  - **F19** — a notice dismissal whose durable clear fails is invisible: the banner re-renders and Dismiss appears to do nothing. Likely fix: clear in memory even when the durable write fails.
  - **F20/F63** — `AppLifecycleObserver` owns only the wake hook while `sad.md` §5 assigns it launch, terminate, sleep and wake. Either it absorbs them or the SAD is amended to match the shipped `AppComposition` split.
  - **F161** — `ModelContainer` construction and migration-plan resolution are paid on the real launch path but sit **outside** the measured restore budget. A schema change that makes opening a 1000-record store expensive would blow the §6 budget in production without failing any test. (Directly relevant now: `settings-presets`' `SchemaV2` migration IS such a schema change — 10.B/§6.B's ≤2000 ms benchmark measured 123 ms, so this specific instance is fine, but the structural gap F161 names is unchanged.)
- **Two FocusBar instances at once** remains explicitly undefined (spec §3 non-goal) — the app assumes exactly one.

### 11.B `v0.3.0` — new debts and residuals

**Debts (`sad.md` §11, `docs/features/settings-presets/`):**

- **The settings-window click-through + VoiceOver pass** — the same category of debt as 11.A's smoke run, now with a second surface: neither the popover (Month 1/2) nor the settings window (this month) has ever been driven by a human or by UI automation against the real app. Explicitly named in `sad.md` §11 as owed before AC-01b is "called done."
- **The `SchemaV1→SchemaV2` migration's ≤ 2000 ms budget is enforced by the CI benchmark only** (review round 3, H10) — there is no code-level timeout on `AppComposition.makeStoreContainer`'s synchronous, unbounded open. A migration that overruns the budget but completes yields `isDurable: true` with no notice; a genuine hang blocks launch with no bound at all. Same shape as F161 above — this feature is the first place it becomes a live schema change rather than a hypothetical one.
- **`consecutiveSettingsWriteFailures` double-counts one specific race** (a settings write that both times out via `noteSettingsCommitTimedOut` and later genuinely fails via `commitSettings`) — accepted as-is (round 11, R11-2 reverted a fix that introduced a worse under-count) because no production code currently reads this counter for anything user-visible.
- **The two app-bundle NFR wall-clock benchmarks** (`RestoreLatencyTests`' ≤500ms/≤2000ms windows) are not actually isolated from cross-suite interleaving — round 8 (R8-3) measured that `-parallel-testing-enabled NO` changes nothing observable, so a red result in either is currently indistinguishable from contention from an unrelated suite. No fix attempted yet.
- **AC-12's behavioral replacement has three named, accepted residuals** (round 15): (1) an unrelated second `ModelContainer` construction added directly inside `applicationDidFinishLaunching` alongside `resolveLaunchStores` would go uncaught; (2) the behavioral test's scope is narrower than the retired script's file coverage — a second container built somewhere else entirely (e.g. inside `SettingsWindowController.swift`) is caught by nothing today; (3) every test passes an explicit scratch `url:`, while production always passes `nil` — the branch that resolves to SwiftData's real App-Sandbox default location, which is what AC-12's "never a shared or user-visible location" half is actually about, is exercised by zero tests.
- **Settings-window first paint (≤200 ms) and the accessibility pass are unmeasured** (spec §6) — no reference machine or VoiceOver checklist is pinned yet.
- **Spec §8 OQ-4, explicitly deferred, not closed:** does switching preset mid-cycle recompute whether the next break is long? Default shipped is yes, but making that visible (a long break appearing/disappearing after a preset switch will look arbitrary to the Engineer until then) is the cycle-position display the v1 plan assigns to the menu-bar surface, not this feature.

**Residuals from round 17, investigated and honestly left open (not silently assumed closed):** toggle write-direction and label-pairing (both tried against the real hosted checkboxes, confirmed NOT to propagate, and a label-swap mutation measured byte-identical at unconstrained width); duration-field labels and preset-button titles (a width-constrained wrap comparison DOES discriminate all four fields, but closing it needs either a fragile hardcoded height or a large duplicated reference view — deferred with the measurements recorded); duration-field error positional pairing (confirmed genuinely unclosable — both fields render the byte-identical message string, so no layout technique could distinguish which field it's attached to).

### Next — Month 4 `v0.4.0` — notifications, sound, session flow

Per `ROADMAP.md`, Month 4 adds actionable `UNUserNotification`s matched to state, calm session/break sounds + a global mute, and a post-session one-line note prompt — plus, carried in from Month 3's scope narrowing (spec §3 non-goal), **focus intent**: an optional single-line task name before start with autocomplete from a capped local history, pairing naturally with the post-session note as the second per-session-text feature. Both features consume `settings-presets`' `SettingsStoring` port shape and the coordinator's dual-counter pattern as their own foundation, the same way this month consumed `session-persistence`'s `SessionStoring`/`FocusData` foundation.
