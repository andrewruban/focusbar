# FocusBar — Technical Report — Part 11

> **Milestone:** `v0.5.0` — **"Today view & worklog"** (a test repair inside it) · **Status:** on PR #10, open — not merged, not tagged (see §9)
> **Feature:** `today-worklog` · **Size:** XS · **Surface:** test code only; no production code
> **Head:** `3126c51` — the fix's source as one committed step, taken from `sdd/today-worklog` at
> `efe4c1b` onto `aab1e27` · **Feature range:** `HEAD^..HEAD`
> This single file **is** this part's report — narrative + the curated key source code inline. Parts
> are numbered per shipped feature/release, not keyed to calendar time — see
> `docs/conventions/part-reports.md`.

---

## 1. Executive summary

One app-bundle test failed once on the CI runner after passing in both earlier runs. Nothing in the product
was wrong. The test `TodayViewTests.clickDrivesTheConfirmation` clicks the hosted "Copy as
Markdown" button, waits for the "Copied" confirmation, then ends the two-second confirmation wait
by firing the test's sleeper double. It fired as soon as the confirmation was visible. The model
shows the confirmation first and asks the sleeper to wait a moment later, so on a slow run there
was no wait to fire yet: the fire resumed nothing, the wait then parked for good, and the
confirmation never expired.

This part makes that test, and one other with the same race, wait until the sleeper actually holds
a parked wait before firing it. **14 lines added, in two test files. No production code changes.**

**How it's proven:**

- The race was reproduced on the development machine on 2026-12-18 by delaying the model's wait by
  300 ms (a temporary edit, reverted). With the delay, the old test failed with the same message CI
  had reported, and the corrected test passed (the two suites, 48 tests, 0 failed).
- `make vet && make test` at `3126c51` on the applied patch chain: exit 0 — FocusCore 89, FocusData
  83, app bundle 778 (777 passed, 1 skipped), no test-host restart.
- CI run 50266172949 on the feature branch at `efe4c1b`: both jobs successful.

**What it does not prove:** that no other test in the suite has a race of this kind. Two were
found by reading every place a test fires the sleeper double; the rest of the suite was not
audited (§11).

---

## 2. Product goal & the problem

The gate is only worth having if a red run means something. A test that fails one run in three for
a reason of its own teaches everyone to re-run and move on, and the next real failure gets the same
treatment. The failure appeared on a commit that changed documents only, which is what made it
plainly a flake and not a regression — and also what would have made it easy to dismiss.

**The committed approach:** fix the test's synchronisation, not its timeout, and change nothing in
the product. The model's order — show the confirmation, then start the wait — is correct: the
Engineer sees "Copied" at once. The test assumed more than the model promises.

---

## 3. Feature overview — acceptance criteria delivered

No acceptance criterion is added or changed. The two tests guard criteria of `today-worklog`:

| Test | Guards | Outcome | Where |
|------|--------|---------|-------|
| `clickDrivesTheConfirmation` | AC-09: a real click confirms, and the confirmation expires | Waits for a parked confirmation wait before firing it | `App/FocusBarTests/TodayViewTests.swift` |
| `onlyCopyWritesToThePasteboard` | AC-10: nothing but the copy action writes to the pasteboard | Waits for a parked boundary wait before `fireAll()` | `App/FocusBarTests/TodayModelCopyTests.swift` |

---

## 4. Architecture & key decisions

No ADR; the change is confined to two test bodies.

- **Wait for the condition the next step needs, not for a neighbouring one.** "The confirmation is
  visible" and "the sleeper holds a wait" are two different moments. The test now polls for the
  second before it fires.
- **`#require`, not `#expect`, for that wait.** If the wait never parks, the test stops there with
  a message that names the cause, instead of failing later on a symptom.
- **The double was left as it is.** A `fireNext` that finds nothing to resume does nothing, by
  design: another test relies on exactly that. Making it fail loud was not attempted here.

**Module boundaries.** `Packages/FocusCore`, `Packages/FocusData` and `App/FocusBar` are untouched.

---

## 5. Code — curated key sources

> **Coverage — read this before assuming you're seeing everything.** All 14 changed lines of this
> part are shown below, inside **46 embedded lines** that include the unchanged code around
> them, counted by lines inside the fenced blocks. The patch is +14 / −0 across two files. **The
> complete diff is archived** at [`../diffs/code.diff`](../diffs/code.diff), mapped in
> [`../15-patch.md`](../15-patch.md).

### 5.1 The order in the model that the test assumed away (unchanged production code)

`.copied` is assigned, and only then is the task created that will ask the sleeper to wait. Shown
for context; this part does not change it.

```swift
        copyStatus = .copied
        confirmationTask = Task { [weak self, sleeper] in
            do { try await sleeper(Self.copyConfirmationDuration) } catch { return }
            guard let self, self.copyGeneration == thisCopy, self.copyStatus == .copied else { return }
            self.copyStatus = .idle
        }
```

### 5.2 Why an early fire is silent (unchanged test double)

```swift
    /// Resumes the oldest pending wait that asked for exactly `duration`.
    func fireNext(duration: Duration) {
        let waiter: CheckedContinuation<Void, Error>? = locked {
            guard let index = waiters.firstIndex(where: { $0.duration == duration }) else { return nil }
            return waiters.remove(at: index).continuation
        }
        waiter?.resume()
    }
```

### 5.3 The corrected test, in full

```swift
    @Test("a real click on the hosted button drives the model to the confirmation, and the confirmation expires (AC-09; the drawing is R-CONFIRM)")
    func clickDrivesTheConfirmation() async throws {
        let rig = try await loadedRig(WorklogFixtures.mixedDay)
        defer { rig.model.hide() }
        let hosted = Hosted(rig.model)
        defer { hosted.close() }
        let button = try #require(findAllButtons(in: hosted.host).first)

        button.performClick(nil)
        #expect(await eventually { rig.model.copyStatus == .copied }, "the click never confirmed")
        #expect(findAllButtons(in: hosted.host).count == 1, "the confirmation must not add a second control")

        // `TodayModel.copy()` sets `.copied` and only then starts the task that asks the sleeper
        // to wait, so `.copied` being visible does not mean a wait is parked yet. Firing before it
        // is parked resumes nothing, the wait then parks for good, and the confirmation never
        // expires — which is how this test failed once on the CI runner (run 50265109429,
        // 2026-12-18) after passing there twice. `confirmationClearsOnTheSleeper` waits the same way.
        try #require(
            await eventually { rig.sleeper.pendingCount(duration: TodayModel.copyConfirmationDuration) == 1 },
            "the model never asked the sleeper for the confirmation duration"
        )
        rig.sleeper.fireNext(duration: TodayModel.copyConfirmationDuration)
        #expect(await eventually { rig.model.copyStatus == .idle }, "the confirmation never expired")
    }
```

### 5.4 The same race before `fireAll()`

```swift
        let readsBeforeBoundary = rig.scripted.readCalls
        // The boundary wait is parked by a task `show()` started; nothing above waits for it.
        // `fireAll()` with nothing parked resumes nothing, and the sanity check below would then
        // fail for a reason that has nothing to do with the pasteboard (the same race that failed
        // `TodayViewTests.clickDrivesTheConfirmation` on the CI runner).
        try #require(await eventually { rig.sleeper.pendingCount >= 1 }, "the boundary wait was never parked")
        rig.sleeper.fireAll()
        #expect(await eventually { rig.scripted.readCalls > readsBeforeBoundary }, "sanity: the boundary re-read happened")
```

There is no production module, user-facing surface or build configuration change in this part.

---

## 6. Testing / QA

- **Counts:** unchanged — FocusCore 89, FocusData 83, app bundle 778. No test added or removed;
  two changed.
- **Gate command:** `make vet && make test`, then `scripts/check-test-run.sh`.
- **Runs:**

  | Where | Tree | Result |
  |---|---|---|
  | CI, run 50265109429 | the feature branch before the fix (a docs-only commit) | **failed**: 1 of 778, `clickDrivesTheConfirmation`, "the confirmation never expired" |
  | Development machine, model's wait delayed 300 ms | the old test | **failed**, same message |
  | Development machine, same delay | the corrected tests (`TodayViewTests`, `TodayModelCopyTests`) | 48 passed, 0 failed |
  | Development machine, no delay | `3126c51` on the applied chain | exit 0: 89 + 83 passed; 777 of 778 passed, 1 skipped |
  | CI, run 50266172949 | the feature branch at `efe4c1b` | success, both jobs |

**Measured NFRs:**

| Aspect | Target | Measured |
|---|---|---|
| Any product NFR | — | **Not applicable**: no production code changed |
| How often the old test failed on CI | none set | 1 failure in 6 executions: three runs (50261770897, 50263831840, 50265109429), two jobs each. Six executions are not a rate |
| How often the corrected test fails on CI | none set | **Unmeasured.** It has run in one CI run, two jobs, both green |

---

## 7. Independent review

**None.** No clean-context review round was run on this change. It was written, reproduced and
gated by its author. The reproduction in §6 is what stands in for a review: it shows the stated
cause produces the reported failure, and that the change removes it.

Nobody independent checked that the second test has the race the author says it has. That one was
found by reading and has never been seen to fail.

---

## 8. Verification — it actually runs

**Run against the real app:** nothing, and nothing was owed by this part. It changes no production
code.

**Covered by tests only:** the gate on the development machine at `3126c51`; CI on the feature
branch at `efe4c1b`.

**Deferred (honest).**
- **The squashed commit ran on one host.** CI ran the feature branch, whose `App` and `Packages`
  are identical to `3126c51`; the commit itself has not run on the CI runner.
- **One green CI run does not show a flake is gone.** The old test passed in two runs before it failed.
- **The earlier parts' gates were not re-run.** The stored series was checked for structure with
  the gates skipped (§9).
- **The real-app run owed by the preceding part is still owed** (§11).

---

## 9. Release status — **not merged, not tagged**

| Step | State |
|---|---|
| Implementation | ✅ `efe4c1b` on `sdd/today-worklog` |
| Review | ⚠️ none (§7) |
| Gate (`make vet && make test`) | ✅ exit 0 at `3126c51`; ✅ CI run 50266172949 |
| Changelog | ✅ recorded in `docs/features/today-worklog/changelog.md` |
| PR | ✅ PR #10, open — the same PR as the feature |
| Merge to `main` | ❌ not merged — the owner's decision |
| Tag | ❌ `v0.5.0` does not exist |
| Patch series | ✅ structure verified through this part, gates skipped |

- **Migration / rollback:** none.
- **About this part's commit:** `3126c51` carries the two test files' change from `efe4c1b`, based
  on `aab1e27`. `App`, `Packages` and `project.yml` are byte-identical to `sdd/today-worklog` at
  `efe4c1b`. It does not carry `main`'s report-tooling `Makefile` targets or
  `.github/workflows/ci.yml`, as before.

---

## 10. Evidence index

| Item | Value |
|------|-------|
| Milestone | `v0.5.0`: Today view & worklog (**PR #10 open; not merged, not tagged**) |
| Source commit | `efe4c1b` on `sdd/today-worklog` |
| This part's commit | `3126c51` (base `aab1e27`), 2 files, +14 / −0 |
| **Archived patch** | [`../patches/part11.patch`](../patches/part11.patch) · [`../diffs/code.diff`](../diffs/code.diff) (36 lines) · [`../15-patch.md`](../15-patch.md) |
| Tests changed | `TodayViewTests.clickDrivesTheConfirmation`, `TodayModelCopyTests.onlyCopyWritesToThePasteboard` |
| The failure | CI run 50265109429, 2026-12-18: 1 of 778 |
| The reproduction | development machine, 2026-12-18, a temporary 300 ms delay before the model's wait |
| CI after the fix | run 50266172949 at `efe4c1b`: success, both jobs |
| Gate | `make vet && make test` → exit 0; `check-test-run: no test-host restart` |

---

## 11. Known issues & what's next

**Owed from this part:**

- **The suite was not audited for this class of race.** Every place a test fires the sleeper
  double was read, and two were fixed. Other doubles and other "wait for X, then act on Y"
  sequences were not examined.
- **`ManualSleeper.fireNext` on an empty queue is silent.** That is what turned a race into a
  timeout with a misleading message. It is relied on by one test, so it was left alone.
- **No independent review** (§7), and the fix's effect on CI rests on one run (§8).

**Carried forward from the preceding parts, still open:**

- **The real-app run of `today-worklog`.** Nothing in that feature has been observed in a running
  FocusBar. Owed before the release is tagged.
- **The author-default decisions of `today-worklog`** remain open to the owner (the preceding
  part's §11 lists them).
- **Toggle render sites are proven in CI only**, and a count only a bridging host can check can go
  stale unnoticed.
- **Why CI was red from August is not known.** **`.github/workflows/ci.yml` is outside the patch
  sequence.**
- **The report contract's later-part check does not run on the development machine** (`rg` is not
  installed there, and the script passes without it).
- **The on-screen click-through and VoiceOver pass.** Owed since Part 1; overdue across every part.
- **Unmeasured:** notification delivery latency; the Today side's drawing time; the real
  pasteboard write; the `SchemaV3 → SchemaV4` migration's duration; settings-window first paint.
- **`NotePromptModel.refresh()` is unbounded**; **⌘Q during an in-flight `attachNote` can lose that
  note**; **a failed automatic `recordTaskName` pins the enrichment banner**; **no code-level
  timeout on the store open**.
- **Three untestable seams, accepted:** the notification delegate method bodies, the focus
  picker's rendered start buttons, the note prompt's Save click.
- **Dogfood KPIs:** session-flow's and today-worklog's 14-day windows have not run; the `v0.2.0`
  KPI is unmet. Tags `v0.2.0` and `v0.3.0` do not exist.
- **The app-bundle wall-clock benchmarks are not isolated from cross-suite interleaving.**
- **settings-presets AC-12 residency test residuals**; **`session-persistence` spec §8 open
  questions** (F18, F19, F20/F63, F161); **two FocusBar instances at once remains undefined.**

Restated from the preceding parts' §11 and not re-verified item by item; nothing in this part's
diff touches them.
