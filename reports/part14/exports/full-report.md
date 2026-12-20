# FocusBar — Technical Report — Part 14

> **Milestone:** none of its own — fixes on top of `v0.5.0`, listed under `[Unreleased]` in
> `CHANGELOG.md` · **Status:** merged via PR #14, not tagged (see §9)
> **Features touched:** `session-flow` (with one new read on the `FocusData` adapter's port) ·
> **Size:** S · **Surface:** the popover open — no new control or text
> **Head:** `a8d9b17` — the two changes' source as one committed step, taken from `main` at
> `346e840` onto `497d999` · **Feature range:** `HEAD^..HEAD`
> This single file **is** this part's report — narrative + the curated key source code inline. Parts
> are numbered per shipped feature/release, not keyed to calendar time — see
> `docs/conventions/part-reports.md`.

---

## 1. Executive summary

Two more debts that the part reports have carried since part 8:

1. **Opening the popover asked the store about every session.** The post-session note prompt
   looks, on each open, for the oldest focus with no note. It asked about each session in turn,
   one store call each, and nearly every session has a note or a skip. It now asks once for all of
   them. Measured against a real on-disk store: **1000 sessions, 92.1 → 22.8 ms per open; 100
   sessions, 9.6 → 2.7 ms.** The history is still read whole on each open, so the cost still grows
   with use, about four times more slowly (`session-flow` review round 2, R2-F16).
2. **A task name that failed to save was never tried again.** A titled focus's name is recorded
   automatically when the focus completes. One failed write dropped the name for good and left
   the "couldn't be saved" banner up until it was dismissed or the app relaunched. A failed name is
   now kept and tried again on the next popover open. Once it saves, the banner goes before it is
   shown (review rounds 4–5, R4-F12/R5-F15).

**8 files, +211 / −21: +90 / −21 in production code, +121 in tests.** One new requirement on a
`FocusData` port, `SessionEnrichmentStoring.resolvedSessionIDs(among:)`. `FocusCore` is untouched.

**How it's proven:**

- Each fix has a pinning test that failed first, on its assertion, and passes now (§6).
- The popover-open cost was measured before and after against a real store (§6).
- `make vet && make test` at `a8d9b17` on the applied patch chain: exit 0 — FocusCore 89,
  FocusData 84, app bundle 805 (804 passed, 1 skipped), no test-host restart.
- CI was green on PR #14 and on `main` after the merge (§6).

**What it does not prove:** neither fix was seen in the running app (§8), and there was no
independent review (§7).

---

## 2. Product goal & the problem

Both are small, and both fall on the moment the Engineer opens the popover.

- **The cost of an open grew with every session ever completed.** No NFR sets a figure for it,
  and at today's volumes it was not noticeable. It was recorded as an open question in
  `session-flow` spec §8 with an owner and a default fix: a bulk query on the enrichment port.
- **A dropped task name is a broken promise of AC-04.** A completed, manually titled focus adds
  its name to the picker's suggestions. After a transient failure it never did. The banner that
  said so could not be cleared by anything the Engineer did, short of dismissing it.

**The committed approach:** each change goes through the SDD `fix` procedure. That means a pinning
test first, the smallest change that turns it green, a fix record next to the feature, and the
feature's open-question register updated.

---

## 3. Feature overview — what each change delivers

| Debt | Feature · AC | Change | Fix record |
|---|---|---|---|
| Popover open asked about each session | `session-flow` · AC-12 (gap: no AC sets the cost) | `SessionEnrichmentStoring.resolvedSessionIDs(among:)`; `NotePromptModel.refresh()` asks once | `docs/features/session-flow/_fixes/2026-12-19-note-prompt-refresh-unbounded.md` |
| Failed task name never retried | `session-flow` · AC-04, AC-10 | A failed name is kept; `SessionPersistenceCoordinator.retryUnsavedTaskNames()` runs on every popover open, before the notices are re-read | `docs/features/session-flow/_fixes/2026-12-19-task-name-never-retried.md` |

No acceptance criterion changed. `session-flow` spec §8's row for R2-F16 is marked resolved for the
per-session calls, with the whole-history read named as still open. The matching row of
`today-worklog` `sad.md` §11 says the same.

---

## 4. Architecture & key decisions

No ADR. The store is still reached only through its ports and the coordinator: the note prompt's
reads were already on `SessionEnrichmentStoring`, and the retried writes go through
`performEnrichmentWrite`, which counts failures.

- **A batched read on the port, not a new query across adapters.** The query that would end the
  cost entirely — the oldest session after the boundary with no note row — joins the session
  table (`SessionStore`) with the note table (`SessionEnrichmentStore`). That is a design change.
  The batched read was the default fix recorded in spec §8. It removes the per-session calls and
  leaves the whole-history read.
- **A protocol-extension default for the new requirement — the author's choice.** It answers one id
  at a time, so the dozen test stand-ins that never look at notes need not each implement it.
  `SessionEnrichmentStore` overrides it, pinned in `FocusData`. The cost: a future production
  conformer that forgets to override it brings the per-session calls back silently.
- **One failed batch read offers no prompt.** The old loop took each failed read as "resolved" and
  moved on — the R19-T1 rule that a saved note must never be skipped over. The same rule now
  applies to every candidate at once.
- **Retry on the popover open, before the notices.** It is the moment the banner would be shown,
  and an open is frequent. Retrying first means a name that saves now never shows its banner.
- **Kept in memory only.** A kept name is lost on quit. The session's own record does not depend
  on it, and a name is only a suggestion. Nothing is kept for a non-durable store, where every
  retry would fail and the degraded-store banner already speaks.
- **A retried name is stamped as used at the retry**, so it can sort above a name saved in
  between. Accepted.

---

## 5. Code — curated key sources

> **Coverage — read this before assuming you're seeing everything.** **231 embedded lines** of
> source, counted inside the fenced blocks, against **232 changed lines** in the patch
> (+211 / −21): about **99.6 %**. The embedded lines include unchanged code around the changes,
> so this is not the share of the diff shown. Every production change is shown except two of the
> three identical task-name call sites (the wake and restore reconciles, `await
> recordTaskName(name)` each). Not shown: the stand-in store's new counter and batched read in
> `NotePromptModelTests`. **The complete diff is archived** at
> [`../diffs/code.diff`](../diffs/code.diff), mapped in [`../15-patch.md`](../15-patch.md).

### 5.1 The batched read — `SessionEnrichmentStoring` and `SessionEnrichmentStore`

The requirement and its one-at-a-time default:

```swift
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool
    /// The members of `sessionIDs` that are resolved, in the sense of `noteResolutionStatus` — in
    /// one call, so a caller checking many sessions does not pay a store round-trip for each. The
    /// note prompt does this on every popover open (fix record session-flow
    /// 2026-12-19-note-prompt-refresh-unbounded).
    func resolvedSessionIDs(among sessionIDs: [UUID]) async throws -> Set<UUID>
    /// Most-recent-first, ≤20 entries.
    func recentTaskNames() async throws -> [String]
    /// Case-insensitively dedupes against an existing entry (bumping it to most-recent instead of
    /// duplicating it) and evicts the least-recently-used entry past 20.
    func recordTaskName(_ name: String) async throws
    func removeTaskName(_ name: String) async throws
    func loadSoundMuted() async throws -> Bool
    func saveSoundMuted(_ muted: Bool) async throws
}

extension SessionEnrichmentStoring {
    /// One `noteResolutionStatus` call per id — correct, and exactly the per-session cost the
    /// requirement exists to avoid. It is here so the many test stand-ins that never look at notes
    /// need not each spell it out. `SessionEnrichmentStore` answers with one fetch of its own,
    /// pinned by `SessionEnrichmentStoreTests`.
    public func resolvedSessionIDs(among sessionIDs: [UUID]) async throws -> Set<UUID> {
        var resolved: Set<UUID> = []
        for id in sessionIDs where try await noteResolutionStatus(for: id) { resolved.insert(id) }
        return resolved
    }
}
```

The real store answers in one fetch:

```swift
    /// One fetch of the note rows for `sessionIDs`, whatever their number.
    public func resolvedSessionIDs(among sessionIDs: [UUID]) async throws -> Set<UUID> {
        guard !sessionIDs.isEmpty else { return [] }
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<StoredSessionNote>(predicate: #Predicate { sessionIDs.contains($0.id) })
        return Set(try context.fetch(descriptor).map(\.id))
    }
```

### 5.2 The note prompt asks once — `NotePromptModel.refresh`

The function's longer doc above this, about the upgrade boundary, is unchanged:

```swift
    ///
    /// Note status is read for every candidate in ONE store call (`resolvedSessionIDs`). It used to
    /// be one call per session, in order, until an unresolved one turned up — and since nearly every
    /// session is resolved, that was one call per session in the history on every popover open:
    /// about 92 ms at 1000 sessions on the development machine (R2-F16; fix record
    /// `docs/features/session-flow/_fixes/2026-12-19-note-prompt-refresh-unbounded.md`). The history
    /// itself is still read whole, one fetch.
    ///
    /// A failed status read offers no prompt (R19-T1: a saved note must never be skipped over). The
    /// per-session loop treated each failed read as resolved and moved on; one failed batch read
    /// now offers nothing, which is that same rule applied to every candidate at once.
    func refresh() async {
        await establishBoundaryIfNeeded()
        guard let history = try? await sessionStore.loadHistory() else {
            pendingSession = nil
            return
        }
        // Locally-resolved sessions never come back this launch — see `locallyResolved`'s doc
        // (round 4, R4-F2). Removed before the store read: on a non-durable store the stored answer
        // is exactly the "still unresolved" that would re-offer the prompt.
        let candidates = boundedEligibleSessions(from: history.sessions)
            .filter { !locallyResolved.contains($0.id) }
        guard !candidates.isEmpty,
              let resolved = try? await enrichmentStore.resolvedSessionIDs(among: candidates.map(\.id))
        else {
            pendingSession = nil
            return
        }
        pendingSession = candidates.first { !resolved.contains($0.id) }
    }
```

### 5.3 Failed task names are kept and retried — `SessionPersistenceCoordinator`

The corrected doc on `failingEnrichmentWriteKinds`, the kept names, the one recording function and
the retry:

```swift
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
```

The live call site, in `attach(to:)`'s chained write. The wake and restore reconciles call the same
function in the same way:

```swift
                // R2-F8: routed through `performEnrichmentWrite` — the one enrichment write that
                // used to bypass the failure counter F7 introduced for the other three.
                if let name = manualIntentToRecord {
                    await self.recordTaskName(name)
                }
```

### 5.4 The popover-open hook — `AppComposition.wirePersistence`

```swift
            // Synchronously too, so the popover is never shown on the Today side even for a frame.
            popoverSides.resetToTimer()
            guard let coordinator else { return }
            Task { @MainActor in
                // Before the notices are re-read, so a task name that saves now does not leave its
                // banner on screen (fix record 2026-12-19-task-name-never-retried).
                await coordinator.retryUnsavedTaskNames()
                await coordinator.refreshPendingNotice()
                // Flow G (AC-12): "the next time the Engineer opens the popover" — the same
                // pre-open refresh hook `pendingNotice` already uses.
                await notePrompt.refresh()
            }
        }
```

### 5.5 The pinning tests

One read per open, whatever the history:

```swift
    /// The prompt is looked for on every popover open. It read each eligible session's note status
    /// with a store call of its own, so the cost of opening the popover grew with the history —
    /// about 92 ms per open at 1000 noted sessions on the development machine (fix record
    /// `docs/features/session-flow/_fixes/2026-12-19-note-prompt-refresh-unbounded.md`).
    @Test("refresh() reads note status in one store call, however long the history")
    func refreshReadsNoteStatusOnceWhateverTheHistory() async {
        let sessions = (0..<40).map { _ in
            FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: nil)
        }
        let sessionStore = SpySessionStoring()
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: sessions, hadDamagedRecords: false))
        let enrichmentStore = FakeNotePromptEnrichmentStoring()
        await enrichmentStore.markResolved(sessions.dropLast().map(\.id))

        let model = NotePromptModel.forTesting(sessionStore: sessionStore, enrichmentStore: enrichmentStore, boundaryStore: FakeNotePromptBoundaryStoring())
        await model.refresh()

        #expect(model.pendingSession?.id == sessions.last?.id)
        #expect(await enrichmentStore.statusReads == 1,
                "refresh() made one note-status store call per session instead of one in all")
    }
```

The batched read on the real store:

```swift
    @Test("the batched read returns exactly the asked-for sessions that have a note row, a skip included")
    func batchedResolutionMatchesTheSingleRead() async throws {
        let store = SessionEnrichmentStore(container: try makeTestStoreContainer())
        let noted = UUID(), skipped = UUID(), open = UUID(), notAsked = UUID()
        try await store.attachNote("done", to: noted)
        try await store.attachNote(nil as String?, to: skipped)
        try await store.attachNote("not in the question", to: notAsked)

        let resolved = try await store.resolvedSessionIDs(among: [noted, skipped, open])

        #expect(resolved == [noted, skipped])
        #expect(try await store.resolvedSessionIDs(among: []) == [])
    }
```

The retry, through the production popover-open hook, whole suite:

```swift

/// A task name that failed to save is tried again (session-flow AC-04, AC-10; fix record
/// `docs/features/session-flow/_fixes/2026-12-19-task-name-never-retried.md`). The name is recorded
/// automatically when a titled focus completes, and nothing ever tried it again. One failed write
/// left the name out of the recent-task list for good and kept the "couldn't be saved" banner up
/// until it was dismissed, the app relaunched, or another name happened to save.
@MainActor
@Suite("A task name that failed to save is retried", .timeLimit(.minutes(1)))
struct TaskNameRetryTests {

    private struct Rig {
        let clock: TestClock
        let controller: SessionController
        let menuBar: MenuBarController
        let enrichmentStore: SpySessionEnrichmentStoring
        let coordinator: SessionPersistenceCoordinator
    }

    /// The production wiring, with a titled focus completed while the store refuses task names.
    private func rigWithAFailedName(_ name: String) async throws -> Rig {
        let clock = TestClock()
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: clock, statusBar: NSStatusBar())
        let enrichmentStore = SpySessionEnrichmentStoring()
        await enrichmentStore.setShouldThrowOnRecordTaskName(true)
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar, store: SpySessionStoring(),
            enrichmentStore: enrichmentStore, storeIsDurable: true,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring())
        await wiring.restored.value

        controller.start(focusDuration: .seconds(1500), title: name)
        clock.advance(by: .seconds(1600))
        controller.tick()
        controller.finishOvertime()
        await wiring.coordinator.drainPendingOperations()
        try #require(wiring.coordinator.consecutiveEnrichmentWriteFailures == 1,
                     "sanity: the completion's task-name write must have failed")
        return Rig(clock: clock, controller: controller, menuBar: menuBar,
                   enrichmentStore: enrichmentStore, coordinator: wiring.coordinator)
    }

    @Test("the next popover open saves the name and takes the banner down")
    func nextPopoverOpenSavesTheName() async throws {
        let rig = try await rigWithAFailedName("write the report")
        await rig.enrichmentStore.setShouldThrowOnRecordTaskName(false)

        rig.menuBar.onWillShowPopover?()

        #expect(await eventually { await rig.enrichmentStore.recordedNames == ["write the report"] },
                "the name that failed to save was not tried again when the popover opened")
        #expect(await eventually { rig.coordinator.pendingNotice != .enrichmentWriteFailure },
                "the banner stayed up after the name it warned about had been saved")
    }

    @Test("a name that fails again keeps the banner up and is tried at the following open too")
    func nameThatFailsAgainIsKept() async throws {
        let rig = try await rigWithAFailedName("write the report")

        rig.menuBar.onWillShowPopover?()
        #expect(await eventually { rig.coordinator.consecutiveEnrichmentWriteFailures == 2 },
                "sanity: the open must have tried the name again")
        #expect(await eventually { rig.coordinator.pendingNotice == .enrichmentWriteFailure })

        await rig.enrichmentStore.setShouldThrowOnRecordTaskName(false)
        rig.menuBar.onWillShowPopover?()
        #expect(await eventually { await rig.enrichmentStore.recordedNames == ["write the report"] })
    }
}
```

---

## 6. Testing / QA

- **Counts:** FocusCore 89 (unchanged); FocusData **84**, up from 83; app bundle **805**, up from
  802 — one new test in `NotePromptModelTests`, two in the new `TaskNameRetryTests`.
- **Gate command:** `make vet && make test`, then `scripts/check-test-run.sh`.
- **Red first.** Each pinning test failed on its assertion before its fix:

  | Fix | Test | Failing line before the fix |
  |---|---|---|
  | One read per open | `NotePromptModelTests.refreshReadsNoteStatusOnceWhateverTheHistory` | `Expectation failed: await enrichmentStore.statusReads == 1` — forty reads for forty sessions |
  | Task name retried | `TaskNameRetryTests.nextPopoverOpenSavesTheName` | `Expectation failed: await eventually { await rig.enrichmentStore.recordedNames == ["write the report"] }` and `… pendingNotice != .enrichmentWriteFailure` |
  | Task name kept on a second failure | `TaskNameRetryTests.nameThatFailsAgainIsKept` | `Expectation failed: await eventually { rig.coordinator.consecutiveEnrichmentWriteFailures == 2 }` |

  `SessionEnrichmentStoreTests.batchedResolutionMatchesTheSingleRead` was written with the store's
  implementation and was not run red.

- **Runs:**

  | Where | Tree | Result |
  |---|---|---|
  | Development machine | `a8d9b17` on the applied chain | exit 0 — FocusCore 89, FocusData 84, app bundle 805 (804 passed, 1 skipped), no test-host restart |
  | Development machine | `fix/note-prompt-and-banner` before its commits | exit 0 — 89 + 84 + 805 (804 passed, 1 skipped), no test-host restart |
  | CI, PR #14 | run 50523333840 | success, both jobs |
  | CI, `main` | `346e840`, the merge commit — run 50524625610 | success, both jobs |

**Measured** (development machine, 2026-12-19). A throwaway test, not committed, built a real
on-disk store with N completed sessions, all noted but the last. It timed `refresh()` over the
real `SessionStore` and `SessionEnrichmentStore`: one warm-up, then five opens. The figures are
the median, with min–max:

| Sessions | Before the fix | After |
|---:|---:|---:|
| 100 | 9.6 ms (9.5–10.0) | 2.7 ms (2.6–2.9) |
| 1000 | 92.1 ms (90.9–95.6) | 22.8 ms (22.5–23.8) |

No product NFR covers the popover open, and none of the measured NFRs is touched by these
changes; none was re-measured.

---

## 7. Independent review

**None.** Neither fix was reviewed in a clean context. Both were written, pinned and gated by their
author. The change crosses a module boundary — a new requirement on a `FocusData` port — which is
where the SDD `fix` procedure recommends a review. It was not run.

---

## 8. Verification — it actually runs

**Run against the real app:** nothing in this part.

**Covered by tests only:**
- One note-status read per open, whatever the history, and the batched read agrees with the single
  one on the real store.
- Through the production popover-open hook: a name that failed is saved at the next open and the
  banner goes; a name that fails again keeps the banner and is tried at the following open.

**Measured outside the app:** the popover-open cost, §6, against a real on-disk store in the test
host.

**Deferred (honest):**
- **A failed task-name write in the running app.** There is no way to make the real store refuse
  one write.
- **The popover's speed in the running app** was not timed.
- **The squashed commit ran on one host.** CI ran the PR branch and `main`, whose `App`,
  `Packages` and `project.yml` are identical to `a8d9b17`. The commit itself has not run on the CI
  runner.

---

## 9. Release status — **merged, not tagged**

| Step | State |
|---|---|
| Implementation | ✅ `cb72926`, `8aa1744` on `fix/note-prompt-and-banner` |
| Review | ⚠️ none (§7) |
| Gate (`make vet && make test`) | ✅ at `a8d9b17`; ✅ CI on PR #14 and on `main` |
| Changelog | ✅ `CHANGELOG.md` `[Unreleased]` |
| PR | ✅ PR #14 |
| Merge to `main` | ✅ `346e840`, 2026-12-19, at the owner's request |
| Tag | — none |
| Patch series | ✅ structure verified through this part (`verify-patch-series.sh --skip-gate`); earlier parts' gates not re-run |

- **Migration / rollback:** no schema change. Reverting restores the per-session reads and drops
  the retry. It touches no stored data.
- **About this part's commit:** `a8d9b17` carries the source change from `d6f94ba` to `346e840` for
  `App`, `Packages`, `project.yml` and the `Makefile`, based on `497d999`. Its `App`, `Packages` and
  `project.yml` are byte-identical to `main` at `346e840`.

---

## 10. Evidence index

| Item | Value |
|------|-------|
| Milestone | none — `[Unreleased]` after `v0.5.0` |
| Source commits | `cb72926`, `8aa1744` on `fix/note-prompt-and-banner` |
| This part's commit | `a8d9b17` (base `497d999`), 8 files, +211 / −21 |
| **Archived patch** | [`../patches/part14.patch`](../patches/part14.patch) · [`../diffs/code.diff`](../diffs/code.diff) · [`../15-patch.md`](../15-patch.md) |
| Fix records | the two listed in §3 |
| Register updates | `docs/features/session-flow/spec.md` §8 (R2-F16); `docs/features/today-worklog/sad.md` §11 |
| CI | run 50523333840 (PR #14); 50524625610 (`main`) |
| Gate | `make vet && make test` → exit 0 — FocusCore 89, FocusData 84, app bundle 805 (804 passed, 1 skipped), no test-host restart |
| Measurement | §6, from a throwaway test, not committed |

---

## 11. Known issues & what's next

**Owed from this part:**

- **No independent review** of either fix (§7), and **neither was seen in the running app** (§8).
- **The note prompt still reads the whole history on every popover open**, about 23 ms per 1000
  sessions on the development machine. Ending it needs a query across two adapters' tables.
- **A production conformer of `SessionEnrichmentStoring` that does not override
  `resolvedSessionIDs`** falls back to one read per session, and no test would notice.
- **Kept task names are lost on quit.**

**Carried forward from the preceding parts, still open:**

- **No independent review** of the fixes in the two preceding parts either (the three debts of
  the previous part; the five real-app fixes of `v0.5.0`), and **neither of the previous part's
  code fixes was seen in the running app.**
- **The 2000 ms upgrade budget is not enforced at runtime**; **launch blocks the main thread for up
  to 10 s** on a hung store open; **an abandoned open keeps running**; **only the note has an exit
  test.**
- **Other views were not audited** for content that takes the size it is offered; **the settings
  window does not scroll**; **the global mouse monitor** rests on the owner's run, not a test;
  **the note prompt names an untitled session "your last focus", in quotes**; **`menu-bar-mvp`
  AC-08's wording is the author's.**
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
- **Three untestable seams, accepted:** the notification delegate method bodies, the focus
  picker's rendered start buttons, the note prompt's Save click.
- **Dogfood KPIs:** session-flow's and today-worklog's 14-day windows have not run — `v0.5.0` was
  tagged without its; the `v0.2.0` KPI is unmet. Tags `v0.2.0` and `v0.3.0` do not exist.
- **The app-bundle wall-clock benchmarks are not isolated from cross-suite interleaving.**
- **settings-presets AC-12 residency test residuals**; **`session-persistence` spec §8 open
  questions** (F18, F19, F20/F63, F161); **two FocusBar instances at once remains undefined.**

**Cleared in this part** (were in the preceding part's §11): `NotePromptModel.refresh()` is
unbounded — cleared for the per-session calls; the whole-history read remains, above. A failed
automatic `recordTaskName` pins the enrichment banner.

Restated from the preceding parts' §11 and not re-verified item by item; nothing in this part's
diff touches them except the two cleared above.
