# FocusBar — Technical Report — Part 13

> **Milestone:** none of its own — fixes on top of `v0.5.0`, listed under `[Unreleased]` in
> `CHANGELOG.md` · **Status:** merged via PR #12, not tagged (see §9)
> **Features touched:** `session-flow`, `settings-presets`, the build configuration · **Size:** S ·
> **Surface:** none visible in normal use — the quit path, the launch path, the app's version string
> **Head:** `388b1c4` — the three changes' source as one committed step, taken from `main` at
> `a0ebfb7` onto `16308c1` · **Feature range:** `HEAD^..HEAD`
> This single file **is** this part's report — narrative + the curated key source code inline. Parts
> are numbered per shipped feature/release, not keyed to calendar time — see
> `docs/conventions/part-reports.md`.

---

## 1. Executive summary

Three debts that every recent part report restated in its §11 are cleared:

1. **A note being saved when the app quits is no longer lost.** The exit flush waited for session
   writes only. A note is written on a separate path, so quitting in the moment a note save took
   could end the process before the note reached the store. Carried since part 8 (review round 5
   of `session-flow`, R5-F16).
2. **A store open that hangs at launch no longer freezes the app.** The store was opened on the
   main thread with no limit, and a hung open or migration froze the app with no message. Launch
   now waits at most 10 s, then carries on without history for that launch and says the history
   could not be opened. Carried since part 3 (review round 3 of `settings-presets`, H10).
3. **The app reports its version as 0.5.0.** `MARKETING_VERSION` had read 0.1.0 through the
   `v0.4.0` and `v0.5.0` tags.

**6 files, +287 / −25: +133 / −21 in production code and `project.yml` (much of it doc comments), +154 / −4 in tests.**

**How it's proven:**

- Each code fix has a pinning test that failed first, on its assertion, and passes now (§6).
- `make vet && make test` at `388b1c4` on the applied patch chain: exit 0 — FocusCore 89,
  FocusData 83, app bundle 802 (801 passed, 1 skipped), no test-host restart.
- The launch benchmarks, which go through the changed open, measured 29 ms from launch to the
  correct state and 10 ms for a 1000-record upgrade (§6).
- CI was green on PR #12 and on `main` after the merge (§6).

**What it does not prove:** neither code fix was seen in the running app (§8), and there was no
independent review (§7). The 2000 ms upgrade budget is still enforced by the benchmark only: an
open slower than that but inside 10 s completes with no notice (§4, §11).

---

## 2. Product goal & the problem

Two of the three were known risks to the Engineer's data, each named with its mechanism in a review
and carried as a debt since. Neither had been seen in use. The third is a build setting: anything
that reads the app's version — About, Finder, a crash report — said 0.1.0.

- **The note.** Spec §7 of `session-flow` sets a zero-tolerance target for note loss. The
  mechanism was stated in the coordinator's own doc. If a note save did not land, the prompt for
  that session came back on the next launch, but the typed text was gone.
- **The open.** `settings-presets` AC-11 says that when the history cannot be opened or brought up
  to date, the app reports it and does not block. A failed open was reported. An open that never
  returned never failed, so the app blocked, with nothing shown.

**The committed approach:** each code change goes through the SDD `fix` procedure. That means a
pinning test first, the smallest change that turns it green, a fix record next to the feature, and
a sweep of every document that quoted the old claim.

---

## 3. Feature overview — what each change delivers

| Debt | Feature · AC | Change | Record |
|---|---|---|---|
| Note lost on quit | `session-flow` · AC-12 | Enrichment writes are counted while in flight; the exit flush waits for none to be left before anything else | `docs/features/session-flow/_fixes/2026-12-19-note-lost-on-quit.md` |
| Store open unbounded | `settings-presets` · AC-11 | The open runs on its own thread; launch waits at most `storeOpenTimeout` (10 s), then takes the in-memory branch and AC-11's notice | `docs/features/settings-presets/_fixes/2026-12-19-store-open-unbounded.md` |
| App version 0.1.0 | build configuration | `MARKETING_VERSION` 0.5.0, the latest tagged release | `CHANGELOG.md` `[Unreleased]` |

No acceptance criterion was added or reworded. Both code fixes are regressions against criteria
that already said the right thing. For the store open, the documents that described the open as
having no bound were corrected: spec §6's NFR row, `sad.md` §10 QG-3 and its §11 row, the test plan,
and a note on task T8, which had listed a bound it did not deliver.

---

## 4. Architecture & key decisions

No ADR. `Packages/FocusCore` and `Packages/FocusData` are untouched. All store access still goes
through `SessionPersistenceCoordinator`. The open is still built by the one composition-root
function, `AppComposition.makeStoreContainer`.

- **Count the enrichment writes, do not chain them.** The session writes are a chain
  (`pendingWrite`) because their order matters. Notes, task names, the mute flag and the worklog
  preference go to other tables, with no order to keep, so the flush only needs to know when none
  is left. A count plus a list of waiters does that without making one write wait for another.
- **Wait for them first in the flush.** `flushBeforeExit()` has early returns: no controller, and a
  restore not yet finished. The wait comes before both. A write that hangs is cut off by
  `terminateFlushTimeout`, which already bounds the whole flush.
- **A 10 s bound, not the 2000 ms budget — the author's choice, not the owner's.** An open cut off
  by the bound loses that launch's sessions to the in-memory store, though it would have finished
  and been durable. That is worth it for a hang, but too high a price for an open that is merely
  slow on a busy disk at login. The budget stays benchmark-enforced. This was decided under the
  owner's standing instruction to take the recommended option.
- **Block the main thread while waiting.** Launch needs the store before it publishes the
  coordinator. That ordering is what closed an earlier ⌘Q race (F10 in
  `applicationDidFinishLaunching`). So the main thread waits on a semaphore with a deadline.
  Rebuilding launch to be asynchronous here was out of proportion to the debt.
- **An open cannot be cancelled.** Past the deadline it runs on and its result is dropped. A
  migration that would have finished either finishes in the background, so the next launch opens
  the migrated store, or is ended with the process at quit. Before this change, force-quitting a
  frozen launch ended it the same way.
- **The version is the latest tag, 0.5.0.** It is not the next release number: choosing that is the
  owner's call, made when tagging.

---

## 5. Code — curated key sources

> **Coverage — read this before assuming you're seeing everything.** **280 embedded lines** of
> source, counted inside the fenced blocks, against **312 changed lines** in the patch
> (+287 / −25): about **89.7 %**. The embedded lines include unchanged code around the changes,
> so this is not the share of the diff shown. Every production and configuration change is shown.
> Not shown: the reworded comment in `SessionPersistenceCoordinatorTests.forcedUpgradeTimeout`
> and the two stand-in stores at the top of `SessionPersistenceNoteExitTests`. **The complete diff
> is archived** at [`../diffs/code.diff`](../diffs/code.diff), mapped in
> [`../15-patch.md`](../15-patch.md).

### 5.1 Enrichment writes are counted — `SessionPersistenceCoordinator`

The doc on `pendingWrite` used to state the gap. It now states where exit durability for these
writes comes from. Below it are the counter and its two functions.

```swift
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
```

Every enrichment write goes through it — the one changed line in `performEnrichmentWrite`:

```swift
        do {
            try await countedEnrichmentWrite(operation)
```

### 5.2 The exit flush waits first — `SessionPersistenceCoordinator.flushBeforeExit`

The function's long doc and the rest of its body are unchanged. Shown here are the doc's end and the
new first statement.

```swift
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
```

### 5.3 The bounded open — `AppComposition.makeStoreContainer` and its helpers

`ResolvedStore.isDurable`'s doc, the bound, the waiting helper, the open itself (moved out of
`makeStoreContainer` unchanged), and `makeStoreContainer` as it now reads:

```swift
    struct ResolvedStore {
        let container: ModelContainer
        /// `false` when the on-disk container could not be opened, or did not open within
        /// `storeOpenTimeout`, and this is the in-memory fallback — nothing written to it survives
        /// the process.
        let isDurable: Bool
    }

    /// How long launch waits for the on-disk store to open before it carries on with the
    /// in-memory fallback and AC-11's notice (fix record 2026-12-19-store-open-unbounded).
    ///
    /// Not spec §6's 2000 ms upgrade budget. That budget is a performance target, checked by
    /// `RestoreLatencyTests`; this is the point past which an open is treated as hung. An open cut
    /// off here would have finished later and been durable, and the Engineer loses this launch's
    /// sessions to the in-memory store instead — worth it for a hang, too high a price for an open
    /// that is merely slow on a busy disk at login. Ten seconds is the author's choice under the
    /// owner's standing instruction, not an owner decision.
    static let storeOpenTimeout: Duration = .seconds(10)

    /// Runs `work` on a thread of its own and waits at most `timeout` for it: its result if it
    /// finished in time, otherwise `nil`. Blocks the calling thread while it waits — the launch
    /// sequence needs the store before it can publish the coordinator (F10 in
    /// `applicationDidFinishLaunching`), so there is nothing else for the main thread to do.
    ///
    /// `work` is not stopped when the wait gives up; a `ModelContainer` open cannot be cancelled.
    /// It runs on, and its result is dropped. If it is a migration that would have finished, it
    /// either finishes in the background — the next launch then opens the migrated store — or is
    /// ended with the process at quit, which is what force-quitting a launch frozen on the same
    /// migration did before this bound existed.
    static func resultWithin<T: Sendable>(
        _ timeout: Duration, _ work: @escaping @Sendable () -> T?
    ) -> T? {
        let slot = ResultSlot<T>()
        let finished = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            slot.store(work())
            finished.signal()
        }
        let (seconds, attoseconds) = timeout.components
        let deadline = DispatchTime.now()
            + .nanoseconds(Int(seconds) * 1_000_000_000 + Int(attoseconds / 1_000_000_000))
        guard finished.wait(timeout: deadline) == .success else { return nil }
        return slot.value
    }

    /// Opens the on-disk store, migrating it to `SchemaV4` first if it is older; `nil` when it
    /// cannot be opened. `url` as `makeStoreContainer`'s doc describes.
    @Sendable
    static func openOnDiskContainer(url: URL?) -> ModelContainer? {
        let schema = Schema(versionedSchema: SchemaV4.self)
        return if let url {
            try? ModelContainer(
                for: schema,
                migrationPlan: SessionSchemaMigrationPlan.self,
                configurations: ModelConfiguration(schema: schema, url: url)
            )
        } else {
            try? ModelContainer(for: schema, migrationPlan: SessionSchemaMigrationPlan.self)
        }
    }

    /// The production `ModelContainer` — resolves inside the App Sandbox container (ADR-0001),
    /// no explicit URL needed. If store creation itself fails (a corrupt container directory,
    /// disk full at first launch), degrade to an in-memory container so the app still launches
    /// rather than crashing at startup — the ADR-0005 "degrade to in-memory for this session"
    /// fallback, applied at its widest point.
    ///
    /// The degradation is **reported**, never silent: an in-memory container accepts every write,
    /// so nothing downstream could otherwise tell that the Engineer's sessions are being discarded.
    /// Throws only if even the in-memory container cannot be built, which the caller handles —
    /// architecture-map §Conventions forbids `fatalError` on a recoverable path.
    ///
    /// An open that has not finished after `openTimeout` takes the same in-memory branch, so a hung
    /// migration ends in AC-11's notice instead of a launch that never completes (fix record
    /// `docs/features/settings-presets/_fixes/2026-12-19-store-open-unbounded.md`; until then this
    /// was a bare `try? ModelContainer(…)` on the main thread). `openOnDisk` is the open itself,
    /// replaceable so `StoreOpenTimeoutTests` can stand in an open that takes as long as it likes.
    ///
    /// `url` exists so tests can exercise this resolution without writing where the app would.
    /// Production passes `nil` and keeps SwiftData's default, sandbox-relative location — the
    /// AC-08 property that there is no explicit path is unchanged. A test that let the default
    /// apply wrote a real session store to `~/Library/Application Support/default.store` on the
    /// unsandboxed test host, i.e. outside any container and in a user-visible, shared-by-default
    /// location — the exact thing AC-08 forbids (review 2026-08-05 round 2, F27).
    static func makeStoreContainer(
        url: URL? = nil,
        openTimeout: Duration = storeOpenTimeout,
        openOnDisk: @escaping @Sendable (URL?) -> ModelContainer? = openOnDiskContainer
    ) throws -> ResolvedStore {
        let schema = Schema(versionedSchema: SchemaV4.self)
        let onDisk = resultWithin(openTimeout) { openOnDisk(url) }
        if let onDisk {
            return ResolvedStore(container: onDisk, isDurable: true)
        }
        let inMemory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let fallback = try ModelContainer(
            for: schema, migrationPlan: SessionSchemaMigrationPlan.self, configurations: inMemory
        )
        return ResolvedStore(container: fallback, isDurable: false)
    }
```

The slot the worker thread hands its result through:

```swift
/// Hands `resultWithin`'s result from the worker thread to the waiting one. The lock is what
/// makes the `@unchecked Sendable` true: the waiter can give up and return while the worker is
/// still running, so the two threads are not otherwise ordered.
private final class ResultSlot<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: T?
    func store(_ value: T?) { lock.withLock { stored = value } }
    var value: T? { lock.withLock { stored } }
}
```

`markStoreNotDurable()`'s doc now names the new way into the fallback. Its odd wrap after "may" is
cosmetic, left as it landed:

```swift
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
```

### 5.4 The version — `project.yml`

```yaml
        PRODUCT_NAME: FocusBar
        # The latest tagged release (`CHANGELOG.md`). It read 0.1.0 through v0.4.0 and v0.5.0
        # because nothing raised it; raise it with the tag.
        MARKETING_VERSION: "0.5.0"
        CURRENT_PROJECT_VERSION: "1"
        GENERATE_INFOPLIST_FILE: "NO"
```

### 5.5 The two pinning suites

The note at quit. The sleep is there only so a flush that does not wait has time to return. It can
make the test pass on broken code, never fail on correct code, and the comment says so:

```swift
/// ⌘Q while a note is being saved (session-flow AC-12, spec §7's zero note-loss KPI; fix record
/// `docs/features/session-flow/_fixes/2026-12-19-note-lost-on-quit.md`). The note write is not on
/// the session write chain, and the exit flush used to drain only that chain — so quitting while a
/// note was being saved ended the process without waiting for it.
@MainActor
@Suite("SessionPersistenceCoordinator — a note being saved at quit", .timeLimit(.minutes(1)))
struct SessionPersistenceNoteExitTests {

    @Test("the exit flush waits for a note save already in flight")
    func exitFlushWaitsForAnInFlightNote() async throws {
        let enrichment = HeldNoteEnrichmentStoring()
        let controller = SessionController(clock: TestClock())
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring(), enrichmentStore: enrichment)
        coordinator.attach(to: controller)
        let sessionID = UUID()

        let save = Task { @MainActor in await coordinator.attachNote("wrote it", to: sessionID) }
        await enrichment.waitUntilAttachBegins()

        // What the store holds at the moment the flush returns — which is the moment the process
        // would end.
        let notesWhenFlushReturned = Task { @MainActor in
            await coordinator.flushBeforeExit()
            return await enrichment.landedNotes.count
        }
        // A flush that does not wait returns within a few main-actor hops; give it ample room to do
        // so before the note is let through. A flush that waits cannot be passed by this either
        // way, so the sleep can only make the test pass on broken code, never fail on correct code.
        try await Task.sleep(for: .milliseconds(100))
        await enrichment.release()

        #expect(await notesWhenFlushReturned.value == 1,
                "the exit flush returned before the note being saved had reached the store")
        #expect(await save.value == .saved)
    }

    @Test("a note save that fails does not keep the exit flush waiting")
    func failedNoteSaveDoesNotHoldTheFlush() async {
        let controller = SessionController(clock: TestClock())
        let coordinator = SessionPersistenceCoordinator(
            store: SpySessionStoring(), enrichmentStore: FailingNoteEnrichmentStoring()
        )
        coordinator.attach(to: controller)

        #expect(await coordinator.attachNote("lost", to: UUID()) == .failed)
        // Returns at all — the suite's time limit is what fails a flush left waiting forever.
        await coordinator.flushBeforeExit()
    }
}
```

The bounded open, whole file:

```swift
/// Opening the store at launch has a bound (settings-presets AC-11 "the app does not block";
/// `sad.md` §10 QG-3 and its §11 debt row; fix record
/// `docs/features/settings-presets/_fixes/2026-12-19-store-open-unbounded.md`). The open ran on the
/// main thread with no limit, so a migration that hung kept the app frozen for as long as it hung.
@Suite("AppComposition — the store open at launch is bounded", .timeLimit(.minutes(1)))
struct StoreOpenTimeoutTests {

    /// What a slow open would eventually hand back: a working container, which the old code would
    /// have reported as durable after waiting the whole time for it.
    private static func slowOpen(_ seconds: TimeInterval) -> @Sendable (URL?) -> ModelContainer? {
        { _ in
            Thread.sleep(forTimeInterval: seconds)
            let schema = Schema(versionedSchema: SchemaV4.self)
            return try? ModelContainer(
                for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            )
        }
    }

    @Test("an open that outlasts the bound falls back to memory, reported as not durable, without waiting for it")
    func openPastTheBoundFallsBack() throws {
        let started = ContinuousClock.now
        let resolved = try AppComposition.makeStoreContainer(
            url: nil, openTimeout: .milliseconds(200), openOnDisk: Self.slowOpen(3)
        )
        let waited = ContinuousClock.now - started

        #expect(!resolved.isDurable,
                "an open cut off by the bound must be reported, so AC-11's notice fires")
        #expect(waited < .seconds(2), "launch waited \(waited) for an open bounded at 200 ms")
    }

    @Test("an open that finishes within the bound is used as the durable store")
    func openWithinTheBoundIsUsed() throws {
        let resolved = try AppComposition.makeStoreContainer(
            url: nil, openTimeout: .seconds(5), openOnDisk: Self.slowOpen(0.05)
        )
        #expect(resolved.isDurable)
    }
}
```

---

## 6. Testing / QA

- **Counts:** FocusCore 89, FocusData 83 (unchanged); app bundle **802**, up from 798 — four new
  tests in two new suites.
- **Gate command:** `make vet && make test`, then `scripts/check-test-run.sh`.
- **Red first.** Each pinning test failed on its assertion before its fix:

  | Fix | Test | Failing line before the fix |
  |---|---|---|
  | Note at quit | `SessionPersistenceNoteExitTests.exitFlushWaitsForAnInFlightNote` | `Expectation failed: await notesWhenFlushReturned.value == 1` |
  | Bounded open | `StoreOpenTimeoutTests.openPastTheBoundFallsBack` | `Expectation failed: !resolved.isDurable` and `Expectation failed: waited < .seconds(2)` — the open was waited for all 3 s |

  The two companion tests passed before their fixes, as expected. `failedNoteSaveDoesNotHoldTheFlush`
  guards the fix against waiting forever on a failed write; before the fix nothing waited at all.
  `openWithinTheBoundIsUsed` guards against the bound dropping an open that finished in time.

- **Runs:**

  | Where | Tree | Result |
  |---|---|---|
  | Development machine | `388b1c4` on the applied chain | exit 0 — FocusCore 89, FocusData 83, app bundle 802 (801 passed, 1 skipped), no test-host restart |
  | Development machine | `fix/carried-debts` before its commits were split | exit 0 — 89 + 83 + 802 (801 passed, 1 skipped), no test-host restart |
  | CI, PR #12 | `1482413` — run 50517832736 | success, both jobs |
  | CI, `main` | `a0ebfb7`, the merge commit — run 50518289850 | success, both jobs |

**Measured NFRs** (development machine, 2026-12-19, `RestoreLatencyTests` at the merged source,
printed by the tests themselves, one run each):

| NFR | Budget | Measured | Note |
|---|---|---|---|
| Launch to the correct state, store open included, 1000 records | ≤ 500 ms | **29 ms** | goes through the bounded open, worker thread included |
| Restore with 1000 records | ≤ 500 ms | **17 ms** | does not touch the changed code |
| `SchemaV1 → SchemaV2` upgrade at 1000 records | ≤ 2000 ms | **10 ms** | goes through the bounded open |

No figure from an earlier run on this machine was set beside these, so the thread hop's own cost
is not isolated. It sits inside the 29 ms. The quit path's added wait was not measured. It is zero
when no enrichment write is in flight.

---

## 7. Independent review

**None.** No clean-context review was run on either fix. Both were written, pinned and gated by
their author. The SDD `fix` procedure recommends a review past five files or across a module
boundary. This part touches six files — three of them tests, plus `project.yml` — all in the app target and its configuration. It was not run.

---

## 8. Verification — it actually runs

**Run against the real app:** nothing in this part. The owner's last runs, on 2026-12-18, were of
builds before these changes.

**Covered by tests only:**
- The exit flush waits for a note save in flight, and a failed save does not hold it.
- An open past the bound is dropped and reported as not durable, without launch waiting for it.
- An open within the bound is used.
- The bundle's version string: `CFBundleShortVersionString` reads 0.5.0 in the app the gate built.
  That was read from the built `Info.plist`, not seen in About.

**Deferred (honest):**
- **A quit timed into a note save.** A save takes milliseconds; it cannot be hit by hand.
- **A hung migration in the running app.** There is none to run. The test stands in a slow open
  for the real one.
- **The fallback's notice after a real timeout** is the existing AC-11 path. Its wiring from
  `isDurable: false` to the notice is covered by `CompositionSettingsWiringTests` and
  `forcedUpgradeTimeout`, not seen on screen for this cause.
- **The squashed commit ran on one host.** CI ran the PR branch and `main`, whose `App`,
  `Packages` and `project.yml` are identical to `388b1c4`. The commit itself has not run on the CI
  runner.

---

## 9. Release status — **merged, not tagged**

| Step | State |
|---|---|
| Implementation | ✅ `609ccca`, `8016977`, `5cf719b` on `fix/carried-debts` |
| Review | ⚠️ none (§7) |
| Gate (`make vet && make test`) | ✅ at `388b1c4`; ✅ CI on PR #12 and on `main` |
| Changelog | ✅ `CHANGELOG.md` `[Unreleased]` |
| PR | ✅ PR #12 |
| Merge to `main` | ✅ `a0ebfb7`, 2026-12-19, at the owner's request |
| Tag | — none; `v0.5.0` stays on `18d2dea` |
| Patch series | ✅ structure verified through this part (`verify-patch-series.sh --skip-gate`); earlier parts' gates not re-run |

- **Migration / rollback:** no schema change. Reverting this part's commit restores the unbounded
  open and the unwaited note write. It touches no stored data.
- **About this part's commit:** `388b1c4` carries the source change from `1f5e0ab` to `a0ebfb7`
  for `App`, `Packages`, `project.yml` and the `Makefile`, based on `16308c1`. Its `App`,
  `Packages` and `project.yml` are byte-identical to `main` at `a0ebfb7`.

---

## 10. Evidence index

| Item | Value |
|------|-------|
| Milestone | none — `[Unreleased]` after `v0.5.0` |
| Source commits | `609ccca`, `8016977`, `5cf719b` on `fix/carried-debts` |
| This part's commit | `388b1c4` (base `16308c1`), 6 files, +287 / −25 |
| **Archived patch** | [`../patches/part13.patch`](../patches/part13.patch) · [`../diffs/code.diff`](../diffs/code.diff) · [`../15-patch.md`](../15-patch.md) |
| Fix records | the two listed in §3 |
| Doc corrections | `docs/features/settings-presets/spec.md` §6 NFR row, `sad.md` §10 QG-3 and §11, `test-plan.md`, `tasks/T8-ac11-misattribution-fix.md` |
| CI | run 50517832736 (PR #12); 50518289850 (`main`) |
| Gate | `make vet && make test` → exit 0 — FocusCore 89, FocusData 83, app bundle 802 (801 passed, 1 skipped), no test-host restart |
| NFR figures | `RestoreLatencyTests` output, §6 |

---

## 11. Known issues & what's next

**Owed from this part:**

- **No independent review** of either fix (§7), and **neither was seen in the running app** (§8).
- **The 2000 ms upgrade budget is not enforced at runtime.** An open slower than that but inside
  10 s completes durable with no notice. Whether to report it is open to the owner
  (`settings-presets` `sad.md` §11).
- **Launch blocks the main thread for up to 10 s** on a hung open. The status item is up but does
  not respond until the open finishes or the bound is reached.
- **An abandoned open keeps running** and is ended with the process at quit if still running —
  the same outcome as force-quitting a frozen launch before this part.
- **Only the note has an exit test.** The flush waits for every enrichment write, by the same path,
  but the task-name, history-removal, mute and worklog-preference writes have no test of their own
  at quit.

**Carried forward from the preceding parts, still open:**

- **No independent review of the five real-app fixes of `v0.5.0`**; **other views were not
  audited** for content that takes the size it is offered; **the settings window does not
  scroll**; **the global mouse monitor** rests on the owner's run, not a test; **the note prompt
  names an untitled session "your last focus", in quotes**; **`menu-bar-mvp` AC-08's wording is the
  author's.**
- **The author-default decisions of `today-worklog`** remain open to the owner — first among them,
  overtime inflated by a sleeping Mac counts towards the day's total.
- **The suite was not audited for sleeper-double races** beyond the two fixed before.
- **Toggle render sites are proven in CI only**, and a count only a bridging host can check can go
  stale unnoticed.
- **Why CI was red from August is not known.** **`.github/workflows/ci.yml` is outside the patch
  sequence.**
- **The report contract's later-part check does not run on the development machine** (`rg` is not
  installed there, and the script passes without it).
- **The VoiceOver pass.** Owed since Part 1.
- **Unmeasured:** notification delivery latency; the Today side's drawing time; the real
  pasteboard write's duration; the `SchemaV3 → SchemaV4` migration's duration; settings-window
  first paint.
- **`NotePromptModel.refresh()` is unbounded**; **a failed automatic `recordTaskName` pins the
  enrichment banner**.
- **Three untestable seams, accepted:** the notification delegate method bodies, the focus
  picker's rendered start buttons, the note prompt's Save click.
- **Dogfood KPIs:** session-flow's and today-worklog's 14-day windows have not run — `v0.5.0` was
  tagged without its; the `v0.2.0` KPI is unmet. Tags `v0.2.0` and `v0.3.0` do not exist.
- **The app-bundle wall-clock benchmarks are not isolated from cross-suite interleaving.**
- **settings-presets AC-12 residency test residuals**; **`session-persistence` spec §8 open
  questions** (F18, F19, F20/F63, F161); **two FocusBar instances at once remains undefined.**

**Cleared in this part** (were in the preceding part's §11): ⌘Q during an in-flight `attachNote`
can lose that note; no code-level timeout on the store open (cleared for a hang; the budget part
remains, above); `MARKETING_VERSION` still `0.1.0`.

Restated from the preceding parts' §11 and not re-verified item by item; nothing in this part's
diff touches them except the three cleared above.
