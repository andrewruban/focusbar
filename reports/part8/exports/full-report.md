# FocusBar — Technical Report — Part 8

> **Milestone:** `v0.4.0` — **"Session flow"** · **Status:** merged to `main` via PR #6 at `52f8a8b` (2026-09-27), tagged `v0.4.0` at `c0d3a67` (see §9)
> **Feature:** `session-flow` · **Size:** M · **Surface:** `desktop-app`
> **Head:** `684b9ae` — the feature's source as one committed step, squashed from `sdd/session-flow`
> at `cde09a1` (113 commits, 21 review rounds) onto `37030c0` · **Feature range:** `HEAD^..HEAD`
> This single file **is** this part's report — narrative + the curated key source code inline. Parts
> are numbered per shipped feature/release, not keyed to calendar time — see
> `docs/conventions/part-reports.md`.

---

## 1. Executive summary

Until this part, FocusBar ran silently and anonymously. A focus that ended while the Engineer was
looking elsewhere just sat in overtime, and nothing recorded what a block of time had been for. This
part makes the timer talk back, in four pieces:

- **Actionable notification.** A focus or break that ends while the app is tracking it (a *live*
  completion) delivers a system notification with the action the popover would offer at that moment:
  Start Break, Start Next, Finish or Convert to Break. Tapping it issues the same command. A tap on a
  notification whose moment has passed does nothing.
- **Calm sound + mute.** One built-in system sound per live completion (`Glass` for a focus ending,
  `Pop` for a break ending), played by the app itself, independent of notification permission. One
  mute switch silences it.
- **Focus intent.** An optional task name (≤200 characters) with prefix autocomplete from a 20-entry
  recent-task history. Entries can be removed one at a time. A chained focus inherits the name.
- **Post-session note.** A passive, skippable, one-line prompt for each completed focus, one at a
  time, oldest first. It is stored apart from the session record, so re-reconciling that session can
  never lose it.

A session only *discovered* after the fact (the app was asleep or closed) gets no notification and no
sound. It is still recorded, and still gets its note prompt.

**How it's proven:** `make vet && make test` is green at `cde09a1` and on the applied patch chain.
The counts are FocusCore **89**, FocusData **63**, app bundle **515 tests / 610 cases** (+187 tests
over the previous part). Review ran **21 rounds**: 20 returned CHANGES REQUESTED, and round 21
returned **PASS**. Against the real app, run by hand on the signed, sandboxed build, the Engineer
observed:
- the notification with its state-matched action, exactly one sound, and a working tap;
- the note prompt, and that it doesn't return after Save;
- mute silencing the sound;
- autocomplete surviving popover reopens, and a removed name never coming back.

**NFR headline:** every write/read budget passes by two orders of magnitude (worst p95 **0.70 ms**
against a 50 ms budget). Notification delivery latency is **unmeasured**.

---

## 2. Product goal & the problem

Month 4 of the roadmap (`v0.4.0`, "Notifications, sound, session flow"), plus the focus-intent scope
that `settings-presets` explicitly deferred here. Its own spec §3 moved intent and autocomplete to
this month, "alongside the post-session note, which is its natural pair". The engine had carried an
unused seam for this since `timer-core`: `TimerEngine.start(settings:title:)` and
`FocusSession.title` existed, and nothing ever populated them from history.

**The committed approach** ([spec](../../../docs/features/session-flow/spec.md) §1): ship all four
pieces as one coherent feature. Scope each one narrowly against the failure modes a
devil's-advocate pass found in the raw idea:

- **Notify and sound only on a live completion.** The app must never chime about a session that
  ended hours ago while the Mac was asleep.
- **Keep the note prompt passive.** It never steals window focus.
- **Store the note as a write separate from the session record.** A later re-reconcile of the same
  session can then never lose it.
- **Inherit a chained focus's intent at the app layer.** The frozen engine API stays closed.

**What breaks downstream if it doesn't land:** Month 5's Today view and worklog turn sessions into
a readable day. Without intent and notes, that worklog has nothing but durations to show.

---

## 3. Feature overview — acceptance criteria delivered

All 16 acceptance criteria from spec §5. "Where" cites the symbol that carries the outcome.

| AC | Outcome | Where |
|----|---------|-------|
| **AC-01** | A typed name (≤200 chars) runs with the focus and is shown in the popover for the whole segment, including while paused; the menu-bar title format is unchanged | `FocusPickerModel.commit` → `SessionController.start(focusDuration:title:)`; `SessionController.displayedIntent` rendered by `ControlsView` |
| **AC-02** | Input past 200 characters is never accepted; a blank or long intent never blocks a start | `FocusPickerModel.title`'s `didSet` cap at `maxTitleLength`; `titleOrNil` |
| **AC-03** | ≥1 typed character offers ≤5 case-insensitive prefix matches, most-recent first; selecting fills the exact name; an untouched field offers nothing | `FocusPickerModel.suggestions`, `selectSuggestion`; the reload-id gate in `FocusPickerView.body` (§5.8) |
| **AC-04** | History capped at 20 with least-recently-used eviction; a case-insensitive repeat moves to most-recent; a cancelled or early-ended focus leaves no trace | `SessionEnrichmentStore.recordTaskName`; `SessionController`'s `isGenuineCompletion` → `manualIntentToRecord` |
| **AC-05** | One name can be removed; no other entry, and no recorded session's title, is affected; it never reappears in autocomplete | `RecentTaskHistoryView` → `SessionPersistenceCoordinator.removeTaskName` → `SessionEnrichmentStore.removeTaskName`; the per-open reload (`PopoverOpenSignal`, `namesReloadID`) |
| **AC-06** | History and notes live in the same App-Sandbox store as sessions and settings, not in a second location | `SchemaV3` in the one `ModelContainer`; `SessionFlowIntegrationTests.enrichmentStoreSharesOnePhysicalContainer` |
| **AC-07** | A live completion, including crossing into overtime, notifies with the state-matched action; a tap issues the same command; a manual Finish or Convert never re-notifies | `NotificationManager.makeRequest(for:)`, `handleTappedAction`; `observationPlan`'s `.command` carve-out |
| **AC-07b** | When auto-start has already chained on, the notification is informational (no buttons) | `makeRequest(for:)`'s `.focus` / `.breakRunning` cases; `informationalRequest(like:)` |
| **AC-08** | A reconciled completion fires neither notification nor sound, but is recorded and (a focus) still gets its note prompt | `attach(to:)` closure skipped while `isApplyingControlledReconcile`; `NotePromptModel.establishBoundaryIfNeeded` before `restore()` |
| **AC-09** | A tap on a stale notification is a silent no-op against any other session | `handleTappedAction`'s three-part guard; `hasTransitionAwaitingFanOut` |
| **AC-10** | Permission is asked once, at a focus start; a decline is never re-prompted, never cached, and costs nothing else; Settings says how to turn it on | `requestPermissionIfNeeded` (one-shot); `handleLiveCompletion`'s fresh `currentAuthorizationStatus()`; `NotificationSoundSettingsModel.declinedPermissionGuidance` shown by `NotificationSoundSectionView` |
| **AC-11** | One calm app-played sound per live completion, muteable; a notification never carries its own sound | `SoundPlayer.soundToPlay(for:origin:)`, `playIfNotMuted`; `presentationOptionsWhileAppIsActive` = `[.banner, .list]`; `.alert`-only authorization |
| **AC-12** | One prompt at a time, oldest unnoted focus first; ≤200 chars or skip in one action; a skip is permanent; the next prompt waits for the next open | `NotePromptModel.refresh`, `submit`, `skip`; `NotePromptView` |
| **AC-13** | An attached note survives the same session being recorded again | `StoredSessionNote` written only by `SessionEnrichmentStore`, never through `StoredFocusSession`; `SessionEnrichmentReconcileTests` (§5.11) |
| **AC-14** | Every focus in an unbroken chain carries the typed intent, on screen *and* on the stored record, without bumping history recency | `SessionController.inheritedIntent` / `inheritedIntentToRecord` → `SessionPersistenceCoordinator.performTitleWrite` → `SessionStoring.updateSessionTitle` |
| **AC-15** | A rhythm edit mid-chain leaves the inherited intent untouched | `inheritedIntent` never reads `lastAppliedSettings`; `SessionControllerIntentInheritanceTests` |

---

## 4. Architecture & key decisions

Three ADRs, all Accepted (`docs/features/session-flow/adr/`). Each is summarised here by its consequence:

- **ADR-0001 — Coordinator-owned state-change dispatcher.** `SessionPersistenceCoordinator` stays
  the sole owner of `SessionController`'s state-change hook and fans each transition out to
  `NotificationManager` and `SoundPlayer`. The fan-out happens only after the transition's store
  write has landed, and never for a reconciled transition. The consequences: AC-08 ("a reconciled
  completion never chimes") is structural, not a flag each observer must check, and a second
  observer can never displace the first.
- **ADR-0002 — One `SessionEnrichmentStoring` port for note, history and mute.** It is declared in
  `FocusData`, not `FocusCore/Ports`, because the engine never consults any of the three. Notes live
  in their own table, keyed by the session id with no relationship. So a re-reconcile, which upserts
  `StoredFocusSession`, cannot touch a note: AC-13 holds by construction.
- **ADR-0003 — Notification and sound as app-layer protocols.** `UserNotificationCentering` and
  `SystemSoundPlaying` are injectable seams in the app target, not engine ports. Tests use fakes, so
  no real permission dialog opens and no real sound plays under test. `FocusCore/Sources` still
  imports only `Foundation`.

**Module boundaries — what was and wasn't allowed to change:**

| Boundary | Held? |
|---|---|
| `TimerEngine`'s frozen public contract (`timer-core/contracts/public-api.md`) | ✅ untouched: no new command, no new `FocusSession` field |
| `FocusCore` imports no SwiftData | ✅ `Foundation` only |
| `FocusCore` *ports* | ⚠️ **changed, narrowly**: `SessionStoring` gained a required `updateSessionTitle(_:for:)`, and `PendingNotice` gained `.enrichmentWriteFailure`. Additive, but source-breaking for any out-of-repo conformer. Shown in full in §5.1. The contract doc does not cover the ports, so it needed no edit. `sad.md` §5 retracts its own earlier "modifies zero `FocusCore` types" |
| All store writes go through `SessionPersistenceCoordinator` | ✅ note, mute, history removal and history recording all go through `performEnrichmentWrite`, with their own independent failure counter |
| No second storage location (AC-06) | ✅ for user data. **One stated exception:** `NotePromptModel`'s upgrade boundary (one `Bool` + one session `UUID`, no user text) lives in `UserDefaults`, inside the same sandbox container. It is the codebase's first `UserDefaults` use, recorded in `sad.md` §5 and in the `NotePromptBoundaryStoring` doc |
| No new App Sandbox entitlement | ✅ `project.yml` unchanged |

**Wiring:**

```
SessionController ──onStateChange──▶ SessionPersistenceCoordinator
                                        │ 1. performTransitionWrite   (SessionStoring)
                                        │ 2. fan-out, in order ─────▶ NotificationManager.observe
                                        │                      └───▶ SoundPlayer.observe
                                        │ 3. recordTaskName / performTitleWrite
                                        ▼
                    SessionEnrichmentStoring (FocusData, SchemaV3) ◀── NotePromptModel,
                                                                        NotificationSoundSettingsModel
   (skipped entirely while isApplyingControlledReconcile — restore/wake never reach step 2)
```

---

## 5. Code — curated key sources

> **Coverage — read this before assuming you're seeing everything.** This section embeds
> **471 of this part's 9,422 changed source lines (~5.0 %)**, counted by lines inside fenced code
> blocks (the wiring sketch in §4 excluded), not estimated. The denominator is the patch's insertions +
> deletions: +9,065 / −357. The diff is test-heavy: 6,549 test lines added against 2,462
> production lines. Every new production module is represented at least in outline. What is not
> shown is mostly test code and the long `NotificationManager` / coordinator doc comments beyond
> the excerpts. **The complete diff is archived** at [`../diffs/code.diff`](../diffs/code.diff),
> mapped in [`../15-patch.md`](../15-patch.md).

### 5.1 The one `FocusCore` change, in full: `SessionStoring` gains `updateSessionTitle`, with no default

The engine clears `FocusSession.title` for every chained focus. That is part of the frozen contract:
no title crosses the API boundary for a chain. So AC-14's "carries the same intent forward" onto the
*record* needed one narrow port method. The notable decision is the *absence* of a default. For
four review rounds a `{}` default won witness selection over `SessionStore`'s actor-isolated
implementation, so every production title write was a no-op. The spy the tests used happened to
match the signature exactly and ran real code, so nothing noticed until round 4 (R4-F3). Every
changed line in `Packages/FocusCore/Sources`:

```diff
     /// Set or clear a pending-notice flag (ADR-0005). Corrected (review round 17, stage-2): this
-    /// said "one of the four" when `PendingNotice` had four cases; it has eight now, and a
-    /// conformer is not required to durably persist all of them — see `PendingNotice.isDurable`'s
-    /// own doc. A non-throwing return here is proof of durability ONLY for a notice where
-    /// `isDurable` is `true`; for the others, a conformer may legitimately no-op.
+    /// said "one of the four" when `PendingNotice` had four cases — a literal count that had
+    /// already gone stale once by round 3, S2-F8. Verify against `PendingNotice.allCases`/
+    /// `.isDurable`, never against a remembered count: a conformer is not required to durably
+    /// persist every case — see `PendingNotice.isDurable`'s own doc. A non-throwing return here is
+    /// proof of durability ONLY for a notice where `isDurable` is `true`; for the others, a
+    /// conformer may legitimately no-op.
     func setNoticePending(_ notice: PendingNotice, _ isPending: Bool) async throws

     /// The currently pending notices.
     func pendingNotices() async throws -> Set<PendingNotice>
+
+    /// Updates ONLY the `title` of an already-recorded session, identified by `id` — never its
+    /// `planned`/`actual`/`overtime`, and never inserts a row (a `sessionID` with no existing row
+    /// is a silent no-op). Added for session-flow's chained-intent persistence (review round 2,
+    /// R2-F3): `FocusSession.title` is cleared by the engine for every chained/auto-started focus
+    /// (`Transitions.swift`'s `openFocus`, an intentional part of the frozen engine contract — a
+    /// chain carries no title across the API boundary), so the app layer records the Engineer's
+    /// inherited intent onto the already-written row AFTER `recordCompletedFocus` lands, through
+    /// this one narrow, additional call — never by constructing a `FocusSession` with a title the
+    /// engine did not actually emit (that would violate `FocusSession.title`'s own "immutable for
+    /// the session's life" doc, AC-19) and never by writing through `SessionEnrichmentStoring`
+    /// (`SessionEnrichmentStore`'s own doc states enrichment writes must never touch
+    /// `StoredFocusSession`, specifically so a later re-reconcile can never clobber an attached
+    /// note, AC-13 — the same boundary would apply to a title write).
+    ///
+    /// **Every conformer must implement this explicitly, and this port must never carry a default
+    /// implementation of it** — see the note where the default used to live, below.
+    ///
+    /// Corrected (review round 5, R5-F2). This used to add "and the signature must match `async
+    /// throws` exactly… an `actor` whose version is sync `throws` does not witness the requirement".
+    /// That is **false**, and the shipping code disproves it: `FocusData`'s `SessionStore` is an
+    /// `actor` declaring this `throws` — synchronously — and it witnesses the requirement, compiles,
+    /// and is the live implementation (`SessionStoreUpdateTitleTests` executes it). Swift lets an
+    /// `async` requirement be witnessed by a synchronous member. The same is true of every other
+    /// member of that adapter and of `SettingsStore`.
+    ///
+    /// The real rule is the narrower one above: a protocol-extension default can win witness
+    /// selection over an actor-isolated synchronous member, so the danger is the *existence of a
+    /// default*, not the signature's shape. Stated precisely because the wrong version would send
+    /// the next conformer author "fixing" four adapters that are already correct.
+    func updateSessionTitle(_ title: String, for sessionID: UUID) async throws
 }

 public extension SessionStoring {
@@
     func recordCompletedFocus(_ session: FocusSession, advancingTo snapshot: Snapshot) async throws {
         try await recordCompletedFocus(session, advancingTo: snapshot, markingPending: nil)
     }
+
+    // NO default `updateSessionTitle` here, deliberately — and do not "restore" one for
+    // convenience (review round 4, R4-F3/R4-F14).
+    //
+    // There WAS one, a silent `{}`. Round 4's stage-2 pass flagged it as a fourth
+    // "reports success on a write that didn't happen" door and judged it unreachable in production
+    // because `SessionStore` implements the method. **It was not unreachable — it was the live
+    // behaviour.** The default extension won witness selection over `SessionStore`'s actor-isolated
+    // implementation, so every production title write went to `{}`.
+    //
+    // (Round 4 recorded the cause as a signature mismatch — that `SessionStore`'s synchronous
+    // `throws` could not witness an `async throws` requirement. Round 5 (R5-F2) showed that is not
+    // so: with the default gone, that exact signature witnesses the requirement and runs. The cause
+    // was the default's presence, full stop.) AC-14's "each chained focus carries the same intent forward" never
+    // persisted at all, and nothing noticed for four review rounds because every test of that path
+    // used `SpySessionStoring` — which happens to declare `async throws`, matching exactly, so the
+    // spy ran real code while the shipping adapter ran none. Measured by instrumenting the adapter:
+    // it never printed.
+    //
+    // Without a default, that mismatch is a compile error instead of a silent no-op. That is the
+    // whole point: this port's conformers are few and all in-repo, so the cost of an explicit
+    // implementation is one line, and the cost of a silent one was a broken acceptance criterion
+    // that survived four rounds of review.
 }
@@
     case historyUnavailable
+    /// session-flow (review F7): a note-attach, sound-mute, or recent-task-history write that could
+    /// not be made durable — distinct from `writeFailure` (the session-snapshot one) and
+    /// `settingsWriteFailure` (the rhythm one), so a broken enrichment write is never read as, and
+    /// never masks, either of those. Memory-only, same shape as the three settings-presets notices
+    /// above: `SessionEnrichmentStoring` has no notice column of its own.
+    case enrichmentWriteFailure
@@
     public var isDurable: Bool {
         switch self {
         case .restoreBanner, .unrestorableState, .damagedHistory, .writeFailure: return true
-        case .settingsWriteFailure, .corruptedSettings, .settingsUnreadable, .historyUnavailable: return false
+        case .settingsWriteFailure, .corruptedSettings, .settingsUnreadable, .historyUnavailable,
+             .enrichmentWriteFailure:
+            return false
         }
     }
```

(The `isDurable` doc comment's count wording, "four" → "five", also changed; see `code.diff`.)

### 5.2 `SchemaV3` and the enrichment port: a new module surface in `FocusData` (ADR-0002)

The whole port, and the one table whose shape carries AC-12 and AC-13. A note row's *existence*
means "resolved": `noteText == nil` is an explicit skip, and no row at all means "not yet asked".

```swift
/// Note/history/mute persistence — declared in `FocusData`, not `FocusCore/Ports/`, because
/// `TimerEngine` never consults note text, task-name history, or the sound-mute flag
/// (sad.md ADR-0002, ADR-0003). `SessionEnrichmentStore` implements this against `SchemaV3`'s
/// three new tables, sharing the app's one physical `ModelContainer`.
public protocol SessionEnrichmentStoring: Sendable {
    func attachNote(_ text: String?, to sessionID: UUID) async throws
    /// `true` once resolved — noted (non-nil text) or explicitly skipped (nil text); `false` when
    /// no row exists yet.
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool
    /// Most-recent-first, ≤20 entries.
    func recentTaskNames() async throws -> [String]
    /// Case-insensitively dedupes against an existing entry (bumping it to most-recent instead of
    /// duplicating it) and evicts the least-recently-used entry past 20.
    func recordTaskName(_ name: String) async throws
    func removeTaskName(_ name: String) async throws
    func loadSoundMuted() async throws -> Bool
    func saveSoundMuted(_ muted: Bool) async throws
}
```

```swift
/// The row's mere *existence* means "resolved" — `noteText == nil` with a row present means
/// "skipped"; no row at all means "not yet asked" (spec AC-12/AC-13). `id` equals the
/// `FocusSession.id` this note belongs to — borrowed identity, the same "shared id, no
/// `@Relationship`" pattern every existing table in this schema already uses.
@Model
public final class StoredSessionNote {
    @Attribute(.unique) public var id: UUID
    public var noteText: String?

    public init(id: UUID, noteText: String? = nil) {
        self.id = id
        self.noteText = noteText
    }
}
```

```swift
/// Purely additive — three wholly new `@Model` types, zero property changes to `StoredSettings`,
/// `StoredFocusSession`, or `StoredLiveSnapshot` — so the migration stage below is a `.lightweight`
/// stage, exactly like `SchemaV1 → SchemaV2`.
public enum SchemaV3: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(3, 0, 0) }
    public static var models: [any PersistentModel.Type] {
        [
            StoredLiveSnapshot.self, StoredFocusSession.self, StoredSettings.self,
            StoredSessionNote.self, StoredRecentTask.self, StoredNotificationSoundPreference.self,
        ]
    }
}
```

The adapter's AC-04 logic: case-insensitive dedup, and least-recently-used eviction past 20.

```swift
    public func recordTaskName(_ name: String) async throws {
        let context = ModelContext(container)
        let rows = try context.fetch(FetchDescriptor<StoredRecentTask>())
        let now = Date()

        if let existing = rows.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            existing.name = name
            existing.lastUsedAt = now
        } else {
            context.insert(StoredRecentTask(name: name, lastUsedAt: now))
            let remaining = rows.sorted { $0.lastUsedAt < $1.lastUsedAt }
            let overflow = (rows.count + 1) - Self.recentTaskHistoryCap
            if overflow > 0 {
                for stale in remaining.prefix(overflow) {
                    context.delete(stale)
                }
            }
        }
        try context.save()
    }
```

### 5.3 The dispatcher: write first, then fan out; never for a reconcile (ADR-0001, AC-07/AC-08/AC-14)

Inside `SessionPersistenceCoordinator.attach(to:)`, the task each write-owing transition chains
onto `pendingWrite`. The transition's store write lands first. Then the observers run, in
registration order. Then the two intent writes run, both captured at command time so a later
command cannot rewrite them.

```swift
            let previous = self.pendingWrite
            self.pendingWrite = Task { @MainActor [weak self] in
                await previous?.value
                guard let self else { return }
                let transitionWriteLanded = await self.performTransitionWrite(emitting: session)
                // Fan-out strictly AFTER the write above has landed (T7) — never before, and never
                // for a reconciled completion (this whole closure is skipped while
                // `isApplyingControlledReconcile`, so a restore/wake completion never reaches here;
                // AC-08). Fan-out is unconditional on the OUTCOME of the write — the popover/sound
                // observers react to the state change itself, not to whether it persisted — so
                // `transitionWriteLanded` is deliberately never consulted here, only below.
                self.fannedOutWriteGeneration = fanOutGeneration
                for observer in self.observers { observer(state, session, origin) }
                // R2-F8: routed through `performEnrichmentWrite` — the one enrichment write that
                // used to bypass the failure counter F7 introduced for the other three.
                if let name = manualIntentToRecord {
                    _ = await self.performEnrichmentWrite(.taskNameRecord) { try await self.enrichmentStore?.recordTaskName(name) }
                }
                // R2-F3: the chained session's own stored row still has `title == nil` at this
                // point (the engine clears it for every chain) — this is the one write that backs
                // AC-14's "carries the same intent forward" onto the RECORD, not just the display.
                // `session.id` is safe to force here: `inheritedIntentToRecord` is non-nil only when
                // `refresh()` also computed a genuine completion, which is exactly when `session` is
                // non-nil (both derive from the same `isGenuineCompletion` check).
                //
                // Gated on `transitionWriteLanded` (review round 3, R3-F8/S2-F1): attempting this
                // against a row `performTransitionWrite` never wrote is a silent no-op
                // (`SessionStore.updateSessionTitle`'s own doc), which used to lose AC-14's
                // persisted intent with nothing counted or shown for it.
                if let name = inheritedIntentToRecord, let session, transitionWriteLanded {
                    await self.performTitleWrite(name, for: session.id)
                }
            }
```

All four enrichment writes share one path. That path counts failures independently of the session
and settings counters, and refuses before writing to a non-durable store:

```swift
    private func performEnrichmentWrite(
        _ kind: EnrichmentWriteKind, _ operation: () async throws -> Void
    ) async -> EnrichmentWriteOutcome {
        guard enrichmentStore != nil else { return .saved }
        // S2-F2 (review round 3): a write against the in-memory fallback container "succeeds" from
        // the store's point of view but discards the write exactly as surely as a thrown error
        // would (`markStoreNotDurable()`'s doc), which used to report success for a note/mute/
        // history write that would not survive quit — F9/R2-F17's false-success shape through a
        // third door.
        //
        // Checked BEFORE the operation rather than after it (review round 4, R4-F12): running the
        // write first left the in-memory container genuinely mutated while reporting failure, so
        // `NotificationSoundSettingsModel.removeTaskName`'s follow-up `refresh()` showed the entry
        // gone right next to an "it didn't save" banner. `commitSettings` already gates before
        // acting; this now matches it.
        guard isStoreDurable else {
            failingEnrichmentWriteKinds.insert(kind)
            consecutiveEnrichmentWriteFailures += 1
            undurableNotices.insert(.enrichmentWriteFailure)
            offerNoticeCandidate(.enrichmentWriteFailure)
            return .storeNotDurable
        }
        do {
            try await operation()
            failingEnrichmentWriteKinds.remove(kind)
            // S2-F6: only once EVERY producer has recovered, not merely this one — see
            // `failingEnrichmentWriteKinds`'s own doc.
            if failingEnrichmentWriteKinds.isEmpty {
                consecutiveEnrichmentWriteFailures = 0
                undurableNotices.remove(.enrichmentWriteFailure)
                // R2-F11: mirrors `commitSettings`'s own re-check — without this, a successful retry
                // after a prior failure left the stale `.enrichmentWriteFailure` banner on screen until
                // the popover or Settings window happened to close and reopen, even though the write it
                // was warning about had just succeeded. Checked against BOTH fields: a failed write can
                // surface in either the popover (`pendingNotice`) or the Settings window
                // (`pendingSettingsNotice`, since R2-F10), depending on which surface issued it.
                if pendingNotice == .enrichmentWriteFailure || pendingSettingsNotice == .enrichmentWriteFailure {
                    await refreshPendingNotice()
                }
            }
            return .saved
        } catch {
            failingEnrichmentWriteKinds.insert(kind)
            consecutiveEnrichmentWriteFailures += 1
            undurableNotices.insert(.enrichmentWriteFailure)
            offerNoticeCandidate(.enrichmentWriteFailure)
            return .failed
        }
    }
```

### 5.4 `NotificationManager`: permission, delivery, and the stale-tap guard (AC-07/07b/09/10/11)

Permission is one-shot, marked spent *before* the `await` (R16-T1), and `.alert`-only, since the
app plays its own sound (F11):

```swift
    func requestPermissionIfNeeded() async {
        guard !hasRequestedPermission else { return }
        // Set BEFORE the request's `await`, never after it (review round 16, R16-T1). The request
        // stays open while the system prompt is unanswered, and a second manual focus start in that
        // time must find the one-shot already spent
        // (`secondManualStartDuringAHeldPermissionRequestDoesNotRequestAgain`).
        hasRequestedPermission = true
        // `.alert` only (review session-flow F11) — a delivered notification never carries its own
        // sound (AC-11: the app plays it itself, via `SoundPlayer`, independently of delivery), so
        // requesting `.sound` authorization surfaced an inert "Play sound for notifications" toggle
        // in System Settings that described a capability the app never uses.
        _ = try? await center.requestAuthorization(options: [.alert])
    }
```

Delivery re-reads authorization on every attempt, so a decline is never cached (AC-10):

```swift
    func handleLiveCompletion(resultingState: TimerState, generation: Int? = nil) async {
        // AC-10: fresh on EVERY attempt — never gated on `hasRequestedPermission` or any cached
        // status, so a permission granted later (via System Settings, outside the app) resumes
        // delivery on the very next completion with no app-side reset.
        guard await center.currentAuthorizationStatus() == .authorized else { return }
        guard var (request, isActionable) = Self.makeRequest(for: resultingState) else { return }
```

The state-to-copy map. Two cases carry AC-07b's "nothing left to start":

```swift
        switch state {
        case .overtime:
            content.title = "Focus complete"
            content.body = "Your planned focus time is up — still counting."
            content.categoryIdentifier = overtimeCategory
            isActionable = true
        case .awaitingNext(let next):
            switch next {
            case .shortBreak, .longBreak:
                content.title = "Focus complete"
                content.body = "Ready for a break."
                content.categoryIdentifier = awaitingBreakCategory
            case .focus:
                content.title = "Break complete"
                content.body = "Ready for the next focus."
                content.categoryIdentifier = awaitingFocusCategory
            }
            isActionable = true
        case .focus:
            // AC-07b: auto-start already chained straight into the next focus.
            content.title = "Break complete"
            content.body = "The next focus has already started."
            content.categoryIdentifier = informationalCategory
            isActionable = false
        case .breakRunning:
            // AC-07b: auto-start already chained straight into the break.
            content.title = "Focus complete"
            content.body = "Your break has already started."
            content.categoryIdentifier = informationalCategory
            isActionable = false
        default:
            return nil
        }
```

The tap guard went through three review rounds. A matching id was not enough: in the gap between a
later transition and its fan-out, the old id still matched, and "Start Break" on notification A
started B's break (R11-F5).

```swift
    func handleTappedAction(notificationID: String, actionIdentifier: String) {
        guard notificationID == currentActionableNotificationID,
              newestStartedObservationGeneration == currentObservationGeneration,
              transitionFanOut?.hasTransitionAwaitingFanOut != true
        else { return }
        currentActionableNotificationID = nil
        switch actionIdentifier {
        case Self.startNextActionIdentifier: controller?.startNext()
        case Self.finishOvertimeActionIdentifier: controller?.finishOvertime()
        case Self.convertToBreakActionIdentifier: controller?.convertToBreak()
        default: break
        }
    }
```

### 5.5 `SoundPlayer`: timer-origin only, decided synchronously (AC-11)

```swift
    nonisolated static func soundToPlay(for state: TimerState, origin: SessionController.StateChangeOrigin) -> SystemSound? {
        guard origin == .timer else { return nil }
        return completionSound(for: state)
    }
```

```swift
    private func playIfNotMuted(_ sound: SystemSound) async {
        let muted = (try? await enrichmentStore.loadSoundMuted()) ?? false
        guard !muted else { return }
        player.play(sound)
    }
```

A failed mute read plays the sound: the store's failure is surfaced by its own banner, and a
completion is never silently swallowed.

### 5.6 Intent inheritance without touching the engine (AC-04/AC-14)

The tail of `SessionController.refresh()`. It decides which of the two intent writes, if any, a
transition owes. A focus ended early (`actual < planned`) owes neither: it leaves "no trace …
regardless of what was typed" (F4).

```swift
        let isGenuineCompletion = session.map { $0.actual >= $0.planned } ?? false
        manualIntentToRecord = (isGenuineCompletion && completingFocusWasManualStart) ? inheritedIntent : nil
        inheritedIntentToRecord = (isGenuineCompletion && !completingFocusWasManualStart) ? inheritedIntent : nil
```

### 5.7 The post-session note: the user-facing surface (AC-12)

The whole prompt view. It lives inside the already-open popover and never activates a window:

```swift
struct NotePromptView: View {
    let session: FocusSession
    let onSubmit: (String) -> Void
    let onSkip: () -> Void

    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Add a note for \"\(session.title ?? "your last focus")\"?")
                .font(.callout)
            TextField("What did you work on?", text: $text)
                .textFieldStyle(.roundedBorder)
                .onChange(of: text) { _, newValue in
                    if newValue.count > NotePromptModel.maxNoteLength {
                        text = String(newValue.prefix(NotePromptModel.maxNoteLength))
                    }
                }
            HStack {
                Spacer()
                Button("Skip", action: onSkip)
                    .buttonStyle(.borderless)
                Button("Save") { onSubmit(text) }
                    .buttonStyle(.borderedProminent)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
        .padding([.horizontal, .top], 12)
    }
}
```

`refresh()` picks the oldest unresolved focus *after the upgrade boundary* (R2-F2). Without that
boundary, the first popover after upgrading would queue one prompt per session in the Engineer's
whole history:

```swift
    func refresh() async {
        await establishBoundaryIfNeeded()
        guard let history = try? await sessionStore.loadHistory() else {
            pendingSession = nil
            return
        }
        for session in boundedEligibleSessions(from: history.sessions) {
            // Locally-resolved sessions never come back this launch — see `locallyResolved`'s doc
            // (round 4, R4-F2). Checked before the store round-trip: on a non-durable store the
            // stored answer is exactly the "still unresolved" that would re-offer the prompt.
            if locallyResolved.contains(session.id) { continue }
            let resolved = (try? await enrichmentStore.noteResolutionStatus(for: session.id)) ?? true
            if !resolved {
                pendingSession = session
                return
            }
        }
        pendingSession = nil
    }
```

This loop does one actor round-trip per history session on every popover open. That is the open
debt R2-F16 (§11).

### 5.8 Autocomplete and the reload-id gate (AC-03/AC-05, review rounds 19–21)

The last defect this feature closed. The popover's hosted content outlives each open, so names
loaded at an earlier open (possibly one just removed in Settings) could be suggested again. The fix
has three parts:
- reload on every open, keyed by a counter the pre-open hook bumps (R19-S1);
- show suggestions only when they were loaded *for this open* (R20-S1);
- let a cancelled load write nothing (R20-T2).

Whether SwiftUI really re-runs `.task(id:)` inside a reopened `NSPopover` could not be shown in any
test window. It was run by hand against the real app in round 21 (§8).

```swift
    var suggestions: [String] {
        let query = title.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return [] }
        let lowercasedQuery = query.lowercased()
        return Array(recentTaskNames.filter { $0.lowercased().hasPrefix(lowercasedQuery) }.prefix(5))
    }
```

```swift
    func loadRecentTaskNames(from store: any SessionEnrichmentStoring, forReloadID reloadID: Int) async {
        let names = (try? await store.recentTaskNames()) ?? []
        guard !Task.isCancelled else { return }
        recentTaskNames = names
        loadedForReloadID = reloadID
    }
```

In `FocusPickerView.body`:

```swift
            // Only names loaded for THIS open (review round 20, R20-S1): the reload below is an async
            // store read, and the popover shows straight after the pre-open hook bumps the id, so
            // without this the previous open's names — possibly one just removed in Settings (AC-05)
            // — rendered until the read landed. Until it does, nothing is offered.
            if model.loadedForReloadID == namesReloadID, !model.suggestions.isEmpty {
                SuggestionListView(names: model.suggestions, onSelect: model.selectSuggestion)
            }
```

```swift
        .task(id: namesReloadID) { await model.loadRecentTaskNames(from: enrichmentStore, forReloadID: namesReloadID) }
```

### 5.9 The Settings surface: "Notifications & Sound" (AC-05/AC-10/AC-11)

```swift
struct NotificationSoundSectionView: View {
    let model: NotificationSoundSettingsModel

    static let heading = "Notifications & Sound"
    static let muteToggleLabel = "Mute completion sound"

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Self.heading)
                .font(.subheadline)

            Toggle(Self.muteToggleLabel, isOn: muteBinding)

            if model.isNotificationPermissionDeclined {
                Text(NotificationSoundSettingsModel.declinedPermissionGuidance)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
```

```swift
    static let declinedPermissionGuidance = "Notifications are off. Enable them in System Settings › Notifications › FocusBar."
```

`RecentTaskHistoryView` lists the history with a per-row `×`. Its tooltip names the entry the
button will remove:

```swift
    static func removeButtonTooltip(for name: String) -> String {
        "Remove “\(name)” from recent tasks"
    }
```

### 5.10 What turned it on: the composition root, and a hardened gate

`AppComposition.wireNotificationAndSound`: installing the delegate here was itself a review finding.
Before F3, no production code ever assigned it, so a tapped action could never reach the app,
however correct `handleTappedAction` was.

```swift
        let notifier = NotificationManager(center: notificationCenter)
        notifier.controller = controller
        // review session-flow F3: without this, `NotificationManager`'s `UNUserNotificationCenterDelegate`
        // conformance was never installed anywhere — a tapped notification action could never reach
        // the app in production, however correct `handleTappedAction` itself was.
        notificationCenter.setDelegate(notifier)
        // review round 11, R11-F5: without this, a tap landing while a later transition's write is
        // still in flight matches the old token and dispatches against the new state. Review round
        // 12, R12-F8: nor is a completion delivered in that window downgraded — it ships live
        // buttons, and its tap too dispatches against the new state. Both sides read this one
        // property, so without it neither sees the pending write (corrected, review round 14,
        // R14-T1: this said the tap would reject those buttons).
        notifier.transitionFanOut = coordinator
        let sound = SoundPlayer(player: soundPlayer, enrichmentStore: enrichmentStore)
        coordinator.addObserver(notifier.observe)
        coordinator.addObserver(sound.observe)
        return NotificationAndSound(notifier: notifier, sound: sound)
```

The build change: `make test-app` now fails a run whose test host crashed and was restarted.
`xcodebuild` alone reported such a run as passed, with the crashed case simply missing (R18-G1).
This patch also adds `scripts/check-test-run.sh` itself, since the gate calls it.

```diff
+APP_TEST_RESULTS := .build/app-tests.xcresult
+
 test-app:
 	xcodegen generate
+	rm -rf $(APP_TEST_RESULTS)
 	set -o pipefail; xcodebuild test \
 	  -project FocusBar.xcodeproj -scheme FocusBar \
-	  -destination 'platform=macOS' -parallel-testing-enabled NO -quiet
+	  -destination 'platform=macOS' -parallel-testing-enabled NO -quiet \
+	  -resultBundlePath $(APP_TEST_RESULTS)
+	scripts/check-test-run.sh $(APP_TEST_RESULTS)
```

### 5.11 A real test: the note survives a re-reconcile (AC-13)

```swift
/// T3 (AC-13): a note attached to a completed focus survives a later `reconcile()` that
/// re-records the SAME `FocusSession` — the note lives in a distinct table (`StoredSessionNote`),
/// written by a distinct path from `SessionStore.recordCompletedFocus`'s own upsert, so re-recording
/// the session row can never clobber an already-attached note.
@Suite("SessionEnrichmentStore + SessionStore — note survives re-reconcile")
struct SessionEnrichmentReconcileTests {

    @Test("a note attached after completion survives the same session being recorded again")
    func noteSurvivesReReconcile() async throws {
        let container = try makeTestStoreContainer()
        let sessionStore = SessionStore(container: container)
        let enrichmentStore = SessionEnrichmentStore(container: container)

        let session = makeFocusSession()
        let snapshot = makeSnapshot()
        try await sessionStore.recordCompletedFocus(session, advancingTo: snapshot, markingPending: nil)

        try await enrichmentStore.attachNote("wrote the report", to: session.id)

        // Reconcile re-records the identical FocusSession (e.g. a crash replay).
        try await sessionStore.recordCompletedFocus(session, advancingTo: snapshot, markingPending: nil)

        #expect(try await enrichmentStore.noteResolutionStatus(for: session.id) == true)
        let context = ModelContext(container)
        let id = session.id
        let notes = try context.fetch(FetchDescriptor<StoredSessionNote>(predicate: #Predicate { $0.id == id }))
        #expect(notes.count == 1)
        #expect(notes.first?.noteText == "wrote the report")
    }
}
```

---

## 6. Testing / QA

- **Counts (at `cde09a1`, re-run fresh for this report):** FocusCore **89** tests / 16 suites
  (unchanged in number; `SessionStoringTests` was edited for the new port member and notice case),
  FocusData **63** / 12 (+23 over the previous part's 40), app bundle **515 tests / 610 cases**
  (+164 over 351; parameterised tests expand to cases). **+187 tests** in all.
- **Test code:** +6,549 / −236 lines across 39 test files, 19 of them new. The largest are
  `SessionFlowIntegrationTests.swift` (827), `CompositionPersistenceTests.swift` (+787 changed),
  `NotificationManagerStalenessTests.swift` (676) and `SessionPersistenceCoordinatorTests.swift`
  (+466). Production code is +2,462 / −120 across 22 files.
- **Levels:**
  - unit: suggestion filter, observation plans, sound mapping, the port;
  - integration against real on-disk SwiftData containers: `SchemaV3`, the enrichment adapter,
    the AC-13 re-reconcile;
  - app-level integration through the real composition root: live vs reconciled, stale taps,
    degraded permission, one shared physical container;
  - hosted-view render tests: the suggestion list and the note prompt inside a hosted popover.
- **Mutation testing** was part of the review from round 7 onward. Round 21 alone ran 26 mutants and
  6 probes. §7 has the outcomes.
- **Gate command:** `make vet && make test`, packages *and* the app bundle. Since this part the
  gate also runs `scripts/check-test-run.sh` (no test-host restart). Result at `cde09a1`: exit 0,
  `check-test-run: no test-host restart`.

**Measured NFRs (spec §6):**

| Aspect | Target | Measured (this session unless stated) |
|---|---|---|
| Recent-task history write (`recordTaskName`, full 20-entry history, on-disk) | ≤ 50 ms p95 | **0.70 ms** p95 (p50 0.52 ms) |
| Note-attach write (200-char note, on-disk) | ≤ 50 ms p95 | **0.41 ms** p95 (p50 0.25 ms) |
| Autocomplete, keystroke to offered list (store read + filter, full history) | ≤ 50 ms p95 | **0.27 ms** p95 (p50 0.24 ms), real on-disk store at a full 20-entry history; the filter step alone is 0.003 ms |
| Live-completion notification delivery | within the ≤1 s tick cadence | **unmeasured**: every delivery test asserts only that a request was added after an untimed wait; the host-loop test with an injected `Clock` was never built (spec §6, review round 3 T-F10) |
| Per-session on-disk footprint, session + 200-char note | ≤ 2 KB retained `.sqlite` | **806 B** retained (1,993 B including the transient journal, which the budget excludes by definition: spec §6 note, R5-F11) |
| Existing budgets, re-measured in the same run | ≤ 50 ms | `SessionStore.recordCompletedFocus` 0.79 ms p95; `SettingsStore.saveSettings` 0.56 ms; `loadSettings` 0.10 ms |

---

## 7. Independent review — 21 rounds

Each round ran three independent, clean-context reviewers in parallel:
1. stage 1: AC traceability, clause by clause from round 19;
2. stage 2: quality, concurrency and doc honesty;
3. from round 7, test adequacy by execution, mutating the code and requiring the new tests to go
   RED.

**Rounds 1–20 returned CHANGES REQUESTED. Round 21 returned PASS.** Rounds 13–17 requested changes
on stage 2 only, with every AC already traced.

**Substantive defects found (a representative sample):**

| # | What it was |
|---|---|
| **F1** (round 1) | **Autocomplete was dead in the shipped app.** The enrichment store reached `PopoverView` but was never passed on, so typing showed nothing. The model's tests passed, and nothing joined model to view |
| **F3** (round 1) | **No notification tap could ever reach the app.** The `UNUserNotificationCenterDelegate` conformance was never installed. Every AC-07/AC-09 test called `handleTappedAction` directly |
| **F4** (round 1) | A focus *ended early* still recorded its typed name into history, violating AC-04's "leaves no trace". Fixed by `isGenuineCompletion` (§5.6) |
| **R2-F2** | The first popover after upgrading would have queued a note prompt for every historical session. Fixed by the upgrade boundary. Rounds 3–4 then found the boundary itself swallowing the AC-08 reconciled session, until it moved before `restore()` |
| **R4-F3** | **AC-14's persisted intent was a no-op in production for four rounds.** A `{}` protocol default beat `SessionStore`'s real implementation at witness selection; the test spy happened not to hit it. The default was removed, so the mismatch is now a compile error (§5.1) |
| **R5-F2 / R6-F9 / R6-F10** | Fixes to false doc comments introduced *new* false claims in the same paragraphs, three rounds running. This is the source of the CLAUDE.md rule "a fix commit re-reads every comment inside the symbol it touches" |
| **R11-F5 → R12-F8 → R15-S1** | A stale tap during an in-flight store write dispatched against the *new* state: A's "Start Break" started B's break. Closed across three rounds by the fan-out-generation gap (§5.4) |
| **R18-G1** | **A hole in the gate itself.** A crashing test case made `xcodebuild` restart the host and still exit 0, with the case missing (601 of 602). Fixed by `scripts/check-test-run.sh` (§5.10) |
| **R19-S1 → R20-S1 → R21-S1** | A name removed in Settings could still be suggested after reopening the popover (AC-05). Fixed with the reload-id gate. The one SwiftUI behaviour no test could show was closed by a real-app run (§8) |

**Why 21 rounds.** Two patterns dominate, and both are about the gap between "tested" and "wired":

1. **A correct unit behind a missing wire.** F1, F3 and R4-F3 share one shape: the component was
   right and exhaustively tested, and production never reached it. Each was invisible to tests that
   called the component directly. The durable fix each time was structural rather than another
   assertion: a required parameter, no default, or a test that goes through the composition root.
2. **Concurrency seams found one gap at a time.** The stale-tap guard, the permission one-shot and
   the note boundary were each correct for the interleaving the previous round named, and wrong for
   the next one. Executed mutants, rather than read-throughs, are what finally converged them.
   Rounds 13–17 were stage-2-only for this reason.

The review record for every round is in `docs/features/session-flow/_review/`.

---

## 8. Verification — it actually runs

**Run against the real app** (signed, sandboxed `make run` build, the Engineer's real store, by hand
by Andrii R):

- **2026-09-27, build of `cde09a1`**, 1-minute focus, auto-start off:
  - **AC-07 + AC-11:** at the planned end, a notification arrived with the state-matched action
    and exactly one sound played. Tapping the action did what the popover button does.
  - **AC-12:** the next popover open showed a note prompt for the completed focus. After Save and
    a reopen, it did not return.
  - **AC-11, mute:** with *Mute completion sound* on, the next completion delivered the
    notification with no sound.
- **2026-09-27, build of `47c8f66` (review round 21, R21-S1):**
  - **AC-03:** a completed titled focus ("client x") was suggested for "cl", and still offered after
    one reopen and after a second.
  - **AC-05:** after removing it in Settings and reopening, it was not suggested at any point and
    did not return.
  - This is what showed that `.task(id:)` does re-run in the real `NSPopover`. "At any point" was
    judged by eye; frame-level timing is unmeasured.

**Covered by tests only (not run by hand):**
- **AC-07b** (informational after auto-start);
- **AC-08** (reconciled completion: silent but recorded);
- **AC-09** (stale tap);
- **AC-10's** first-start permission prompt, which was not confirmed in the run above (permission
  may already have been granted), and its declined path;
- **AC-13** (re-reconcile);
- **AC-14 / AC-15** (chain inheritance);
- **AC-06** (container residency), backed by `enrichmentStoreSharesOnePhysicalContainer` reading the
  value back from disk.

**Deferred (honest).**
- **Sleep/wake and relaunch scenarios (AC-08) were not reproduced by hand.** They need a real
  sleep or a quit mid-segment, timed across a boundary. That is feasible, but it was not done in
  this pass.
- **No UI automation drove the popover or Settings window.** Every real-app observation above was
  made by a person. The on-screen click-through and VoiceOver pass carried since earlier parts is
  therefore *partially* addressed (a human used both surfaces for these flows) but not cleared (§11).
- **Tests that exist but cannot reach everything:**
  - The notification-center delegate method bodies run in no test, because
    `UNNotificationResponse` has no public initializer (R10-F1).
  - No test presses the focus picker's rendered start buttons (R9-F9).
  - No test clicks the note prompt's Save button.

  All three are accepted debt in `sad.md` §11. The real-app run above exercised the delegate path
  (a tap worked) and the Save button, which is evidence for this build but not a regression guard.

---

## 9. Release status — **merged and tagged**

| Step | State |
|---|---|
| Implementation | ✅ complete: 16 `SDD-Task` commits (T1–T16) of 113 on `sdd/session-flow` |
| Review | ✅ PASS at round 21 (`_review/review-2026-09-27-round21.md`) |
| Gate (`make vet && make test`) | ✅ exit 0 at `cde09a1`, re-run fresh for this report; ✅ the patch chain `verify-report-series` (part1 → part8, every gate) → `patch-series: PASS` (part8 applied after part7; its `make test` ran green on the applied tree, no test-host restart) |
| Changelog | ✅ `docs/features/session-flow/changelog.md` + root `CHANGELOG.md` `[v0.4.0]` |
| PR | ✅ **PR #6**, `andrewruban/sdd/session-flow` → `main` |
| Merge to `main` | ✅ done: `52f8a8b`, 2026-09-27, merged by Andrii R |
| Tag `v0.4.0` | ✅ annotated tag on `c0d3a67` (main after PR #7), pushed 2026-09-27. Cut **without** the spec §7 dogfood window: the owner's decision; the KPIs are now checked after release (§11) |

- **Migration:** `SchemaV2` → `SchemaV3` is one additive `.lightweight` stage in
  `SessionSchemaMigrationPlan`, adding `StoredSessionNote`, `StoredRecentTask` and
  `StoredNotificationSoundPreference`. It runs automatically on first launch after upgrade and
  touches no existing row. The upgrade-time budget was **not re-measured** for this stage. The
  previous part measured `SchemaV1 → V2` at 123 ms @ 1,000 records.
- **Rollback:** SwiftData cannot downgrade a store. Before any user runs a `SchemaV3` build,
  reverting is clean. After that, a build whose plan stops at `SchemaV2` **fails to open** the store,
  so a pull-back must keep `SchemaV3` in the plan and leave the three tables unread
  (`migrations/01_add_sessionenrichment.down.md`).
- **About this part's commit:** `684b9ae` is a squash of the feature's source, made for this report
  because the feature branch's own `HEAD` is a docs commit. It is based on `37030c0`, the state the
  preceding parts reconstruct. Two differences from `sdd/session-flow`, both outside the product:
  - it omits `main`'s three report-tooling `Makefile` commits, which were never delivered as parts;
  - it omits the `.github/workflows/ci.yml` wiring of the same crash-restart check, because the
    sequence has never carried `ci.yml`.

  Every other source path is byte-identical to `sdd/session-flow` at `cde09a1`. The PR ships the
  branch, not this commit.

---

## 10. Evidence index

| Item | Value |
|------|-------|
| Milestone | `v0.4.0`: Session flow (**merged via PR #6 at `52f8a8b`, tagged at `c0d3a67`**, §9) |
| Feature branch | `sdd/session-flow` at `cde09a1`: 113 commits over `main` (`a5f5608`), 16 `SDD-Task` trailers |
| This part's commit | `684b9ae` (squash, base `37030c0`), 63 files, +9,065 / −357 |
| **Archived patch** | [`../patches/part8.patch`](../patches/part8.patch) · [`../diffs/code.diff`](../diffs/code.diff) (App, Packages, project.yml, Makefile: 11,293 lines) · [`../15-patch.md`](../15-patch.md) |
| New schema version | `SchemaV3` (`FocusData`): 3 entities, 77 LOC; adapter `SessionEnrichmentStore` 105 LOC; port 20 LOC |
| Core change | `SessionStoring.updateSessionTitle` + `PendingNotice.enrichmentWriteFailure` (+75 / −11, §5.1); engine untouched |
| App additions | `Notifications/NotificationManager` (484), `Popover/NotePromptModel` (288), `Sound/SoundPlayer` (99), `Settings/NotificationSoundSettingsModel` (69), `RecentTaskHistoryView` (47), `NotePromptView` (39), `NotificationSoundSectionView` (32), `PopoverOpenSignal` (20); coordinator +394 / −18; composition root +318 / −53 |
| Tests | 667 total (89 / 63 / 515; 610 app cases), +187 this part; test code +6,549 / −236 |
| ADRs | 3 Accepted (`docs/features/session-flow/adr/`) |
| Review records | 21 rounds (`docs/features/session-flow/_review/`), PASS at round 21 |
| Real-app runs | §8: 2026-09-27 at `cde09a1` (AC-07, AC-11, AC-12) and at `47c8f66` (AC-03, AC-05) |
| SDD artifacts | `docs/features/session-flow/`: spec, sad, 3 ADRs, data-model, staged migration, API sync report, tasks, changelog; user guide `docs/user-guide/notifications.md`; `docs/troubleshooting/notifications.md` |
| Gate | `make vet && make test` → exit 0; `check-test-run: no test-host restart` |

---

## 11. Known issues & what's next

**Owed from this part** (spec §8 / `sad.md` §11, owner Andrii R):

- **Notification delivery latency is unmeasured** (spec §6). The row's own measurement, a host-loop
  test with an injected `Clock` driving the tick boundary, was never built.
- **R2-F16: `NotePromptModel.refresh()` is unbounded.** It does a full-history fetch plus one actor
  round-trip per session on every popover open (§5.7). It is not an AC violation today, but it
  grows with use. Default fix: a bulk "first N unresolved ids" query.
- **Three untestable seams, accepted:**
  - the notification delegate method bodies (R10-F1);
  - the focus picker's rendered start buttons (R9-F9);
  - the note prompt's Save click.

  Each has its exit condition in `sad.md` §11.
- **⌘Q during an in-flight `attachNote` can lose that note.** `flushBeforeExit()` does not await
  enrichment writes (`SessionPersistenceCoordinator.pendingWrite`'s doc). The prompt is re-offered
  next launch, but this is the one place spec §7's zero note-loss KPI is not structurally guaranteed.
- **A failed automatic `recordTaskName` pins the enrichment banner** until dismissed or relaunched.
  Nothing retries it. This is intended, since something really is unsaved, but it is recorded.
- **Spec §7 KPIs needed a 14-day dogfood window before ship.** They cover missed notifications,
  intent adoption ≥50%, note loss and stale misfires. **That window has not run**, and `v0.4.0` was
  tagged without it. The KPIs are now owed as a post-release check.
- **Real-app coverage gaps:** AC-08's sleep/wake and relaunch path and AC-10's permission prompt
  were not reproduced by hand (§8).

**Carried forward from earlier parts (`reports/part3/` §11, `reports/part2/` §11), still open:**

- **The on-screen click-through and VoiceOver pass.** It has been owed since Part 1. This part is
  the first where a person drove the popover and Settings window for specific flows (§8). No
  systematic click-through or VoiceOver pass has run, so it is **still open, and overdue across
  every part so far**.
- **No code-level timeout on the store open.** It is synchronous and unbounded. A `SchemaV2 → V3`
  migration that overruns has no bound, and its duration was not measured in this part.
- **The app-bundle wall-clock benchmarks are not isolated from cross-suite interleaving** (R8-3).
- **AC-12 (settings-presets) residency test residuals** (round 15): three named gaps, unchanged.
- **Settings-window first paint and the accessibility pass are unmeasured.**
- **The `v0.2.0` dogfood KPI is unmet.** Tags `v0.2.0` and `v0.3.0` do not exist either: only
  `v0.1.0` and `v0.4.0` are tagged.
- **`session-persistence` spec §8 open questions** (F18, F19, F20/F63, F161): still open.
- **Two FocusBar instances at once remains undefined** (spec §3 non-goal).

Not re-verified item by item in this pass: the carried code-level debts above are restated from
`reports/part3/` §11. Nothing in this part's diff touches them, except where noted.
