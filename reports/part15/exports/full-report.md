# FocusBar — Technical Report — Part 15

> **Milestone:** Month 6 of the roadmap (`v1.0.0`), not released — listed under `[Unreleased]` in
> `CHANGELOG.md` · **Status:** REVIEWED, READY TO SHIP — PR #17 open, CI green, not merged (see §9)
> **Feature:** `app-chrome-settings` · **Size:** M · **Surface:** `desktop-app` — the settings
> window's new App section, the menu-bar item, the Dock
> **Head:** `de83495` — the feature's source as one committed step, taken from
> `sdd/app-chrome-settings` at `a425f77` onto `cb149ca` · **Feature range:** `HEAD^..HEAD`
> This single file **is** this part's report — narrative + the curated key source code inline. Parts
> are numbered per shipped feature/release, not keyed to calendar time — see
> `docs/conventions/part-reports.md`.

---

## 1. Executive summary

The settings window gains an **App** section with four controls:

1. **Open at login.** macOS opens FocusBar when the Engineer logs in. The setting always shows what
   macOS reports, including "waiting for your approval", which comes with a button to System
   Settings › General › Login Items.
2. **Show in the Dock and app switcher.** Off by default; it switches at once, without a relaunch.
   With it on, clicking the Dock icon or switching in with ⌘-Tab opens the settings window. A click
   on the menu-bar item or a notification does not, and the app's own launch never does.
3. **Menu bar shows.** Icon and time, time only, or icon only. VoiceOver reads the same in all three.
4. **Reset local data…** It removes every stored session, note, recent task name, the live
   snapshot and every setting, and turns open at login off. FocusBar is then back at its first
   launch, without a relaunch. A confirmation names each count and defaults to Cancel. The reset is
   refused while a session is in progress or the stored data is unreachable, and a failed removal
   changes nothing.

**49 files, +4823 / −93: +1833 / −61 in production code (21 files), +2990 / −32 in tests (28
files).** `FocusCore` is untouched. `FocusData` gains one port and one adapter. No schema change.

**How it's proven:**

- 18 acceptance criteria, each traced to code and a test (§3).
- The reset's 2 s budget is measured on the CI runner: **p95 1187.6 ms** on 10 000 sessions, 10 000
  notes and 500 task names (§6).
- Two clean-context review rounds: **PASS**. Round 1 found 9 issues (4 major), round 2 found 5
  more in the fixes (1 major). All 14 are fixed, and every fix but one is pinned by a test that
  fails with it reverted (§7).
- `make vet && make test` at `de83495`: exit 0. FocusCore 89, FocusData 88, app bundle 901 (900
  passed, 1 skipped). CI on PR #17 ran all 901 app tests and passed them all.

**What it does not prove:** none of it was seen in the running app. The Dock icon, a real login,
the approval path, VoiceOver, a notification click and Escape on the confirmation are all owed a
manual pass (§8).

---

## 2. Product goal & the problem

The roadmap's Month 6 is the `v1.0.0` milestone. This part is the app-chrome work that
`settings-presets` deferred in its spec §3:

- launch at login (roadmap F13/R18)
- the Dock icon (R9)
- the menu-bar format
- "Reset local data" (R19)

Three of the four are presentation preferences, and the fourth is the product's only destructive
action.

The constraint that shaped it: **the persistence design is the most-reviewed code in the app.**
`SessionPersistenceCoordinator` is the only path to the store, and the exit flush was hardened over
many review rounds. A reset cuts across all of it. It deletes every kind four adapters own, while
sessions, notes, settings commits, wakes and a quit can all be in flight. The committed approach:

- the removal is one transaction behind a port only the coordinator holds;
- a fixed order runs behind a session-start latch;
- the coordinator holds the writes that arrive during the reset, rather than refusing them;
- every live owner of state is re-seeded in place, not rebuilt.

The Month 6 slicing, and every decision taken under the owner's standing instruction to take the
recommended option, are the author's choices, not owner decisions. The spec, the SAD and the review
record mark them so.

---

## 3. Feature overview — acceptance criteria delivered

| AC | Outcome | Where |
|----|---------|-------|
| **AC-01** | Turning open at login on registers FocusBar; the setting shows on and survives a relaunch | `AppChromeSettingsModel.setOpenAtLogin`, `SystemLoginItem` |
| **AC-02** | "Waiting for your approval" is shown with its own text and an action to Login Items | `AppChromeSectionView` (`approvalNeededText`), `LoginItemState.approvalNeeded` |
| **AC-03** | A change macOS refuses shows macOS's state and says so | `AppChromeSettingsModel.setOpenAtLogin` (`loginItemMessage`) |
| **AC-04** | The state is re-read on every showing of the window and on a return to FocusBar while it is open | `settingsWindowController.onWillShow`, `AppComposition.refreshLoginItemOnBecomingActive` |
| **AC-05** | The Dock icon switches at once; the window stays in front; the choice is kept | `AppChromeSettingsModel.setDockIconVisible`, `ApplicationPresentation`, `SettingsWindowController.bringToFront` |
| **AC-06** | With the Dock icon on, a Dock click or a switch-in with no window open shows the settings window | `ActivationResponse.showsSettingsWindow`, `AppComposition.handleActivation` |
| **AC-06b** | A launch shows the Dock icon (if on) and nothing else | `AppDelegate.main()` applies the policy without activating; `ActivationFacts.isLaunchActivation` |
| **AC-07** | The chosen format is on the menu-bar item within 1 s | `MenuBarController.titleFormat`, `TitleFormatter.attributedTitle(for:format:)` |
| **AC-08** | Overtime is distinguishable without colour, and the announced value is the same in every format | `TitleFormatter.accessibilityValue(for:)` |
| **AC-09** | A confirmation names each count, then the reset removes everything and returns to a first launch | `LocalDataReset.confirm()`, `LocalDataStore`, `SystemResetAlerts` |
| **AC-10** | Cancelling, or closing the confirmation, removes nothing | `LocalDataResetPrompt.run()`, `SystemResetAlerts.cancelsOnEscape` |
| **AC-11** | Refused while a session is in progress, before any confirmation | `LocalDataReset.refusalNow()` |
| **AC-12** | No session can start from confirmation to the end of the reset | `SessionController.takeStartLatch()` |
| **AC-13** | A failed removal changes nothing, in the store or outside it | `LocalDataStore.removeAllLocalData()` (one save), `LocalDataReset.confirm()` order |
| **AC-14** | Refused when the stored data could not be opened this launch | `SessionPersistenceCoordinator.canReachStoredData` |
| **AC-15** | An open settings window shows the first-launch values when the reset finishes; edits made before it are discarded | `LocalDataReset.reseedFirstLaunchState()`, `localDataResetGeneration`, `drainSettingsCommits()` |
| **AC-16** | If macOS will not turn open at login off, the reset stands and the Engineer is told separately | `LocalDataReset.confirm()` (`.doneButOpenAtLoginStillOn`) |
| **AC-17** | Opening FocusBar again from Finder, Launchpad or Spotlight shows the settings window | `AppDelegate.applicationShouldHandleReopen` → `ActivationResponse` |

---

## 4. Architecture & key decisions

Six ADRs, each in one line of consequence:

- **ADR-0001:** the Dock and format choices live in the preferences domain, not the store. So
  `main()` can apply the Dock choice before the run loop and before the store opens. A launch never
  flashes the wrong presentation, and the choices work when the store is unreachable.
- **ADR-0002:** the reset removes every kind of the current schema in one `ModelContext` save,
  through a new `LocalDataResetting` port that only the coordinator holds. "All-or-nothing" is
  SQLite's transaction, not code. The kinds are read from the schema, so a later kind is removed
  without the adapter changing.
- **ADR-0003:** a fixed order runs behind a session-start latch: the store, then the preferences,
  the re-seed, the return to idle, and open at login last. While it runs, the coordinator holds the
  writes that arrive. It replays them if the removal fails and discards them if it succeeds. Pause,
  Resume and Stop keep working; only starts are refused.
- **ADR-0004:** every live owner of state is re-seeded in place, so an open settings window shows
  the defaults the moment the reset ends. The alternative was rebuilding the launch, which would
  have rebuilt the hardened settings-window and exit-flush wiring.
- **ADR-0005:** open at login is read from macOS on every showing. FocusBar never remembers it, so
  a change made in System Settings cannot be shown stale.
- **ADR-0006:** the bundle stays an agent (`LSUIElement`), and the activation policy is switched at
  runtime. The cost is a reopen / switch-in rule that must tell a switch-in from FocusBar's own
  clicks and its own launch.

**Boundaries held:**

- `Packages/FocusCore` is untouched: `git diff cb149ca de83495 --stat -- Packages/FocusCore` is
  empty. The latch is on `SessionController`, which commands the engine; it is not in the engine.
- No store access bypasses `SessionPersistenceCoordinator`. `LocalDataStore` is constructed in
  `AppComposition.makeStores` and handed only to the coordinator. The reset reaches the store only
  through `coordinator.removeAllLocalData()`.

```
 Settings window ─ App section ──▶ LocalDataResetPrompt ──▶ LocalDataReset.confirm()
                                                              │ 1 latch (SessionController)
                                                              │ 2 hold  (coordinator)
                                                              ▼
                     SessionPersistenceCoordinator.removeAllLocalData()
                       drain: session + wake chains, enrichment writes, settings commits
                       ──▶ LocalDataResetting (FocusData) ── one save ──▶ store
                                                              │ 3 preferences cleared
                                                              │ 4 re-seed in place (ADR-0004)
                                                              │ 5 engine idle, write suppressed
                                                              │ 6 endLocalDataReset: discard held,
                                                              │   resume a waiting ⌘Q
                                                              ▼ 7 open at login off (last)
```

---

## 5. Code — curated key sources

> **Coverage — read this before assuming you're seeing everything.** **1008 embedded lines**,
> counted inside the fenced code blocks below. The patch changes **4916 lines** (+4823 / −93).
> **1894** of them are production code (+1833 / −61), the rest tests. The embedded lines include
> unchanged code around the changes and four tests, so the figure is not the share of the diff
> shown.
>
> Every new production module is shown in full or by its key symbols: the `FocusData` port and
> adapter, `LocalDataReset`, the App section's view, the alerts, the activation rule, the login item
> and the presentation adapter. The one change near a frozen component — the session-start latch on
> `SessionController` — is shown in full.
>
> **Not shown:**
> - `AppChromePreferences` (the preferences keys and their store);
> - `TitleFormatter`'s three formats;
> - `MenuBarController`'s format and own-click mark;
> - the `NotePromptModel`, `SettingsController` and `WorklogSettingsModel` re-seed methods;
> - most of the composition's plumbing;
> - the test doubles.
>
> **The complete diff is archived** at [`../diffs/code.diff`](../diffs/code.diff), mapped in
> [`../15-patch.md`](../15-patch.md).

### 5.1 The new `FocusData` port and adapter — one save, read from the schema

The whole of both files. The `stageDeletion` doc records a platform finding: the documented per-type
delete wrote at once, which would have made the reset all-or-nothing only per kind.

```swift
import Foundation

/// What the reset confirmation names (app-chrome-settings spec AC-09): how many recorded sessions,
/// notes and recent task names a reset would remove. Numbers only — the confirmation never shows a
/// task name or a note (SAD §8, privacy).
public struct LocalDataCounts: Equatable, Sendable {
    public let sessions: Int
    public let notes: Int
    public let recentTaskNames: Int

    public init(sessions: Int, notes: Int, recentTaskNames: Int) {
        self.sessions = sessions
        self.notes = notes
        self.recentTaskNames = recentTaskNames
    }
}

/// The reset port (app-chrome-settings ADR-0002). Declared here rather than in `FocusCore` because
/// the engine never consults it (`session-flow` ADR-0002's rule), and given no default
/// implementations so that a conformer missing a method is a compile error.
///
/// **Only `SessionPersistenceCoordinator` may hold a conformer.** `removeAllLocalData()` deletes
/// rows of every kind the other four adapters own; called from anywhere else it would run outside
/// the coordinator's latch and drain (ADR-0003), and a write in flight could land after it.
public protocol LocalDataResetting: Sendable {
    /// The counts the confirmation shows. Read-only.
    func localDataCounts() async throws -> LocalDataCounts

    /// Removes every row of every kind of the current schema, all-or-nothing: either the call
    /// returns and nothing is left, or it throws and nothing was removed.
    func removeAllLocalData() async throws
}

import Foundation
import SwiftData

/// The reset adapter over the shared `ModelContainer` (app-chrome-settings ADR-0002). Actor-isolated
/// like the other four stores, and the only one that touches kinds another adapter owns — which is
/// why only the coordinator holds it (see `LocalDataResetting`).
public actor LocalDataStore: LocalDataResetting {
    private let container: ModelContainer
    /// Test seam: stage every deletion, then throw instead of saving. It is how
    /// `LocalDataStoreTests.failedSaveRemovesNothing` proves the deletions are staged in the
    /// context and reach the file only through the single save — the property ADR-0002 rests on.
    private let failBeforeSave: Bool

    public init(container: ModelContainer) {
        self.init(container: container, failBeforeSave: false)
    }

    init(container: ModelContainer, failBeforeSave: Bool) {
        self.container = container
        self.failBeforeSave = failBeforeSave
    }

    /// The kinds a reset removes: the current schema's own list, never a hand-written one, so a
    /// kind added by a later schema stage is removed without this file changing — and the
    /// completeness test, which enumerates the same list, proves it.
    static var currentModels: [any PersistentModel.Type] {
        SessionSchemaMigrationPlan.schemas.last!.models
    }

    public func localDataCounts() async throws -> LocalDataCounts {
        let context = ModelContext(container)
        return LocalDataCounts(
            sessions: try context.fetchCount(FetchDescriptor<StoredFocusSession>()),
            notes: try context.fetchCount(FetchDescriptor<StoredSessionNote>()),
            recentTaskNames: try context.fetchCount(FetchDescriptor<StoredRecentTask>())
        )
    }

    public func removeAllLocalData() async throws {
        let context = ModelContext(container)
        // Never saved behind our back: the one save below is the only write.
        context.autosaveEnabled = false
        for type in Self.currentModels {
            try Self.stageDeletion(of: type, in: context)
        }
        if failBeforeSave {
            // No rollback: the context is simply abandoned unsaved, which is exactly what a throwing
            // `save()` leaves behind. A rollback here could mask nothing — an immediate delete would
            // already be on disk — but it would make the test's claim less direct.
            throw InducedSaveFailure()
        }
        // ONE save, so SQLite commits every kind's deletion or none of them (spec AC-13).
        try context.save()
    }

    /// Opens the existential, fetches every row of the kind and deletes each one in `context`, so the
    /// deletion is staged in memory and reaches the file only through the caller's single save.
    ///
    /// **Not `context.delete(model:)`.** The platform documents that per-type delete as applied
    /// "during the next save operation", but on this platform it wrote to the file at once:
    /// `LocalDataStoreTests.failedSaveRemovesNothing` found every kind empty after a removal whose
    /// save never ran (2026-12-19). A reset built on it would be all-or-nothing only per kind, and
    /// a failure between two kinds would leave a partial reset — exactly what spec AC-13 forbids.
    /// Fetching and deleting row by row costs time instead; spec §6's ≤ 2 s on 20 500 rows is
    /// measured by `LocalDataRemovalBenchmarkTests`.
    private static func stageDeletion<T: PersistentModel>(of type: T.Type, in context: ModelContext) throws {
        for row in try context.fetch(FetchDescriptor<T>()) {
            context.delete(row)
        }
    }

    struct InducedSaveFailure: Error {}
}
```

### 5.2 The reset's order — `LocalDataReset`

`confirm()` is ADR-0003 in code. Everything up to the latch and the hold runs on the main actor with
no `await` between them, so the "no session in progress" check holds at the moment of confirming.

```swift
/// Checks whether a reset may be offered and, if so, reads the counts the confirmation names.
/// Refused before any confirmation is shown (spec AC-11, AC-14).
func request() async -> RequestOutcome {
    if let refusal = refusalNow() { return .refused(refusal) }
    do {
        return .confirm(try await coordinator.localDataCounts())
    } catch {
        return .refused(.countsUnreadable)
    }
}

/// Runs the reset in ADR-0003's order. Everything up to taking the latch and starting the hold
/// happens on the main actor with no `await` in between, so the "no session in progress" check
/// is judged at the moment of confirming and nothing can start after it (spec AC-12).
func confirm() async -> ConfirmOutcome {
    if let refusal = refusalNow() { return .refused(refusal) }
    guard let latch = controller.takeStartLatch() else { return .refused(.resetInProgress) }
    coordinator.beginLocalDataReset()
    isResetting = true
    defer { isResetting = false }

    do {
        try await coordinator.removeAllLocalData()
    } catch {
        // The store is as it was, so what was held belongs in it. Preferences and open at
        // login were not touched — they change only once the data is gone (spec AC-13).
        await coordinator.endLocalDataReset(removed: false)
        controller.releaseStartLatch(latch)
        return .failed
    }

    preferences.clearFocusBarPreferences()
    await reseedFirstLaunchState()
    // From rest this also clears the position in the cycle (spec AC-11). Its snapshot write is
    // suppressed: the hold is still on, and the emptied store already reads as idle.
    controller.cancel()
    await coordinator.endLocalDataReset(removed: true)
    controller.releaseStartLatch(latch)

    // Last, and outside the store's outcome: a refusal here does not undo the reset (AC-16).
    let appChrome = owners.appChrome
    appChrome.refreshLoginItem()
    if appChrome.loginItemState != .off { appChrome.setOpenAtLogin(false) }
    return appChrome.loginItemState == .off ? .done : .doneButOpenAtLoginStillOn
}

private func refusalNow() -> Refusal? {
    if isResetting || controller.isStartLatched { return .resetInProgress }
    if Self.isSessionInProgress(controller.state) { return .sessionInProgress }
    if !coordinator.canReachStoredData { return .storedDataUnreachable }
    if !coordinator.hasFinishedLaunchRestore { return .restoreUnfinished }
    return nil
}

/// ADR-0004's list, in the order a launch builds the same state.
private func reseedFirstLaunchState() async {
    let settings = SessionPersistenceCoordinator.firstLaunchSettings
    coordinator.resetToFirstLaunch()
    controller.applyCommittedSettings(settings)
    owners.settingsController.resetToFirstLaunch(to: settings)
    owners.settingsForm.resyncFromController()
    owners.appChrome.resetToFirstLaunch()
    await owners.sound.resetToFirstLaunch()
    await owners.worklog.resetToFirstLaunch()
    await owners.notePrompt.resetToFirstLaunch()
}
```

### 5.3 The coordinator's hold — writes that arrive during the reset

Held writes are continuations, replayed in arrival order if the removal fails and resumed as
"discarded" if it succeeds. `removeAllLocalData()` drains everything already in flight first.

```swift
/// Where the coordinator stands in a reset. `.holding` from `beginLocalDataReset()` until
/// `endLocalDataReset` decides; `.replaying` while a failed reset's held writes are written back,
/// so a write arriving during the replay queues behind them instead of overtaking an older one
/// (two mute toggles held in order must land in that order).
enum LocalDataResetHold: Equatable { case none, holding, replaying }

/// A write that arrived while the reset held this coordinator, waiting to be replayed (the
/// removal failed, so the store is as it was and the write still belongs in it) or discarded
/// (the removal succeeded, and the write would put back data the Engineer asked to remove —
/// a note on a session that no longer exists, a settings commit of values the reset replaced).
private struct HeldWrite {
    let replay: @MainActor () async -> Void
    let discard: @MainActor () -> Void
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
```

### 5.4 A discarded write answers success — the generation check

This is review round 1's first finding, and round 2's third. A held write that the reset discards
answers success, so a caller that acted on the answer afterwards undid the reset in memory. The
settings commit put the replaced rhythm back on the engine. The mute and worklog toggles showed
values the store no longer held. A commit already running when the reset began was neither held nor
drained.

```swift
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

/// The settings window's commit: the write through the coordinator, then the rhythm on the
/// engine. A commit the local-data reset held and discarded answers `true` like a landed one;
/// applying it would put the edits the reset replaced back on the engine, and the next session
/// would run on them while the window shows the defaults (review 2026-12-19, finding 1; spec
/// AC-15) — so the rhythm is applied only if no reset removed the data meanwhile
/// (`SessionPersistenceCoordinator.localDataResetGeneration`). A commit already running when a
/// reset begins is not held but waited for: the removal drains it first, so its row is removed
/// with the rest and its rhythm is replaced by the re-seed (`drainSettingsCommits()`). A static function so the reset's
/// own tests wire the same closure production does.
@MainActor
static func settingsCommit(
    coordinator: SessionPersistenceCoordinator, controller: SessionController
) -> (AppSettings) async -> Bool {
    { [weak coordinator, weak controller] settings in
        let generation = coordinator?.localDataResetGeneration
        let succeeded = await coordinator?.commitSettings(settings) ?? true
        guard coordinator?.localDataResetGeneration == generation else { return succeeded }
        controller?.applyCommittedSettings(settings)
        return succeeded
    }
}

/// AC-11: round-trips through `SessionEnrichmentStoring`, via the coordinator (F7). Only assigns
/// the displayed `soundMuted` on a SUCCESSFUL write (review session-flow F9): assigning unconditionally, as this used to, showed "muted" in Settings —
/// and kept `SoundPlayer` re-reading a store that still held the OLD value — even when the write
/// had failed, falsely confirming AC-11's "silences it for every future completion".
///
/// Nor when a local-data reset held the write and discarded it (review 2026-12-19, finding 1):
/// that answers success too, after the reset's re-seed has already shown the first-launch
/// value, and assigning then would show "muted" over a store that holds no mute choice.
func setSoundMuted(_ muted: Bool) async {
    let generation = coordinator.localDataResetGeneration
    guard await coordinator.saveSoundMuted(muted),
          coordinator.localDataResetGeneration == generation else { return }
    soundMuted = muted
}
```

### 5.5 Quitting during a reset

This is review round 1's second finding. Before it, a ⌘Q could write the removed session back into
the emptied store, or end the process between the deletion and the re-seed.

```swift
/// Returns once no reset holds this coordinator — at once if none does. For the quit path
/// (`AppComposition.terminate`): a ⌘Q while the store is being emptied must neither cut the
/// removal off nor write the live snapshot into the store between the removal and the reset's
/// own return to idle (review 2026-12-19, finding 2). Resumed by `endLocalDataReset` on both
/// outcomes, after every held write has been replayed or discarded.
func awaitLocalDataResetEnd() async {
    guard localDataResetHold != .none else { return }
    await withCheckedContinuation { localDataResetEndWaiters.append($0) }
}

// In flushBeforeExit(), at the top of its write loop:
// While a local-data reset holds this coordinator, the store is being emptied or has
// just been: a snapshot written now would put the session the Engineer asked to remove
// back into it (review 2026-12-19, finding 2). `AppComposition.terminate` waits for the
// reset to end before calling this, so this is reached only when that wait timed out —
// and then writing nothing is the lesser loss: if the removal goes on to fail, the
// store still holds the snapshot from before the hold, missing only what changed
// during it. Checked on every pass, since each write below is an `await`.
if localDataResetHold == .holding { return }

/// Durability at exit (sad.md §5/§8, spec §6): block termination until the final snapshot is
/// durable, and never let a ⌘Q race ahead of an in-flight launch restore.
///
/// Extracted from `AppDelegate.applicationShouldTerminate` because nothing could reach it
/// there — no test constructs `AppDelegate`, so replacing `.terminateLater` with
/// `.terminateNow`, or deleting the reply call, left the whole gate green while silently
/// dropping the final snapshot or hanging every quit forever (review 2026-08-05 round 4, F47).
///
/// `restored` is `wirePersistence`'s launch-restore handle, awaited FIRST (bounded by
/// `restoreTimeout`, F56): `flushBeforeExit()` drains both write chains, but NEITHER is
/// populated for the whole of `restore()`'s disk read — so a ⌘Q landing during that read found
/// nothing to wait for and flushed the engine's still-idle state over whatever `restore()` was
/// about to apply. (Said "only drains `pendingWrite`" until round 10's F111; that has been
/// untrue since round 8 taught the drain to await `pendingWake` too — round 9's F104 corrected
/// the same claim one function above this one and missed this copy. The F45 argument the
/// sentence supports is unaffected; only its premise was stale.)
/// (F45's guard 1 — genuinely load-bearing, confirmed by mutation in
/// `CompositionPersistenceTests`, not merely defence-in-depth as an earlier round claimed,
/// round 5 F55; the coordinator's own `hasCompletedRestore` check is guard 2). The flush itself
/// is then bounded by `flushTimeout` (F68) — wrapped as its own `Task` so `awaitWithTimeout` can
/// race it exactly as it races `restored`.
///
/// Between the two, a local-data reset in progress is awaited to its end
/// (`SessionPersistenceCoordinator.awaitLocalDataResetEnd()`, review 2026-12-19, finding 2),
/// bounded by `restoreTimeout` too.
@MainActor
static func terminate(
    coordinator: SessionPersistenceCoordinator?,
    awaiting restored: Task<Void, Never>?,
    awaitingSettingsCommit settingsCommit: Task<Void, Never>? = nil,
    restoreTimeout: Duration = terminateRestoreTimeout,
    flushTimeout: Duration = terminateFlushTimeout,
    reply: @escaping @MainActor (Bool) -> Void
) -> NSApplication.TerminateReply {
    guard let coordinator else { return .terminateNow }
    Task { @MainActor in
        await awaitWithTimeout(restored, timeout: restoreTimeout)
        // A local-data reset in progress finishes first (review 2026-12-19, finding 2): cut off
        // mid-way, the flush below could write the removed session back into the emptied store.
        // Bounded by the restore timeout for the same reason as the line above; if it trips,
        // `flushBeforeExit()` writes nothing while the reset still holds.
        let resetEnd = Task { @MainActor in await coordinator.awaitLocalDataResetEnd() }
        await awaitWithTimeout(resetEnd, timeout: restoreTimeout)
        // The settings window's close-commit (F12) races the same way the launch restore does
        // (F45/F56 above) — bounded by the same restore timeout rather than a third constant,
        // since it is the same class of "a stuck volume must not hang quit forever" bound.
        await awaitWithTimeout(settingsCommit, timeout: restoreTimeout)
        let flush = Task { @MainActor in await coordinator.flushBeforeExit() }
        await awaitWithTimeout(flush, timeout: flushTimeout)
        reply(true)
    }
    return .terminateLater
}
```

### 5.6 The session-start latch — the one change beside the frozen engine

```swift
/// Proof of holding the session-start latch. Only `takeStartLatch()` makes one, and only the
/// token that took the latch releases it, so a stale token — one from a reset that already
/// finished — cannot release a later reset's latch.
struct StartLatchToken: Equatable {
    fileprivate let id = UUID()
}

/// Takes the latch, or returns `nil` if it is already held. While it is held, every command
/// that starts a segment — `start(focusDuration:title:)`, `startNext()` and `perform(.startNext)`,
/// the routes the popover and notification actions use — is refused without touching the
/// engine. Nothing else is: Pause, Resume and Stop keep working (ADR-0003 rejects a maintenance
/// mode that would refuse them).
///
/// The reset takes it on the main actor at confirmation, before its first `await`, and holds it
/// until its last step, so no session can begin between the "no session in progress" check and
/// the store being emptied (spec AC-12). The engine itself is untouched: FocusCore is frozen,
/// and the latch is a property of who may command it, not of the timer.
func takeStartLatch() -> StartLatchToken? {
    guard startLatch == nil else { return nil }
    let token = StartLatchToken()
    startLatch = token
    return token
}

/// Releases the latch if `token` is the one that holds it; any other token does nothing.
func releaseStartLatch(_ token: StartLatchToken) {
    guard startLatch == token else { return }
    startLatch = nil
}
```

### 5.7 The reopen / switch-in rule and the launch's own activation

`ActivationResponse` is pure, so every combination of facts is a unit test. `isLaunchActivation`
came from review round 1, finding 3. Its stamp moved to the end of `applicationDidFinishLaunching`
in round 2 (R2-1), because the synchronous store open could use up the window first.

```swift
/// What `ActivationResponse` needs to know at the moment of the event.
struct ActivationFacts: Equatable, Sendable, CustomStringConvertible {
    var presentation: AppPresentation
    /// Any FocusBar window on screen — the settings window, an alert.
    var hasVisibleWindow: Bool
    /// The launch wiring has built the settings window (`AppComposition.LaunchTail`); before it,
    /// there is nothing to show (SAD §11).
    var launchFinished: Bool
    /// The menu-bar controller marked this activation as its own: with the Dock icon shown, a click
    /// on the menu-bar item also activates the app, and must open the popover alone (ADR-0006,
    /// Negative). A click on one of FocusBar's notifications sets the same mark (T12,
    /// `MenuBarController.markOwnActivation()`); the name predates it.
    var activationFromMenuBarClick: Bool
    /// The activation came with FocusBar's own start — opened from Finder, Launchpad or Spotlight
    /// while not running, which activates the app as it launches. Spec AC-06b: a start opens no
    /// window, with the Dock icon on or off. Without this fact the start's activation read as a
    /// switch-in once the launch wiring had finished, and opened the settings window (review
    /// 2026-12-19, finding 3). Decided by `AppComposition.isLaunchActivation`.
    var isLaunchActivation: Bool

    var description: String {
        "\(presentation) visible:\(hasVisibleWindow) finished:\(launchFinished) menuBarClick:\(activationFromMenuBarClick) launch:\(isLaunchActivation)"
    }
}

/// The reopen / switch-in rule of ADR-0006, pure so every combination is a unit test.
enum ActivationResponse {

    /// Whether `event` brings the settings window forward.
    ///
    /// - A reopen always does once launch has finished, in either presentation: it is an explicit
    ///   request to see FocusBar, and FocusBar's one window is the settings window.
    /// - Becoming active does only when it can be a switch-in — the app switcher lists FocusBar only
    ///   while the Dock icon is shown, so with the agent presentation an activation came from
    ///   something else and opens nothing — and only when no FocusBar window is already visible and
    ///   the activation was not the Engineer's own click on the menu-bar item or on a notification,
    ///   nor FocusBar's own start (AC-06b).
    static func showsSettingsWindow(for event: ActivationEvent, _ facts: ActivationFacts) -> Bool {
        guard facts.launchFinished else { return false }
        switch event {
        case .reopen:
            return true
        case .becameActive:
            return facts.presentation == .regular
                && !facts.hasVisibleWindow
                && !facts.activationFromMenuBarClick
                && !facts.isLaunchActivation
        }
    }
}

/// How long after `applicationDidFinishLaunching` returns a became-active event counts as the
/// launch's own activation (`ActivationFacts.isLaunchActivation`, spec AC-06b). Measured from
/// the return, not the call: the store opens synchronously inside it, and the launch's
/// activation is delivered only after it (`AppDelegate.launchedAt`). Opening FocusBar from
/// Finder activates it as it starts; an Engineer switching to it with the app switcher within
/// this long of the launch finishing is the case given up. The author's choice under the owner's standing
/// instruction, not an owner decision; unmeasured against a real Finder launch — the test host
/// cannot launch the app (review 2026-12-19, finding 3).
static let launchActivationWindow: Duration = .seconds(2)

/// Whether a became-active event at `now` is the launch's own activation: before launch has
/// been recorded at all, or within `launchActivationWindow` of it. Sampled when the event
/// arrives, not after `activationSettleDelay`.
static func isLaunchActivation(now: ContinuousClock.Instant, launchedAt: ContinuousClock.Instant?) -> Bool {
    guard let launchedAt else { return true }
    return now - launchedAt < launchActivationWindow
}

/// Returning to FocusBar re-reads open at login only while the settings window is on screen
/// (spec AC-04: "returns to FocusBar from another app while the window is open"), and not when
/// the activation is FocusBar's own click on the menu-bar item or a notification. Unconditional,
/// it queried the login service on every activation — and with the Dock icon shown a click on
/// the menu-bar item activates the app, so opening the popover gained a query spec §6 budgets
/// at zero (review 2026-12-19, finding 4). The window check alone left that query whenever the
/// window was open behind another app (round 2, R2-4): the click mark is read here without
/// being spent, since `handleActivation` consumes it afterwards. Such a click does not bring
/// the window forward, and a window brought forward later re-reads in `onWillShow`.
@MainActor
static func refreshLoginItemOnBecomingActive(
    _ model: AppChromeSettingsModel?, settingsWindowController: SettingsWindowController?,
    menuBar: MenuBarController?
) {
    guard settingsWindowController?.window?.isVisible == true,
          menuBar?.hasRecentOwnClickMark != true else { return }
    model?.refreshLoginItem()
}

func applicationDidFinishLaunching(_ notification: Notification) {
    // Recorded on the way out, after the synchronous store open below, which can hold the main
    // thread for up to `storeOpenTimeout`. The launch's own activation is delivered only once
    // this method returns, so stamping on the way in let a slow open — a migration, a busy disk
    // — use up the whole launch window first (review 2026-12-19 round 2, R2-1).
    defer { launchedAt = .now }
    // … the launch body, unchanged …
}

/// A switch-in with the app switcher — or any other activation, which the rule tells apart
/// (app-chrome-settings AC-06, ADR-0006).
func applicationDidBecomeActive(_ notification: Notification) {
    // Spec AC-04: returning to FocusBar re-reads open at login, so an open window never shows a
    // state changed meanwhile in System Settings — only while that window is open.
    AppComposition.refreshLoginItemOnBecomingActive(
        launchTail?.appChromeModel, settingsWindowController: launchTail?.settingsWindowController,
        menuBar: menuBar)
    // The settings-window decision waits one short beat: a click on a FocusBar notification
    // activates the app, and its response — which marks that activation as FocusBar's own —
    // is not ordered before this callback (see `AppComposition.activationSettleDelay`).
    let isLaunchActivation = AppComposition.isLaunchActivation(now: .now, launchedAt: launchedAt)
    Task { @MainActor [weak self] in
        try? await Task.sleep(for: AppComposition.activationSettleDelay)
        self?.respondToActivation(.becameActive, isLaunchActivation: isLaunchActivation)
    }
}
```

### 5.8 The user-facing surface — the App section

The whole view, with its copy.

```swift
import SwiftUI

/// The models the settings window's "App" section needs, passed as one value so the section is
/// either wholly present or wholly absent.
struct AppChromeSection {
    let model: AppChromeSettingsModel
    let resetPrompt: LocalDataResetPrompt
}

/// The "App" settings section (SAD §4, UI architecture): open at login, the Dock icon, what the
/// menu bar shows, and — set apart below a divider — "Reset local data…". Reuses the settings
/// form's `Toggle`, caption and subheadline conventions (`WorklogSectionView`); no new component.
/// Every action goes through `AppChromeSettingsModel` or `LocalDataResetPrompt`, which is where it
/// is tested: on this host a hosted checkbox is not a control a test can click
/// (`HostedToggleBridging`).
struct AppChromeSectionView: View {
    let section: AppChromeSection

    static let heading = "App"
    static let openAtLoginLabel = "Open at login"
    static let approvalNeededText =
        "macOS is waiting for your approval before it opens FocusBar at login. "
            + "Approve it in System Settings › General › Login Items."
    static let openLoginItemsLabel = "Open Login Items Settings…"
    static let dockIconLabel = "Show in the Dock and app switcher"
    static let formatLabel = "Menu bar shows"
    static let resetButtonLabel = "Reset local data…"

    static func title(for format: MenuBarTitleFormat) -> String {
        switch format {
        case .iconAndTime: return "Icon and time"
        case .timeOnly: return "Time only"
        case .iconOnly: return "Icon only"
        }
    }

    /// What a narrower format gives up, said where the Engineer chooses (spec AC-07).
    static func description(for format: MenuBarTitleFormat) -> String? {
        switch format {
        case .iconAndTime: return nil
        case .timeOnly: return "Hides which phase is running."
        case .iconOnly: return "Hides the time."
        }
    }

    private var model: AppChromeSettingsModel { section.model }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Self.heading)
                .font(.subheadline)

            Toggle(Self.openAtLoginLabel, isOn: openAtLoginBinding)
            if showsApprovalNeeded {
                Text(Self.approvalNeededText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(Self.openLoginItemsLabel) { model.openLoginItemsSettings() }
                    .buttonStyle(.borderless)
            }
            if let message = model.loginItemMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Toggle(Self.dockIconLabel, isOn: dockIconBinding)

            Picker(Self.formatLabel, selection: formatBinding) {
                ForEach(MenuBarTitleFormat.allCases, id: \.self) { format in
                    Text(Self.title(for: format)).tag(format)
                }
            }
            if let description = formatDescription {
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()
            Button(Self.resetButtonLabel) { Task { await section.resetPrompt.run() } }
                .buttonStyle(.borderless)
                .disabled(isResetDisabled)
        }
    }

    // Not `private`, for the reason `WorklogSectionView.overtimeBinding` gives: a test drives what
    // `body` hands each control, since the hosted controls themselves cannot be clicked here.

    /// On only when macOS reports on; approval needed is shown as not on, with its own text
    /// (spec AC-02).
    var openAtLoginBinding: Binding<Bool> {
        Binding(get: { model.loginItemState == .on }, set: { model.setOpenAtLogin($0) })
    }

    var showsApprovalNeeded: Bool { model.loginItemState == .approvalNeeded }

    var dockIconBinding: Binding<Bool> {
        Binding(get: { model.dockIconVisible }, set: { model.setDockIconVisible($0) })
    }

    var formatBinding: Binding<MenuBarTitleFormat> {
        Binding(get: { model.format }, set: { model.setFormat($0) })
    }

    var formatDescription: String? { Self.description(for: model.format) }

    var isResetDisabled: Bool { section.resetPrompt.isBusy }
}
```

### 5.9 The reset's words and the confirmation's keys

Cancel is the default button and takes Return; Reset has no key. `NSAlert` gives a button titled
"Cancel" the Escape key even when it is added first, so Return is set explicitly. That left Escape
unbound, and a key monitor scoped to the confirmation's own window gives it back (review findings 5
and R2-2).

```swift
/// The confirmation's text (spec AC-09): each count, even when zero, every setting, and that it
/// cannot be undone. The alert itself makes Cancel the default button (T12).
static func confirmationMessage(for counts: LocalDataCounts) -> String {
    "This removes \(counted(counts.sessions, "recorded session")), "
        + "\(counted(counts.notes, "note")) and \(counted(counts.recentTaskNames, "recent task name")), "
        + "and returns every setting to its default. FocusBar returns to its first launch. "
        + "This cannot be undone."
}

static func message(for refusal: Refusal) -> String {
    switch refusal {
    case .sessionInProgress:
        return "Local data can't be reset while a session is in progress. Stop the session first."
    case .storedDataUnreachable:
        return "FocusBar can't reach its stored data in this launch, so it can't remove it. "
            + "Quitting and opening FocusBar again may let it."
    case .restoreUnfinished:
        return "FocusBar is still opening its stored data. Try again in a moment."
    case .countsUnreadable:
        return "FocusBar couldn't read its stored data, so it can't reset it now. Your data is unchanged."
    case .resetInProgress:
        return "A reset is already running."
    }
}

/// Cancel is the default button and takes Return; Reset gets no key equivalent, so no key alone
/// confirms (spec AC-09). Cancel's Return is set explicitly: `NSAlert` gives a button titled
/// "Cancel" Escape even when it is added first (measured by
/// `AppChromeSectionTests.confirmationAlertDefaultsToCancel` before this line existed), which
/// left Return with no button at all. A button holds one key equivalent, so Cancel giving up
/// Escape for Return left Escape doing nothing (review 2026-12-19, finding 5); `show` restores it
/// with a key monitor while the confirmation is up (`cancelsOnEscape`). Built here, separately
/// from showing it, so a test can read the buttons without running a modal.
static func makeConfirmationAlert(counts: LocalDataCounts) -> NSAlert {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = confirmTitle
    alert.informativeText = LocalDataReset.confirmationMessage(for: counts)
    let cancel = alert.addButton(withTitle: cancelButtonTitle)
    cancel.keyEquivalent = "\r"
    let reset = alert.addButton(withTitle: resetButtonTitle)
    reset.keyEquivalent = ""
    reset.hasDestructiveAction = true
    return alert
}

/// Shows the confirmation (spec AC-09) and answers `true` only if the Engineer chose Reset.
func confirmReset(counts: LocalDataCounts) async -> Bool
/// Shows an outcome or a refusal.
func inform(title: String, message: String) async
}

/// The Escape half of the confirmation's keys: a plain Escape press in the confirmation's own
/// window cancels — consumed, so it reaches nothing else — and every other event passes through
/// untouched. The window check is needed: shown as a sheet, the confirmation is modal for the
/// settings window only, so the popover can open and take key meanwhile, and an Escape meant
/// for it — or for the focus picker's field — would otherwise cancel a confirmation the Engineer
/// cannot see (review 2026-12-19 round 2, R2-2). Static and pure so a test can drive it with
/// synthesized events; whether a local monitor sees a real Escape inside the alert's modal
/// session is unverified on the real app (the test host cannot press a key into a modal).
static func cancelsOnEscape(_ event: NSEvent, in alertWindow: NSWindow?, cancel: () -> Void) -> NSEvent? {
    let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
    guard event.type == .keyDown, event.keyCode == escapeKeyCode, modifiers.isEmpty,
          let alertWindow, alertWindow.windowNumber > 0, event.windowNumber == alertWindow.windowNumber
    else { return event }
    cancel()
    return nil
}
```

### 5.10 The model, the login item and the presentation adapter

```swift
/// Asks macOS to turn open at login on or off, then shows what macOS reports — whether or not it
/// accepted. A refusal adds the message and changes nothing else (spec AC-03).
func setOpenAtLogin(_ on: Bool) {
    var refused = false
    do {
        if on { try loginItem.register() } else { try loginItem.unregister() }
    } catch {
        refused = true
    }
    refreshLoginItem()
    if refused {
        loginItemMessage = on ? Self.registerRefusedMessage : Self.unregisterRefusedMessage
    }
}

/// Remembers the choice, applies the presentation — in effect before this returns — and
/// announces it (spec AC-05). A running session is not touched.
func setDockIconVisible(_ visible: Bool) {
    preferences.showsDockIcon = visible
    dockIconVisible = visible
    presentation.apply(AppPresentation(showsDockIcon: visible))
    onDockIconChange?()
}

/// The reset's re-seed for this model (ADR-0004), called after the preferences were cleared:
/// reloads the two choices — now their defaults — and re-applies them, so the Dock icon goes and
/// the menu bar returns to icon and time at once. Open at login is not touched here: the reset
/// turns it off as its last step and refreshes this model then (ADR-0003).
///
/// When the Dock icon was shown, its removal is announced like the Engineer's own switch: the
/// reset is confirmed from the settings window, and the policy change can hand focus to another
/// app, leaving the window — and the reset's outcome alert on it — behind (review 2026-12-19,
/// finding 6). Not announced when nothing changed, so a reset with the icon already off does not
/// pull the window forward.
func resetToFirstLaunch() {
    let wasVisible = dockIconVisible
    format = preferences.menuBarTitleFormat
    dockIconVisible = preferences.showsDockIcon
    presentation.apply(AppPresentation(showsDockIcon: dockIconVisible))
    onFormatChange?(format)
    if wasVisible != dockIconVisible { onDockIconChange?() }
}

/// The production adapter over `SMAppService.mainApp`.
///
/// Never constructed in the test host: `AppDelegate.applicationDidFinishLaunching` returns before
/// the launch wiring that builds it when the host runs the unit-test bundle, and tests inject a
/// double instead. The assertion makes a construction there crash the host — which
/// `scripts/check-test-run.sh` reports as a test-host restart — rather than quietly register the
/// test host as a login item of the developer's account.
final class SystemLoginItem: LoginItemControlling {
    private let service = SMAppService.mainApp

    init() {
        assert(ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
               "SystemLoginItem must not be constructed in the unit-test host; inject a double")
    }

    func state() -> LoginItemState {
        LoginItemState(systemStatus: service.status)
    }

    func register() throws {
        do {
            try service.register()
        } catch {
            guard state().reflects(registering: true) else { throw error }
        }
    }

    func unregister() throws {
        do {
            try service.unregister()
        } catch {
            guard state().reflects(registering: false) else { throw error }
        }
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

/// The production adapter. `setActivationPolicy` takes effect before it returns, which is what
/// lets the suite prove the switch (spec §6, "Dock switch applied in-suite"); the Dock icon
/// appearing on screen is the manual check.
final class ApplicationPresentation: PresentationApplying {
    private let application: NSApplication

    init(application: NSApplication) {
        self.application = application
    }

    func apply(_ presentation: AppPresentation) {
        _ = application.setActivationPolicy(presentation.activationPolicy)
    }
}
```

### 5.11 What turns it on — the launch presentation and the composition

There is no build-setting or `project.yml` change. The feature is switched on by two things:
`main()` applying the stored Dock choice before the run loop, and `wirePersistence` building the
section and handing it to `SettingsView`.

```swift
/// The Dock choice is read and applied here, before the run loop and before the store opens,
/// so a launch at login with the icon on shows the icon and nothing else: applying a policy
/// does not activate the app or open a window (app-chrome-settings AC-06b, ADR-0001/0006).
static func main() {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    let presentation = AppComposition.launchPresentation(
        storedShowsDockIcon: UserDefaultsAppChromePreferences(defaults: .standard).showsDockIcon,
        isRunningUnitTests: isRunningUnitTests
    )
    ApplicationPresentation(application: app).apply(presentation)
    app.run()
}

// app-chrome-settings T12: the "App" section. A format change redraws the status item's
// title at once (spec AC-07); the rest of its wiring needs the window controller, below.
let appChromeModel = AppChromeSettingsModel(
    preferences: appChrome.preferences, loginItem: appChrome.loginItem, presentation: appChrome.presentation
)
appChromeModel.onFormatChange = { [weak menuBar] format in menuBar?.titleFormat = format }
// The reset's alerts are sheets on the settings window, which is built after them: the
// content closure below needs the section, and the section needs the alerts.
weak var alertWindowSource: SettingsWindowController?
let localDataReset = LocalDataReset(
    controller: controller, coordinator: coordinator, preferences: appChrome.preferences,
    owners: LocalDataReset.FirstLaunchOwners(
        settingsController: settingsController, settingsForm: settingsFormModel,
        sound: notificationSoundModel, worklog: worklogSettingsModel,
        notePrompt: notePrompt, appChrome: appChromeModel
    )
)
let localDataResetPrompt = LocalDataResetPrompt(
    reset: localDataReset, alerts: SystemResetAlerts(window: { alertWindowSource?.window })
)
let appChromeSection = AppChromeSection(model: appChromeModel, resetPrompt: localDataResetPrompt)

let settingsWindowController = SettingsWindowController(
    settingsController: settingsController, commitTimeout: settingsCommitTimeout
) {
    [weak controller, weak coordinator] in
    guard let controller else { return AnyView(EmptyView()) }
    return AnyView(SettingsView(
        model: settingsFormModel,
        sessionController: controller,
        storedRhythmAtLaunch: loadedRhythm,
        persistence: coordinator,
        notificationSoundModel: notificationSoundModel,
        worklogModel: worklogSettingsModel,
        appChrome: appChromeSection
    ))
}
alertWindowSource = settingsWindowController
// Spec AC-05: the window stays open and in front across a change of Dock presentation. One
// main-actor hop, so the activation-policy change has been applied before the window is
// ordered front again.
appChromeModel.onDockIconChange = { [weak settingsWindowController] in
    Task { @MainActor in settingsWindowController?.bringToFront() }
}
// review round 4, F15: without this, a notice that became pending while the window was
// closed (or was pending before construction) would not be picked up until some later
// popover open — mirrors `menuBar.onWillShowPopover` above.
settingsWindowController.onWillShow = { [weak coordinator] in
    // Spec AC-04 (ADR-0005): open at login is read from macOS on every showing, before the
    // window is ordered front, so it never shows a state from before.
    appChromeModel.refreshLoginItem()
    // … the notice and model refreshes, unchanged …
}
```

### 5.12 The pinning tests

Four of the suite's tests, with their comments:

- the round-1 finding that a discarded settings commit came back;
- a quit during a reset;
- reset completeness against every kind of the schema;
- the `FocusData` atomicity test that found the per-type delete writing at once.

```swift
@Test("a settings commit held by the reset and discarded leaves the session on the first-launch rhythm (AC-15)")
func heldSettingsCommitIsNotAppliedAfterTheReset() async throws {
    let dir = try Self.tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let app = try await Launch(dir: dir, gatedRemoval: true)
    defer { app.preferences.discard() }
    let resetter = try #require(app.scriptedResetter)
    let firstLaunch = SessionPersistenceCoordinator.firstLaunchSettings
    app.wiring.settingsController.setFocusDuration(.seconds(45 * 60))
    await resetter.armRemovalGate()

    let confirming = Task { await app.wiring.localDataReset.confirm() }
    #expect(await eventually { await resetter.isRemovalHeld })
    // The window closes while the store is being emptied: its commit reaches the hold.
    let closing = Task { await app.wiring.settingsController.commitOnClose() }
    #expect(await eventually { app.wiring.coordinator.heldLocalDataResetWriteCount == 1 })
    await resetter.releaseRemoval()

    #expect(await confirming.value == .done)
    #expect(await closing.value, "a discarded write reports success — no banner for it")
    #expect(app.controller.lastAppliedSettings == firstLaunch,
            "the discarded edit must not become the rhythm the next session runs on")
    #expect(try LocalDataResetCompletenessTests.count(StoredSettings.self, in: app.container) == 0)
    #expect(app.wiring.settingsFormModel.focusText == RhythmDurationValidator.minutesText(firstLaunch.focusDuration))
}

@Test("⌘Q during a reset answers only after the reset has finished, and the store stays empty")
func quitWaitsForTheReset() async throws {
    let rig = try await Rig()
    try await rig.recordOneFocus()
    await rig.resetter.armRemovalGate()
    let running = Task { @MainActor in await rig.reset.confirm() }
    #expect(await eventually { await rig.resetter.isRemovalHeld })

    var replied = false
    let answer = AppComposition.terminate(coordinator: rig.coordinator, awaiting: nil) { _ in replied = true }
    #expect(answer == .terminateLater)
    try await Task.sleep(for: .milliseconds(200))
    #expect(!replied, "the quit waits while the store is being emptied")

    await rig.resetter.releaseRemoval()
    #expect(await running.value == .done)
    #expect(await eventually { replied })
    #expect(try await rig.counts() == Self.empty)
    #expect(try await rig.session.loadHistory().sessions.isEmpty)
    let snapshot = try await rig.session.loadLiveSnapshot()
    #expect(snapshot == nil || snapshot?.state == .idle, "only the reset's idle state may be saved at exit")
}

@Test("every stored kind is empty and the preferences equal a fresh install's after its first launch")
func resetLeavesNothingBehind() async throws {
    let rig = try await LocalDataResetTests.Rig(login: .on)
    try await rig.recordOneFocus()
    await rig.changeEverySetting()
    await rig.notePrompt.establishBoundaryIfNeeded()
    rig.throwaway.defaults.set(true, forKey: Self.foreignKey)

    let kinds = SchemaV4.models
    #expect(Schema(versionedSchema: SchemaV4.self).entities.count == rig.container.schema.entities.count,
            "the kinds checked here are the kinds the container holds")
    for kind in kinds {
        #expect(try Self.count(kind, in: rig.container) > 0, "precondition: \(kind) has a row")
    }
    for key in FocusBarPreferenceKeys.all where key != FocusBarPreferenceKeys.notePromptBoundarySessionID {
        #expect(rig.throwaway.defaults.object(forKey: key) != nil, "precondition: \(key) is set")
    }

    #expect(await rig.reset.confirm() == .done)

    for kind in kinds {
        #expect(try Self.count(kind, in: rig.container) == 0, "\(kind) still has rows")
    }
    #expect(rig.throwaway.defaults.bool(forKey: Self.foreignKey), "a key FocusBar does not own survives")
    rig.throwaway.defaults.removeObject(forKey: Self.foreignKey)

    let reset = rig.throwaway.defaults.persistentDomain(forName: rig.throwaway.suiteName) ?? [:]
    let fresh = try await Self.freshInstallPreferencesAfterFirstLaunch()
    #expect(NSDictionary(dictionary: reset) == NSDictionary(dictionary: fresh),
            "reset: \(reset) fresh: \(fresh)")
}

@Test("a removal whose save fails removes nothing")
func failedSaveRemovesNothing() async throws {
    try await withSeededStore { url, container in
        // The nearest failure that can be induced on disk: every deletion is staged in the
        // context, then the save is made to throw. If the platform's per-type delete wrote to
        // the file at once instead of at the save (ADR-0002, Neutral), rows would be missing
        // here even though no save ever ran.
        let store = LocalDataStore(container: container, failBeforeSave: true)
        await #expect(throws: (any Error).self) { try await store.removeAllLocalData() }

        let reopened = try makeStoreContainer(at: url)
        let remaining = try rowCounts(in: reopened)
        #expect(remaining.values.allSatisfy { $0 > 0 }, "rows removed by a failed reset: \(remaining)")
    }
}
```

---

## 6. Testing / QA

- **Counts:** FocusCore 89 (unchanged); FocusData **88**, up from 84; app bundle **901**, up from
  805.
- **Gate command:** `make vet && make test`.
- **Red first.** The tasks ran test-first. The review fixes each had a test that failed before the
  fix, or that failed again with the fix reverted (mutation check):

  | Finding | Test | Failing line with the fix absent |
  |---|---|---|
  | R1-1 discarded settings commit applied | `AppChromeFlowTests.heldSettingsCommitIsNotAppliedAfterTheReset` | `Expectation failed: app.controller.lastAppliedSettings == firstLaunch` |
  | R1-1 mute / worklog toggles | `LocalDataResetTests.heldToggleIsNotShownAfterTheReset` | `!rig.sound.soundMuted`; `rig.worklog.overtimeCountsAsFocus` |
  | R1-2 quit during a reset | `quitWaitsForTheReset`, `quitTimeoutWritesNothingWhileHeld`, `flushAfterRemovalWritesNothing` | `!replied`; `loadLiveSnapshot() == before`; `loadLiveSnapshot() == nil` |
  | R1-3 launch activation | `ActivationResponseTests.launchActivationOpensNothing` and the exhaustive table | `!ActivationResponse.showsSettingsWindow(...)` |
  | R1-4 login query on activation | `AppChromeFlowTests.becomingActiveRefreshesLoginOnlyWithTheWindowOpen` | `app.login.stateQueries == closed` |
  | R1-5 / R2-2 Escape | `AppChromeSectionTests.escapeCancelsTheConfirmation` | `cancelsOnEscape(...) == nil`; `cancels == 1` |
  | R1-6 Dock removal not announced | `AppChromeSettingsModelTests.resetAnnouncesDockRemovalOnlyWhenItChanged` | `announced == 1` |
  | R1-7 unseeded kind | `LocalDataStoreTests.removesEveryKind` | `seeded.values.allSatisfy { $0 >= 1 }` |
  | R1-8 deferred wake | `SessionPersistenceResetTests.wakeDeferredWhileHeld` | `loadLiveSnapshot()?.capturedAt == rig.clock.now` |
  | R2-3 in-flight settings commit | `SessionPersistenceResetTests.inFlightSettingsCommitIsDrainedBeforeTheRemoval` | `settings.loadSettings() == nil` |
  | R2-4 menu-bar click with the window open | `becomingActiveRefreshesLoginOnlyWithTheWindowOpen` | `app.login.stateQueries == clicked` |

  Two fixes have no failing test:
  - R1-9 moved a declaration.
  - R2-1 is in `AppDelegate`, which no test can construct. It was checked by reading.

- **Runs:**

  | Where | Tree | Result |
  |---|---|---|
  | Development machine | `de83495` on the applied chain | exit 0 — FocusCore 89, FocusData 88, app bundle 901 (900 passed, 1 skipped), no test-host restart |
  | Development machine | `f45c47c` on the feature branch | exit 0 — the same counts |
  | CI, workflow_dispatch | `25b83ac` (round-1 fixes) — run 50541625614 | success |
  | CI, PR #17 | `a425f77` — run 50542705027 | success, both jobs; app bundle 901 of 901 passed, none skipped |

  The one skip on the development machine predates this feature. CI runs it.

**Measured NFRs** (spec §6). The rule is: measured inside the gated suite on the CI runner; a
developer-machine figure is labelled and does not close the row.

| Aspect | Target | Measured |
|---|---|---|
| Reset duration — the whole `LocalDataReset.confirm()` (AC-09) | ≤ 2 s p95, on-disk, 10 000 sessions + 10 000 notes + 500 task names | **CI: p95 1187.6 ms, max 1197.1 ms, n = 20** (run 50542705027, `BENCH app-reset`). Earlier CI run 50539496246: p95 1252.3 ms. Developer machine: 642.8 ms |
| The removal alone (`LocalDataStore`) | — (component of the above) | CI: p95 1192.0 ms (run 50542705027, `BENCH reset-removal`); developer machine 669.9 ms at `de83495` |
| Format change visible (AC-07) | ≤ 1 s | Asserted with the injected clock unmoved: the title is set before the choice returns (`AppChromeFlowTests.formatChangeIsImmediate`). Not a wall-clock figure |
| Dock switch applied (AC-05) | applied before the choice returns | Read back from `NSApplication.activationPolicy()` in the test host (`dockSwitchAppliedBeforeReturn`) |
| Dock icon visible in the Dock | ≤ 1 s | **Unmeasured** — needs the real Dock |
| Open-at-login shown vs reported | 0 mismatches | Every `LoginItemState` on every showing, with a substitute login service |
| Reset completeness / atomicity | 0 left / 0 changed | Every `SchemaV4` kind against an on-disk store; the preferences domain equals a fresh install's after its first launch; a failing save removes nothing |
| Accessibility parity (AC-08) | identical across formats | the state × format matrix |
| Work added to opening the popover | 0 preference reads, 0 login queries, 0 counts | counting doubles around the pre-open hook and the activation path |

---

## 7. Independent review

**Two clean-context rounds, PASS**
([`docs/features/app-chrome-settings/_review/review-2026-12-19.md`](../../../docs/features/app-chrome-settings/_review/review-2026-12-19.md)).

- **Round 1** reviewed the whole diff, `c84ec65..dc37372`. It traced all 18 acceptance criteria and
  found **9 issues: 4 major, 5 minor.**
- **Round 2** reviewed only the fix, `dc37372..25b83ac`. It found **5 more: 1 major, 3 minor, 1
  nit.** Those five fixes were checked by the author, by mutation and by the gate, **not by a third
  reviewer.**

| # | Severity | Defect | Fix |
|---|---|---|---|
| R1-1 | major | A settings commit the reset held and discarded answered `true`, and the production `onCommit` applied it. The engine ran on the replaced rhythm while the window showed the defaults. The test rig's `onCommit` differed from production, so nothing caught it | `localDataResetGeneration`; the shared `AppComposition.settingsCommit`; the same guard on the mute and worklog toggles, found by grepping for the class |
| R1-2 | major | A quit during a reset could write the removed session back, or leave the reset half done | `awaitLocalDataResetEnd()` in `terminate`; no snapshot write while held |
| R1-3 | major | With the Dock icon on, a Finder launch's own activation opened the settings window | `ActivationFacts.isLaunchActivation`, 2 s window |
| R1-4 | major | Every activation queried the login service, and with the Dock icon on a menu-bar click activates the app | refresh only with the window visible |
| R1-5 | minor | Return on Cancel took Escape away | key monitor; Cancel stays the default |
| R1-6 | minor | The reset's Dock removal did not bring the window back | `onDockIconChange` on a change |
| R1-7 | minor | A completeness assertion that could not fail; two false comments | precondition per kind; comments corrected |
| R1-8 | minor | A test asserted a flag, not the realignment | asserts the rewritten snapshot |
| R1-9 | minor | A new doc comment had taken over another symbol's | moved |
| R2-1 | major | The launch window was stamped before the synchronous store open, so a slow open reopened R1-3 | stamped on return |
| R2-2 | minor | The Escape monitor was not scoped to the confirmation's window | window check |
| R2-3 | minor | A settings commit already running when the reset began was neither held nor drained | counted and drained before the removal |
| R2-4 | minor | A menu-bar click with the window open behind another app still queried the login service | skip when FocusBar's own click mark is set |
| R2-5 | nit | A quit-bound doc said 10 s; it is now four waits, 20 s | restated |

**Why it took two rounds.** Round 1's two biggest findings were one class: a seam whose answer
looks like success when the reset has superseded it. The fix for that class was itself incomplete.
It handled writes the hold caught, not one already in flight (R2-3). Round 2 also caught the R1-3
fix measuring from the wrong instant (R2-1). In both cases a test passed while the code did not do
what the test's name claimed, and only reading the full path found it.

---

## 8. Verification — it actually runs

**Run against the real app:** nothing. The app was not launched. Launching this build on the
development machine would read and write the owner's real preferences domain and store, and a reset
would delete them.

**Covered by tests in the test host:**

- The reset against an on-disk store, through the composed objects. Every kind is emptied and the
  preferences equal a fresh install's. A second launch over the reset store is a first launch.
- The hold, replay and discard; the latch on every start route; the quit wait; refusals; the
  failure path.
- The activation policy really switches (`NSApplication`, read back).
- The format reaches the real `NSStatusItem` button. The accessibility value is identical across
  formats.
- The App section renders inside the wired settings window.
- The confirmation's buttons and key equivalents. Escape handling, with synthesized events.

**Deferred (honest):**

- **The Dock icon appearing and leaving**, and the ≤ 1 s row. The test host cannot show the Dock.
- **A real login opening FocusBar**, and that it takes no focus (AC-06b at login).
- **The approval-needed path** in System Settings.
- **VoiceOver on the real menu-bar item.**
- **A real notification click with the Dock icon shown**, and the 250 ms settle delay. The test
  host cannot post one.
- **Escape on the confirmation**: whether the local monitor sees it inside the alert's modal session.
- **A Finder launch with the Dock icon on** opening no window, and the 2 s launch window. Nothing
  can construct `AppDelegate` in a test.
- **The squashed commit ran on one host.** CI ran the feature branch, whose `App` and `Packages`
  are byte-identical to `de83495`. The commit itself has not run on the CI runner.

---

## 9. Release status — **reviewed, PR open, not merged**

| Step | State |
|---|---|
| Implementation | ✅ T1–T14, `0ebb161` … `dc37372` on `sdd/app-chrome-settings` |
| Review | ✅ PASS, two rounds; fixes `25b83ac`, `f45c47c` (§7) |
| Gate (`make vet && make test`) | ✅ at `de83495` and `f45c47c`; ✅ CI on PR #17 |
| Changelog | ✅ `CHANGELOG.md` `[Unreleased]`; `docs/features/app-chrome-settings/changelog.md` |
| PR | ✅ PR #17, open |
| Merge to `main` | — not merged; the owner's decision |
| Tag | — none |
| Patch series | ✅ structure verified through this part (`verify-patch-series.sh --skip-gate`); earlier parts' gates not re-run |

- **Migration / rollback:** no schema change. Two new preference keys:
  `app-chrome.showsDockIcon` and `app-chrome.menuBarTitleFormat`. To roll back, revert; an earlier
  build ignores the keys. A reset that has already run cannot be undone by any rollback. That is
  its contract, and the confirmation says so.
- **About this part's commit:** `de83495` carries the source change from `c84ec65` to `a425f77`
  for `App` and `Packages`, based on `cb149ca`. `project.yml` and the `Makefile` are not part of
  the change. `App` and `Packages` are byte-identical to the feature branch at `a425f77`.

---

## 10. Evidence index

| Item | Value |
|------|-------|
| Milestone | Month 6 (`v1.0.0`), not released — `[Unreleased]` |
| Source commits | `0ebb161` … `dc37372` (T1–T14), `25b83ac`, `f45c47c` on `sdd/app-chrome-settings` |
| This part's commit | `de83495` (base `cb149ca`), 49 files, +4823 / −93 |
| **Archived patch** | [`../patches/part15.patch`](../patches/part15.patch) · [`../diffs/code.diff`](../diffs/code.diff) · [`../15-patch.md`](../15-patch.md) |
| Spec · SAD · ADRs | `docs/features/app-chrome-settings/` — `spec.md`, `sad.md`, `adr/0001`–`0006` |
| Review record | `docs/features/app-chrome-settings/_review/review-2026-12-19.md` (PASS) |
| Task outcomes | `docs/features/app-chrome-settings/tasks/t1`–`t14` |
| User guide | `docs/user-guide/app-settings.md` |
| CI | runs 50539496246, 50541625614, 50542705027 (PR #17) |
| Gate | `make vet && make test` → exit 0 — FocusCore 89, FocusData 88, app bundle 901 (900 passed, 1 skipped), no test-host restart |
| Benchmarks | `BENCH app-reset` (`AppChromeBudgetTests`), `BENCH reset-removal` (`LocalDataRemovalBenchmarkTests`) |

---

## 11. Known issues & what's next

**Owed from this part:**

- **Nothing of it was seen in the running app.** The seven checks under §8 "Deferred" need a manual
  pass before the release is tagged.
- **Round 2's five fixes were not independently re-reviewed.**
- **A real ⌘-Tab switch-in within 2 s of the launch finishing opens nothing.** This is the cost of
  telling the launch's own activation apart. The 2 s is the author's choice and is unmeasured
  against a real launch.
- **A quit during a reset can take up to 20 s** if every step is stuck, the sum of four bounded
  waits. If the wait for the reset times out, a state change made during the reset is not saved.
- **A settings commit that hangs blocks a reset.** The removal waits for it with no bound of its
  own. The store would be stuck in that case anyway.
- **The completeness test names `SchemaV4`.** A later schema version fails its guard until the test
  moves to it, which is deliberate but is an edit.

**Carried forward from the preceding parts, still open:**

- **No independent review** of the fixes in the three preceding parts (the note prompt's read and
  the retried task name; the three debts; the five real-app fixes of `v0.5.0`). **None of the
  previous two parts' code fixes was seen in the running app.**
- **The note prompt still reads the whole history on every popover open**, about 23 ms per 1000
  sessions on the development machine. **A production conformer of `SessionEnrichmentStoring` that
  does not override `resolvedSessionIDs`** falls back to one read per session unnoticed.
  **Kept task names are lost on quit.**
- **The 2000 ms upgrade budget is not enforced at runtime**; **launch blocks the main thread for up
  to 10 s** on a hung store open; **an abandoned open keeps running**; **only the note has an exit
  test.**
- **Other views were not audited** for content that takes the size it is offered; **the settings
  window does not scroll** — it now has one more section; **the global mouse monitor** rests on the
  owner's run, not a test; **the note prompt names an untitled session "your last focus", in
  quotes**; **`menu-bar-mvp` AC-08's wording is the author's.**
- **The author-default decisions of `today-worklog`** remain open to the owner — first among them,
  overtime inflated by a sleeping Mac counts towards the day's total.
- **The suite was not audited for sleeper-double races** beyond the two fixed before.
- **Toggle render sites are proven in CI only**, and a count only a bridging host can check can go
  stale unnoticed. This part added such a count (`HostedToggleBridging.appChromeSectionButtons`).
- **Why CI was red from August is not known.** **`.github/workflows/ci.yml` is outside the patch
  sequence.**
- **The report contract's later-part check does not run on the development machine** (`rg` is not
  installed there, and the script passes without it).
- **The VoiceOver pass.** Owed since Part 1, now including the menu-bar item's three formats.
- **Unmeasured:** notification delivery latency; the Today side's drawing time; the real
  pasteboard write's duration; the `SchemaV3 → SchemaV4` migration's duration; settings-window
  first paint; the Dock icon's appearance (this part).
- **Three untestable seams, accepted:** the notification delegate method bodies, the focus
  picker's rendered start buttons, the note prompt's Save click. This part adds two: the
  `AppDelegate` activation and launch callbacks, and the alert's modal key handling.
- **Dogfood KPIs:** session-flow's and today-worklog's 14-day windows have not run — `v0.5.0` was
  tagged without its; the `v0.2.0` KPI is unmet. Tags `v0.2.0` and `v0.3.0` do not exist.
- **The app-bundle wall-clock benchmarks are not isolated from cross-suite interleaving.** This now
  includes `BENCH app-reset`.
- **settings-presets AC-12 residency test residuals**; **`session-persistence` spec §8 open
  questions** (F18, F19, F20/F63, F161); **two FocusBar instances at once remains undefined.**

**Cleared in this part:** none of the carried items.

Restated from the preceding parts' §11 and not re-verified item by item. Nothing in this part's diff
touches them except where noted above.
