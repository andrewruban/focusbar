import Foundation
import Observation
import FocusCore
import FocusData

/// The **only** path to EITHER durable store — `SessionStoring` and, since T6, `SettingsStoring`
/// too (ADR-0004, sad.md §5; widened review round 8, R8-18, which found this doc still scoped to
/// one store after the other was added — `commitSettings`'s own doc already stated the wider
/// truth) — every write, whether triggered by a transition, restore, wake, exit, or a settings
/// commit, goes through this type. That is not tidiness: it is the component that counts
/// *consecutive* write failures for AC-10, independently for each store, so a write that bypassed
/// it would be a failure nothing counts.
@MainActor
@Observable
final class SessionPersistenceCoordinator {

    private let store: any SessionStoring
    /// The settings adapter (T6, sad.md §4 point 3: "the coordinator gains a settings write path
    /// and a **separate** consecutive-failure counter from the session one"). Optional with a
    /// `nil` default so every existing `SessionPersistenceCoordinator(store:)` call site — the
    /// session-persistence suite has dozens — keeps compiling unchanged; the composition root
    /// (T14) is the only production caller that supplies a real one.
    private let settingsStore: (any SettingsStoring)?
    /// Note/history adapter (T2, ADR-0002). Optional with a `nil` default for the same reason
    /// `settingsStore` is — existing `SessionPersistenceCoordinator(store:)` call sites keep
    /// compiling unchanged; the composition root (T14) supplies a real one.
    private let enrichmentStore: (any SessionEnrichmentStoring)?
    /// The worklog adapter (today-worklog T7, ADR-0002/ADR-0004): the day read and the
    /// overtime-as-focus preference. Optional with a `nil` default for the same reason the two
    /// above are — but unlike them a missing store is never a silent success on the READ side:
    /// `readWorklogDay` answers `.failed`, because an empty day and "nothing to read from" must
    /// not look alike (spec AC-12). `AppComposition.makePersistence` requires it, so production
    /// cannot drop it by omission.
    private let worklogStore: (any WorklogStoring)?
    /// The reset port (app-chrome-settings ADR-0002): counts what a reset would remove and removes
    /// every stored kind in one transaction. Optional with a `nil` default for the same reason the
    /// stores above are — the dozens of existing `SessionPersistenceCoordinator(store:)` call sites
    /// keep compiling — but, like the worklog read, a missing port is never a silent success:
    /// `localDataCounts()` and `removeAllLocalData()` throw without one. `AppComposition.makePersistence`
    /// requires it, so production cannot drop it by omission. Only this coordinator may hold a
    /// conformer (the port's own doc); `LocalDataReset` reaches it through the two methods here.
    private let localDataResetter: (any LocalDataResetting)?
    /// Stamps `lastUnsavedCompletionAt`. The coordinator had no clock before today-worklog; it is
    /// used for that one stamp and nothing else, so the default is harmless to every test that
    /// does not ask about an unsaved completion. `AppComposition.makePersistence` requires it and
    /// production passes the same clock the engine runs on.
    private let clock: any Clock

    /// Secondary observers registered via `addObserver(_:)` (ADR-0001) — `NotificationManager` and
    /// `SoundPlayer` (T14), each forwarded the SAME transition, in registration order, strictly
    /// AFTER `performTransitionWrite` has landed. An array, not a single closure slot: registering a
    /// second observer APPENDS, it never displaces the first (T8's regression net pins exactly
    /// this). `@ObservationIgnored` — no view reads it; see `lastCase`'s doc below for the rule.
    @ObservationIgnored
    private var observers: [(TimerState, FocusSession?, SessionController.StateChangeOrigin) -> Void] = []
    /// `@ObservationIgnored` — no view reads it; see `lastCase`'s doc below for the rule (round 13,
    /// F145: three rounds running had closed an enumerated list instead of this rule, leaving
    /// properties like this one behind).
    @ObservationIgnored
    private weak var controller: SessionController?

    /// The notice currently shown in the popover, or `nil`. Only one at a time — if several are
    /// pending (spec AC-01/05/05b/10 can co-occur), a fixed priority order picks which one shows;
    /// dismissing it re-queries so the next pending kind, if any, takes its place.
    private(set) var pendingNotice: PendingNotice?

    /// The order a notice is shown in when more than one is pending — most urgent first.
    /// `.settingsWriteFailure` ranks above `.historyUnavailable` (review round 3, H6): the two are
    /// unrelated failures (a settings commit vs. the history store's own launch open/migration),
    /// and `.historyUnavailable` sat first only because it is set at launch — with the old order, a
    /// settings write that failed *after* an undismissed launch-time history notice never surfaced
    /// at all, which is exactly the "must never... mask one" AC-10 forbids, just from an unrelated
    /// notice instead of `writeFailure`'s own session-loss warning. It stays below
    /// `.unrestorableState`/`.writeFailure` (genuine session-loss) — that relationship is untouched.
    private static let noticePriority: [PendingNotice] = [.unrestorableState, .writeFailure, .settingsWriteFailure, .enrichmentWriteFailure, .historyUnavailable, .corruptedSettings, .settingsUnreadable, .damagedHistory, .restoreBanner]

    /// The settings-scoped notice shown in the SETTINGS WINDOW, computed and ranked independently
    /// of `pendingNotice` above (review round 5, NEW-1b). `pendingNotice` picks ONE notice across
    /// every kind by a single global ranking — a session-level notice (e.g. `.unrestorableState`)
    /// can legitimately outrank a settings write failure there, which is correct for the POPOVER
    /// (only one notice fits) but wrong for the settings window: filtering that single globally-
    /// ranked value to "is it settings-related" then finds nothing to show whenever a higher-ranked
    /// session notice is already pending, silently hiding a genuine settings write failure — AC-10's
    /// "tells the Engineer plainly" violated by the exact write it exists to report. This field
    /// answers a narrower question — "which settings notice, if any, is pending" — entirely
    /// independent of whatever session-level notice is also pending.
    private(set) var pendingSettingsNotice: PendingNotice?

    /// The order `pendingSettingsNotice` is picked in when more than one settings notice is
    /// pending — a subsequence of `noticePriority` above. `.enrichmentWriteFailure` joined this
    /// list in review round 2 (R2-F10): two of its three producers — the mute toggle and the
    /// recent-task removal control — are Settings-window-only surfaces (`NotificationSoundSectionView`,
    /// `RecentTaskHistoryView`), so before this a failed write there showed a banner nowhere the
    /// Engineer was actually looking — `pendingNotice` (the popover) is not visible while the
    /// Settings window is open. Ranked last: unlike the three genuine settings kinds, an enrichment
    /// failure is not itself a threat to the RHYTHM, so it should not outrank one that is.
    private static let settingsNoticePriority: [PendingNotice] = [
        .settingsWriteFailure, .corruptedSettings, .settingsUnreadable, .enrichmentWriteFailure,
    ]

    /// The last state *case* observed — compared by case, never by payload, since
    /// `.focus(remaining:)` changes its associated value every tick with no case change owed.
    /// `@ObservationIgnored`: written on every state change including same-case ticks — i.e. once
    /// per second while counting, more registrar traffic than `onDrainBegan` below — and no view
    /// reads it either. **The rule this type follows, stated once so it never needs recounting:**
    /// every **mutable** stored property is `@ObservationIgnored` unless a view reads it directly —
    /// `let` properties (e.g. `store` above) are never instrumented by `@Observable` and need no
    /// annotation. In this type the view-read `var`s are `pendingNotice` (the popover's seam) and
    /// `pendingSettingsNotice` (the settings window's seam, review round 5, NEW-1b); in
    /// `SessionController` it is `state`. Three rounds in a row (11 F132, 12 F135, 13 F145) each
    /// closed a specific enumerated list of properties without re-deriving it from this rule, so the
    /// list itself kept going stale as new properties were added (round 14, F151; round 6, RD6-3 —
    /// this list itself went stale again the moment `pendingSettingsNotice` was added). Verify
    /// against the rule, not against a count.
    @ObservationIgnored
    private var lastCase: TimerStateCase?

    /// Consecutive failed writes across **every** write path (transition, restore, wake, exit) —
    /// the AC-10 counter. Reset to zero on any success.
    /// `@ObservationIgnored` — no view reads it; see `lastCase`'s doc above for the rule.
    @ObservationIgnored
    private(set) var consecutiveFailures = 0

    /// The most recent snapshot handed to the store, **whether or not that write landed**.
    ///
    /// Wake realignment must reconcile a snapshot whose `capturedAt` predates the sleep — that
    /// anchor is what turns wall-clock elapsed into the advanced state (AC-02), and it is why wake
    /// cannot simply reconcile `controller.snapshot()`, which stamps `capturedAt = now` and would
    /// compute zero elapsed. Normally the stored row *is* that anchor. But writes are best-effort,
    /// so while they are failing the stored row lags the engine, and reconciling it would revert
    /// the Engineer's running session (review 2026-08-05, F06). This keeps the anchor the engine
    /// actually reached, so a lagging store can never roll the session backwards.
    /// `@ObservationIgnored` — no view reads it; see `lastCase`'s doc above for the rule.
    @ObservationIgnored
    private var lastAttemptedSnapshot: Snapshot?

    /// Notices the store refused to persist. Shown for the remainder of this session so a broken
    /// store cannot also silence the warning about itself (ADR-0005; review F03).
    /// `@ObservationIgnored` — no view reads it; see `lastCase`'s doc above for the rule.
    @ObservationIgnored
    private var undurableNotices: Set<PendingNotice> = []

    /// The tail of the serialized write chain: the transition path, restore's success path,
    /// restore's unrestorable-reset path, and wake all link onto it, so those four writes stay
    /// ordered and `flushBeforeExit()` has a single handle to await (F17).
    ///
    /// Restore and wake used to write off-chain, which made the ordering promise false for them:
    /// ⌘Q during a launch restore returned without awaiting the write carrying the AC-01/AC-05
    /// notice, so a notice ADR-0005 had deliberately made atomic could still be lost at exit
    /// (review 2026-08-05 round 3, F39; the unrestorable-reset write was missed in that same pass
    /// and closed separately, round 4, F46).
    ///
    /// **Three things stay off-chain, by design — cited by FUNCTION NAME, never a line number: this
    /// list was wrong twice running (round 5, F57; round 6, F66), and wrong a third time at round 4
    /// of session-flow (R4-F11), because a line number in a comment shifts on every edit to the
    /// comment itself, including this one. Verify by grep, not by trusting this text:**
    /// - The three bare `setNoticePending` calls — `dismissNotice`, `checkHistoryForDamage`, and
    ///   `queueNotice`'s durable attempt. None is snapshot-advancing. A lost `queueNotice` write
    ///   degrades to `undurableNotices` and is still shown this session (ADR-0005); a lost
    ///   `dismissNotice` clear is NOT covered by that fallback — it re-shows the dismissed banner
    ///   next `refreshPendingNotice()`, which is F19's still-open gap (spec §8), not something this
    ///   chain fixes.
    /// - `flushBeforeExit`'s own write. Issued directly, never through `chainedThrowing` — a design
    ///   choice, not a technical impossibility (round 9, F104: an earlier version of this note
    ///   claimed it "cannot" link onto this chain because the drain "has already emptied both
    ///   chains", which is false on both counts — `pendingWrite` is never reset to `nil` once
    ///   anything has ever written, so nothing is ever "emptied", per this same file's own
    ///   `drainPendingOperations()` doc; and the write COULD be wrapped in `chainedThrowing` exactly
    ///   as `restore()`/`performWakeRealignment()` are). What actually keeps it ordered is
    ///   `flushBeforeExit`'s own loop (round 9, F100): it drains both chains, writes, and — if
    ///   either chain moved DURING that write — drains and writes again, until a full pass observes
    ///   neither chain move. That is what makes its final write always reflect whatever the chains
    ///   most recently settled to, without needing to literally be one of their links.
    /// - `performTitleWrite`'s **live call site only** (added round 4 R4-F11; corrected round 5,
    ///   R5-F5). Not a choice *there*: the live call executes INSIDE the task this property holds,
    ///   so `chainedThrowing` would capture that same task as `previous` and await itself. Measured,
    ///   not theorised — wrapping the function body deadlocked both chained-intent regression tests.
    ///   Round 4 then generalised that impossibility to all three call sites, which was wrong: the
    ///   `performWakeRealignment()` call sits outside its own `chainedThrowing` block, which awaits
    ///   `task.value` before returning, so `pendingWrite` holds a completed task there and linking
    ///   on is free; it chains at the call site. (`restore()` had a third call site, chained the
    ///   same way, until review round 7 deleted it as unreachable — R7-F6.) See
    ///   `performTitleWrite`'s own doc.
    ///
    /// SCOPE OF THIS LIST (round 5, R5-F16): it enumerates writes to **`store`** — the
    /// `SessionStoring` port — and nothing else. It is not a list of every durable write this
    /// coordinator makes. `performEnrichmentWrite`'s producers (the note, task-name, history-removal,
    /// sound-mute and worklog-preference writes — `EnrichmentWriteKind`) and `commitSettings`' `settingsStore.saveSettings` are also
    /// off this chain, deliberately: they target different stores with no ordering relationship to
    /// the session chain. Exit durability for them comes from elsewhere: `flushBeforeExit()` waits
    /// for every enrichment write in flight (`drainEnrichmentWrites()`), and
    /// `AppComposition.terminate` waits for the settings window's close commit, the one caller of
    /// `commitSettings`. Until 2026-12-19 the first of those did not exist, and a ⌘Q landing inside
    /// an in-flight `attachNote` could end the process before the note reached the store (fix
    /// record `docs/features/session-flow/_fixes/2026-12-19-note-lost-on-quit.md`). Stated here
    /// because a reader following this doc's own "verify by grep" instruction WILL find those
    /// writes and must not have to guess whether they are an oversight.
    /// `@ObservationIgnored` — no view reads it; see `lastCase`'s doc above for the rule.
    @ObservationIgnored
    private var pendingWrite: Task<Void, Never>?

    /// How many `performEnrichmentWrite` operations have started and not yet returned or thrown,
    /// and who is waiting for that to reach zero. A count rather than a chain like `pendingWrite`:
    /// these writes go to other tables with no order to keep among themselves or against the
    /// session chain, so `flushBeforeExit()` only needs to know when none is left in flight.
    /// `@ObservationIgnored` — no view reads them; see `lastCase`'s doc above for the rule.
    @ObservationIgnored
    private var enrichmentWritesInFlight = 0
    @ObservationIgnored
    private var enrichmentWritesDrained: [CheckedContinuation<Void, Never>] = []

    /// Runs one enrichment write while it is counted in `enrichmentWritesInFlight`. The count
    /// drops on a throw as well as a return (`defer`), so a failed write never leaves the exit
    /// flush waiting for it — pinned by `failedNoteSaveDoesNotHoldTheFlush`.
    private func countedEnrichmentWrite(_ operation: () async throws -> Void) async throws {
        enrichmentWritesInFlight += 1
        defer {
            enrichmentWritesInFlight -= 1
            if enrichmentWritesInFlight == 0 {
                let waiting = enrichmentWritesDrained
                enrichmentWritesDrained = []
                for waiter in waiting { waiter.resume() }
            }
        }
        try await operation()
    }

    /// Returns once no enrichment write is in flight. Loops because a write may start while this
    /// waits; each pass waits for the count to reach zero again.
    private func drainEnrichmentWrites() async {
        while enrichmentWritesInFlight > 0 {
            await withCheckedContinuation { enrichmentWritesDrained.append($0) }
        }
    }

    /// Fired synchronously at the very top of `drainPendingOperations()`, before it reads either
    /// chain — lets a test act at the exact instant a drain begins instead of guessing with a
    /// sleep. `internal`, not `private`: `@testable import` needs this visibility to set it;
    /// production code never assigns it, so it is `nil` and a no-op there (review round 8, F81/F83
    /// — both `DelayedSessionStoring`-based regression tests for this drain used to sequence on a
    /// bare sleep, which could land before or after the drain had actually started).
    ///
    /// **Fires once per DRAIN, which since F100 can be several times per `flushBeforeExit()`** — that
    /// function loops drain→write→re-drain until neither chain moves. A one-shot consumer (a
    /// `CheckedContinuation` resumer, as both current tests use) must therefore clear this from
    /// inside its own closure; a second `resume()` on one continuation traps rather than failing
    /// cleanly (round 10, F125). Both call sites do.
    ///
    /// `@ObservationIgnored` — matching `SessionController.onStateChange`'s identical seam (round 9,
    /// F106): without it, `@Observable`'s macro routes every read/write through the observation
    /// registrar, issuing an `access(keyPath:)` on each drain for a property no view ever reads —
    /// the popover observes `pendingNotice`, never this.
    @ObservationIgnored
    var onDrainBegan: (() -> Void)?

    /// Awaits `pendingWrite` alone, looping until it stops changing — the change detector is
    /// direct `Task` identity comparison (`Task` conforms to `Equatable`; an earlier version used
    /// a hand-rolled generation counter on the false premise that `Task` has no such conformance —
    /// round 8, F82). A single read-then-await releases the main actor for its duration, and a
    /// real transition (a tick expiring a focus, say) firing in exactly that window chains a NEW
    /// write the already-captured reference never sees — at exit, `flushBeforeExit` then advanced
    /// the snapshot past a completed focus whose record write was left un-awaited, costing
    /// AC-06b's "only ever a duplicate, never a record" guarantee (round 7, F72).
    ///
    /// Used by `performWakeRealignment` and, as the write half of `drainPendingOperations()`
    /// below, by `flushBeforeExit`. **Never** by anything that is itself part of the WAKE chain —
    /// see that function's doc for why.
    private func drainPendingWrite() async {
        var drained: Task<Void, Never>?
        while let tail = pendingWrite, tail != drained {
            drained = tail
            await tail.value
        }
    }

    /// Awaits `pendingWake` **and** `pendingWrite` together, looping until neither has anything new
    /// to await — the same fix as `drainPendingWrite()`, extended to the wake chain (round 8, F80).
    /// `flushBeforeExit` used to read `pendingWake` exactly once, so a wake starting DURING the
    /// subsequent write-drain was never awaited — the same F73 data loss in the mirror ordering
    /// (⌘Q first, wake second). Looping both, re-checking after every await, closes it: whichever
    /// chain moved most recently is re-drained until a full pass observes no change on either.
    ///
    /// **Only safe for a caller outside both chains** — i.e. `flushBeforeExit`. `performWakeRealignment`
    /// must never call this: by the time it runs, `pendingWake` already points to the very task
    /// wrapping IT, so draining `pendingWake` there would await the currently-running task and
    /// deadlock. That is why the wake path calls `drainPendingWrite()` alone.
    ///
    /// `internal`, not `private`: `@testable import` needs this visibility so a test can drain the
    /// chained write a transition (e.g. `cancel()`) issued **without** also going through
    /// `flushBeforeExit`, which issues a write of its own past its own guard once anything has ever
    /// been persisted — a test that drains via `flushBeforeExit` cannot tell the transition's own
    /// write from that follow-up write (review round 20, F168). **The production callers are
    /// `flushBeforeExit` and `removeAllLocalData`** (app-chrome-settings T9), both outside either
    /// chain — `performWakeRealignment` deliberately calls `drainPendingWrite()` instead, for the
    /// deadlock reason in the paragraph above (review round 21, F172).
    func drainPendingOperations() async {
        onDrainBegan?()
        var drainedWake: Task<Void, Never>?
        var drainedWrite: Task<Void, Never>?
        while true {
            if let tail = pendingWake, tail != drainedWake {
                drainedWake = tail
                await tail.value
                continue   // the wake may have chained a write — re-check from the top
            }
            if let tail = pendingWrite, tail != drainedWrite {
                // `pendingWrite` is never reset to `nil` once anything has ever written, so
                // checking `pendingWrite != nil` alone spins forever after the first drain — it
                // stays true even once fully drained. Compare against the tail actually drained,
                // same as the wake branch above (self-caught while diagnosing a live 99%-CPU hang
                // in this exact loop, round 8 follow-up).
                await drainPendingWrite()
                drainedWrite = pendingWrite
                continue   // draining could itself have taken long enough for a new wake to start
            }
            break
        }
    }

    /// Runs `operation` as the next link in the write chain, awaits it, and rethrows whatever it
    /// threw — so callers keep their existing `do`/`catch` behaviour unchanged.
    ///
    /// The caller still waits for its own write exactly as before; the difference is that
    /// `pendingWrite` refers to it for the duration, so a concurrent `flushBeforeExit()` drains it
    /// instead of racing past. Assigning `pendingWrite` before the first `await` is what makes it
    /// visible to a flush arriving immediately afterwards. The chain task itself never throws —
    /// the error travels in a box — because `flushBeforeExit` awaits it and must not inherit a
    /// failure that belongs to another caller.
    private func chainedThrowing(_ operation: @escaping @MainActor () async throws -> Void) async throws {
        let previous = pendingWrite
        let box = ThrownError()
        let task = Task { @MainActor in
            await previous?.value
            do { try await operation() } catch { box.error = error }
        }
        pendingWrite = task
        await task.value
        if let error = box.error { throw error }
    }

    /// True once `restore()` has returned — including the early "fresh install" and "live input
    /// already won" returns, since `defer` fires on every exit path that reaches it. The one path
    /// that does NOT reach it is `guard let controller else { return }`, which returns first: a
    /// coordinator whose weak `controller` is already gone leaves this `false` forever, but that is
    /// harmless, because `flushBeforeExit()` guards on that same weak reference and bails before
    /// ever consulting this flag (round 5, F60 — a prior version of this comment said "by any
    /// path" without qualifying that one exception). Until the flag flips, the engine's `.idle` is
    /// merely its construction-time default, not a fact about what is actually retained on disk.
    ///
    /// `pendingWrite` is `nil` for the whole of `restore()`'s disk read **unless the Engineer acts
    /// during it** — `attach`'s closure chains a write of its own the moment a command fires,
    /// independent of `chainedThrowing`. In the ordinary case there is nothing yet for
    /// `flushBeforeExit()` to drain: a ⌘Q landing during the read itself would find nothing to
    /// drain and write the engine's still-idle state straight over the session actually retained on
    /// disk — the silent total loss spec N1 forbids (review 2026-08-05 round 4, F45; round 14,
    /// F152). `defer` guarantees this flag flips only once `restore()` genuinely exits, which is
    /// exactly the boundary of the unsafe window.
    /// `@ObservationIgnored` — no view reads it; see `lastCase`'s doc above for the rule.
    @ObservationIgnored
    private var hasCompletedRestore = false

    /// Bumped every time `attach`'s closure sees a state change that OWES a write — a transition or
    /// a completed session — whatever caused it, Engineer or timer. Never bumped by a controlled
    /// `reconcile` (guarded out separately, see `isApplyingControlledReconcile`).
    ///
    /// **`performWakeRealignment`'s counter.** Its question is "was a write owed during my read?":
    /// it snapshots this before the read and skips the reconcile if it moved, because reconciling
    /// the row it read would revert whatever that write was about to persist — and a CASE-CROSSING
    /// TICK owes a write just as much as a command does.
    ///
    /// Bumped only when something is actually owed, not unconditionally on every call — a ROUTINE
    /// TICK (same case, nothing owed) used to bump it too, so a tick landing inside a wake's read
    /// counted as "live input during this window" exactly as genuine action would, and the wake
    /// bailed out silently on a timer firing, not an Engineer. The engine's own wall-clock `tick()`
    /// keeps `controller.state` numerically correct regardless, which is what let this hide for a
    /// round, but flow 3's own write — the fresh anchor a subsequent crash would restore from —
    /// never happened (round 9, F91).
    /// `@ObservationIgnored` — no view reads it; see `lastCase`'s doc above for the rule.
    @ObservationIgnored
    private var owedWriteGeneration = 0

    /// The `owedWriteGeneration` value whose fan-out to `observers` has most recently begun. Every
    /// write `owedWriteGeneration` counts is fanned out exactly once, in chain order, whatever the
    /// write's outcome — so the two differ exactly while a write-owing transition has changed
    /// `controller.state` but not yet reached the observers. A controlled reconcile (restore, wake)
    /// changes `controller.state` too but owes no fan-out: `attach(to:)`'s closure returns on
    /// `isApplyingControlledReconcile` before the bump, so it never opens the gap (wording narrowed,
    /// review round 12, R12-F6). `NotificationManager` reads that gap through
    /// `hasTransitionAwaitingFanOut` (review round 11, R11-F5): its staleness token is cleared by the
    /// fan-out, so during the write it still matched a notification the Engineer had already moved
    /// past; and a notification delivered inside it is informational (R12-F8). "Whatever the
    /// write's outcome" is pinned by `SessionFlowIntegrationTests.currentTapWorksWhileTheStoreIsFailing`,
    /// the synchronous capture by `tapOnACompletionFannedOutBehindLaterCommandsIsANoOp` (R12-F1/F2). A second counter rather than a second meaning for `owedWriteGeneration`
    /// — see `userCommandGeneration`'s doc for what one variable with two meanings cost.
    /// `@ObservationIgnored` — no view reads it; see `lastCase`'s doc above for the rule.
    @ObservationIgnored
    private var fannedOutWriteGeneration = 0

    /// `TransitionFanOutTracking` — see `fannedOutWriteGeneration`.
    var hasTransitionAwaitingFanOut: Bool { fannedOutWriteGeneration != owedWriteGeneration }

    /// Bumped on the subset of the above that the ENGINEER caused — `StateChangeOrigin.command` or
    /// `.shortcut` (a global-shortcut press, global-hotkeys ADR-0003), i.e. everything except the
    /// tick loop.
    ///
    /// **`restore()`'s counter.** Its question is different: "did the Engineer act during my read?"
    /// — used to tell "nothing has happened yet" from "the Engineer already acted", so a session
    /// started inside the read window is never clobbered by the stale row the read returned.
    ///
    /// Split from `owedWriteGeneration` because a timer tick answers the two questions differently
    /// and one counter could only answer one of them (round 10, F112). With them merged, a
    /// case-crossing tick (`.focus`→`.overtime`) firing between a racing wake's reconcile and a
    /// late `restore()`'s read read as Engineer action, so `restore()` returned early and never
    /// queued AC-01's confirmation — round 9's F103 recurring through a different door. Sixth round
    /// this one variable's dual meaning produced a finding (F54, F64, F85, F91, F103, F112).
    ///
    /// A former one-shot `hasSeenLiveInput` flag was deleted in round 9 (F101) as pure redundancy —
    /// it was set at the identical site as the counter's first increment, so
    /// `hasSeenLiveInput ⟺ generation > 0` always held; the same argument round 8's F82 used to
    /// delete a different generation counter. These two counters are NOT that kind of redundancy:
    /// they genuinely diverge, on exactly the timer-driven transitions F112 is about.
    ///
    /// `restore()`'s start-then-cancel scenario (F54) is two COMMANDS (idle→focus, focus→idle),
    /// both owed, so both still bump this and the guard still fires.
    /// `@ObservationIgnored` — no view reads it; see `lastCase`'s doc above for the rule.
    @ObservationIgnored
    private var userCommandGeneration = 0

    /// True while `restore()`/`realignAfterWake()` is driving `controller.reconcile(_:)` itself.
    /// `reconcile` triggers the same `onStateChange` hook the ordinary transition-write path
    /// (T6) listens on, and without this guard that path would fire a **second**, redundant
    /// write for the very same state change restore/wake is already about to persist explicitly.
    /// Checked synchronously inside the `onStateChange` closure — `reconcile` calls `refresh()`
    /// (which fires the hook) synchronously, before returning, so the check happens while this
    /// flag is still `true`; checking it later, inside the spawned `Task`, would race, since that
    /// `Task` only runs after the caller's synchronous block (and the flag reset) has finished.
    /// `@ObservationIgnored` — no view reads it; see `lastCase`'s doc above for the rule.
    @ObservationIgnored
    private var isApplyingControlledReconcile = false

    /// Consecutive failed SETTINGS writes — fully independent of `consecutiveFailures` above (T6,
    /// sad.md §4 point 3): neither counter resets or increments the other, so a broken settings
    /// write can never mask session-loss accounting and vice versa. Reset to zero on any
    /// successful settings write.
    ///
    /// **Not exact on one specific race** — see `noteSettingsCommitTimedOut`'s doc: a write that
    /// both times out and later genuinely fails is counted twice, a known, accepted debt (review
    /// round 10 R10-3, reverted round 11 R11-2; tracked in `sad.md` §11).
    /// `@ObservationIgnored` — no view reads it; see `lastCase`'s doc above for the rule.
    @ObservationIgnored
    private(set) var consecutiveSettingsWriteFailures = 0

    init(
        store: any SessionStoring,
        settingsStore: (any SettingsStoring)? = nil,
        enrichmentStore: (any SessionEnrichmentStoring)? = nil,
        worklogStore: (any WorklogStoring)? = nil,
        localDataResetter: (any LocalDataResetting)? = nil,
        clock: any Clock = SystemClock()
    ) {
        self.store = store
        self.settingsStore = settingsStore
        self.enrichmentStore = enrichmentStore
        self.worklogStore = worklogStore
        self.localDataResetter = localDataResetter
        self.clock = clock
    }

    /// Registers a secondary observer of every LIVE transition (never a reconciled one — see
    /// `attach`'s closure, which is skipped entirely while `isApplyingControlledReconcile`, so a
    /// restore/wake completion never reaches here; AC-08). Appends — never replaces a previously
    /// registered observer (T7/T8).
    func addObserver(_ observer: @escaping (TimerState, FocusSession?, SessionController.StateChangeOrigin) -> Void) {
        observers.append(observer)
    }

    /// The rhythm a fresh install loads — what a local-data reset re-seeds the live controllers
    /// with (app-chrome-settings ADR-0004). The same value as `deepWorkFallback`, named for that
    /// use, so the reset and `loadSettingsAtLaunch()` cannot drift apart.
    static var firstLaunchSettings: AppSettings { deepWorkFallback }

    /// The fixed MVP numbers offered when no stored rhythm can be used — a fresh install, a
    /// genuinely corrupted row, or a launch-read that threw (AC-04b).
    private static let deepWorkFallback = AppSettings(
        focusDuration: RhythmPreset.deepWork.focusDuration,
        shortBreakDuration: RhythmPreset.deepWork.shortBreakDuration,
        longBreakDuration: RhythmPreset.deepWork.longBreakDuration,
        focusesBeforeLongBreak: RhythmPreset.deepWork.focusesBeforeLongBreak,
        overtimeEnabled: true,
        autoStartEnabled: false
    )

    /// Settings launch-restore (T7, AC-02/AC-04b). No row (fresh install) offers Deep Work's
    /// numbers with no notice (data-model.md: "no seed row... read exactly like nothing stored
    /// yet", same fallback value AC-04b uses for a genuinely corrupted row, two distinct causes
    /// sharing one recovery value by design). A row present but failing the floor rule on one or
    /// more of the four numbers falls back to Deep Work's number for just those fields — the
    /// other fields, and both behaviour toggles, are never touched — and queues
    /// `.corruptedSettings`. A fully valid row is offered back unchanged (AC-02).
    func loadSettingsAtLaunch() async -> AppSettings {
        guard let settingsStore else { return Self.deepWorkFallback }

        // A THROW here is a genuinely broken read against an open store — distinct from `loaded ==
        // nil`, the ordinary "no row yet" fresh-install case (data-model.md: both fall back to the
        // same Deep Work numbers, but only the throw is a fault worth telling the Engineer about).
        // Collapsing both into one `try?` silently presented a broken read exactly as a working,
        // empty app — the outcome spec §2 forbids (review 2026-08-22, F4).
        let loaded: AppSettings?
        do {
            loaded = try await settingsStore.loadSettings()
        } catch {
            // Nothing was read at all — distinct from the per-field fallback below, which
            // preserves every valid field and only substitutes the invalid one(s) (review round 3,
            // H4: the two used to share `.corruptedSettings`, whose copy then had to describe both
            // a partial fallback and a total loss, and could only be true of one of them).
            loaded = nil
            undurableNotices.insert(.settingsUnreadable)
            offerNoticeCandidate(.settingsUnreadable)
        }
        guard let loaded else {
            // `loaded == nil` with no throw is ordinarily just "no row yet" (a genuine fresh
            // install) — silent by design (data-model.md). But when the store itself is degraded
            // (`!isStoreDurable`, review round 7, R7-2), a nil read is indistinguishable from a
            // fresh install for the WRONG reason: the fallback in-memory container never had the
            // Engineer's row to begin with, so their real rhythm is being silently replaced with
            // Deep Work's numbers. `.historyUnavailable` (set by `markStoreNotDurable()`) already
            // tells the Engineer their HISTORY is at risk; it says nothing about the RHYTHM, so
            // this queues the rhythm-scoped notice too — same copy, same recovery value, as the
            // genuine-throw branch above, because from the Engineer's chair the two are the same
            // fact: nothing durable could be read, so Deep Work's defaults were used instead.
            if !isStoreDurable {
                undurableNotices.insert(.settingsUnreadable)
                offerNoticeCandidate(.settingsUnreadable)
            }
            return Self.deepWorkFallback
        }

        var anyFieldInvalid = false
        let focusDuration = Self.validatedOrDeepWorkFallback(loaded.focusDuration, deepWork: RhythmPreset.deepWork.focusDuration, invalid: &anyFieldInvalid)
        let shortBreakDuration = Self.validatedOrDeepWorkFallback(loaded.shortBreakDuration, deepWork: RhythmPreset.deepWork.shortBreakDuration, invalid: &anyFieldInvalid)
        let longBreakDuration = Self.validatedOrDeepWorkFallback(loaded.longBreakDuration, deepWork: RhythmPreset.deepWork.longBreakDuration, invalid: &anyFieldInvalid)
        let focusesBeforeLongBreak: Int
        switch LongBreakThresholdValidator.validate(stored: loaded.focusesBeforeLongBreak) {
        case .valid(let value):
            focusesBeforeLongBreak = value
        case .invalid:
            focusesBeforeLongBreak = RhythmPreset.deepWork.focusesBeforeLongBreak
            anyFieldInvalid = true
        }

        if anyFieldInvalid {
            undurableNotices.insert(.corruptedSettings)
            offerNoticeCandidate(.corruptedSettings)
        }

        return AppSettings(
            focusDuration: focusDuration,
            shortBreakDuration: shortBreakDuration,
            longBreakDuration: longBreakDuration,
            focusesBeforeLongBreak: focusesBeforeLongBreak,
            overtimeEnabled: loaded.overtimeEnabled,
            autoStartEnabled: loaded.autoStartEnabled
        )
    }

    private static func validatedOrDeepWorkFallback(_ duration: Duration, deepWork: Duration, invalid: inout Bool) -> Duration {
        switch RhythmDurationValidator.validate(duration) {
        case .valid(let value): return value
        case .invalid:
            invalid = true
            return deepWork
        }
    }

    /// The settings write path (T6) — `SettingsController.onCommit` (T5's seam) is wired to call
    /// this from the composition root (T14), keeping this coordinator the only path to either
    /// store (CLAUDE.md). Unlike the session counter, this notifies the Engineer on the very
    /// FIRST failure, not the second: a commit-on-close write is rare (once per settings-window
    /// visit), so waiting for a second failure could let a silently-lost edit go unremarked for
    /// an entire visit — AC-10's "tells the Engineer plainly" is unconditional for settings.
    /// Returns whether the write actually landed durably (review round 3, H15) — the settings
    /// window keeps itself open on `false` rather than closing and hoping the popover eventually
    /// shows the failure; see `SettingsWindowController.windowShouldClose(_:)`.
    ///
    /// Held while a local-data reset holds this coordinator (app-chrome-settings ADR-0003) — see
    /// `holdUntilLocalDataResetEnds`.
    @discardableResult
    func commitSettings(_ settings: AppSettings) async -> Bool {
        if localDataResetHold != .none {
            return await holdUntilLocalDataResetEnds(discarded: true) { await self.commitSettingsNow(settings) }
        }
        settingsCommitsInFlight += 1
        defer {
            settingsCommitsInFlight -= 1
            if settingsCommitsInFlight == 0 {
                let waiting = settingsCommitsDrained
                settingsCommitsDrained = []
                for waiter in waiting { waiter.resume() }
            }
        }
        return await commitSettingsNow(settings)
    }

    /// How many settings commits have started past the reset hold and not yet returned, and who is
    /// waiting for that to reach zero — the settings counterpart of `enrichmentWritesInFlight`. A
    /// commit that began before `beginLocalDataReset()` is neither held nor on either chain, so
    /// without this `removeAllLocalData()` did not wait for it, and a slow one — the settings window
    /// keeps a timed-out commit running in the background (`SettingsWindowController.
    /// commitOrTimeout`) and stays open to confirm a reset from — landed after the removal: the
    /// store kept the edited rhythm while the engine and the window showed the defaults (review
    /// 2026-12-19 round 2, R2-3). A replayed held commit is not counted: it runs only after a failed
    /// removal. `@ObservationIgnored` — no view reads them.
    @ObservationIgnored
    private var settingsCommitsInFlight = 0
    @ObservationIgnored
    private var settingsCommitsDrained: [CheckedContinuation<Void, Never>] = []

    /// Returns once no settings commit counted in `settingsCommitsInFlight` is running.
    private func drainSettingsCommits() async {
        while settingsCommitsInFlight > 0 {
            await withCheckedContinuation { settingsCommitsDrained.append($0) }
        }
    }

    /// `commitSettings` past the reset hold — the write itself, unchanged.
    private func commitSettingsNow(_ settings: AppSettings) async -> Bool {
        guard let settingsStore else { return true }
        do {
            try await settingsStore.saveSettings(settings)
            // The reset is gated on `isStoreDurable` (review round 3, H14): a write against a
            // non-durable store "succeeds" from `saveSettings`'s point of view (the in-memory
            // fallback accepts everything) but discards the rhythm exactly as surely as a thrown
            // error, and falls straight through to `.settingsWriteFailure` below — resetting the
            // counter here made that fall-through write show as a failure while claiming zero
            // consecutive failures, the two disagreeing about the same event.
            if isStoreDurable {
                consecutiveSettingsWriteFailures = 0
                undurableNotices.remove(.settingsWriteFailure)
                // Checked against `pendingSettingsNotice`, not `pendingNotice` (NEW-1b): a session
                // notice can outrank `.settingsWriteFailure` in the GLOBAL ranking while it is still
                // the settings-scoped notice actually showing in the settings window, so refreshing
                // only when the global field happened to equal it would leave a stale settings
                // notice on screen after a since-recovered write.
                if pendingSettingsNotice == .settingsWriteFailure {
                    await refreshPendingNotice()
                }
                return true
            }
            // Falls through: the write "succeeded" against a non-durable store, which is itself a
            // failure to persist the rhythm — counted here so the counter and the notice agree
            // about the same event (review round 3, H14).
            consecutiveSettingsWriteFailures += 1
        } catch {
            consecutiveSettingsWriteFailures += 1
        }
        // Either the write threw, or it "succeeded" against a non-durable (in-memory-fallback)
        // store — which discards the rhythm just as surely as a thrown error would. Both land on
        // `.settingsWriteFailure`, never `.historyUnavailable`: that notice names the HISTORY
        // store's own open/migration failure, a different cause, and reusing it here re-committed
        // the exact misattribution AC-10 exists to prevent (review 2026-08-22, F14; the reuse
        // survived that fix and was caught again in review round 2, G4). Re-asserted on every such
        // write so a dismissed notice doesn't let a later commit vanish silently.
        undurableNotices.insert(.settingsWriteFailure)
        offerNoticeCandidate(.settingsWriteFailure)
        return false
    }

    /// Told that a settings commit-on-close attempt timed out (review round 8, R8-1) — the write
    /// itself may still land later (the loser of `SettingsWindowController.commitOrTimeout`'s race
    /// keeps running in the background, per that function's own doc), but AC-10 requires the
    /// Engineer see a failure notice at the moment they closed the window on unconfirmed data, not
    /// silently after the fact. Before this existed, the timeout branch resumed `false` without
    /// telling the coordinator anything: `pendingSettingsNotice` stayed `nil` and
    /// `consecutiveSettingsWriteFailures` stayed 0 for the whole visit, contradicting
    /// `commitOrTimeout`'s own doc comment ("the Engineer sees the same failure notice a fast
    /// rejection would show"). Mirrors `commitSettings`'s failure bookkeeping without touching the
    /// store, since no store call is involved on this path.
    ///
    /// **Known, accepted double-count** (review round 10, R10-3; the attempted fix reverted round
    /// 11, R11-2): if the same underlying write BOTH times out here AND later genuinely fails
    /// through `commitSettings`, the counter increments twice for one attempt. Round 10 tried
    /// reconciling the two with a boolean flag; that flag had no attempt identity, so it also
    /// introduced a stuck-`true` case that silently swallowed a LATER, unrelated genuine failure —
    /// a worse defect than the one it fixed, since `consecutiveSettingsWriteFailures` has no
    /// production reader today (`SettingsController.onCommitTimeout` fires the notice unconditionally,
    /// independent of this counter) but its own doc promises exactness. A correct fix needs a real
    /// per-attempt token threaded from `SettingsWindowController.commitOrTimeout` through both this
    /// method and `commitSettings` — worth doing if a reader of this counter is ever added; not
    /// worth the state until then.
    func noteSettingsCommitTimedOut() {
        consecutiveSettingsWriteFailures += 1
        undurableNotices.insert(.settingsWriteFailure)
        offerNoticeCandidate(.settingsWriteFailure)
    }

    /// Consecutive failed enrichment writes — note-attach, sound-mute, recent-task-history removal
    /// (review session-flow F7), since round 2 (R2-F8) recording a manually-typed name into that
    /// same history on a genuine completion, and (today-worklog) the overtime-as-focus preference
    /// save — fully independent of `consecutiveFailures` and
    /// `consecutiveSettingsWriteFailures` above, for the same reason those two are independent of
    /// each other: a broken enrichment write must never mask, or be masked by, either. Reset to
    /// zero on any successful enrichment write.
    /// `@ObservationIgnored` — no view reads it; see `lastCase`'s doc above for the rule.
    @ObservationIgnored
    private(set) var consecutiveEnrichmentWriteFailures = 0

    /// Attaches (or clears, `text == nil`) a post-session note (T10, AC-12/AC-13) — routed through
    /// the coordinator (review session-flow F7) so a failed write is counted and surfaced, instead
    /// of the `try?` `NotePromptModel` used to swallow it with: CLAUDE.md states this coordinator is
    /// the only path to the store, "a write that bypassed it would be a failure nothing counts" —
    /// undercutting spec §7's "Note-loss incidents: target 0" with nothing to show for a lost write.
    ///
    /// Returns the full outcome rather than a `Bool` (review round 4, R4-F2): `NotePromptModel` must
    /// distinguish a retryable failure from a non-durable store, because on a non-durable store
    /// EVERY retry fails, which left AC-12's "skip it in one action" unsatisfiable — the prompt
    /// re-rendered on every popover open, forever, each attempt bumping the failure counter.
    @discardableResult
    func attachNote(_ text: String?, to sessionID: UUID) async -> EnrichmentWriteOutcome {
        await performEnrichmentWrite(.note) { try await self.enrichmentStore?.attachNote(text, to: sessionID) }
    }

    /// AC-11: the sound-mute toggle, routed through the coordinator for the same reason
    /// `attachNote` above is.
    @discardableResult
    func saveSoundMuted(_ muted: Bool) async -> Bool {
        await performEnrichmentWrite(.mute) { try await self.enrichmentStore?.saveSoundMuted(muted) }.isSaved
    }

    /// AC-05: removing one recent-task-history entry, routed through the coordinator for the same
    /// reason `attachNote` above is.
    @discardableResult
    func removeTaskName(_ name: String) async -> Bool {
        await performEnrichmentWrite(.historyRemoval) { try await self.enrichmentStore?.removeTaskName(name) }.isSaved
    }

    // MARK: Worklog (today-worklog T7)

    /// Reads the sessions recorded in `[start, end)` and says what is known to be missing from
    /// them (today-worklog ADR-0002, spec AC-12/AC-13).
    ///
    /// The completeness judgement lives here because this is the one type that knows all three
    /// reasons: the read itself reports damaged rows, `isStoreDurable` says whether anything
    /// written this launch will survive, and `lastUnsavedCompletionAt` remembers a completed focus
    /// whose record never landed. It does not consult `pendingNotice`: a banner the Engineer has
    /// dismissed is gone, while the day is exactly as incomplete as before.
    ///
    /// A read that throws — or a coordinator built without a worklog store — is `.failed`, never
    /// an empty `.loaded`: showing zeros for a day that could not be read is the one thing the
    /// Today view must not do. A read failure is not a write failure and feeds none of the AC-10
    /// counters, for the reason `checkHistoryForDamage` gives.
    ///
    /// Not chained behind `pendingWrite`: the caller re-reads whenever a write lands, so a read
    /// that overtakes an in-flight write is corrected by the read that write triggers.
    func readWorklogDay(from start: Date, before end: Date) async -> WorklogDayOutcome {
        guard let worklogStore else { return .failed }
        let read: WorklogDayRead
        do {
            read = try await worklogStore.entries(recordedFrom: start, before: end)
        } catch {
            return .failed
        }
        var incomplete: Set<WorklogIncompleteness> = []
        if read.damagedCount > 0 { incomplete.insert(.damagedRecord) }
        if !isStoreDurable { incomplete.insert(.storeNotDurable) }
        if let failedAt = lastUnsavedCompletionAt, start <= failedAt, failedAt < end {
            incomplete.insert(.unsavedCompletion)
        }
        return .loaded(read, incomplete: incomplete)
    }

    /// When the most recent completed-focus record failed to save, by the injected clock — `nil`
    /// until one does. Stamped by `noteUnsavedCompletion()`.
    ///
    /// Held in memory only: after a relaunch the day reads as complete although a session is
    /// missing from it. That is a named, accepted risk (today-worklog sad.md §11); the durable
    /// `.writeFailure` notice is what still tells the Engineer a write failed. Only the latest
    /// failure is kept, which is enough for the one question asked of it — "is today missing a
    /// session?" — since a later failure can only be at a later time.
    /// `@ObservationIgnored` — no view reads it; see `lastCase`'s doc below for the rule.
    @ObservationIgnored
    private var lastUnsavedCompletionAt: Date?

    /// Called from every path that tried to record a completed focus and failed: the live
    /// transition write, and the restore and wake writes when `reconcile` emitted a session.
    /// Never from a snapshot-only write — losing a snapshot loses no session.
    ///
    /// Advances `storeRevision` as well, although nothing was stored: a visible Today view has to
    /// re-read to learn that the day is now incomplete (today-worklog ADR-0003).
    private func noteUnsavedCompletion() {
        lastUnsavedCompletionAt = clock.now
        storeRevision += 1
    }

    /// Advances by one after each write that changes what the Today view shows (today-worklog T8,
    /// ADR-0003), so a visible view re-reads exactly when the stored day changed — and not on a
    /// tick, a pause or any other transition that stores a snapshot only. The same shape as
    /// `PopoverOpenSignal.count`: the value means nothing, a change means "read again".
    ///
    /// Deliberately observed (no `@ObservationIgnored`, unlike the counters above): `TodayModel`
    /// tracks it. Nothing else may read it inside a view body, or that view would re-render on
    /// every completed focus.
    ///
    /// The sites, each pinned by a test in `SessionPersistenceStoreRevisionTests`, or in
    /// `SessionPersistenceWorklogReconcileTests` for the restore and wake paths:
    /// - a completed-focus record that landed — `performTransitionWrite`, and the restore and wake
    ///   writes when `reconcile` emitted a session;
    /// - a title write that landed — `performTitleWrite`;
    /// - a note or an overtime-preference write that saved — `performEnrichmentWrite`;
    /// - a completed-focus record that FAILED — `noteUnsavedCompletion()`.
    /// A write path added later that changes a session, a note or the preference must advance it
    /// too, or the view goes silently stale; that is the risk sad.md §11 names.
    private(set) var storeRevision = 0

    /// Whether overtime counts towards the focus-time total. Read through the coordinator so that
    /// no model holds a store (CLAUDE.md).
    ///
    /// `nil` when the preference could not be read — the read threw, or there is no worklog store.
    /// It used to answer `true` there, the never-saved default (spec AC-14), and that was wrong:
    /// "never saved" and "could not read" are different facts. An Engineer who had turned the
    /// setting off would have been shown, and would have copied, a focus total that includes
    /// overtime, labelled as including it, with nothing saying so (review of 2026-12-17). The
    /// caller decides what an unknown preference means: `TodayModel` shows the day as not loaded,
    /// `WorklogSettingsModel` keeps the value it shows. A store with no preference row still
    /// answers `true` — that IS the never-saved case. A failed read is not a write failure: it
    /// raises no notice and moves no counter.
    func loadOvertimeCountsAsFocus() async -> Bool? {
        guard let worklogStore else { return nil }
        return try? await worklogStore.loadOvertimeCountsAsFocus()
    }

    /// Saves the overtime-as-focus preference through the same counted path as the note, mute and
    /// history writes (today-worklog ADR-0004): a failure raises `.enrichmentWriteFailure`, and a
    /// non-durable store reports failure without writing.
    @discardableResult
    func saveOvertimeCountsAsFocus(_ value: Bool) async -> Bool {
        await performEnrichmentWrite(.worklogPreference) {
            try await self.worklogStore?.saveOvertimeCountsAsFocus(value)
        }.isSaved
    }

    /// The writes `performEnrichmentWrite` guards, tracked individually since review round 3
    /// (S2-F6): before this, ANY one producer's success cleared the single shared
    /// `.enrichmentWriteFailure` notice/counter, even while a DIFFERENT producer's write was still
    /// failing — e.g. an automatic, Engineer-invisible `recordTaskName` succeeding on the very next
    /// completed focus silently cleared a still-unsaved mute-toggle failure's banner.
    private enum EnrichmentWriteKind: Hashable {
        case note, mute, historyRemoval, taskNameRecord
        /// today-worklog T7. The only kind written to `worklogStore` rather than `enrichmentStore`
        /// — `performEnrichmentWrite`'s nil-store guard checks the store this kind actually uses.
        case worklogPreference
    }

    /// Which of the kinds above are CURRENTLY failing — the shared notice/counter clear only
    /// once this is empty (S2-F6). `@ObservationIgnored` — no view reads it; see `lastCase`'s doc
    /// above for the rule.
    ///
    /// Every kind can be retried. `.taskNameRecord` is the one the Engineer cannot retry by hand:
    /// it is written automatically when a manually-titled focus completes. Until 2026-12-19 nothing
    /// retried it either, so one transient failure pinned the shared `.enrichmentWriteFailure`
    /// banner and `consecutiveEnrichmentWriteFailures` until `dismissNotice` or a relaunch, and the
    /// name never reached the recent-task list (review round 4, R4-F12; round 5, R5-F15). A failed
    /// name is now kept in `unsavedTaskNames` and tried again on the next popover open
    /// (`retryUnsavedTaskNames`). While it keeps failing the warning stands — S2-F6's reading,
    /// since something really is still unsaved.
    ///
    /// Round 4's version of this doc named `.note` as the stuck example. That is no longer true, and
    /// was made untrue by R4-F2 in the same round: a `.note` failure against a DURABLE store returns
    /// `.failed`, so `NotePromptModel.submit`/`skip` leave `pendingSession` set and `refresh()`
    /// re-offers the prompt — always retryable, so `.note` drains. Against a non-durable store every
    /// kind is stuck regardless, and the degraded-store banner is the honest signal.
    @ObservationIgnored
    private var failingEnrichmentWriteKinds: Set<EnrichmentWriteKind> = []

    /// Task names whose automatic record failed against a durable store, oldest first, waiting for
    /// `retryUnsavedTaskNames`. Not kept across a relaunch: the session's own record does not
    /// depend on it, and a name is only a suggestion for the picker. Not kept for a non-durable
    /// store either: every retry would fail for the rest of the launch, and the degraded-store
    /// banner already says so. `@ObservationIgnored` — no view reads it; see `lastCase`'s doc above
    /// for the rule.
    @ObservationIgnored
    private var unsavedTaskNames: [String] = []

    /// The automatic task-name record of a completed, manually-titled focus (AC-04), counted like
    /// every enrichment write and, if the store rejects it, kept for `retryUnsavedTaskNames`.
    private func recordTaskName(_ name: String) async {
        let outcome = await performEnrichmentWrite(.taskNameRecord) {
            try await self.enrichmentStore?.recordTaskName(name)
        }
        if outcome == .failed { unsavedTaskNames.append(name) }
    }

    /// Tries every kept task name again, oldest first. Called on each popover open, before the
    /// notices are re-read, so a name that saves now takes its banner down before it is shown
    /// (fix record `docs/features/session-flow/_fixes/2026-12-19-task-name-never-retried.md`). A
    /// retried name is stamped as used now, not when its focus completed, so it may sort above a
    /// name that saved in between — a small reordering of suggestions, accepted.
    func retryUnsavedTaskNames() async {
        let names = unsavedTaskNames
        unsavedTaskNames = []
        for name in names { await recordTaskName(name) }
    }

    /// The outcome of an enrichment write, distinguishing "the store rejected it" from "there is no
    /// durable store to write to" (review round 4, R4-F2). Both are failures for
    /// counter/banner purposes, but they differ for the Engineer: a genuine failure is worth
    /// retrying, while a non-durable store will reject every retry for the life of the launch, so a
    /// UI that keeps re-offering the same action becomes un-dismissable. `NotePromptModel` is the
    /// one caller that needs to tell them apart.
    enum EnrichmentWriteOutcome {
        case saved
        case failed
        case storeNotDurable

        var isSaved: Bool { self == .saved }
    }

    /// Shared write path for the enrichment writes above and the worklog preference. A `nil` store
    /// for the kind being written (none supplied — e.g. a narrower test's coordinator) is a silent
    /// no-op success, matching `commitSettings`'s own `guard let settingsStore else { return true }`.
    /// The store checked is the one the kind writes to: the worklog preference goes to
    /// `worklogStore`, so it must not be waved through — or refused — on `enrichmentStore`'s
    /// account (`SessionPersistenceWorklogPreferenceTests` builds its coordinator with a worklog
    /// store and no enrichment store for exactly this).
    ///
    /// Held while a local-data reset holds this coordinator (app-chrome-settings ADR-0003) — see
    /// `holdUntilLocalDataResetEnds`. `operation` is escaping for that reason alone: a held write
    /// runs after this call has suspended.
    private func performEnrichmentWrite(
        _ kind: EnrichmentWriteKind, _ operation: @escaping @MainActor () async throws -> Void
    ) async -> EnrichmentWriteOutcome {
        if localDataResetHold != .none {
            return await holdUntilLocalDataResetEnds(discarded: .saved) {
                await self.performEnrichmentWriteNow(kind, operation)
            }
        }
        return await performEnrichmentWriteNow(kind, operation)
    }

    /// `performEnrichmentWrite` past the reset hold — the write itself, unchanged.
    private func performEnrichmentWriteNow(
        _ kind: EnrichmentWriteKind, _ operation: @escaping @MainActor () async throws -> Void
    ) async -> EnrichmentWriteOutcome {
        let hasStoreForKind = kind == .worklogPreference ? worklogStore != nil : enrichmentStore != nil
        guard hasStoreForKind else { return .saved }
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
            try await countedEnrichmentWrite(operation)
            // Only the two kinds the Today view shows; a mute, a history removal or a task-name
            // record changes nothing on it. Past the nil-store guard above, so a no-op "success"
            // against a missing store never counts as a change.
            if kind == .note || kind == .worklogPreference { storeRevision += 1 }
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

    /// Wires this coordinator to observe `controller`'s state changes. Called once, from the
    /// composition root (T11).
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

            // A local-data reset holds the coordinator (app-chrome-settings ADR-0003): a write now
            // would either race the removal or land in the emptied store — the reset's own return
            // to idle included. `lastCase` is already current (above), so the next change after the
            // hold compares against the right case; if the reset fails, `endLocalDataReset` writes
            // the one snapshot this skipped. No fan-out either: the reset takes this hold together
            // with `SessionController.takeStartLatch()` and only with no session in progress, so the
            // only change possible here is a stop between segments or the reset's own return to idle.
            if self.localDataResetHold != .none {
                self.stateWriteSuppressedByLocalDataReset = true
                return
            }

            // Everything reaching here owes a write — never a controlled reconcile, never a routine
            // same-case tick (round 9, F91 — a tick used to bump this too, since the bump
            // previously ran unconditionally above the guard).
            self.owedWriteGeneration += 1
            let fanOutGeneration = self.owedWriteGeneration
            // ...but only a COMMAND is the Engineer acting. A case-crossing tick owes a write while
            // being nobody's action, and `restore()` must not read it as "the Engineer already
            // acted" (round 10, F112). See both counters' docs for the two questions they answer.
            // An exhaustive switch, not `== .command`: a shortcut press is the Engineer acting too
            // (global-hotkeys ADR-0003), and the next origin added must be decided here, not
            // silently left out of the restore arbitration.
            switch origin {
            case .command, .shortcut: self.userCommandGeneration += 1
            case .timer: break
            }

            // Writes are chained rather than fired independently, so they land in the order the
            // transitions happened and so `flushBeforeExit()` has a single handle to await
            // (review F17). Without this, the durability of a focus completed moments before ⌘Q
            // rested on unspecified task ordering.
            // Captured now, at command time, alongside `state`/`session` themselves — by the time
            // the chained write below actually runs, `controller` may have moved further (another
            // command queued right behind this one), and both the fan-out and the recent-task
            // recording must describe THIS transition, not whatever the controller reads later.
            let manualIntentToRecord = self.controller?.manualIntentToRecord
            // R2-F3: captured alongside `manualIntentToRecord` above, for the identical reason —
            // by the time the chained write below actually runs, `controller` may have moved
            // further, and both must describe THIS transition.
            let inheritedIntentToRecord = self.controller?.inheritedIntentToRecord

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
                    await self.recordTaskName(name)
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
        }
    }

    /// The write half of the transition path, once something is known to be owed. Returns whether
    /// the write actually landed (review round 3, R3-F8/S2-F1) — the chained-intent title write
    /// right below this function's one call site must never attempt to update a row this call
    /// itself failed to create; `SessionStore.updateSessionTitle`'s own doc makes an unmatched id a
    /// silent no-op, so without this signal a failed session write silently ate the title too.
    @discardableResult
    private func performTransitionWrite(emitting session: FocusSession?) async -> Bool {
        guard let controller else { return false }

        // Stamped once and reused for both the write and the wake anchor, so the anchor records
        // exactly what we tried to persist (F06).
        let snapshot = controller.snapshot()
        lastAttemptedSnapshot = snapshot
        do {
            if let session {
                try await store.recordCompletedFocus(session, advancingTo: snapshot)
                storeRevision += 1
            } else {
                try await store.saveLiveSnapshot(snapshot)
            }
            consecutiveFailures = 0
            return true
        } catch {
            if session != nil { noteUnsavedCompletion() }
            await recordWriteFailure()
            return false
        }
    }

    /// The write backing AC-14's "carries the same intent forward" onto the RECORD (review round
    /// 2, R2-F3) — routed through the SESSION failure counter (review round 3, R3-F8/S2-F1): a
    /// bare `try?` here used to silently discard a failed title write with nothing counted,
    /// reinstating the "a write whose failure nothing counts" shape R2-F8 had just closed on a
    /// sibling write (`recordTaskName`), one commit later. Shares `consecutiveFailures` with the
    /// session-record write it always follows, rather than a counter of its own — both write the
    /// same `StoredFocusSession` row, and a title write immediately after a healthy record write is
    /// the same class of failure AC-10 already tracks.
    ///
    /// **The LIVE call site must write off-chain; the wake call site chains** (review round 4
    /// R4-F11, corrected round 5 R5-F5; `restore()`'s third call site deleted as unreachable, round
    /// 7 R7-F6 — see the comment where it stood).
    ///
    /// Round 4 proposed wrapping this function's body in `chainedThrowing`; that was implemented and
    /// **measured to deadlock**, and round 4 then generalised the impossibility to all three call
    /// sites. That generalisation was wrong. The deadlock is a property of the LIVE call site alone:
    /// it sits INSIDE the `Task` that IS `pendingWrite` — `attach(to:)` assigns the task, and the
    /// live call runs within that task's own closure — so `chainedThrowing`'s
    /// `let previous = pendingWrite` captures the very task currently executing and
    /// `await previous?.value` waits on itself.
    ///
    /// The `performWakeRealignment()` call site is *outside* the `chainedThrowing` block that
    /// precedes it, and `chainedThrowing` awaits `task.value` before returning — so there
    /// `pendingWrite` holds an already-completed task and linking on is free. It is wrapped at the
    /// call site, which is why this function itself does not chain.
    ///
    /// WHAT CHAINING THE WAKE SITE BUYS — and what it does not. It does NOT close a ⌘Q durability
    /// gap: `performWakeRealignment` already runs inside the `pendingWake` chain, which
    /// `drainPendingOperations()` awaits alongside `pendingWrite`. Round 5 initially recorded such a
    /// gap; verifying the exit paths showed it was already awaited. What it does buy is ordering
    /// against a CONCURRENT transition write — a command the Engineer issues while the wake's title
    /// write is in flight queues behind it — pinned by
    /// `SessionPersistenceCoordinatorTests.wakeTitleWriteQueuesACommandWriteBehindItOnTheChain`
    /// (review round 7, R7-F6; round 5 stated this benefit and nothing asserted it).
    ///
    /// The live path keeps its ordering without the chain: it runs after `performTransitionWrite`
    /// has completed inside the same chained task, and is gated on that write having landed.
    ///
    /// NOT a residual (review round 6, R6-F9, correcting this paragraph a fourth time): an earlier
    /// version of this sentence claimed a ⌘Q landing between the live record write and this
    /// follow-up was uncovered because `flushBeforeExit` "will not await" it. That is false —
    /// verify by grep, per `pendingWrite`'s own instruction: this call executes INSIDE the closure
    /// `attach(to:)` assigns to `self.pendingWrite` (`pendingWrite`'s own bullet 3 says exactly
    /// this), and `flushBeforeExit()` → `drainPendingOperations()` → `drainPendingWrite()` does
    /// `await tail.value` on that whole task — which cannot return until this call has completed
    /// too. The live title write IS drained at exit; what it is not is a separate chain LINK,
    /// which is a different claim.
    private func performTitleWrite(_ name: String, for sessionID: UUID) async {
        do {
            try await store.updateSessionTitle(name, for: sessionID)
            storeRevision += 1
            consecutiveFailures = 0
        } catch {
            await recordWriteFailure()
        }
    }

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

    /// Restore on launch (flow 1) plus the damaged-history check (flow 5) — both triggered by the
    /// same launch entrypoint. Call once, before the menu bar renders.
    func restore() async {
        guard let controller else { return }
        // Enforced, not just documented (round 14, F148 — three rounds of stating this as a
        // precondition let it stay unenforced). Every check below assumes exactly one caller ever
        // reaches it: without this guard, a second call could read a disk row that lagged whatever
        // a wake had already legitimately settled since the first call, and reconcile over it.
        guard !hasCompletedRestore else { return }
        defer { hasCompletedRestore = true }
        do {
            guard let snapshot = try await store.loadLiveSnapshot() else {
                // Fresh install — nothing retained. Already idle by construction; unremarkable.
                lastCase = TimerStateCase(controller.state)
                await checkHistoryForDamage()
                return
            }

            // The status item and popover are live while the read above was in flight, so the
            // Engineer may have started a focus in that window; applying the stored snapshot now
            // would clobber it. `userCommandGeneration > 0` is the sole signal (review F16, round 5
            // F54) — ticks never bump it (`.timer` is the one origin the bump's switch excludes, round 10 F112), and a
            // racing wake can't either: `performWakeRealignment` refuses to run until
            // `hasCompletedRestore` is true, which this call has not yet set (its OWN guard, round
            // 11 F128 — see that guard's doc; not this function's `hasCompletedRestore` guard above,
            // round 14 F148, which only blocks a second call reaching THIS function — round 15,
            // F154 corrected this citation after it named the wrong guard).
            if userCommandGeneration > 0 {
                lastCase = TimerStateCase(controller.state)
                // The snapshot just read may itself describe a focus that finished while the app
                // was closed (AC-04: overtime off, planned length passed) — the Engineer's own
                // command still wins the live session, but that completed focus is not covered by
                // any other write path: the Engineer's own write, chained by `attach`'s closure the
                // moment the command fired, overwrites the single retained row via
                // `upsertSnapshotRow` with no trace of it. `previewReconcile` runs the engine's real
                // `reconcile` against a scratch copy — the live controller is untouched — so this
                // records exactly what `reconcile` says happened, per AC-09, without resurrecting it
                // (review round 11, F127; a prior version of this branch returned unconditionally
                // here, silently discarding that record forever).
                if let emitted = controller.previewReconcile(snapshot) {
                    let advanced = controller.snapshot()
                    lastAttemptedSnapshot = advanced
                    do {
                        // On the chain, same as every other write path (F39/F46) — a ⌘Q racing this
                        // write must drain it too, not just the Engineer's own transition write.
                        try await chainedThrowing {
                            try await self.store.recordCompletedFocus(emitted, advancingTo: advanced)
                        }
                        storeRevision += 1
                        consecutiveFailures = 0
                    } catch {
                        noteUnsavedCompletion()
                        await recordWriteFailure()
                    }
                }
                await checkHistoryForDamage()
                return
            }

            let wasIdle: Bool
            if case .idle = snapshot.state { wasIdle = true } else { wasIdle = false }
            // The spec's AC-05 bundles "corrupt bytes" and "written by an incompatible version"
            // under one outcome. Corrupt bytes throw before we get here (SessionStore); a version
            // mismatch is checked here so the right NOTICE is chosen — this inspects the input's
            // version tag, not the state reconcile computes, so it does not violate AC-09's "never
            // second-guess the engine's result".
            let versionCompatible = snapshot.schemaVersion == TimerEngine.currentSchemaVersion

            isApplyingControlledReconcile = true
            let emitted = controller.reconcile(snapshot)
            isApplyingControlledReconcile = false
            lastCase = TimerStateCase(controller.state)
            // review session-flow round 2, R2-F4: `reconcile()` above DID run `refresh()`
            // internally, which correctly computed these for `emitted` — but `attach`'s own
            // `onStateChange` closure never sees them, because it returns immediately while
            // `isApplyingControlledReconcile` is `true` (AC-08's notification/sound suppression).
            // That suppression is legitimate; silently also dropping the recent-task-history write
            // and the chained-intent persistence is not — AC-08 says the session "is still recorded
            // normally", with no carve-out for its name. Captured here, right after `reconcile`
            // returns, for the same reason the live path captures them at command time: the
            // upcoming `await` could let this state move again before the write below runs.
            //
            // review round 3, S2-F4/R3-F2: on a genuine RELAUNCH (unlike sleep/wake, where the
            // process and its in-memory `inheritedIntent` survive), `controller` is a BRAND-NEW
            // instance — nothing ever called `start(title:)` on this object, so
            // `controller.manualIntentToRecord`/`inheritedIntentToRecord` are unconditionally `nil`
            // here regardless of what actually happened before the app closed. Left uncorrected,
            // the paragraph above overclaimed AC-08's "still recorded normally" for the name
            // specifically, which this path could not yet deliver. The `?? emitted?.title` fallback
            // recovers the HISTORY write (AC-04) for exactly the case it can be recovered: a
            // CHAINED focus's own stored row always has `title == nil` (`inheritedIntentToRecord`'s
            // own doc — the engine clears it on every chain), so a non-nil `emitted.title` can only
            // mean the completing focus was itself a MANUAL start — safe to treat as a manual name
            // here without risking a wrongly-bumped inherited one (AC-14 unaffected). This does
            // NOT recover the persisted CHAINED intent across a full relaunch — that information
            // has no surviving source on this path (there is no in-memory `inheritedIntent` left to
            // read, and the chained row's own `title` is nil by design), unlike wake, where the
            // process never went away.
            let manualIntentToRecordAcrossReconcile = controller.manualIntentToRecord ?? emitted?.title
            // No `inheritedIntentToRecord` capture here, and no title write below (removed, review
            // round 7, R7-F6). For the reason the paragraph above gives, `controller` is brand new on
            // this path, so `inheritedIntentToRecord` is always `nil` — the branch that wrote it
            // could never run in production, no test reached it, and deleting it left the gate green
            // (mutation M14, executed). The live chained intent is persisted on the two paths where
            // it exists: `attach`'s closure and `performWakeRealignment()`.

            // The version tag is not the only way a snapshot can be unrestorable. The engine's
            // validity gate also rejects a negative cycle tally or any negative duration
            // (`Transitions.isValid`), and resets to idle when it does — CONTEXT.md's definition of
            // an unrestorable snapshot is precisely "fails the engine's validity gate". Judging by
            // the version tag alone announced "Resumed your focus session." for a session the
            // engine had just discarded (review 2026-08-05 round 2, F22).
            //
            // This reads the engine's *result* rather than re-deriving validity, so AC-09 still
            // holds — the app never second-guesses reconcile, it only reports what reconcile did. A
            // valid snapshot never lands on `.idle` unless it was already idle, so this detects the
            // reset exactly, without firing on any legitimate restore.
            let engineDiscardedTheSession: Bool
            if case .idle = controller.state, !wasIdle, emitted == nil {
                engineDiscardedTheSession = true
            } else {
                engineDiscardedTheSession = false
            }

            // Decided BEFORE the write, so the notice can ride inside it. sad.md §6 flow 1:
            // "Record any completed focus, advance the snapshot, and mark the restore banner
            // pending — one transaction." Announcing the restore in a second write would let a
            // hard kill land between the two and lose the banner (ADR-0005; review F07).
            let noticeOwed: PendingNotice?
            if !versionCompatible || engineDiscardedTheSession {
                noticeOwed = .unrestorableState
            } else {
                noticeOwed = wasIdle ? nil : .restoreBanner
            }

            let advanced = controller.snapshot()
            lastAttemptedSnapshot = advanced
            do {
                // On the chain (F39), so ⌘Q mid-restore drains this write instead of racing it.
                try await chainedThrowing {
                    if let emitted {
                        try await self.store.recordCompletedFocus(
                            emitted, advancingTo: advanced, markingPending: noticeOwed
                        )
                    } else {
                        try await self.store.saveLiveSnapshot(advanced, markingPending: noticeOwed)
                    }
                }
                if emitted != nil { storeRevision += 1 }
                consecutiveFailures = 0
                // R2-F4: only once the session write above has actually landed — mirrors the live
                // path's own ordering (write, then the two enrichment writes).
                if emitted != nil, let name = manualIntentToRecordAcrossReconcile {
                    await recordTaskName(name)
                }
            } catch {
                if emitted != nil { noteUnsavedCompletion() }
                await recordWriteFailure()
                // The write that was carrying the notice never landed. The atomicity guarantee is
                // about the *success* path, so falling back here loses nothing — but it has to go
                // through `queueNotice`, which degrades to memory when the store refuses. A bare
                // `try? setNoticePending` wrote the notice nowhere and remembered it nowhere, so on
                // an unwritable volume the Engineer was told nothing at all, breaking AC-01's
                // "never discarded unseen" (review 2026-08-05 round 2, F23).
                if let noticeOwed { await queueNotice(noticeOwed) }
            }
        } catch {
            // An unreadable snapshot (SessionStoreError from FocusData, or any other load
            // failure) — the engine is already idle by construction; nothing to reconcile.
            lastCase = TimerStateCase(controller.state)
            // Replace the unreadable row with the engine's (idle) state, carrying the notice in
            // that same write. Two reasons, both AC-05: the notice must appear "once per
            // unrestorable snapshot, not once per launch" — leaving the bad bytes in place
            // re-queued it on every later launch after the Engineer dismissed it — and the
            // notice's own copy ("was reset") has to be true of the store, not just of the
            // in-memory engine (review 2026-08-05, F04).
            do {
                // On the chain (F46), same as the restore success and wake writes (F39) — without
                // this, ⌘Q while this write was in flight lost the "couldn't be restored" notice
                // ADR-0005 made atomic, exactly the failure F39 described for the happy path.
                try await chainedThrowing {
                    try await self.store.saveLiveSnapshot(
                        controller.snapshot(), markingPending: .unrestorableState
                    )
                }
                consecutiveFailures = 0
            } catch {
                await recordWriteFailure()
                // Same reasoning as the branch above (F23): the notice must survive a store that
                // cannot record it, since that store is exactly the one the Engineer needs warning
                // about. AC-05's notice is owed whether or not the reset write landed.
                await queueNotice(.unrestorableState)
            }
        }
        await checkHistoryForDamage()
    }

    /// The tail of the wake-operation chain — the whole read→reconcile→write of
    /// `realignAfterWake()`, not just its write. `flushBeforeExit()` awaits this FIRST (F73): a
    /// wake's read has no equivalent of `restore()`'s `hasCompletedRestore` guard, so without this
    /// a ⌘Q landing during a wake's disk read persisted the un-realigned pre-wake state — the
    /// entire sleep interval silently lost on the next launch.
    /// `@ObservationIgnored` — no view reads it; see `lastCase`'s doc above for the rule.
    @ObservationIgnored
    private var pendingWake: Task<Void, Never>?

    /// Wake realignment (flow 3, spec AC-02/AC-09b) — identical read → reconcile → apply
    /// sequence to `restore()`, but deliberately silent: no notice is ever queued, however many
    /// times the Mac wakes (CONTEXT.md's Restore-vs-wake-alignment distinction). A backward clock
    /// (AC-09b) needs no special handling here — the engine's own elapsed-clamp already preserves
    /// the session; this simply doesn't get in its way.
    ///
    /// A thin, chaining wrapper around `performWakeRealignment()` — chained the same way
    /// transition writes are, so two wakes landing close together never run their reads
    /// concurrently, and exposed as `pendingWake` so `flushBeforeExit()` has something to await
    /// for the WHOLE operation, not only its final write (F73).
    ///
    /// Deferred while a local-data reset holds this coordinator (app-chrome-settings ADR-0003): a
    /// realignment reads and writes the very store the reset is emptying. `endLocalDataReset` runs
    /// it after a failed removal and drops it after a successful one, when the engine is idle and
    /// there is nothing left to realign.
    func realignAfterWake() async {
        await beginWakeRealignment()?.value
    }

    /// The synchronous half of `realignAfterWake()`: defers the realignment or chains it onto
    /// `pendingWake` before returning, and returns the chained task (`nil` when deferred).
    /// `AppLifecycleObserver` calls this straight from the wake notification, with no `Task` hop
    /// first, so the realignment is pending — and `awaitWakeSettled()` waits for it — from the
    /// moment the notification is delivered. With the hop, a shortcut press handled in between
    /// found nothing pending and acted on the pre-sleep state (global-hotkeys review F4).
    @discardableResult
    func beginWakeRealignment() -> Task<Void, Never>? {
        if localDataResetHold != .none {
            isLocalDataResetWakeDeferred = true
            return nil
        }
        let previous = pendingWake
        let task = Task { @MainActor [weak self] in
            await previous?.value
            await self?.performWakeRealignment()
        }
        pendingWake = task
        return task
    }

    /// Returns once no wake realignment is in flight (global-hotkeys ADR-0004, AC-09): a shortcut
    /// press waits on this so it acts on the state the timer is in after catching up with sleep,
    /// never on the pre-sleep one. Returns at once when nothing is pending — including when a reset
    /// deferred the realignment (`realignAfterWake()` then sets no `pendingWake`; the reset holds
    /// the start latch and no session runs, so there is nothing for a press to race). Loops so a
    /// wake chained while it waited is awaited too. Waits indefinitely — the caller bounds it.
    func awaitWakeSettled() async {
        while let tail = pendingWake {
            await tail.value
            if pendingWake == tail { return }
        }
    }

    private func performWakeRealignment() async {
        guard let controller else { return }

        // Defer entirely to `restore()` while it hasn't yet completed. Reconciling and writing
        // here can otherwise race ahead of a launch `restore()`'s own still-in-flight read: for an
        // incompatible-version row, this call's `reconcile` correctly resets it to idle and writes
        // that fresh, valid row back — silently, per AC-02 — before `restore()`'s read (which can
        // sample the row at completion) ever sees the bytes that made it unrestorable. `restore()`
        // then reads back a valid idle row and concludes nothing was wrong, permanently losing
        // AC-05's notice along with the only evidence that would have proven it necessary (review
        // round 11, F128). Nothing is lost by waiting: `restore()`'s own reconcile computes the
        // identical elapsed-since-`capturedAt` math this call would, on the same retained row, so a
        // wake landing in this narrow window is fully subsumed by the restore that is already
        // about to run — only the double-write's ability to clobber `restore()`'s evidence is
        // removed.
        guard hasCompletedRestore else { return }

        // Drain any in-flight transition write before reading, mirroring `flushBeforeExit` — for
        // the identical reason (F17): the stored row lags the engine while a write is merely
        // outstanding, not only while writes are failing. Without this, a wake landing mid-write
        // could read the stale pre-write row and reconcile it, silently reverting the Engineer's
        // own action in memory (the F06 failure mode on the in-flight branch rather than the
        // failing one — review round 6, F65). A single await is not enough (F72), same reasoning
        // as `flushBeforeExit`. WRITE-only, never the combined drain: `pendingWake` already points
        // to the task wrapping this very call, so draining it here would deadlock (F80's doc).
        await drainPendingWrite()

        // The READ is deliberately outside the write's `do`. Folding it in fed a failed
        // `loadLiveSnapshot()` to `recordWriteFailure()`, so an unreadable snapshot at wake told the
        // Engineer "this session currently can't be saved" while writes were perfectly healthy —
        // the same conflation F08 fixed for the history read. It also compounded: the counter it
        // wrongly incremented is what `freshestSnapshotForWake` branches on, so a read-only failure
        // permanently switched wake to the in-memory anchor and ignored a healthy stored row from
        // then on (review 2026-08-05 round 2, F24). A read that fails at wake simply means there is
        // nothing to realign against; no AC covers it and no counter should move.
        let generationBeforeRead = owedWriteGeneration
        let snapshot: Snapshot?
        do {
            snapshot = try await freshestSnapshotForWake()
        } catch {
            return
        }
        guard let snapshot else { return }

        // Anything that owed a write during the read above must win over the pre-sleep snapshot just
        // read — the same F16/F54 shape `restore()` already guards, on the wake path (round 8, F85).
        // `restore()` can additionally check "is the engine idle right now", but wake's read commonly
        // starts with a session already running, so only the generation moving proves something
        // happened DURING this specific window.
        //
        // The OWED-WRITE counter, not `userCommandGeneration`: unlike `restore()`, this call must
        // also yield to a case-crossing TICK, because reconciling the row it read would revert the
        // transition that tick just made and drop the write it owes (round 10, F112 — the two
        // callers ask different questions of the same event; see both counters' docs).
        guard owedWriteGeneration == generationBeforeRead else { return }

        // Whether the write below is recording a completed focus — read by the `catch`, which also
        // catches failures from before `reconcile` ran and must not report those as a lost session.
        var isRecordingCompletedFocus = false
        do {
            isApplyingControlledReconcile = true
            let emitted = controller.reconcile(snapshot)
            isApplyingControlledReconcile = false
            lastCase = TimerStateCase(controller.state)
            // R2-F4, same reasoning as `restore()`'s manual-intent capture above: `reconcile()` just
            // computed these via its internal `refresh()`, but `attach`'s closure never sees them
            // while `isApplyingControlledReconcile` is `true`. Unlike `restore()`, the inherited
            // intent is live here — the process, and `controller`, never went away.
            let manualIntentToRecordAcrossReconcile = controller.manualIntentToRecord ?? emitted?.title
            let inheritedIntentToRecordAcrossReconcile = controller.inheritedIntentToRecord

            let advanced = controller.snapshot()
            lastAttemptedSnapshot = advanced
            // On the chain (F39) for the same reason restore is: a wake write must not be racing
            // an exit flush or a transition write the Engineer started right after waking.
            isRecordingCompletedFocus = emitted != nil
            try await chainedThrowing {
                if let emitted {
                    try await self.store.recordCompletedFocus(emitted, advancingTo: advanced)
                } else {
                    try await self.store.saveLiveSnapshot(advanced)
                }
            }
            if isRecordingCompletedFocus { storeRevision += 1 }
            isRecordingCompletedFocus = false
            consecutiveFailures = 0
            if let emitted {
                if let name = manualIntentToRecordAcrossReconcile {
                    await recordTaskName(name)
                }
                if let name = inheritedIntentToRecordAcrossReconcile {
                    // On the chain (round 5, R5-F5): `chainedThrowing` above has already returned,
                    // so `pendingWrite` holds a completed task and linking on cannot self-await —
                    // unlike the live call site. What the link buys here is ORDER, not exit
                    // durability (`flushBeforeExit()` drains `pendingWake`, which wraps this whole
                    // call): a command write the Engineer issues meanwhile queues behind this one.
                    // Pinned by `wakeTitleWriteQueuesACommandWriteBehindItOnTheChain` (R7-F6).
                    try? await chainedThrowing {
                        await self.performTitleWrite(name, for: emitted.id)
                    }
                }
            }
        } catch {
            // No AC covers a load failure specifically at wake (as opposed to launch); treated as
            // an ordinary write-path failure feeding the AC-10 counter.
            if isRecordingCompletedFocus { noteUnsavedCompletion() }
            await recordWriteFailure()
        }
    }

    /// Durability at exit (`sad.md` §8 "Durability at exit", spec §6): the one write this
    /// coordinator deliberately **awaits** rather than fire-and-forgets.
    /// `AppDelegate.applicationShouldTerminate` → `AppComposition.terminate` calls this and
    /// answers `.terminateLater`, holding the terminate reply until this returns **or**
    /// `terminateFlushTimeout` elapses — whichever lands first, because `awaitWithTimeout`
    /// abandons the loser rather than joining it (point 2 below states the same bound from the
    /// loop's side; `CompositionPersistenceTests` pins the timeout half). So the final transition
    /// is durable before the process ends *unless* that bound trips — or a local-data reset still
    /// holds this coordinator, when no snapshot is written at all (see the check in the loop).
    ///
    /// Not `AppLifecycleObserver` — that type owns the wake notification only, no terminate hook
    /// (review round 19, F162). `sad.md` §5/§8 still assign the hook there; that mismatch is the
    /// deferred open question in `spec.md` §8, not a description of what ships.
    func flushBeforeExit() async {
        // A note the Engineer has just saved is not on either chain drained below
        // (`pendingWrite`'s "SCOPE OF THIS LIST"), so it is waited for on its own. First, and
        // before the `controller` guard, because nothing below may return while a note is still on
        // its way to the store: the restore guard further down returns without writing. A write
        // that hangs is cut off by the same `terminateFlushTimeout` that bounds this whole call.
        // Pinned by `exitFlushWaitsForAnInFlightNote` (fix record 2026-12-19-note-lost-on-quit).
        await drainEnrichmentWrites()
        guard let controller else { return }
        // Drains any in-flight WAKE (its whole read+reconcile+write, F73) and any in-flight
        // TRANSITION write (F17), looping until neither has anything new to await (F72, F80): a
        // wake's read has nothing on `pendingWrite` for its duration — the same unsafe window F45
        // identified for `restore()` — and a single read of either chain missed work that arrived
        // while this function was awaiting the other one.
        //
        // The write below is ALSO a real `await`, so it opens the identical window one statement
        // later: something (most concretely a wake) can start while THIS write is in flight, and
        // a single write-then-return would persist whatever `controller.snapshot()` was BEFORE
        // that arrival — the same loss, just narrower (round 9, F100; a prior version of this
        // comment called that residual "materially smaller… a single fast store call, not a disk
        // read", which is false: `FocusBarApp.swift`'s `terminateFlushTimeout` exists precisely
        // because this call has no bound and a stuck volume is a more common failure moment AT
        // QUIT than at launch — up to 5 s, not negligible). So the whole drain-then-write is
        // looped: after the write, if either chain moved DURING it, the write's own result is
        // stale and must be superseded — drain again (folding in whatever just arrived) and issue
        // a fresh write against the now-settled state.
        //
        // **Why the unbounded loop terminates.** An earlier version of this note claimed "nothing
        // keeps injecting new work into a coordinator whose controller only this function is driving
        // at this point in the app's lifecycle". Both clauses are false (round 10, F121):
        // `SessionController`'s tick loop is still live for the whole of the flush — a quit does not
        // stop it — and the wake observer is still installed, which is precisely the premise of this
        // function's own regression tests. The real bound is two-part:
        //  1. The supply of chain-moving events is finite — CONDITIONAL on `autoStartEnabled: false`
        //     currently being in effect for THIS Engineer: a same-case tick owes no write and moves
        //     neither chain (see `attach`'s closure), so only CASE-CROSSING ticks re-arm the loop,
        //     and a segment sequence can cross a finite number of boundaries without a new command
        //     (`.focus`→`.overtime` once, a focus expiring once, a break ending once) — ONLY
        //     because nothing auto-chains into the next segment (round 11, F131: an earlier version
        //     of this point omitted that condition; with auto-start on, `settleFocusBoundary` and
        //     `completeBreak`, `Packages/FocusCore/Sources/FocusCore/Engine/Transitions.swift`, chain
        //     focus↔break indefinitely, and point 1 alone would not bound the loop). Wakes are
        //     external OS events, not something this loop generates.
        //
        //     Corrected (review round 16, stage-2): this point previously cited `autoStartEnabled:
        //     false` as `AppSettings.mvpDefaults`' fixed value, as though every launch had it off.
        //     The settings-presets feature made auto-start Engineer-settable and persisted
        //     (`SettingsController.setAutoStartEnabled`, restored at launch via
        //     `loadSettingsAtLaunch`) — `mvpDefaults` is now only the never-normally-reached
        //     fallback (`AppSettings.mvpDefaults`'s own doc). For any Engineer who currently
        //     has auto-start ON, point 1 does NOT bound the loop at all, same as F131 already
        //     described for that setting; point 2 below is the sole bound in that case, not merely
        //     a backstop "not normally needed".
        //  2. `AppComposition.terminate` races this entire call against `terminateFlushTimeout`
        //     using `awaitWithTimeout`, which ABANDONS the loser rather than joining it — so even a
        //     pathologically re-armed loop cannot delay `reply(true)` past that bound, and the app
        //     stays quittable. That is the guarantee the app actually rests on; point 1 is a bound
        //     only while auto-start is off — no longer the safe assumption it once was, now that
        //     it's an Engineer setting rather than a fixed default.
        await drainPendingOperations()

        // Guard 2 of F45's fix (the composition root supplies guard 1: awaiting the launch restore's
        // own Task before ever calling this). Even so, defend here: a flush landing before
        // `restore()` has completed AND before any real transition has happened has no grounds to
        // believe `.idle` is true — `restore()` may still be mid-read, about to apply something else
        // entirely. Writing here would race ahead of that and silently discard it.
        //
        // Checked ONCE, outside the loop, which is what it always effectively was: it used to sit
        // inside, reading as per-iteration protection, but the write below sets `lastAttemptedSnapshot`
        // unconditionally, so from the second iteration onward the condition was trivially true and
        // the guard could never fire (round 10, F126). Note this still runs AFTER the first drain, not
        // before it — returning here must not abandon an in-flight wake or transition write, so the
        // drain is not something to skip on the way out.
        guard hasCompletedRestore || lastAttemptedSnapshot != nil else { return }

        while true {
            // While a local-data reset holds this coordinator, the store is being emptied or has
            // just been: a snapshot written now would put the session the Engineer asked to remove
            // back into it (review 2026-12-19, finding 2). `AppComposition.terminate` waits for the
            // reset to end before calling this, so this is reached only when that wait timed out —
            // and then writing nothing is the lesser loss: if the removal goes on to fail, the
            // store still holds the snapshot from before the hold, missing only what changed
            // during it. Checked on every pass, since each write below is an `await`.
            if localDataResetHold == .holding { return }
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

    /// Told at composition time that the store is the in-memory fallback: writes will succeed but
    /// nothing survives quit, so the write-failure counter can never notice. Warn immediately
    /// instead — AC-10's "never silently presents an unsaved session as a protected one" (F02).
    ///
    /// Uses `.historyUnavailable`, not `.writeFailure` (T8, AC-11 misattribution fix): the truth
    /// of an in-memory fallback is that the on-disk history could not be opened (or a migration
    /// failed, or was still running at `AppComposition.storeOpenTimeout`) and has NOT been
    /// discarded — not that the current session may
    /// not be saved, which is what the pre-fix code told the Engineer.
    func markStoreNotDurable() {
        isStoreDurable = false
        undurableNotices.insert(.historyUnavailable)
        // Routed through the rank-respecting path (review round 14, stage-2 minor), not a blind
        // assignment: today this is only ever reached at composition time
        // (`AppComposition.makePersistence`), before `attach(to:)`/`restore()` ever run, so
        // `pendingNotice` is always nil here in production — but that was call-site discipline,
        // not a code-level guarantee, and `offerNoticeCandidate` already exists specifically so a
        // notice can never silently downgrade a higher-ranked one already pending.
        offerNoticeCandidate(.historyUnavailable)
    }

    /// Set once at composition time by `markStoreNotDurable()`; read by `commitSettings` so a
    /// settings write into the fallback container re-warns instead of reporting a clean success
    /// (F14 above). `@ObservationIgnored` — no view reads it directly; see `lastCase`'s doc above
    /// for the rule this follows (review round 2, G10: this property had drifted from it).
    @ObservationIgnored
    private var isStoreDurable = true

    // MARK: Local-data reset (app-chrome-settings ADR-0002, ADR-0003, ADR-0004)

    /// Whether stored data can be reached this launch — false when the store fell back to memory
    /// (`markStoreNotDurable()`; CONTEXT, "Stored data not reachable this launch"). A reset is
    /// refused then: it could neither read nor remove what is on disk, and would empty only this
    /// launch's in-memory copy while saying the history was gone (spec AC-14). A read-only view of
    /// `isStoreDurable`.
    var canReachStoredData: Bool { isStoreDurable }

    /// Whether the launch `restore()` has returned. A reset is refused before it has: the restore
    /// still owns the engine and the snapshot, and would write the restored session straight back
    /// into the store the reset just emptied (ADR-0003). A read-only view of `hasCompletedRestore`.
    var hasFinishedLaunchRestore: Bool { hasCompletedRestore }

    /// The counts the reset's confirmation names (spec AC-09). Throws when there is no reset port,
    /// rather than answering zeros: "nothing stored" and "could not count" must not look alike.
    func localDataCounts() async throws -> LocalDataCounts {
        guard let localDataResetter else { throw LocalDataResetUnavailable() }
        return try await localDataResetter.localDataCounts()
    }

    /// Whether the store holds any record other than the live snapshot — the stored half of the
    /// first-launch decision (first-run-onboarding ADR-0001, spec AC-06). The one path to that read,
    /// like every other store access.
    ///
    /// Throws, rather than answering `false`, when stored data cannot be reached this launch: the
    /// in-memory fallback is empty by construction, so reading it would call every such launch a
    /// first launch and show the welcome each time (spec AC-06, the unreachable-store bullet). The
    /// port is not even asked then (`FirstLaunchRecordReadTests.notDurableThrows`). Throws too with
    /// no reset port, for `localDataCounts()`'s reason.
    func holdsAnyRecord() async throws -> Bool {
        guard isStoreDurable else { throw StoredDataNotReachable() }
        guard let localDataResetter else { throw LocalDataResetUnavailable() }
        return try await localDataResetter.holdsAnyRecord()
    }

    /// Where the coordinator stands in a reset. `.holding` from `beginLocalDataReset()` until
    /// `endLocalDataReset` decides; `.replaying` while a failed reset's held writes are written back,
    /// so a write arriving during the replay queues behind them instead of overtaking an older one
    /// (two mute toggles held in order must land in that order).
    enum LocalDataResetHold: Equatable { case none, holding, replaying }

    /// See `LocalDataResetHold`. `@ObservationIgnored` — no view reads it; see `lastCase`'s doc for
    /// the rule.
    @ObservationIgnored
    private(set) var localDataResetHold: LocalDataResetHold = .none

    /// A write that arrived while the reset held this coordinator, waiting to be replayed (the
    /// removal failed, so the store is as it was and the write still belongs in it) or discarded
    /// (the removal succeeded, and the write would put back data the Engineer asked to remove —
    /// a note on a session that no longer exists, a settings commit of values the reset replaced).
    private struct HeldWrite {
        let replay: @MainActor () async -> Void
        let discard: @MainActor () -> Void
    }

    /// Arrival order is replay order. `@ObservationIgnored` — no view reads it.
    @ObservationIgnored
    private var heldLocalDataResetWrites: [HeldWrite] = []

    /// How many writes are waiting on the reset — for a test to know every write it issued has
    /// reached the hold before it decides the outcome.
    var heldLocalDataResetWriteCount: Int { heldLocalDataResetWrites.count }

    /// A state change whose write the hold suppressed (see `attach(to:)`), owed if the reset fails.
    @ObservationIgnored
    private var stateWriteSuppressedByLocalDataReset = false

    /// A wake that arrived during the hold (see `realignAfterWake()`).
    @ObservationIgnored
    private(set) var isLocalDataResetWakeDeferred = false

    /// How many resets have removed the stored data. A held write is discarded by reporting
    /// success, so its caller cannot tell "written" from "superseded by the reset" by the answer
    /// alone — and a caller that acts on the answer afterwards would undo the reset in memory. The
    /// settings commit in `AppComposition.wirePersistence` applied the discarded rhythm to the
    /// engine that way, leaving the next session on the edits the reset had replaced (review
    /// 2026-12-19, finding 1; spec AC-15). A caller reads this before its write and skips its
    /// follow-up when it has moved. Advanced by `endLocalDataReset(removed: true)` before any held
    /// write is resumed. `@ObservationIgnored` — no view reads it.
    @ObservationIgnored
    private(set) var localDataResetGeneration = 0

    /// Callers of `awaitLocalDataResetEnd()` waiting for the hold to end. `@ObservationIgnored` —
    /// no view reads it.
    @ObservationIgnored
    private var localDataResetEndWaiters: [CheckedContinuation<Void, Never>] = []

    /// Returns once no reset holds this coordinator — at once if none does. For the quit path
    /// (`AppComposition.terminate`): a ⌘Q while the store is being emptied must neither cut the
    /// removal off nor write the live snapshot into the store between the removal and the reset's
    /// own return to idle (review 2026-12-19, finding 2). Resumed by `endLocalDataReset` on both
    /// outcomes, after every held write has been replayed or discarded.
    func awaitLocalDataResetEnd() async {
        guard localDataResetHold != .none else { return }
        await withCheckedContinuation { localDataResetEndWaiters.append($0) }
    }

    private func resumeLocalDataResetEndWaiters() {
        let waiters = localDataResetEndWaiters
        localDataResetEndWaiters = []
        for waiter in waiters { waiter.resume() }
    }

    /// Suspends the caller until the reset ends: `replay` runs, and its result is returned, if the
    /// removal failed; `discarded` is returned if it succeeded. A discarded write reports success —
    /// the reset superseded it, so there is no failure to warn about and no banner is raised for it.
    private func holdUntilLocalDataResetEnds<T: Sendable>(
        discarded: T, replay: @escaping @MainActor () async -> T
    ) async -> T {
        await withCheckedContinuation { (continuation: CheckedContinuation<T, Never>) in
            heldLocalDataResetWrites.append(HeldWrite(
                replay: { continuation.resume(returning: await replay()) },
                discard: { continuation.resume(returning: discarded) }
            ))
        }
    }

    /// Starts holding for a reset (ADR-0003, option 1). From here until `endLocalDataReset`:
    /// state-change writes are suppressed, enrichment and settings writes are held in arrival
    /// order, and a wake realignment is deferred. Called on the main actor at confirmation, before
    /// the reset's first `await`, together with `SessionController.takeStartLatch()` — the two
    /// halves of "nothing new reaches the store while it is being emptied". Pause, Resume and Stop
    /// keep working; only their snapshot writes wait.
    func beginLocalDataReset() {
        assert(localDataResetHold == .none, "a reset is already holding this coordinator")
        localDataResetHold = .holding
    }

    /// Removes every stored kind in one transaction (ADR-0002) once nothing older can land after it:
    /// the session and wake chains are drained (`drainPendingOperations()`), then every enrichment
    /// write and every settings commit already in flight (`drainEnrichmentWrites()`,
    /// `drainSettingsCommits()`). Writes that arrive from here on are held
    /// (`beginLocalDataReset()` must have run). Throws the port's failure untouched — the store is
    /// then exactly as it was — or `LocalDataResetUnavailable` with no port.
    func removeAllLocalData() async throws {
        assert(localDataResetHold == .holding, "removeAllLocalData() outside beginLocalDataReset()")
        guard let localDataResetter else { throw LocalDataResetUnavailable() }
        await drainPendingOperations()
        await drainEnrichmentWrites()
        await drainSettingsCommits()
        try await localDataResetter.removeAllLocalData()
    }

    /// Ends the hold. After a failed removal (`removed: false`) the store is as it was, so what was
    /// held belongs in it: the suppressed state change is written once, the held writes are replayed
    /// in arrival order — new writes queue behind them until the last one lands — and a deferred
    /// wake realigns. After a successful one, held writes are discarded and a deferred wake dropped.
    /// The reset calls this last, after its own return to idle, so that change's write is
    /// suppressed too (ADR-0003: "return the engine to idle with its write suppressed").
    func endLocalDataReset(removed: Bool) async {
        if removed {
            localDataResetGeneration += 1
            let discarded = heldLocalDataResetWrites
            heldLocalDataResetWrites = []
            stateWriteSuppressedByLocalDataReset = false
            isLocalDataResetWakeDeferred = false
            localDataResetHold = .none
            for write in discarded { write.discard() }
            resumeLocalDataResetEndWaiters()
            return
        }
        localDataResetHold = .replaying
        if stateWriteSuppressedByLocalDataReset {
            stateWriteSuppressedByLocalDataReset = false
            // Chained like `attach`'s writes, so it lands behind anything still on the chain.
            let previous = pendingWrite
            pendingWrite = Task { @MainActor [weak self] in
                await previous?.value
                await self?.performTransitionWrite(emitting: nil)
            }
        }
        while !heldLocalDataResetWrites.isEmpty {
            let next = heldLocalDataResetWrites.removeFirst()
            await next.replay()
        }
        localDataResetHold = .none
        if isLocalDataResetWakeDeferred {
            isLocalDataResetWakeDeferred = false
            await realignAfterWake()
        }
        resumeLocalDataResetEndWaiters()
    }

    /// This coordinator's part of the first-launch re-seed after a successful removal (ADR-0004):
    /// everything it remembers in memory about data that no longer exists — the notices on screen,
    /// the three failure counters and the failing kinds behind them, the task names waiting for a
    /// retry, the unsaved-completion stamp and the wake anchor. The queued notices themselves were
    /// stored with the live snapshot and went with it. `storeRevision` advances so `TodayModel` and
    /// the focus picker's recent names re-read the emptied store.
    ///
    /// `.historyUnavailable` is kept if the store is not durable — a reset is refused then
    /// (`canReachStoredData`), so this is a guard, not a path.
    func resetToFirstLaunch() {
        pendingNotice = nil
        pendingSettingsNotice = nil
        undurableNotices = isStoreDurable ? [] : [.historyUnavailable]
        consecutiveFailures = 0
        consecutiveSettingsWriteFailures = 0
        consecutiveEnrichmentWriteFailures = 0
        failingEnrichmentWriteKinds = []
        unsavedTaskNames = []
        lastUnsavedCompletionAt = nil
        lastAttemptedSnapshot = nil
        storeRevision += 1
    }

    /// Re-reads which notices are pending and picks the one to show, by priority. Called when the
    /// popover is about to open (spec AC-01/05/05b/10: "the next popover open").
    ///
    /// Merges the durable flags with `undurableNotices` — notices the store refused to accept. A
    /// store too broken to record the write-failure notice is exactly the store the Engineer most
    /// needs warning about, so those are still shown, just not across a relaunch (ADR-0005's
    /// "degrade to in-memory for this session").
    func refreshPendingNotice() async {
        let pending = await allPendingNotices
        pendingNotice = Self.noticePriority.first { pending.contains($0) }
        pendingSettingsNotice = Self.settingsNoticePriority.first { pending.contains($0) }
    }

    /// Every notice currently pending, durable and in-memory together — not just the one
    /// `pendingNotice` surfaces by priority. `pendingNotice` is a single nullable field, so a test
    /// that only checks it against every OTHER class is tautological the moment the first
    /// `== expected` assertion holds (review 2026-08-22, F8): this exposes the real underlying set,
    /// which can genuinely hold more than one member even though only its highest-priority entry is
    /// ever shown.
    var allPendingNotices: Set<PendingNotice> {
        get async {
            let durable = (try? await store.pendingNotices()) ?? []
            return durable.union(undurableNotices)
        }
    }

    /// Durably clears the currently shown notice, then re-checks for another pending one.
    ///
    /// `undurableNotices.remove(notice)` only clears the in-memory **degradation** flag — the one
    /// `queueNotice` sets when the store itself refused to persist the notice. For a notice that
    /// WAS durably stored, `try?` here silently drops a failed clear-write, and
    /// `refreshPendingNotice()` then re-reads the store, finds the flag still set, and re-shows the
    /// same banner: dismissal is non-functional in exactly that case, not merely non-durable. A
    /// comment here once claimed the opposite — that dismissal always survives in memory even when
    /// the durable clear fails — which is F19's *proposed* resolution, still open in spec §8, not
    /// what this code does (review 2026-08-05 round 4, F50).
    func dismissNotice() async {
        guard let notice = pendingNotice else { return }
        await dismissNotice(notice)
    }

    /// Dismisses a SPECIFIC notice, whether or not it is currently `pendingNotice` (review round 5,
    /// NEW-1b): the settings window's dismiss button shows `pendingSettingsNotice`, which can
    /// legitimately differ from the globally-ranked `pendingNotice` when a session notice outranks
    /// it — dismissing via the no-argument overload above would then have cleared the WRONG
    /// (session) notice, since it only ever looks at `pendingNotice`.
    func dismissNotice(_ notice: PendingNotice) async {
        undurableNotices.remove(notice)
        try? await store.setNoticePending(notice, false)
        await refreshPendingNotice()
    }

    /// AC-05b: a damaged history row is excluded, never all-or-nothing — this only queues the
    /// notice; it never blocks or alters the snapshot's own restore outcome above.
    private func checkHistoryForDamage() async {
        do {
            let result = try await store.loadHistory()
            if result.hadDamagedRecords {
                try await store.setNoticePending(.damagedHistory, true)
            }
        } catch {
            // A history READ failure is not a write failure. Feeding it to the AC-10 counter told
            // the Engineer "this session currently can't be saved" while writes were perfectly
            // healthy — false, and it masks the real damaged-history story (review F08). The AC-10
            // counter stays confined to the four write paths sad.md §8 names.
            await noteHistoryUnreadable()
        }
    }

    /// AC-10: from the second consecutive failure onward, tell the Engineer the session cannot be
    /// saved. Two things this must survive (review F03): the notice write can itself fail on the
    /// very store that is failing, so it degrades to memory (ADR-0005); and it is re-attempted on
    /// every later failure, not only the second, so a store that recovers still ends up durable.
    private func recordWriteFailure() async {
        consecutiveFailures += 1
        guard consecutiveFailures >= 2 else { return }
        await queueNotice(.writeFailure)
    }

    /// A history that cannot be read is reported as damaged history — the honest message — and
    /// never as a write failure.
    private func noteHistoryUnreadable() async {
        await queueNotice(.damagedHistory)
    }

    /// Mark a notice pending durably if the store will take it, in memory if it will not.
    ///
    /// Checks `notice.isDurable` FIRST (review round 17, stage-2), rather than always attempting
    /// `store.setNoticePending` and reading a non-throwing return as proof of durability: for a
    /// memory-only kind (see `PendingNotice.isDurable`'s own doc — verify against that switch, not
    /// against a remembered count here; S2-F8, review round 3, found this comment's own count had
    /// already gone stale once), `SessionStore.setNoticePending` is a documented no-op — it returns
    /// successfully without writing anything, since a memory-only kind carries no column on the
    /// stored row. The OLD shape here would have called `undurableNotices.remove
    /// (notice)` on that successful-but-empty return, silently ERASING the in-memory record of a
    /// notice `markStoreNotDurable()` (or a future caller) had inserted — the notice would then
    /// vanish from `allPendingNotices` on the next `refreshPendingNotice()`, unseen, the exact
    /// thing ADR-0005 exists to prevent. Not reachable through any call site today (`queueNotice`
    /// is currently called only with `.writeFailure`/`.damagedHistory`, both durable) — closed
    /// before a FUTURE call site could trip it, rather than left to call-site discipline alone.
    private func queueNotice(_ notice: PendingNotice) async {
        if notice.isDurable {
            do {
                try await store.setNoticePending(notice, true)
                undurableNotices.remove(notice)
            } catch {
                undurableNotices.insert(notice)
            }
        } else {
            undurableNotices.insert(notice)
        }
        if pendingNotice == nil || Self.rank(notice) < Self.rank(pendingNotice!) {
            pendingNotice = notice
        }
    }

    private static func rank(_ notice: PendingNotice) -> Int {
        noticePriority.firstIndex(of: notice) ?? noticePriority.count
    }

    /// Offers `notice` as a candidate for both `pendingNotice` (global ranking) and, when it is one
    /// of the settings kinds (`settingsNoticePriority`), `pendingSettingsNotice` (settings-scoped
    /// ranking) — the call
    /// site every settings-notice-setting branch above shares, so the two fields stay in sync there
    /// (review round 5, NEW-1b). `queueNotice` below sets `pendingNotice` alone through a separate
    /// path — harmless today since it is only ever called with non-settings kinds (`.writeFailure`,
    /// `.damagedHistory`), but the "in sync" guarantee rests on that call-site discipline, not on
    /// any code-level constraint (review round 6, RD6-4 — this comment previously overclaimed the
    /// two fields "can never drift out of sync").
    private func offerNoticeCandidate(_ notice: PendingNotice) {
        if pendingNotice == nil || Self.rank(notice) < Self.rank(pendingNotice!) {
            pendingNotice = notice
        }
        if let settingsRank = Self.settingsNoticePriority.firstIndex(of: notice) {
            if pendingSettingsNotice == nil || settingsRank < (Self.settingsNoticePriority.firstIndex(of: pendingSettingsNotice!) ?? Int.max) {
                pendingSettingsNotice = notice
            }
        }
    }
}

/// Thrown by the coordinator's reset methods when it was built without a reset port — never a
/// silent zero or a silent success (app-chrome-settings ADR-0002).
struct LocalDataResetUnavailable: Error, Equatable {}

/// Thrown by `holdsAnyRecord()` in a launch whose store fell back to memory (CONTEXT, "Stored data not
/// reachable this launch") — so the first-launch decision can tell "could not tell" from "nothing".
struct StoredDataNotReachable: Error, Equatable {}

/// Carries an error out of the write chain's non-throwing `Task` back to the caller that owned it.
/// `@MainActor` throughout, so a plain reference type is sufficient.
@MainActor
private final class ThrownError {
    var error: Error?
}

/// The case-only view of `TimerState` — the transition-detection comparator. Deliberately
/// discards every associated value (`remaining`, `elapsed`, …), which is what keeps a same-case
/// tick from ever looking like a transition.
enum TimerStateCase: Equatable {
    case idle, focus, overtime, breakRunning, paused, awaitingNext

    init(_ state: TimerState) {
        switch state {
        case .idle: self = .idle
        case .focus: self = .focus
        case .overtime: self = .overtime
        case .breakRunning: self = .breakRunning
        case .paused: self = .paused
        case .awaitingNext: self = .awaitingNext
        }
    }
}

extension SessionPersistenceCoordinator: TransitionFanOutTracking {}

// MARK: - Worklog read types (today-worklog T7)

/// The two worklog ports as one dependency. `WorklogStore` implements both.
typealias WorklogStoring = WorklogReading & WorklogPreferenceStoring

/// Why the record of a day may be missing a session (today-worklog ADR-0002, spec AC-13).
enum WorklogIncompleteness: Hashable, Sendable {
    /// A stored session inside the requested interval is damaged and was skipped.
    case damagedRecord
    /// The store could not be opened at launch; what is held is this launch's only, and not kept.
    case storeNotDurable
    /// A focus completed during this launch, inside the requested interval, and its record could
    /// not be saved.
    case unsavedCompletion
}

/// The result of `SessionPersistenceCoordinator.readWorklogDay(from:before:)`. A failed read is a
/// case of its own so that it can never be mistaken for a day with no sessions (spec AC-12).
enum WorklogDayOutcome: Equatable, Sendable {
    case loaded(WorklogDayRead, incomplete: Set<WorklogIncompleteness>)
    case failed
}
