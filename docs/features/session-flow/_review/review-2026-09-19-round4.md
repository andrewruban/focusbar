# Review — session-flow — round 4 — 2026-09-19

**Verdict: CHANGES REQUESTED**

| | |
|---|---|
| Scope | `git diff a5f56084..HEAD` on `sdd/session-flow` — round 4, re-reviewing the whole feature diff after the round-3 fix pass (`a4c4419..07a567d`, six commits: batches 1/2/3, the `64602c2` docs correction, batch 5 `ec85a8b`, batch 6 `07a567d`) |
| Diff stat (whole feature) | 82 files, 7,428 insertions / 104 deletions |
| Reviewers | three clean-context `sdd:reviewer` passes (opus, effort high, run in parallel, whole-feature diff, independent of each other): (1) stage-1 §4 US + §5 AC end-to-end trace with explicit per-finding verdicts on all 25 round-3 findings; (2) stage-2 quality/conventions/concurrency/security/boundary-violations, closest scrutiny on the round-3 fix commits read individually; (3) test adequacy — **deletion tests actually executed**, not reasoned statically, with the tree restored and verified clean afterward |
| Baseline read | `spec.md` §4/§5/§6/§6.1/§7/§8, `sad.md` §5/§6/§9/§10 + `target_surfaces`, all three Accepted `adr/`, `data-model.md`, `migrations/`, `tasks.json`, `tasks/tracker.md`, `tasks/t13-*.md`, `CONTEXT.md`, `CLAUDE.md`, all three prior review records, `docs/user-guide/notifications.md`, `docs/troubleshooting/notifications.md` |
| Gate | `make vet` → clean (`Build complete!`). `make test` → **exit 0** on the parent session's run and on the stage-1 reviewer's independent re-run. Correct labels: **FocusCore 89 tests/16 suites · FocusData 59 tests/11 suites · app bundle `xcodebuild test` (count suppressed by `-quiet`)**. Round 3's record mislabelled the FocusCore run as the app-bundle run; corrected here. |
| Gate caveat — **the app bundle is flaky** | Measured by the test-adequacy reviewer: **4 full clean-tree runs at HEAD → 2 red** at `CompositionPersistenceTests.settingsWindowRefreshesNoticeBeforeShowing`; 2 further runs red at `SettingsViewTests.hostedRemovalButtonRemovesExactlyThatEntry` and `SettingsWindowControllerTests`. Base commit `a5f5608` was 2/2 green; `CompositionSettingsWiringTests` alone 3/3 green — so this is contention-sensitive timing from untimed 30 ms `Task.sleep` waits, not logic. **A green gate is therefore not a valid close signal for round 4 until this is fixed.** |
| NFR §6 | Re-measured on-disk this round: `recordTaskName` p95 0.53 ms · `attachNote` p95 0.30 ms · `recordCompletedFocus` p95 0.41–0.54 ms · `saveSettings` p95 0.29 ms — all vs ≤50 ms. Storage 798 B/record vs ≤2 KB. The notification-delivery row remains honestly marked `unmeasured` (T-F10 closed by disclosure), independently re-verified true: no test times delivery against an injected `Clock`. |

## Trace summary

**No user story and no acceptance criterion has dropped out of the chain.** All seven §4 user stories have ≥1 AC and ≥1 `sad.md` §6 flow; all 16 §5 ACs (AC-01…AC-15 incl. AC-07b) appear in `tasks.json` `acs`, reach production code, and all 16 tasks are `done` in `tracker.md`. `data-model.md`'s three `@Model` types match `SchemaV3.swift`; sad §2's additive-only schema constraint holds. This is the fourth consecutive round with an intact artifact chain.

**The round-3 fix pass is materially better than rounds 2 and 3.** 17 of 25 round-3 findings are genuinely CLOSED with a regression assertion confirmed to go red on reversion. Most significantly, **all three correctness bugs round 3 found inside round 2's own fix commit** — `performTitleWrite` bypassing the failure counter, `performEnrichmentWrite`'s false success against a non-durable store, and the unguarded staleness-token clear — are this time fixed *and* properly pinned. The S2-F3 pair (`olderBelatedClearNeverWipesNewerToken` + `currentGenerationClearStillClears`) is a model of how to pin a guard without letting it degrade into a permanent no-op. **No new defect of rounds 2/3's shapes was introduced**: all three reviewers traced the changed control flow and found no bare `try?` bypassing a counter, no success reported against a non-durable store, no unguarded generation mutation.

**But the defect class recurs a fourth time, on six findings** — and R3-F3 shows its sharper form. All three reviewers independently found that R3-F3's fix *does not take effect at the production launch site*: `applicationDidFinishLaunching` creates `restoreTask` first and only then the wiring task that calls `establishBoundaryIfNeeded()`, so the boundary is established concurrently with `restore()`, not before it. It works today only because `restore()` happens to suspend at `loadLiveSnapshot()` before writing — a scheduling accident, while the code's own comments assert a structural guarantee ("*before `restore()`'s Task is even created*"). Deleting the call outright leaves all 464 app-bundle tests green. This is a fix whose **comment asserts a guarantee the call graph does not provide, with no test to contradict it**.

One reviewer disagreement, resolved on evidence: the stage-1 pass read **T-F17** as CLOSED; the test-adequacy pass *executed* the deletion test (replaced `removeTaskName`'s body with a no-op — three sibling tests went red, this one stayed green) and found it still structurally incapable of failing, because `removeTaskName` ends in an unconditional `refresh()` that re-reads a constant stub. The executed result stands.

## Findings and resolutions

All findings resolved with the user (Andrii R) via `AskUserQuestion`, 2026-09-19, in two grouped calls (four questions, then two). Citations are as reported by the reviewers; verify current line numbers when re-entering `implement`, per `CLAUDE.md`'s cite-by-symbol convention.

### Group A — Stage-1, production behaviour at risk

- **[R4-F1] R3-F3's boundary fix does not take effect at the production launch site, and is deletable with the gate green.** `App/FocusBar/FocusBarApp.swift` (`AppComposition.wirePersistence`'s `establishBoundaryIfNeeded()` call; `AppDelegate.applicationDidFinishLaunching`'s `restoreTask` creation, which precedes the wiring `Task`), `App/FocusBar/Popover/NotePromptModel.swift` (`establishBoundaryIfNeeded()` and its doc). AC-08, AC-12; `CLAUDE.md`'s comment-honesty and "never claim verified when only compiled" rules. Found independently by all three reviewers. Two parts: (a) the claimed ordering is false — `completeLaunchWiring(restoreTask:)` is non-optional so production always takes the `existingRestoreTask` branch, and the boundary lands ahead of the reconcile write only by scheduling accident; (b) zero tests pin it — the only regression test calls `establishBoundaryIfNeeded()` by hand and its own comment concedes it "*models*" the wiring rather than exercising it. Stage-2 additionally found `establishBoundaryIfNeeded()` is **not reentrancy-safe** (check-then-`await`-then-set, now reachable from both `wirePersistence` and `refresh()`'s popover-driven `Task`), so two overlapping invocations can both pass the guard and the later one overwrite the boundary with a just-reconciled session. → **Fix now, structurally**: persist a `Date`/`completedAt` cutoff instead of "last session id in history" so the boundary read is synchronous, and establish it in `applicationDidFinishLaunching` *before* `restoreTask` is created; make the establish path reentrancy-safe; correct both false comments; add a composition-level test that drives the real wiring with a store whose history grows during `restore()`.

- **[R4-F2] S2-F2's durability gate leaves the note prompt un-dismissable on a degraded store.** `App/FocusBar/Session/SessionPersistenceCoordinator.swift` (`performEnrichmentWrite`'s `guard isStoreDurable`), consumed by `App/FocusBar/Popover/NotePromptModel.swift` (`submit(_:)`, `skip()`) and rendered by `App/FocusBar/Popover/PopoverView.swift`. AC-12 ("skippable in one action"; "skipping is permanent for that session"). Once `markStoreNotDurable()` has fired, `attachNote` always returns `false`, so `pendingSession` is never cleared and the same prompt re-renders on every popover open forever, each attempt incrementing `consecutiveEnrichmentWriteFailures`. A regression introduced by the round-3 fix commit itself: reporting the failure honestly is correct, but nothing gives the Engineer an exit. → **Fix now**: on `!isStoreDurable`, let `skip()`/`submit()` resolve the slot in memory for this launch — the degraded-store notice already tells the Engineer it will not survive quit.

### Group B — Stage-1, AC-critical production paths executed by zero tests

- **[R4-F3] `SessionStore.updateSessionTitle` — the real `FocusData` adapter behind AC-14's persisted intent — is executed by zero tests.** `Packages/FocusData/Sources/FocusData/SessionStore.swift` (`updateSessionTitle(_:for:)`); port default no-op at `Packages/FocusCore/Sources/FocusCore/Ports/SessionStoring.swift`. AC-14. R3-F1's first two halves landed (spy + coordinator assertion), but its third — "*add a `FocusData` test for `SessionStore.updateSessionTitle`*" — was not written. Every existing test of this path uses `SpySessionStoring`. **Deletion test: replacing the adapter body with `{}` leaves the entire gate green**; the `#Predicate` fetch and the `guard … else { return }` no-op branch are both unverified. → **Fix now**: the `FocusData` test round 3 specified — updates the row; unknown id is a documented no-op that never inserts.

- **[R4-F4] AC-04's reconcile-path history write and R3-F2's `?? emitted?.title` fallback are executed by zero tests, and the intended target test structurally cannot reach them.** `App/FocusBar/Session/SessionPersistenceCoordinator.swift` (the `manualIntentToRecord ?? emitted?.title` fallback and the reconcile-path enrichment write); `App/FocusBarTests/SessionFlowIntegrationTests.swift` (`FakeIntegrationEnrichmentStoring.recordedNames`, written but asserted nowhere). AC-04, AC-08. Round 3's resolution named the exact assertion to add; it was not added — and the target case constructs `SessionPersistenceCoordinator(store:)` **with no `enrichmentStore` at all**, so `performEnrichmentWrite` short-circuits on its nil-store guard and `recordedNames` can never populate. No test anywhere builds a coordinator *with* an enrichment store and then calls `restore()`. **Deletion test: removing `?? emitted?.title` leaves the gate green.** → **Fix now**: thread the enrichment store into the integration case and assert `recordedNames` on the reconcile path; the stubbed snapshot's existing title makes the fallback the only thing that can satisfy it.

### Group C — Stage-1/2, test-strength fixes that were written but cannot fail

- **[R4-F5] T-F11's guidance-string assertion is guarded by the very condition it must assert.** `App/FocusBarTests/SettingsViewTests.swift` (`declinedPermissionGuidanceRenders`). AC-10. The added check sits inside `if deniedFields.contains(where: { $0.stringValue == …declinedPermissionGuidance })`, so when the string stops rendering — the regression — the block is skipped and only the height delta T-F11 itself rejected remains. **Deletion test executed**: replacing the guidance `Text` with three `Divider()`s left the suite 3/3 green. → **Fix now**: make the positive claim unconditional; if `Text` genuinely does not bridge to `NSTextField` headlessly, establish that once and add an `accessibilityIdentifier` rather than hedging at runtime.

- **[R4-F6] T-F12's hosted note-text test is a pure tautology.** `App/FocusBarTests/PopoverViewTests.swift` (`NotePromptViewTextSurvivalTests.typedTextSurvivesAFailedSave`). AC-12, spec §7's zero-tolerance note-loss KPI. The test supplies `onSubmit` itself, invokes it itself, then asserts values it just wrote; it never invokes `NotePromptView`'s own `Button("Save")` nor reads the `@State` where the risk lives. **Deletion test executed**: severing the field binding *and* deleting the whole Save button left it green. → **Fix now**: drive the real `NotePromptModel.submit(_:)` through a hosted `PopoverView` with a throwing coordinator; **if the Save action genuinely cannot be clicked headlessly, delete the test and record the gap honestly** rather than shipping one that pins nothing (per `CLAUDE.md`).

- **[R4-F7] T-F17's double still masks the assertion.** `App/FocusBarTests/NotificationSoundSettingsHistoryTests.swift` (`failedRemovalLeavesTheEntryVisible`) against `App/FocusBar/Settings/NotificationSoundSettingsModel.swift` (`removeTaskName(_:)`). AC-05. `removeTaskName` ends in an unconditional `refresh()` that re-reads the stub's constant list, so "correctly kept" and "wrongly dropped" remain indistinguishable — the stub change moved the tautology rather than removing it. **Deletion test executed**: no-op'ing `removeTaskName`'s body turned three sibling tests red and left this one green. → **Fix now**: give the double a removal side-effect so success and failure yield observably different lists, and assert both directions.

- **[R4-F8] T-F15's positional-selection half was not applied.** `App/FocusBarTests/SettingsViewTests.swift` (`hostedRemovalButtonRemovesExactlyThatEntry`, `Array(buttons.suffix(3))`); no `accessibilityIdentifier` on `RecentTaskHistoryView`'s removal button. The exact-count half landed; the "select by `accessibilityIdentifier` rather than suffix position" half did not — and the bare total-button-count literal is itself brittle against any unrelated button added to the form. This is also one of the two tests observed flaking. → **Fix now**: identify the removal button and select by it.

### Group D — Gate integrity and test hermeticity

- **[R4-F9] The app-bundle gate is flaky, so "green" is not a valid close signal.** `App/FocusBarTests/CompositionPersistenceTests.swift` (`settingsWindowRefreshesNoticeBeforeShowing`) and `App/FocusBarTests/SettingsViewTests.swift` (`hostedRemovalButtonRemovesExactlyThatEntry`), both using untimed 30 ms `Task.sleep`. Measured: 4 clean-tree runs at HEAD → 2 red; base `a5f5608` 2/2 green; the suite alone 3/3 green — contention-sensitive timing, not logic. → **Fix now**: replace the fixed sleeps with bounded polled waits on the observable condition, and **re-run the gate ≥3× before round 4 is called closed**.

- **[R4-F10] S2-F5's `UserDefaults.standard` leak survives at three call sites, including the one that runs the real launch wiring.** `App/FocusBar/FocusBarApp.swift` (`AppComposition.completeLaunchWiring` has **no `notePromptBoundaryStore` parameter at all**, so it always forwards the `UserDefaults.standard` default); `App/FocusBarTests/RestoreLatencyTests.swift` (two sites) and `App/FocusBarTests/CompositionPersistenceTests.swift` (`completeLaunchWiringMenuTargetOpensTheSameWindowController`). Batch 3 widened this by moving boundary establishment *into* `wirePersistence`. **Measured, not inferred**: after deleting the domain and running `RestoreLatencyTests`, `com.focusbar.app` came back holding `session-flow.notePromptBoundaryEstablished = 1` and a synthetic seed test's `notePromptBoundarySessionID` UUID — a test writing the **shipped app's own live note-prompt cutoff**, run-order dependent across the machine. (The reviewer restored the domain.) → **Fix now**: add the defaulted parameter to `completeLaunchWiring` and forward it; pass a fake at all three sites; consider making the parameter non-defaulted so the leak cannot be silently reacquired.

### Group E — Stage-2, coordinator correctness and documented invariants

- **[R4-F11] `performTitleWrite` is an off-chain `store` write at both reconcile call sites, making `pendingWrite`'s exhaustive doc wrong a third time.** `App/FocusBar/Session/SessionPersistenceCoordinator.swift` (`restore()` and `performWakeRealignment()` title writes, against `pendingWrite`'s "**Two things stay off-chain, by design**" enumeration — whose own text warns "*this list was wrong twice running… Verify by grep, not by trusting this text*"). The live path is correctly inside the chain. → **Fix now**: wrap both reconcile-path calls in `chainedThrowing`, or extend the doc's enumerated list with the reason it is deliberate.

- **[R4-F12] `performEnrichmentWrite` runs the write before the durability gate, and `failingEnrichmentWriteKinds` never drains for a producer that cannot be retried.** `App/FocusBar/Session/SessionPersistenceCoordinator.swift`. AC-10. On a degraded store a `removeTaskName` genuinely takes effect in the in-memory container while being reported as failed, so the follow-up `refresh()` shows the entry gone next to a failure banner; and a failed `.note` write whose prompt is later resolved leaves `.note` in the set forever, so no later mute/history success can clear the shared banner or reset the counter. → **Fix now**: check `isStoreDurable` before attempting the operation (matching `commitSettings`' ordering intent), and at minimum document `failingEnrichmentWriteKinds`' intended stuck state and its only exit.

### Group F — Artifact and comment drift

- **[R4-F13] Design artifacts and code comments contradict the shipped design or each other.** → **Fix all now**:
  - `docs/features/session-flow/sad.md` §10's resolved-OQ2 paragraph still states the port is "**not an extension of the frozen `SessionStoring` port**", contradicting the §5 Correction added by `64602c2` in the same file; and the §5 boundary description still says "predate this feature's **first popover-open**", stale since R3-F3 moved it to launch wiring (and stale again after R4-F1's move).
  - `docs/features/session-flow/tasks/t13-chained-intent-inheritance.md` still reads "in-memory, no persistence" in its title, heading and `files_hint` (missing `SessionPersistenceCoordinator.swift` and `SessionStoring.swift`), though `64602c2` corrected `tasks.json`'s T13.
  - `App/FocusBar/Notifications/NotificationManager.swift` (`observe`'s doc, "*Unconditionally invalidates the staleness token FIRST*") — S2-F3 made it conditional three lines below.
  - `App/FocusBarTests/SessionControllerIntentInheritanceTests.swift`'s suite header still claims "in-memory only — `displayedIntent` is never persisted and `FocusCore` is untouched", quoting a `sad.md` sentence that file now explicitly retracts. Round 3's "suite header claiming the opposite of the truth" recurring on the very file R3-F1 flagged.
  - `docs/user-guide/notifications.md` and `docs/troubleshooting/notifications.md` describe the note prompt unconditionally; the upgrade boundary — under which every focus completed before install is permanently excluded — is documented nowhere user-facing.
  - This record corrects round 3's gate labels (the 89 tests/16 suites run is **FocusCore**, not the app bundle) and records **T-F13**, which closed a real gap (the `UserDefaults: NotePromptBoundaryStoring` key/`UUID` round-trip, previously asserted by nothing) but was missing from round 3's record through a transcription hole. T-F13's own docstring premise ("executed by NOTHING") overclaims and should read "asserted by nothing" — see R4-F10.

### Minor, carried as notes (no separate finding)

- A superseded-generation `observe` still delivers an actionable notification whose action is guaranteed to no-op (`NotificationManager`). AC-09-compliant, but undocumented and untested — decide explicitly and record the choice while fixing R4-F13's comment.
- `NotePromptModelTests`' `UserDefaults` round-trip proves getter/setter self-consistency only; a matching typo in both keys would still ship green. Hermeticity itself is correct (unique `suiteName`, `removePersistentDomain` in `defer`).

### Deferred (recorded in `spec.md` §8, owner Andrii R)

- **[R2-F16]** `NotePromptModel.refresh()`'s unbounded per-session actor round-trip — latent NFR concern, larger port-shape change. Still deferred, unchanged since round 2.
- **[R2-F17]** `performEnrichmentWrite`'s nil-store guard returning success — currently unreachable in production. Still deferred, unchanged since round 2.
- **[R4-F14 — filed as a deferral, then FIXED during the fix pass]** `SessionStoring.updateSessionTitle`'s **default no-op**, judged here "unreachable in production today (`SessionStore` implements it)". **That judgement was wrong, and the fix pass proved it.** Writing R4-F3's `FocusData` adapter test showed the adapter was never called: `SessionStore` is an `actor` declaring the method sync `throws` against an `async throws` requirement, so the default extension won dispatch and every production title write went to `{}` — AC-14's chained intent has never persisted. Four rounds missed it because every test of that path used `SpySessionStoring`, which declares `async throws`, matching exactly, and so ran real code while the shipping adapter ran none. Fixed in batch 4: the default extension is removed, so the mismatch is now a compile error; removing it immediately surfaced three doubles that never really conformed. See the post-review addendum below.

## Verified clean / genuinely fixed (do not re-litigate in round 5)

- **17 of 25 round-3 findings CLOSED** with an assertion confirmed to fail on reversion: R3-F4, R3-F5, R3-F6, R3-F7 (all three sub-fixes), R3-F8/S2-F1, R3-F9/S2-F7 (modulo R4-F13's two residual artifact sites), S2-F2, S2-F3, S2-F6, S2-F8, T-F10, T-F14, T-F16, T-F17→superseded by R4-F7.
- **All three stage-1 bugs round 3 found in round 2's own fix commit are fixed *and* pinned** — the first round where new-bug fixes arrived with real regression tests.
- **Architecture boundaries hold.** All `Packages/FocusCore/Sources` files import `Foundation` only — no AppKit, SwiftUI or SwiftData. `import SwiftData` appears only under `Packages/FocusData` and the app target/tests. `TimerEngine`/`FocusSession` untouched — spec §3's "no engine API changes" holds literally. All store writes route through `SessionPersistenceCoordinator`; `performTitleWrite` closed the last bypass. ADR-0001 and ADR-0003 hold without qualification; ADR-0002's amendment honestly describes the shipped `updateSessionTitle` carve-out.
- **Security / privacy §6.1 clean.** Zero `os_log`/`Logger`/`print`/`NSLog` statements in `App/FocusBar` or either package's sources — no task name or note text can reach a log. No network. One physical `ModelContainer`. The one new storage location (the `UserDefaults` boundary marker) holds a `Bool` and a `UUID` only, no free text.
- **The deliberate `SessionPersistenceCoordinator` doc comments were not stripped or thinned** — the round-3 commits extended them in place, matching the required density. No `TODO`/`FIXME` left in the new code.
- **ACs with a full, honest clean bill this round:** AC-01, AC-02, AC-03, AC-05, AC-06, AC-07, AC-07b, AC-09, AC-11, AC-13, AC-15.
- **Genuinely honest tests confirmed by executed deletion test:** `typingIntoHostedTaskFieldRendersSuggestions`, `displayedIntentRendersWhilePaused` + `pausingATitledFocusKeepsItsIntentDisplayed`, the chained-intent trio and the `transitionWriteLanded` gate, the non-durable and per-producer enrichment cases, the two `recordTaskName` failure-routing cases, `olderBelatedClearNeverWipesNewerToken` + `currentGenerationClearStillClears`, `implementsWillPresentDelegateMethod`, `StorageBudgetTests`' 200-char note assertion, and the on-disk autocomplete benchmark.

## Resolution

All 14 findings resolved via `AskUserQuestion` (Andrii R, 2026-09-19) across two grouped calls: **13 resolved "Fix now"** (R4-F1 structurally, via a persisted `Date` cutoff established before `restoreTask` is created; R4-F2 by resolving the slot in memory when non-durable; R4-F3–R4-F13 as specified above), and **one new deferral** (R4-F14, recorded in `spec.md` §8 beside R2-F17). None dismissed as not-an-issue. R2-F16 and R2-F17 remain deferred, unchanged.

## Gate

**CHANGES REQUESTED** — all findings return to `implement`. Priority:

1. **R4-F1** — the only finding where production behaviour is at risk rather than test coverage.
2. **R4-F2** — AC-12 unsatisfiable on a degraded store, introduced by round 3's own fix.
3. **R4-F3, R4-F4** — AC-critical production paths executed by zero tests, both specified verbatim in round 3's own resolutions.
4. **R4-F9** — fix the flaky gate early; until it is fixed, "green" cannot close any other finding.
5. **R4-F5, R4-F6, R4-F7, R4-F8** — test-strength fixes that were written but cannot fail.
6. **R4-F10, R4-F11, R4-F12, R4-F13** — hermeticity, coordinator invariants, artifact drift.

Re-review the changed surface afterward — **round 5**, filed as `review-<date>-round5.md`.

Positive signal, stated plainly: this is the strongest fix pass of the four. The majority of round 3's findings are genuinely closed with tests that would fail on reversion, the three bugs round 3 found in round 2's commit were fixed *and* pinned, no new defect of the old shapes was introduced, and the artifact chain has now survived four full rounds intact. The pattern still to break is narrower than before but sharper: **R3-F3 was "fixed" by code whose own comment asserts a guarantee the call graph does not provide.** Round 3 proposed the check; round 4 makes it mandatory before the next fix commit is written — **for each fix, quote the exact assertion that fails without it, *and name the production call site that assertion runs through*.** A test that exercises a hand-ordered pair of model calls does not pin a wiring guarantee. Two further process notes: the deletion test is only trustworthy when *executed* (the one reviewer disagreement this round was settled by running it), and R4-F9 must land first, because a flaky gate silently converts every other "verified green" into a coin flip.

---

## Post-review addendum — what the fix pass changed about these findings

Recorded here rather than silently, because two findings did not survive contact with the code as
written.

**R4-F14 was not a latent risk — it was an active, shipped defect.** See its entry above. The
lesson generalises past this feature: *a spy that matches a protocol requirement more exactly than
the production adapter does will run real code while the adapter runs none, and every test stays
green.* Both the reviewer and this record judged the door unreachable by reading the conformer list;
only executing the real adapter revealed otherwise. Where a port has a default implementation, "the
real type implements it" is not evidence that the real implementation is the one being called.

**R4-F11's resolved fix was impossible, and the impossibility is the finding.** The agreed action
was to route `performTitleWrite` through `chainedThrowing`. Implemented, it deadlocked: the live
call site executes *inside* the `Task` that IS `pendingWrite`, so `chainedThrowing` captures that
same task as `previous` and awaits itself. Both chained-intent regression tests caught it
immediately. The write therefore stays off-chain — not as an oversight but because it cannot chain —
and `pendingWrite`'s enumerated list (which warns in its own text that it had been wrong twice
running) now reads "Three things" and names it with the measured reason. The one real cost, a ⌘Q
landing between the record write and the title write, is recorded on `performTitleWrite` itself.

**R4-F1 was fixed toward the resolved goal, not the resolved mechanism.** The agreed option was a
persisted `Date` cutoff, chosen on the premise that it makes the boundary read synchronous. That
premise does not hold: `FocusSession` carries no timestamp and `SessionStoring.loadHistory()`
returns `[FocusSession]`, so a `Date` cutoff cannot be *applied* without either changing the frozen
port (spec §3) or adding a `SessionEnrichmentStoring` method with a default no-op across ~10 doubles
— reintroducing exactly the R4-F14 shape. The goal behind the option, ordering by structure rather
than scheduling luck, is met instead by a happens-before edge: `AppComposition.makeLaunchRestoreTask`
establishes the boundary and calls `restore()` inside one `Task`.

**R4-F5 and R4-F8's suggested mechanism does not exist in this host.** Both resolutions called for
selecting or asserting via `accessibilityIdentifier`. Measured: a hosted `RecentTaskHistoryView`
yields three `SwiftUIAppKitButton`s whose `accessibilityIdentifier()`, `toolTip` and `title` are all
empty; `.help(_:)` does not bridge either; and a plain SwiftUI `Text` never appears as an
`NSTextField` even in a real window (only the four editable rhythm fields do). R4-F8 is instead made
sound by exercising *every* row, so no ordering permutation survives; R4-F5 by a content-sensitive
height floor (one caption line measures 17.0 pt; the filler views that defeated the old bare `>` are
~1 pt), with the residual stated in the test. The measurements are recorded in
`ViewTreeSearch.swift` so the next round does not re-derive them.

