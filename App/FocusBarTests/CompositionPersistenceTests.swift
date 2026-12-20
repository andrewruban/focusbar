import Testing
import Foundation
import AppKit
import SwiftUI
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// Models a suspended operation that stays suspended until explicitly cancelled — the opposite of
/// a bare `withCheckedContinuation { _ in }`, whose continuation nothing can ever resume, which
/// leaks the awaiting `Task` (and its continuation) for the life of the process even after
/// `.cancel()` is called on it (round 6, F70: a `Task.cancel()` only flips `isCancelled`; nothing
/// resumes a continuation unless something reacts to that flip).
private actor CancellableLatch {
    private var continuation: CheckedContinuation<Void, Never>?
    /// Set by whichever of `cancel()` / `awaitCancellation()` runs first, so the other can tell a
    /// cancel already happened rather than assuming a continuation is still waiting to be stored.
    /// Without this: `cancel()` racing ahead of `awaitCancellation()` installing its continuation
    /// resumes nothing (there is nothing to resume yet), the continuation installed moments later
    /// is never resumed, and the awaiting `Task` hangs until the suite's `.timeLimit` — a lost
    /// wakeup, round 7 F75. It survived on scheduling luck (≥30 ms elapsing before the cancel) in
    /// the shape rounds 2, 4 and 5 each removed elsewhere.
    private var isCancelled = false

    func awaitCancellation() async {
        if isCancelled { return }
        await withCheckedContinuation { continuation = $0 }
    }
    func cancel() {
        isCancelled = true
        continuation?.resume()
        continuation = nil
    }
}

/// T11 — proves the composition-root wiring end to end: a real (non-mock) SessionStore, a real
/// coordinator, restore before the UI renders, and the existing Observation-driven title sync
/// (MenuBarController.observeState) picking up the restored state with no extra glue.
/// Several cases below await `AppComposition.terminate`'s reply. Each wait is bounded by
/// `awaitCallback` (review round 10, R10-F5), so a seam that regresses to never replying fails that
/// one case in seconds with the run's summary intact. `.timeLimit` stays as the backstop only: a
/// tripped limit restarts the test host, which drops every not-yet-run test from the summary
/// (mirrors `SessionPersistenceLifecycleRaceTests.swift`, F44).
@MainActor
@Suite("Composition — persistence wiring", .timeLimit(.minutes(1)))
struct CompositionPersistenceTests {

    @Test("restoring a non-idle session updates both the controller and the menu-bar title, via the real store")
    func restoreFlowsThroughToTheMenuBarTitle() async throws {
        let container = try makeTestContainer()
        let store = SessionStore(container: container)
        // Seed a retained live session, as if a previous run quit mid-focus.
        try await store.saveLiveSnapshot(makeSnapshot(
            state: .focus(remaining: .seconds(1500)),
            capturedAt: Date()
        ))

        let (controller, menuBar) = AppComposition.makeMenuBar(clock: SystemClock())
        let coordinator = AppComposition.makePersistence(controller: controller, store: store, settingsStore: nil, enrichmentStore: NoOpSessionEnrichmentStoring(), worklogStore: UnavailableWorklogStore(), localDataResetter: UnavailableLocalDataResetter(), clock: SystemClock(), storeIsDurable: true)

        #expect(menuBar.statusItem.button?.attributedTitle.string.contains("Ready") == true, "starts idle before restore runs")

        await coordinator.restore()

        if case .focus = controller.state {} else {
            Issue.record("expected the real store's retained snapshot to have restored .focus")
        }
        // MenuBarController's existing withObservationTracking hook (menu-bar-mvp) must have
        // already re-synced the title with no code added here — proving restore integrates with
        // the pre-existing UI wiring rather than needing its own sync call.
        #expect(menuBar.statusItem.button?.attributedTitle.string.contains("Ready") == false)
    }

    /// The launch wiring itself — everything `AppDelegate` does after building the menu bar.
    ///
    /// This used to live inline in `applicationDidFinishLaunching`, where no test could reach it;
    /// once R18 made the delegate skip that block under the test harness, the wake observer, the
    /// notice-aware popover swap, the `onWillShowPopover` hook and the launch restore were executed
    /// by nothing at all, and deleting any of them kept the whole gate green (review 2026-08-05
    /// round 3, F34). `wirePersistence` exists so the delegate holds only the guard and one call,
    /// and the wiring is asserted here.
    @Test("wirePersistence installs the notice-aware popover, the refresh hook, the wake observer and restores")
    func wirePersistenceInstallsTheWholeLaunchWiring() async throws {
        let container = try makeTestContainer()
        let store = SessionStore(container: container)
        let clock = TestClock()
        // A retained non-idle session plus a pending notice: launch must restore the one and be
        // able to show the other.
        try await store.saveLiveSnapshot(
            makeSnapshot(state: .focus(remaining: .seconds(1500)), capturedAt: clock.now),
            markingPending: .restoreBanner
        )

        let (controller, menuBar) = AppComposition.makeMenuBar(clock: clock)
        // A private center, not NSWorkspace.shared.notificationCenter: that channel is
        // process-global, and another suite posting a wake notification to simulate one would
        // otherwise fire this test's coordinator too (review 2026-08-05 round 4, F51).
        let notificationCenter = NotificationCenter()
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar, store: store, enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            notificationCenter: notificationCenter,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )
        await wiring.restored.value

        // 1. The launch restore ran — and landed on the retained session's real remaining time.
        guard case .focus(let afterRestore) = controller.state else {
            Issue.record("launch wiring must restore the retained session, got \(controller.state)")
            return
        }
        #expect(afterRestore == .seconds(1500))

        // 2. The wake observer is live — AC-02's only production wake wiring. Driven through the
        //    real notification it subscribes to, and asserted by the elapsed time it must realign:
        //    a "still .focus" check would pass even with no observer at all, since restore already
        //    left it in .focus.
        clock.advance(by: .seconds(300))
        notificationCenter.post(
            name: NSWorkspace.didWakeNotification, object: nil
        )
        try await Task.sleep(for: .milliseconds(80))
        guard case .focus(let afterWake) = controller.state else {
            Issue.record("a wake must realign, not lose, the session — got \(controller.state)")
            return
        }
        #expect(afterWake == .seconds(1200),
                "the wake observer must realign the session across the elapsed sleep (AC-02)")

        // 3. The refresh hook is installed. Nothing else populates `pendingNotice`, so the restore
        //    banner reaching the coordinator IS the proof that opening the popover refreshes it.
        let hook = try #require(menuBar.onWillShowPopover, "onWillShowPopover must be wired")
        #expect(wiring.coordinator.pendingNotice == nil, "nothing is shown until the popover opens")
        hook()
        try await Task.sleep(for: .milliseconds(50))
        #expect(wiring.coordinator.pendingNotice == .restoreBanner,
                "the pre-open hook must refresh the notice the launch restore queued")

        // 4. The hosted content is the notice-aware PopoverView. Measured by render height with the
        //    notice now pending, against a baseline that differs from the hosted content ONLY in
        //    having no coordinator: it carries the same "Settings…" row the final swap adds.
        //    Corrected (review round 8, R8-F2): the baseline used to be `PopoverView(controller:)`
        //    alone, which the Settings row makes shorter than the hosted content whether or not the
        //    banner renders — so dropping the final swap's `persistence:` (mutation B5) stayed green.
        let hosted = try #require(menuBar.popoverContentHeight)
        let plain = NSHostingView(rootView: PopoverView(controller: controller, onOpenSettings: {}))
        plain.layout()
        #expect(hosted > plain.fittingSize.height,
                "the popover must have been swapped for the persistence-aware one that renders the banner")

        // 5. And dismissing clears it, so the banner is not permanent.
        await wiring.coordinator.dismissNotice()
        #expect(wiring.coordinator.pendingNotice == nil)
    }

    /// F47 — `applicationShouldTerminate` was executed by no test, so replacing `.terminateLater`
    /// with `.terminateNow` (dropping the final snapshot) or deleting the reply call (hanging every
    /// quit) both left the app-bundle gate green. `AppComposition.terminate` is the extracted,
    /// testable seam. It also carries F45's guard 1: awaiting the launch restore's own `Task`
    /// before ever flushing, so a ⌘Q landing during the restore's disk read cannot race ahead of it.
    ///
    /// F55 — the previous version of this test asserted `replyCount == 0` immediately after calling
    /// `terminate` (true regardless of guard 1, since the spawned Task provably hasn't run yet) and
    /// then `replyCount == 1` after a fixed sleep — every assertion held even with guard 1 deleted,
    /// because `flushBeforeExit`'s OWN guard also declines to write during the read window, so
    /// "idle never landed" was equally true whether or not restore was awaited. The fix here is to
    /// capture `controller.state` INSIDE the reply closure, at the moment of reply: guard 1 present
    /// means the reply cannot fire until restore's reconcile has run, so state must be `.focus`; with
    /// guard 1 gone, the reply fires while the engine is still at its construction-time `.idle`.
    ///
    /// F58 — sequencing was a bare sleep with the read+write's combined delay plus ~80 ms of margin;
    /// on a loaded host the reply could land after the assertion. The reply closure now resumes a
    /// continuation instead, so the test waits for the actual event, not a guess at its timing.
    @Test("terminate awaits the launch restore, then the flush, before replying — exactly once")
    func terminateAwaitsRestoreThenFlushesBeforeReplyingOnce() async throws {
        let clock = TestClock()
        // Only the FIRST snapshot write (the restore's own) is slow; a later flush write, if one
        // happens, would otherwise mask whether ordering was actually enforced.
        let store = DelayedSessionStoring(
            loadDelay: .milliseconds(100), writeDelay: .milliseconds(100), slowWrites: 1
        )
        await store.setStubbedSnapshot(
            makeSnapshot(state: .focus(remaining: .seconds(1500)), capturedAt: clock.now)
        )

        let (controller, menuBar) = AppComposition.makeMenuBar(clock: clock)
        // A private center (F51/F59): the shared NSWorkspace one is process-global, and this test's
        // wiring must not be reachable from any other suite's post.
        let notificationCenter = NotificationCenter()
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar, store: store, enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            notificationCenter: notificationCenter,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )

        var replyCount = 0
        var repliedWith: Bool?
        var stateAtReply: TimerState?
        var outcome: NSApplication.TerminateReply?

        // `terminate` itself returns synchronously (captured into `outcome` before the first
        // suspension below); the reply fires later, asynchronously — the reply closure resumes
        // the bounded wait (`awaitCallback`) directly the moment it runs, so the test waits for the
        // actual event rather than guessing at its timing with a sleep (F58) — and a reply that never
        // comes fails here in seconds rather than tripping the suite limit (R10-F5).
        let replied = await awaitCallback { resume in
            outcome = AppComposition.terminate(coordinator: wiring.coordinator, awaiting: wiring.restored) { success in
                replyCount += 1
                repliedWith = success
                // Captured AT the moment of reply — this is what F55 needed: with guard 1 present
                // the reply cannot fire before restore's reconcile has run, so this must be
                // `.focus`; with guard 1 removed it would be `.idle`, the engine's untouched
                // construction-time default.
                stateAtReply = controller.state
                resume()
            }
        }
        try #require(replied, "the terminate reply never arrived (bounded wait, review round 10, R10-F5)")

        #expect(outcome == .terminateLater)
        #expect(replyCount == 1, "reply must fire exactly once")
        #expect(repliedWith == true)
        if case .focus = stateAtReply {} else {
            Issue.record("""
                the reply must not fire until the launch restore has actually settled the \
                session; got \(String(describing: stateAtReply)) — idle here means the flush \
                raced ahead of restore's own reconcile
                """)
        }

        // And the retained session's real state — never idle — is what ended up durable.
        let idleWrites = await store.savedSnapshots.filter {
            if case .idle = $0.state { return true }
            return false
        }
        #expect(idleWrites.isEmpty, "terminate must never let idle land over the restored session")
        withExtendedLifetime(controller) {}
    }

    /// F56 — `terminate` used to await the launch restore unconditionally. If the store read never
    /// settles (a locked or stalled volume, a damaged container — the kind of failure Swift's
    /// cooperative cancellation cannot interrupt), the app could never be quit. `restoreTimeout`
    /// bounds the wait; this drives it with a restore `Task` that never completes and a short
    /// timeout, and requires the reply to land anyway.
    @Test("terminate falls through to the flush if the launch restore never settles")
    func terminateFallsThroughWhenRestoreNeverSettles() async throws {
        let clock = TestClock()
        let store = DelayedSessionStoring()
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: clock)
        let notificationCenter = NotificationCenter()
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar, store: store, enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            notificationCenter: notificationCenter,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )

        // Models a stuck read: suspended until this test cancels it below.
        let latch = CancellableLatch()
        let stuckRestore = Task<Void, Never> {
            await withTaskCancellationHandler {
                await latch.awaitCancellation()
            } onCancel: {
                Task { await latch.cancel() }
            }
        }

        var replyCount = 0
        var outcome: NSApplication.TerminateReply?
        let replied = await awaitCallback { resume in
            outcome = AppComposition.terminate(
                coordinator: wiring.coordinator, awaiting: stuckRestore, restoreTimeout: .milliseconds(30)
            ) { _ in
                replyCount += 1
                resume()
            }
        }
        try #require(replied, "the terminate reply never arrived (bounded wait, review round 10, R10-F5)")

        #expect(outcome == .terminateLater)
        #expect(replyCount == 1, "a stuck restore must not make quitting impossible")
        // Genuinely reclaims the Task (via CancellableLatch), not merely flipping isCancelled.
        stuckRestore.cancel()
        await stuckRestore.value
        withExtendedLifetime(controller) {}
    }

    /// F68 — `restoreTimeout` (F56) bounded only the launch READ; `flushBeforeExit()`, called
    /// immediately after, made the same class of blocking SwiftData call with no bound at all. On a
    /// locked or stalled volume at QUIT — the more common failure moment than at launch — the app
    /// was still unquittable, the exact defect F56 was raised to prevent, one line later (review
    /// 2026-08-06 round 6, F68). Drives it with a write that never settles and a short
    /// `flushTimeout`, and requires the reply to land anyway.
    @Test("terminate replies even if the exit flush's own write never settles")
    func terminateRepliesWhenFlushWriteNeverSettles() async throws {
        let clock = TestClock()
        // The write never completes within any bound this test could wait for. Its abandoned
        // Task.sleep(3600s) — and the flush Task racing it in awaitWithTimeout — outlive this test
        // case (round 7, F77): unlike CancellableLatch's continuation (F70/F75), Task.sleep DOES
        // respond to cancellation in principle, but nothing here holds a handle to cancel it, since
        // it is buried inside the coordinator's own write path. Left as an accepted, bounded leak
        // (resolves on its own within the hour, holds no real resource) rather than threaded
        // through the production API purely to make a test tidier.
        let store = DelayedSessionStoring(writeDelay: .seconds(3600))
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: clock)
        let notificationCenter = NotificationCenter()
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar, store: store, enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            notificationCenter: notificationCenter,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )
        await wiring.restored.value

        // A real transition so flushBeforeExit's guard lets the write through.
        controller.start(focusDuration: .seconds(1500), title: nil)
        // The handshake, not a guessed sleep (round 7, F77) — the idiom rounds 2 and 4 standardised.
        try #require(await store.waitUntilWriteBegins(), "the write under test never began")

        var replyCount = 0
        var outcome: NSApplication.TerminateReply?
        let replied = await awaitCallback { resume in
            outcome = AppComposition.terminate(
                coordinator: wiring.coordinator, awaiting: nil,
                restoreTimeout: .milliseconds(30), flushTimeout: .milliseconds(30)
            ) { _ in
                replyCount += 1
                resume()
            }
        }
        try #require(replied, "the terminate reply never arrived (bounded wait, review round 10, R10-F5)")

        #expect(outcome == .terminateLater)
        #expect(replyCount == 1, "a stuck exit-flush write must not make quitting impossible")
        withExtendedLifetime(controller) {}
    }

    /// F75 — `cancel()` arriving before `awaitCancellation()` has installed its continuation used
    /// to resume nothing (there was nothing to resume yet); the continuation installed moments
    /// later then hung forever. Forces exactly that ordering — `cancel()` completes BEFORE
    /// `awaitCancellation()` is ever called — and requires the latter to still return.
    @Test("CancellableLatch's awaitCancellation returns immediately if cancel already happened")
    func cancellableLatchHandlesCancelBeforeAwait() async throws {
        let latch = CancellableLatch()
        await latch.cancel()          // cancelled before anyone is waiting
        await latch.awaitCancellation() // must not hang
    }

    @Test("terminate returns .terminateNow and never replies when there is no persistence coordinator")
    func terminateWithNoCoordinatorReturnsTerminateNow() async throws {
        var replyCount = 0
        let outcome = AppComposition.terminate(coordinator: nil, awaiting: nil) { _ in replyCount += 1 }
        #expect(outcome == .terminateNow)
        try await Task.sleep(for: .milliseconds(20))
        #expect(replyCount == 0, "terminateNow must never be paired with a reply call")
    }

    /// F10 — `applicationDidFinishLaunching` used to publish `persistenceCoordinator` only after
    /// `wirePersistence` fully resolved, including its `await` of the settings-load read. A ⌘Q
    /// landing in that window found `persistenceCoordinator == nil` and `applicationShouldTerminate`
    /// returned `.terminateNow` immediately — skipping the restore wait AND `flushBeforeExit()`. The
    /// fix publishes a synchronously-built coordinator to `wirePersistence(coordinator:)` and
    /// `terminate` before any `await`; this proves `terminate` sees the SAME coordinator instance
    /// `wirePersistence` goes on to fully wire.
    ///
    /// Calls the PRODUCTION `wirePersistence` directly, not `wirePersistenceForTesting` (review
    /// round 7, R7-F1): since round 7 `coordinator:` is required there, so "does not build a second
    /// one" is a property of the signature — what this still pins is that the function wires and
    /// returns the instance it was handed, not a copy.
    @Test("wirePersistence wires and returns the pre-built coordinator it was handed (review 2026-08-22, F10)")
    func wirePersistenceReusesThePreBuiltCoordinator() async throws {
        let container = try makeTestContainer()
        let store = SessionStore(container: container)
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let notificationCenter = NotificationCenter()

        // Mirrors what `applicationDidFinishLaunching` now does: build + publish synchronously,
        // BEFORE any `await`.
        let preBuilt = AppComposition.makePersistence(
            controller: controller, store: store, settingsStore: nil,
            enrichmentStore: NoOpSessionEnrichmentStoring(), worklogStore: UnavailableWorklogStore(), localDataResetter: UnavailableLocalDataResetter(), clock: SystemClock(), storeIsDurable: true
        )
        let launchRestore = AppComposition.makeLaunchRestoreTask(
            coordinator: preBuilt, sessionStore: store, enrichmentStore: NoOpSessionEnrichmentStoring(),
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )

        let wiring = await AppComposition.wirePersistence(
            controller: controller, menuBar: menuBar, coordinator: preBuilt,
            launchRestore: launchRestore, enrichmentStore: NoOpSessionEnrichmentStoring(),
            todayModel: AppComposition.makeTodayModelForTesting(coordinator: preBuilt),
            appChrome: .forTesting(), globalShortcuts: .forTesting(), welcome: .forTesting(),
            notificationCenter: notificationCenter
        )

        #expect(
            wiring.coordinator === preBuilt,
            "wirePersistence(coordinator:) must wire and return the caller's instance, not a different one"
        )
    }

    /// G5 (review round 2) — `wirePersistence` used to build its OWN restore `Task` internally and
    /// only publish it to the caller once the whole (async) function returned — including the
    /// settings-load `await` after the restore task's creation. A ⌘Q landing in that narrower window
    /// (after the coordinator was published per F10, but before `wirePersistence` itself returned)
    /// still saw `launchRestoreTask == nil` in `applicationShouldTerminate`, skipping the restore
    /// wait. The fix mirrors F10's own pattern: the caller builds the restore `Task` synchronously,
    /// publishes it immediately, and hands it to `wirePersistence` to reuse — this proves that reuse,
    /// exactly as F10's test proves coordinator reuse. Production `wirePersistence`, directly, for
    /// the reason F10's doc above gives (R7-F1).
    @Test("wirePersistence returns the pre-built launch restore task as its restore handle (review round 2, G5)")
    func wirePersistenceReusesThePreBuiltRestoreTask() async throws {
        let container = try makeTestContainer()
        let store = SessionStore(container: container)
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let notificationCenter = NotificationCenter()
        let preBuiltCoordinator = AppComposition.makePersistence(
            controller: controller, store: store, settingsStore: nil,
            enrichmentStore: NoOpSessionEnrichmentStoring(), worklogStore: UnavailableWorklogStore(), localDataResetter: UnavailableLocalDataResetter(), clock: SystemClock(), storeIsDurable: true
        )

        // Mirrors what `applicationDidFinishLaunching` now does: build + publish the restore task
        // synchronously, BEFORE any `await` — including `wirePersistence`'s own settings-load await.
        let launchRestore = AppComposition.makeLaunchRestoreTask(
            coordinator: preBuiltCoordinator, sessionStore: store,
            enrichmentStore: NoOpSessionEnrichmentStoring(),
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )

        let wiring = await AppComposition.wirePersistence(
            controller: controller, menuBar: menuBar, coordinator: preBuiltCoordinator,
            launchRestore: launchRestore, enrichmentStore: NoOpSessionEnrichmentStoring(),
            todayModel: AppComposition.makeTodayModelForTesting(coordinator: preBuiltCoordinator),
            appChrome: .forTesting(), globalShortcuts: .forTesting(), welcome: .forTesting(),
            notificationCenter: notificationCenter
        )

        #expect(
            wiring.restored == launchRestore.task,
            "wirePersistence must hand back the caller's restore task, not a second one — terminate awaits THAT handle"
        )
    }

    /// F12 — `SettingsWindowController.windowShouldClose` used to spawn an unstructured `Task` with
    /// a discarded handle for the commit-on-close write. `terminate` had nothing to await, so a
    /// close-settings-then-⌘Q sequence could quit before the write ever ran. The fix retains the
    /// handle as `pendingCloseCommit` and threads it into `terminate(awaitingSettingsCommit:)`; this
    /// drives a slow settings write, closes the window, and requires `terminate` not to reply until
    /// that write has actually landed.
    @Test("terminate awaits an in-flight settings close-commit before replying (review 2026-08-22, F12)")
    func terminateAwaitsSettingsCloseCommitBeforeReplying() async throws {
        let clock = TestClock()
        let store = SessionStore(container: try makeTestContainer())
        let settingsStore = SpySettingsStoring()
        await settingsStore.setWriteDelay(.milliseconds(100))
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: clock)
        let notificationCenter = NotificationCenter()
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar, store: store, settingsStore: settingsStore,
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true, notificationCenter: notificationCenter,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )

        let windowController = wiring.settingsWindowController
        defer { windowController.window?.close() } // review round 9, R9-6: every show()-calling case must tear its window down
        windowController.show() // realize the window so windowShouldClose has something to close
        _ = windowController.windowShouldClose(try #require(windowController.window))
        let closeCommit = windowController.pendingCloseCommit
        #expect(closeCommit != nil, "the close must have produced a retained handle to await")

        var replyCount = 0
        let replied = await awaitCallback { resume in
            _ = AppComposition.terminate(
                coordinator: wiring.coordinator, awaiting: wiring.restored,
                awaitingSettingsCommit: closeCommit
            ) { _ in
                replyCount += 1
                resume()
            }
        }
        try #require(replied, "the terminate reply never arrived (bounded wait, review round 10, R10-F5)")

        #expect(replyCount == 1)
        let saved = await settingsStore.savedSettings
        #expect(saved.count == 1, "the close-commit write must have landed before terminate replied")
        withExtendedLifetime(controller) {}
    }

    @Test("handleShouldTerminate — the seam applicationShouldTerminate calls — derives awaitingSettingsCommit from the settings window controller itself, not a hand-passed handle (review round 8, R8-4b)")
    func handleShouldTerminateDerivesSettingsCommitFromWindowController() async throws {
        let clock = TestClock()
        let store = SessionStore(container: try makeTestContainer())
        let settingsStore = SpySettingsStoring()
        await settingsStore.setWriteDelay(.milliseconds(100))
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: clock)
        let notificationCenter = NotificationCenter()
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar, store: store, settingsStore: settingsStore,
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true, notificationCenter: notificationCenter,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )

        let windowController = wiring.settingsWindowController
        defer { windowController.window?.close() } // review round 9, R9-6
        windowController.show()
        _ = windowController.windowShouldClose(try #require(windowController.window))
        #expect(windowController.pendingCloseCommit != nil, "sanity: the close produced a handle for handleShouldTerminate to find")

        var replyCount = 0
        let replied = await awaitCallback { resume in
            _ = AppComposition.handleShouldTerminate(
                coordinator: wiring.coordinator,
                launchRestoreTask: wiring.restored,
                settingsWindowController: windowController,
                globalShortcuts: wiring.globalShortcuts
            ) { _ in
                replyCount += 1
                resume()
            }
        }
        try #require(replied, "the terminate reply never arrived (bounded wait, review round 10, R10-F5)")

        #expect(replyCount == 1)
        let saved = await settingsStore.savedSettings
        #expect(
            saved.count == 1,
            "handleShouldTerminate must derive settingsWindowController.pendingCloseCommit itself and await it — a broken derivation (e.g. passing nil) would let this reply before the write landed"
        )
        withExtendedLifetime(controller) {}
    }

    @Test("a second close attempt while the first commit is still in flight does not spawn a second, overlapping write (review round 7, R7-6)")
    func overlappingCloseAttemptsDoNotDoubleCommit() async throws {
        let clock = TestClock()
        let store = SessionStore(container: try makeTestContainer())
        let settingsStore = SpySettingsStoring()
        await settingsStore.setWriteDelay(.milliseconds(100))
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: clock)
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar, store: store, settingsStore: settingsStore,
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )

        let windowController = wiring.settingsWindowController
        defer { windowController.window?.close() } // review round 9, R9-6
        windowController.show()

        // A repeated ⌘W while the first commit is still mid-flight (the write has a 100ms delay,
        // nothing here waits for it) — `isCommittingClose` must refuse the second attempt outright
        // rather than spawning a second overlapping `commitOnClose()` task.
        _ = windowController.windowShouldClose(try #require(windowController.window))
        _ = windowController.windowShouldClose(try #require(windowController.window))

        try await Task.sleep(for: .milliseconds(200)) // let the one genuine write land
        let saved = await settingsStore.savedSettings
        #expect(saved.count == 1, "two overlapping close attempts must produce exactly one write, not two")
        withExtendedLifetime(controller) {}
    }

    @Test("makePersistence wires the coordinator to observe the given controller")
    func makePersistenceWiresObservation() async throws {
        let container = try makeTestContainer()
        let store = SessionStore(container: container)
        let (controller, _) = AppComposition.makeMenuBar(clock: TestClock())
        // Held for the duration of the test — the coordinator's onStateChange closure captures
        // it [weak self]; discarding the only strong reference deallocates it immediately and
        // silently no-ops every subsequent write, exactly as it would in production if
        // AppDelegate didn't retain it (this is why AppDelegate stores it in a property).
        let coordinator = AppComposition.makePersistence(controller: controller, store: store, settingsStore: nil, enrichmentStore: NoOpSessionEnrichmentStoring(), worklogStore: UnavailableWorklogStore(), localDataResetter: UnavailableLocalDataResetter(), clock: SystemClock(), storeIsDurable: true)
        _ = coordinator

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(100))

        let restored = try await store.loadLiveSnapshot()
        #expect(restored != nil, "starting a focus through the wired controller must persist via the real store")
    }
}

/// T14 — wiring settings into the composition root (AC-02, AC-12).
@MainActor
@Suite("Composition — settings wiring")
struct CompositionSettingsWiringTests {

    @Test("a clean stored rhythm loads and seeds both the settings and session controllers (AC-02)")
    func loadsStoredRhythmIntoBothControllers() async throws {
        let container = try makeTestContainer()
        let settingsStore = SettingsStore(container: container)
        let stored = AppSettings(
            focusDuration: .seconds(3000), shortBreakDuration: .seconds(600),
            longBreakDuration: .seconds(1800), focusesBeforeLongBreak: 3,
            overtimeEnabled: false, autoStartEnabled: true
        )
        try await settingsStore.saveSettings(stored)

        let clock = TestClock()
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: clock)
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar,
            store: SessionStore(container: container), settingsStore: settingsStore,
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )

        #expect(wiring.settingsController.focusDuration == stored.focusDuration)
        #expect(wiring.settingsController.overtimeEnabled == false)
        // T11's one-shot-override baseline was seeded too — a start() with an override still
        // carries the stored rhythm's other five values. `remaining == .seconds(120)` alone only
        // echoes the input back; it holds even if `applyCommittedSettings(loadedRhythm)` were
        // deleted from `wirePersistence` entirely, since `start`'s own `mvpDefaults` fallback also
        // seeds `focusDuration` from its argument (review 2026-08-22, F21). Driving the override to
        // completion and checking `overtimeEnabled` — false in `stored`, true in `mvpDefaults` — is
        // what actually distinguishes "seeded from the stored rhythm" from "seeded from the
        // fallback", the same technique `SessionControllerOneShotOverrideTests` uses.
        controller.start(focusDuration: .seconds(120), title: nil) // a one-shot override
        clock.advance(by: .seconds(120))
        controller.tick()
        switch controller.state {
        case .overtime:
            Issue.record("overtimeEnabled: false from the stored rhythm must govern — seeing overtime means the one-shot-override baseline was never actually seeded from wirePersistence's loaded rhythm")
        case .breakRunning:
            break // expected: overtime off completes the focus, autoStart on (stored) chains into the break
        default:
            Issue.record("expected the focus to complete into a running break, got \(controller.state)")
        }
    }

    @Test("corrupted stored fields are sanitized end-to-end through wirePersistence — a started segment never latches any of them (AC-04b, review round 7, R7-5; strengthened round 8, R8-11)")
    func corruptedStoredFieldNeverReachesAStartedSegment() async throws {
        let container = try makeTestContainer()
        let context = ModelContext(container)
        // THREE corrupted fields at once (review round 8, R8-11 — the prior version corrupted only
        // `focusSeconds`, leaving `shortBreakSeconds`/`longBreakSeconds` never exercised on this
        // end-to-end path), leaving `focusesBeforeLongBreak` and both toggles valid so the test can
        // isolate the duration-field sanitization from the threshold validator's own path.
        context.insert(StoredSettings(
            focusSeconds: -1, // corrupted
            shortBreakSeconds: -1, // corrupted
            longBreakSeconds: .nan, // corrupted
            focusesBeforeLongBreak: 4, overtimeEnabled: false, autoStartEnabled: true
        ))
        try context.save()
        let settingsStore = SettingsStore(container: container)
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())

        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar,
            store: SessionStore(container: container), settingsStore: settingsStore,
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )

        #expect(
            wiring.settingsController.focusDuration == RhythmPreset.deepWork.focusDuration,
            "sanity: the settings controller itself was seeded with the sanitized value"
        )

        // The real production path: `start` latches whatever `wirePersistence` actually seeded
        // into the RUNNING `SessionController`, not a value this test constructs by hand.
        controller.start(focusDuration: wiring.settingsController.focusDuration, title: nil)

        // `lastAppliedSettings` — not the argument just echoed back above — is what
        // `PopoverView.focusPicker` offers and what every LATER segment in the cycle latches
        // (`start`'s own doc: "the other five values come from... lastAppliedSettings"). Checking
        // only the argument-echo, as the prior version of this test did, cannot distinguish
        // "wirePersistence actually sanitized the stored row" from "start's own fallback happened
        // to produce the same number" — this checks the field a later segment would actually read.
        let applied = try #require(controller.lastAppliedSettings)
        #expect(applied.focusDuration == RhythmPreset.deepWork.focusDuration, "the corrupted focus field must never reach lastAppliedSettings")
        #expect(applied.shortBreakDuration == RhythmPreset.deepWork.shortBreakDuration, "the corrupted short-break field must never reach lastAppliedSettings")
        #expect(applied.longBreakDuration == RhythmPreset.deepWork.longBreakDuration, "the NaN long-break field must never reach lastAppliedSettings")

        #expect(
            controller.state == .focus(remaining: RhythmPreset.deepWork.focusDuration),
            "the corrupted -1s field must never reach a running segment — bypassing the coordinator's validation on the launch path (calling settingsStore.loadSettings() directly instead of loadSettingsAtLaunch) would latch the corrupted value here with the rest of the gate green"
        )
    }

    @Test("wirePersistence's own isLaunchSeed: true, at its one real call site, must reach a segment already restored active before the settings load returns — proving AC-06's note stays silent and AC-09's restored-differences note fires, through PRODUCTION wiring rather than a hand-mirrored isLaunchSeed call (review round 10, R10-4)")
    func launchSeedReachesAnAlreadyRestoredSegment() async throws {
        let container = try makeTestContainer()

        // An interrupted focus, latched with makeSnapshot's defaults (short break 300s).
        try await SessionStore(container: container).saveLiveSnapshot(
            makeSnapshot(state: .focus(remaining: .seconds(1200)), capturedAt: Date()),
            markingPending: nil
        )
        // The stored rhythm changed while the app was closed — short break is now 600s, not the
        // 300s the interrupted focus actually latched — giving AC-09 something real to report.
        let settingsStore = SettingsStore(container: container)
        try await settingsStore.saveSettings(AppSettings(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(600),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: true, autoStartEnabled: false
        ))

        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let coordinator = AppComposition.makePersistence(
            controller: controller, store: SessionStore(container: container),
            settingsStore: settingsStore, enrichmentStore: NoOpSessionEnrichmentStoring(), worklogStore: UnavailableWorklogStore(), localDataResetter: UnavailableLocalDataResetter(), clock: SystemClock(), storeIsDurable: true
        )
        // Forces the exact ordering `wirePersistence`'s own structure allows but does not
        // guarantee (review round 10, R10-4): the restore fully completes — the segment is
        // already active — BEFORE `wirePersistence` reaches its `loadSettingsAtLaunch()` /
        // `applyCommittedSettings(_, isLaunchSeed: true)` call, by pre-building and awaiting the
        // restore task and handing both the already-restored coordinator and the completed task
        // to the SAME `wirePersistence` production code every real launch calls — round 9's
        // `SettingsRestoreMatrixTests` mirrors this ordering with a hand-written `isLaunchSeed`
        // call instead, which cannot catch a break in `wirePersistence`'s OWN argument.
        let preRestore = Task { @MainActor in await coordinator.restore() }
        _ = await preRestore.value
        #expect(controller.state == .focus(remaining: .seconds(1200)), "sanity: the segment is already active before wirePersistence's settings-load call runs")

        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar,
            store: SessionStore(container: container), settingsStore: settingsStore,
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true, coordinator: coordinator, restoreTask: preRestore,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )

        let view = SettingsView(
            settingsController: wiring.settingsController, sessionController: controller,
            storedRhythmAtLaunch: wiring.settingsController.stagedSettings
        )
        #expect(
            view.timingNoteTexts.isEmpty,
            "a launch-restore into an already-active segment must never be mistaken for a live Engineer edit — if isLaunchSeed:true failed to reach rhythmAtSegmentStart here, AC-06's 'applies from your next segment' note would falsely fire the instant the app opened"
        )
        #expect(
            view.restoredDifferencesText != nil,
            "the restored session's own short-break value must still be reported as differing from the now-changed stored rhythm (AC-09) — this is the note the false AC-06 note above would otherwise stand in for"
        )
    }

    @Test("a settings commit that times out on close surfaces AC-10's notice through the REAL coordinator wiring, not just a hand-wired stub (review round 8, R8-1)")
    func timedOutCloseCommitSurfacesNoticeThroughProductionWiring() async throws {
        let clock = TestClock()
        let store = SessionStore(container: try makeTestContainer())
        let settingsStore = SpySettingsStoring()
        await settingsStore.setWriteDelay(.seconds(10)) // never resolves within the injected timeout below
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: clock)
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar, store: store, settingsStore: settingsStore,
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true, settingsCommitTimeout: .milliseconds(30),
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )

        let windowController = wiring.settingsWindowController
        defer { windowController.window?.close() } // review round 9, R9-6 — the timeout path never closes the window itself
        windowController.show()
        _ = windowController.windowShouldClose(try #require(windowController.window))
        try await Task.sleep(for: .milliseconds(100)) // past the 30ms injected timeout

        #expect(
            wiring.coordinator.consecutiveSettingsWriteFailures == 1,
            "the timeout must count as EXACTLY one failure on the REAL coordinator (review round 10, R10-3/D1 — a looser >= 1 here could not have caught the double-count R10-3 fixed)"
        )
        await wiring.coordinator.refreshPendingNotice()
        #expect(
            wiring.coordinator.pendingSettingsNotice == .settingsWriteFailure,
            "AC-10's notice must surface through the actual composition-root wiring — before R8-1's fix, this stayed nil through the whole visit"
        )
        withExtendedLifetime(controller) {}
    }

    @Test("a settings commit that SUCCEEDS before the timeout must never raise AC-10's failure notice once the timeout elapses (review round 9, R9-1)")
    func successfulCloseNeverRaisesAFalseFailureNoticePastTheTimeout() async throws {
        let clock = TestClock()
        let store = SessionStore(container: try makeTestContainer())
        let settingsStore = SpySettingsStoring() // no delay: the write resolves well before the timeout
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: clock)
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar, store: store, settingsStore: settingsStore,
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true, settingsCommitTimeout: .milliseconds(30),
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )

        let windowController = wiring.settingsWindowController
        defer { windowController.window?.close() } // review round 9, R9-6
        windowController.show()
        _ = windowController.windowShouldClose(try #require(windowController.window))
        try await Task.sleep(for: .milliseconds(100)) // past the 30ms timeout the fast write already beat

        #expect(
            await settingsStore.savedSettings.count == 1,
            "sanity: the write itself must have actually landed before the timeout"
        )
        #expect(
            wiring.coordinator.consecutiveSettingsWriteFailures == 0,
            "a write that already succeeded must not be counted as a failure once the race's losing timeout task wakes up"
        )
        await wiring.coordinator.refreshPendingNotice()
        #expect(
            wiring.coordinator.pendingSettingsNotice == nil,
            "AC-10 must never tell the Engineer a successful write failed — before this fix, every close eventually raised this notice once commitTimeout elapsed"
        )
        withExtendedLifetime(controller) {}
    }

    @Test("committing a rhythm edit forwards it to the RUNNING SessionController, not only to the store (AC-06/AC-07, review round 4, F4)")
    func commitForwardsToTheRunningSessionController() async throws {
        let container = try makeTestContainer()
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let sessionStore = SessionStore(container: container)
        let settingsStore = SettingsStore(container: container)
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar,
            store: sessionStore, settingsStore: settingsStore, enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )

        controller.start(focusDuration: wiring.settingsController.focusDuration, title: nil)
        #expect(!controller.hasPendingSegmentRhythmChange, "nothing has been committed yet")

        // Commit through the SAME seam the settings window uses (`SettingsController.onCommit`,
        // wired in `wirePersistence`) — not by calling `controller.applyCommittedSettings`
        // directly, which every other AC-06/AC-07 test does and which cannot catch a break in the
        // composition-root seam itself (`FocusBarApp.swift`'s `settingsController.onCommit`
        // closure). Deleting that closure's `controller?.applyCommittedSettings(settings)` line
        // left the whole gate green before this test existed.
        wiring.settingsController.selectPreset(.sprint)
        await wiring.settingsController.commitOnClose()
        try await Task.sleep(for: .milliseconds(30))

        #expect(
            controller.hasPendingSegmentRhythmChange,
            "the commit must reach the RUNNING SessionController through the composition-root wiring, not just the store — otherwise the settings window's own pending-change note would be describing a change the engine never received"
        )
    }

    @Test("selecting a preset mid-session stages the change like a hand edit — the running segment is untouched (AC-01, review round 4, F23)")
    func selectingPresetMidSessionStagesRatherThanApplies() async throws {
        // test-plan.md's AC-01 row claimed this as a distinct integration test; none actually
        // drove `selectPreset` (as opposed to a hand-edited field) while a focus was running.
        let container = try makeTestContainer()
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar,
            store: SessionStore(container: container), settingsStore: SettingsStore(container: container),
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )
        let runningFocusDuration = wiring.settingsController.focusDuration
        controller.start(focusDuration: runningFocusDuration, title: nil)

        wiring.settingsController.selectPreset(.sprint) // stages only — no commit yet
        #expect(
            controller.state == .focus(remaining: runningFocusDuration),
            "selecting a preset must never itself alter the running segment — it stages, exactly like a hand-edited field"
        )

        await wiring.settingsController.commitOnClose()
        try await Task.sleep(for: .milliseconds(30))
        #expect(
            controller.state == .focus(remaining: runningFocusDuration),
            "even once committed, the change must not retroactively alter the ALREADY-running segment — AC-06 governs when it takes effect"
        )
        #expect(controller.hasPendingSegmentRhythmChange, "the committed preset change must be stated as pending for the next segment")
    }

    @Test("committing a rhythm edit persists via the real SettingsStore, sharing the session's container (AC-12)")
    func commitPersistsViaTheRealStoreSharingOneContainer() async throws {
        let container = try makeTestContainer()
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let sessionStore = SessionStore(container: container)
        let settingsStore = SettingsStore(container: container)
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar,
            store: sessionStore, settingsStore: settingsStore, enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )

        wiring.settingsController.selectPreset(.sprint)
        await wiring.settingsController.commitOnClose()
        try await Task.sleep(for: .milliseconds(30))

        // Read back through a SEPARATE SettingsStore over the SAME container — proves the write
        // landed in the one physical store session-persistence already uses, not a second location.
        let reread = SettingsStore(container: container)
        let persisted = try await reread.loadSettings()
        #expect(persisted?.focusDuration == RhythmPreset.sprint.focusDuration)
        #expect(wiring.coordinator.consecutiveSettingsWriteFailures == 0)
    }

    @Test("quitting and relaunching against the same on-disk container offers the same rhythm back (AC-02)")
    func relaunchOffersTheSameRhythmBack() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-settings-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) } // review round 11, R11-9
        let url = dir.appendingPathComponent("store.sqlite")

        do {
            let container = try makeTestContainer(at: url)
            let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
            let wiring = await AppComposition.wirePersistenceForTesting(
                controller: controller, menuBar: menuBar,
                store: SessionStore(container: container), settingsStore: SettingsStore(container: container),
                enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
                notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
            )
            wiring.settingsController.selectPreset(.classic)
            await wiring.settingsController.commitOnClose()
            try await Task.sleep(for: .milliseconds(30))
        }

        // A fresh process, same on-disk container.
        let reopenedContainer = try makeTestContainer(at: url)
        let (reopenedController, reopenedMenuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let relaunched = await AppComposition.wirePersistenceForTesting(
            controller: reopenedController, menuBar: reopenedMenuBar,
            store: SessionStore(container: reopenedContainer), settingsStore: SettingsStore(container: reopenedContainer),
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )

        #expect(relaunched.settingsController.focusDuration == RhythmPreset.classic.focusDuration)
        #expect(relaunched.settingsController.activeRhythm == .preset(.classic))
    }

    @Test("no settingsStore given (in-memory-fallback shape) still loads Deep Work defaults with no crash")
    func noSettingsStoreDegradesToDeepWorkDefaults() async throws {
        let container = try makeTestContainer()
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar,
            store: SessionStore(container: container), enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )

        #expect(wiring.settingsController.focusDuration == RhythmPreset.deepWork.focusDuration)
    }

    @Test("the popover's Settings affordance, as wired by wirePersistence, actually opens the singleton window (AC-01b, review round 4, F6)")
    func popoverSettingsAffordanceOpensTheRealWindow() async throws {
        let container = try makeTestContainer()
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar,
            store: SessionStore(container: container), settingsStore: SettingsStore(container: container),
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )

        // Structural half: the REAL composed popover (not one the test builds separately) must be
        // hosting the Settings control. Counted, not measured: this used to compare the composed
        // height with a popover built with `onOpenSettings: nil`, which stopped telling the two
        // apart when the footer gained the quit control — the row is there either way
        // (`PopoverViewQuitControlTests.quitSharesTheSettingsRow`). The idle composed popover hosts
        // the footer's controls and nothing else, so two means quit AND Settings…, one means the
        // swap lost its `onOpenSettings:`.
        let contentView = try #require(menuBar.popoverContentView)
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 300, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = contentView
        contentView.layoutSubtreeIfNeeded()
        #expect(
            findAllButtons(in: contentView).count == 2,
            "the composed popover must actually be hosting the Settings affordance beside the quit control, not a version without it"
        )

        // Behavioral half: invoke the EXACT closure instance `wirePersistence` passed as
        // `onOpenSettings` — proving it is wired to `settingsWindowController.show()`, not just
        // present in the rendered tree. A mutation deleting the second `setPopoverContent` swap (or
        // its `onOpenSettings:` argument) fails the structural half above; a mutation that keeps the
        // swap but breaks what the closure DOES fails this half.
        defer { wiring.settingsWindowController.window?.close() } // review round 9, R9-6
        #expect(!wiring.settingsWindowController.hasWindow)
        wiring.openSettingsAction()
        #expect(wiring.settingsWindowController.hasWindow, "the popover's Settings affordance must open the singleton settings window")
    }

    @Test("the popover's REAL, rendered \"Settings…\" NSButton — not the composed closure invoked directly — opens the singleton window (review round 5, NEW-1a)")
    func popoverRenderedSettingsButtonOpensTheRealWindow() async throws {
        let container = try makeTestContainer()
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar,
            store: SessionStore(container: container), settingsStore: SettingsStore(container: container),
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )

        let contentView = try #require(menuBar.popoverContentView)
        // A bare `NSHostingView`, never placed in a window, does not fully materialize SwiftUI's
        // AppKit backing store — mirrors why `SettingsWindowControllerTests` hosts its content in a
        // real `NSWindow` rather than inspecting a detached view.
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 300, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = contentView
        contentView.layoutSubtreeIfNeeded()
        let buttons = findAllButtons(in: contentView)
        // The footer's two: the quit control first, "Settings…" last (render order, pinned in
        // isolation by `PopoverViewQuitControlTests.quitAndSettingsAreSeparateControls`). `#require`,
        // not `#expect`: a click on the wrong one of the two would be a click on quit.
        try #require(buttons.count == 2, "the idle popover renders exactly two real NSButtons — the footer's quit control and \"Settings…\"; got \(buttons.count)")
        var quits = 0
        menuBar.quitApp = { quits += 1 }
        let settingsButton = try #require(buttons.last)
        // NOT `settingsButton.title == "Settings…"` (attempted, review round 10, R10 minors — B3):
        // `findAllButtons`'s own doc explains why — SwiftUI's AppKit-backed Button renders its label
        // as a nested SwiftUI text layer, not AppKit's own `title` property, so `.title` comes back
        // empty headlessly regardless of what the button actually shows. Unlike the ⌘, `NSMenuItem`
        // R9-9 pinned (a genuine AppKit control), this one has no text-based assertion available
        // outside a real window-server connection.

        defer { wiring.settingsWindowController.window?.close() } // review round 9, R9-6
        #expect(!wiring.settingsWindowController.hasWindow)
        settingsButton.performClick(nil)
        #expect(
            wiring.settingsWindowController.hasWindow,
            "clicking the ACTUAL rendered button — not calling openSettingsAction() directly — must open the settings window; a decoy action swapped onto the button while openSettingsAction stays intact would only be caught here"
        )
        #expect(quits == 0, "the Settings… control must not quit")
    }

    /// The quit control exists from the first popover on, before any persistence wiring: a launch
    /// whose wiring never completes is exactly when the Engineer needs a way out.
    @Test("the popover makeMenuBar installs already carries the quit control, and a real click on it calls the controller's quitApp (fix 2026-12-18-no-way-to-quit)")
    func placeholderPopoverQuitControlQuits() throws {
        let (_, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        var quits = 0
        menuBar.quitApp = { quits += 1 }

        let contentView = try #require(menuBar.popoverContentView)
        // Hosted in a real window, as `popoverRenderedSettingsButtonOpensTheRealWindow` explains.
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 300, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = contentView
        contentView.layoutSubtreeIfNeeded()
        let buttons = findAllButtons(in: contentView)
        try #require(buttons.count == 1, "the placeholder popover renders exactly one real NSButton — the quit control; got \(buttons.count)")

        buttons[0].performClick(nil)

        #expect(quits == 1)
    }

    @Test("the popover wirePersistence installs keeps the quit control, and a real click on it quits without opening settings (fix 2026-12-18-no-way-to-quit)")
    func wiredPopoverQuitControlQuits() async throws {
        let container = try makeTestContainer()
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar,
            store: SessionStore(container: container), settingsStore: SettingsStore(container: container),
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )
        // Replaced AFTER the wiring built the popover: the control must read `quitApp` when it is
        // clicked, or this replacement would come too late and the click would end the test host.
        var quits = 0
        menuBar.quitApp = { quits += 1 }

        let contentView = try #require(menuBar.popoverContentView)
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 300, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = contentView
        contentView.layoutSubtreeIfNeeded()
        let buttons = findAllButtons(in: contentView)
        try #require(buttons.count == 2, "the wired idle popover renders the footer's two controls; got \(buttons.count)")

        defer { wiring.settingsWindowController.window?.close() }
        buttons[0].performClick(nil)

        #expect(quits == 1)
        #expect(!wiring.settingsWindowController.hasWindow, "the quit control must not open settings")
    }

    @Test("after wirePersistence the status item's menu carries Settings…, and choosing it opens the singleton window (fix 2026-12-18-no-way-to-quit)")
    func wiredStatusItemMenuOpensSettings() async throws {
        let container = try makeTestContainer()
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        #expect(
            !menuBar.makeContextMenu().items.contains { $0.title == MenuBarController.settingsMenuItemTitle },
            "sanity: before the wiring there is no settings window to open, so no item"
        )
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar,
            store: SessionStore(container: container), settingsStore: SettingsStore(container: container),
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )
        defer { wiring.settingsWindowController.window?.close() }

        let item = try #require(
            menuBar.makeContextMenu().items.first { $0.title == MenuBarController.settingsMenuItemTitle },
            "wirePersistence must give the status item's menu its settings action"
        )
        #expect(!wiring.settingsWindowController.hasWindow)
        let target = try #require(item.target as? NSObject)
        _ = target.perform(try #require(item.action), with: item)

        #expect(wiring.settingsWindowController.hasWindow, "the menu's Settings… must open the singleton settings window")
    }

    @Test("wirePersistence wires the settings window's resyncContent hook to the SAME form model its content renders (round 6, RD6-11; composition-level coverage, review round 7, R7-4)")
    func wirePersistenceWiresResyncContentToTheRealFormModel() async throws {
        let container = try makeTestContainer()
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar,
            store: SessionStore(container: container), settingsStore: SettingsStore(container: container),
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )

        defer { wiring.settingsWindowController.window?.close() } // review round 9, R9-6
        wiring.settingsWindowController.show()

        // An invalid entry, staged directly on the SAME `SettingsFormModel` instance
        // `wirePersistence` handed to the window's content — left uncommitted-to-the-controller
        // (it never passes validation) but still sitting in the model's own text/error state.
        wiring.settingsFormModel.focusText = "-5"
        wiring.settingsFormModel.commitFocusText()
        #expect(wiring.settingsFormModel.focusError != nil, "sanity: the model must have refused the value")

        wiring.settingsWindowController.window?.performClose(nil)
        try await Task.sleep(for: .milliseconds(50))
        wiring.settingsWindowController.show()

        #expect(
            wiring.settingsFormModel.focusText != "-5",
            "reopening through the REAL production wiring must resync the field text from the stored rhythm — removing wirePersistence's own `resyncContent` assignment leaves the rejected \"-5\" showing forever, with the whole gate otherwise green"
        )
        #expect(wiring.settingsFormModel.focusError == nil, "reopening must clear the stale inline error along with the stale text")
    }

    @Test("wirePersistence wires the settings window's onWillShow to refresh the pending notice before it opens (review round 4, F15)")
    func settingsWindowRefreshesNoticeBeforeShowing() async throws {
        let container = try makeTestContainer()
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar,
            store: SessionStore(container: container), settingsStore: SettingsStore(container: container),
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )
        #expect(wiring.coordinator.pendingNotice == nil)

        // Seed a notice directly into the STORE, through a separate instance over the SAME
        // container — bypassing the coordinator entirely, so `pendingNotice` stays nil until
        // something actually re-reads the store. Only a genuine pre-show refresh (not merely
        // `pendingNotice` already having been set some other way) can pick this up.
        try await SessionStore(container: container).setNoticePending(.damagedHistory, true)
        #expect(wiring.coordinator.pendingNotice == nil, "seeding the store directly must not itself update the coordinator's cached notice")

        defer { wiring.settingsWindowController.window?.close() } // review round 9, R9-6
        wiring.settingsWindowController.show()
        // Bounded poll, not a fixed sleep: the refresh lands on a @MainActor hop this test does not
        // own, and a 30 ms guess here was measured red in 2 of 4 clean-tree runs (review round 4,
        // R4-F9). `eventually` returns as soon as the hop actually runs.
        let refreshed = await eventually { wiring.coordinator.pendingNotice == .damagedHistory }
        #expect(
            refreshed,
            "show() must have refreshed the pending notice via the wired onWillShow hook, picking up what only the store knew"
        )
    }

    @Test("AppComposition.resolveLaunchStores — the exact function applicationDidFinishLaunching calls — shares ONE physical container between the session and settings stores, not a second location (AC-12, review round 4 F7; superseding the check-single-settings-container.sh text scan, review round 14, R14-AC12)")
    func launchProductionStoreWiringSharesOnePhysicalContainer() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-makestores-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) } // review round 11, R11-9
        let url = dir.appendingPathComponent("store.sqlite")

        // The REAL production entry point — `applicationDidFinishLaunching` calls this exact
        // function and nothing else for store construction (review round 14, R14-AC12) — not a
        // container the test builds and hands in, which is what every other test in this suite
        // does and why a second-container mutation in production wiring was previously undetected
        // by anything. This is BEHAVIORAL, not a source-text pattern match: it cannot be defeated
        // by type inference, aliasing, or any other syntactic bypass, because it never reads
        // source at all — only whether the write actually round-trips through one physical file.
        let (controller, _) = AppComposition.makeMenuBar(clock: TestClock())
        guard let (_, stores, _) = AppComposition.resolveLaunchStores(controller: controller, clock: SystemClock(), url: url) else {
            Issue.record("resolveLaunchStores must succeed against a writable scratch URL")
            return
        }

        try await stores.session.saveLiveSnapshot(
            makeSnapshot(state: .focus(remaining: .seconds(1500)), capturedAt: Date()), markingPending: nil
        )
        try await stores.settings.saveSettings(AppSettings(
            focusDuration: .seconds(1234), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: true, autoStartEnabled: false
        ))

        // Reopen the SAME url from scratch, through wholly independent store instances. If
        // `resolveLaunchStores` (or anything it calls) ever constructed a second container for
        // settings, this settings read would come back nil (or from a different, undiscovered
        // location) while the session read still succeeds — exactly the drift a mutation there
        // would introduce with the gate otherwise green.
        let reopened = try AppComposition.makeStoreContainer(url: url)
        let rereadSession = SessionStore(container: reopened.container)
        let rereadSettings = SettingsStore(container: reopened.container)
        let liveSnapshot = try await rereadSession.loadLiveSnapshot()
        let persistedSettings = try await rereadSettings.loadSettings()

        #expect(liveSnapshot != nil, "the session write must be visible through the one physical container")
        #expect(
            persistedSettings?.focusDuration == .seconds(1234),
            "the settings write must be visible through the SAME physical container the session store used — a second location would leave this nil"
        )
    }

    /// The sibling gap the test above leaves open (review round 15, stage-1 + stage-2, independently
    /// found): it discards `resolveLaunchStores`' third return value (the coordinator) entirely, so
    /// nothing exercises whether `storeIsDurable: resolved.isDurable` and `settingsStore:
    /// stores.settings` at `resolveLaunchStores`' own `makePersistence(...)` call are threaded
    /// through correctly, rather than a hardcoded `true`
    /// or a dropped/`nil` settings store — both mutation-proven this round to leave `make test`
    /// green through the OTHER test alone. Both are exactly the F02 class of defect (AC-10/AC-11):
    /// a hardcoded `storeIsDurable: true` means a genuinely degraded launch never warns the
    /// Engineer, and a dropped `settingsStore` means every launch silently reads Deep Work's
    /// defaults regardless of what was actually stored (AC-02).
    ///
    /// Forces `makeStoreContainer`'s REAL fallback path — not a hand-passed `storeIsDurable: false`,
    /// which every other degraded-store test in this file uses and which proves nothing about
    /// whether `resolveLaunchStores` itself threads the resolved value through — by pointing the
    /// store URL INSIDE a path segment that is a plain FILE, not a directory: SwiftData cannot open
    /// a store there, so `try? ModelContainer(...)` genuinely returns `nil` and
    /// `makeStoreContainer` takes its in-memory-fallback branch for real.
    @Test("AppComposition.resolveLaunchStores threads BOTH storeIsDurable and settingsStore into the coordinator it returns — not just shares a physical container (AC-02/AC-10/AC-11, review round 15)")
    func launchProductionStoreWiringThreadsDurabilityAndSettingsStoreIntoTheCoordinator() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-degraded-launch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let blockingFile = dir.appendingPathComponent("blocks-the-directory")
        try Data().write(to: blockingFile)
        // A path segment UNDER a plain file — not a directory FocusData could ever create a store
        // inside.
        let url = blockingFile.appendingPathComponent("store.sqlite")

        let (controller, _) = AppComposition.makeMenuBar(clock: TestClock())
        let launch = try #require(AppComposition.resolveLaunchStores(controller: controller, clock: SystemClock(), url: url))
        #expect(!launch.resolved.isDurable, "sanity: this URL must genuinely force the in-memory fallback, or this test proves nothing about the durability half below")

        await launch.coordinator.refreshPendingNotice()
        #expect(
            launch.coordinator.pendingNotice == .historyUnavailable,
            "storeIsDurable must be threaded from the resolved container into the coordinator's markStoreNotDurable() — a hardcoded storeIsDurable: true at the production call site would leave the Engineer unwarned on a genuinely degraded launch (AC-11, the F02 class)"
        )

        // settingsStore threading, separately: write through the SAME settings store this launch
        // resolved (still the in-memory container — writes succeed, nothing survives quit, which
        // is exactly why the durability warning above matters), then read it back through the
        // coordinator's own launch-load path.
        try await launch.stores.settings.saveSettings(AppSettings(
            focusDuration: .seconds(1234), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: true, autoStartEnabled: false
        ))
        let loaded = await launch.coordinator.loadSettingsAtLaunch()
        #expect(
            loaded.focusDuration == .seconds(1234),
            "settingsStore must be threaded into the coordinator, not dropped or nil'd — a nil settingsStore silently falls back to Deep Work's defaults, with the gate green, regardless of what was actually stored (AC-02)"
        )
    }

    /// Closes the gap `launchProductionStoreWiringThreadsDurabilityAndSettingsStoreIntoTheCoordinator`
    /// above leaves open (review round 17, test-adequacy — CONFIRMED by mutation AND `xccov`
    /// coverage, which measured 0% on the closure this replaced): `applicationDidFinishLaunching`'s
    /// Task tail used to make FOUR separate assignments from `wirePersistence` + `installAppMenu`'s
    /// results; dropping the LAST two (`settingsWindowController`, `settingsMenuTarget`) while
    /// keeping the first two left the whole app bundle green, silently reintroducing F12 (a ⌘Q
    /// during an in-flight settings commit no longer waits, since `handleShouldTerminate` derives
    /// `awaitingSettingsCommit` from a `nil` window controller) and breaking the ⌘, command (an
    /// `NSMenuItem`'s `target` is not itself a strong reference). `AppComposition.completeLaunchWiring`
    /// — the function that now replaces those four assignments with one — bundles `wirePersistence`
    /// and `installAppMenu` together specifically so this can call it directly and prove the
    /// returned menu target genuinely opens the SAME `settingsWindowController` instance the same
    /// call produced, not a decoy or a detached one.
    @Test("AppComposition.completeLaunchWiring — the exact function applicationDidFinishLaunching's Task tail calls — retains a menu target that opens THIS launch's settings window, not a detached one (AC-01b, review round 17)")
    func completeLaunchWiringMenuTargetOpensTheSameWindowController() async throws {
        let originalMainMenu = NSApp.mainMenu
        defer { NSApp.mainMenu = originalMainMenu }
        NSApp.mainMenu = nil

        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-launchtail-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("store.sqlite")

        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let launch = try #require(AppComposition.resolveLaunchStores(controller: controller, clock: SystemClock(), url: url))
        // review round 4, R4-F10: a fake, never `UserDefaults.standard` — otherwise this test writes
        // the boundary keys into the SHIPPED app's own `com.focusbar.app` defaults.
        let boundaryStore = FakeNotePromptBoundaryStoring()
        let launchRestore = AppComposition.makeLaunchRestoreTask(
            coordinator: launch.coordinator, sessionStore: launch.stores.session,
            enrichmentStore: launch.stores.enrichment, notePromptBoundaryStore: boundaryStore
        )

        let tail = await AppComposition.completeLaunchWiring(
            controller: controller, menuBar: menuBar, coordinator: launch.coordinator,
            launchRestore: launchRestore, enrichmentStore: launch.stores.enrichment,
            todayModel: AppComposition.makeTodayModelForTesting(coordinator: launch.coordinator),
            appChrome: .forTesting(), globalShortcuts: .forTesting(), welcome: .forTesting()
        )
        defer { tail.settingsWindowController.window?.close() }

        let settingsItem = try #require(NSApp.mainMenu?.items.first?.submenu?.items.first { $0.keyEquivalent == "," })
        #expect(
            settingsItem.target === tail.settingsMenuTarget,
            "the installed menu item must carry THIS launch's own menu target — a dropped or swapped assignment would leave this nil or a different instance"
        )

        #expect(!tail.settingsWindowController.hasWindow, "sanity: no window yet")
        _ = settingsItem.target?.perform(settingsItem.action, with: settingsItem)
        #expect(
            tail.settingsWindowController.hasWindow,
            "the ⌘, command, dispatched exactly as AppKit would, must open THIS launch's settingsWindowController — a menu target retaining a DIFFERENT (detached) window controller would leave this false while the menu item itself still fires"
        )
    }

    @Test("the Cmd+, app menu opens the singleton settings window")
    func settingsMenuCommandOpensTheWindow() throws {
        let settingsController = SettingsController(loaded: AppSettings(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: true, autoStartEnabled: false
        ))
        let windowController = SettingsWindowController(settingsController: settingsController) { AnyView(EmptyView()) }
        defer { windowController.window?.close() } // review round 9, R9-6
        var opened = false
        let target = SettingsMenuTarget {
            windowController.show()
            opened = true
        }
        let menu = AppComposition.makeAppMenu(target: target)

        let settingsItem = menu.items.first?.submenu?.items.first { $0.keyEquivalent == "," }
        #expect(settingsItem != nil)
        #expect(settingsItem?.keyEquivalentModifierMask == .command)
        #expect(
            settingsItem?.title == "Settings…",
            "AC-01b's only named settings entry point must read as a settings command (review round 9, R9-9 — this string was placeholder-reducible with the gate green)"
        )

        _ = target.perform(try #require(settingsItem?.action), with: nil)
        #expect(opened)
        #expect(windowController.hasWindow)
    }

    @Test("the ⌘, menu item's OWN target/action actually routes to the settings target — not proven merely by calling target.perform directly (review round 5, NEW-1a)")
    func settingsMenuItemRoutesThroughItsOwnTargetAssignment() throws {
        let settingsController = SettingsController(loaded: AppSettings(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: true, autoStartEnabled: false
        ))
        let windowController = SettingsWindowController(settingsController: settingsController) { AnyView(EmptyView()) }
        defer { windowController.window?.close() } // review round 9, R9-6
        let target = SettingsMenuTarget { windowController.show() }
        let menu = AppComposition.makeAppMenu(target: target)
        let settingsItem = try #require(menu.items.first?.submenu?.items.first { $0.keyEquivalent == "," })

        // Deleting `settingsItem.target = target` in `makeAppMenu` leaves `settingsItem.target`
        // `nil` — this is the assertion that actually catches that, unlike calling
        // `target.perform(...)` directly above, which is invariant to whether the item's own
        // `target` property was ever set.
        #expect(settingsItem.target === target, "the menu item itself must carry the target — without it, NSMenuItem validation with a nil target and no responder in the chain silently disables the item")

        // Dispatched exactly as AppKit would when the Engineer presses ⌘, — through the item's own
        // target/action pair, not by calling the target directly.
        _ = settingsItem.target?.perform(settingsItem.action, with: settingsItem)
        #expect(windowController.hasWindow, "the menu item's own target/action must route to opening the settings window")
    }

    @Test("installAppMenu — the seam applicationDidFinishLaunching calls — actually assigns NSApp.mainMenu, not only builds a menu nobody installs (AC-01b, review round 8, R8-4a)")
    func installAppMenuAssignsNSAppMainMenu() throws {
        let originalMainMenu = NSApp.mainMenu
        defer { NSApp.mainMenu = originalMainMenu }

        let settingsController = SettingsController(loaded: AppSettings(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: true, autoStartEnabled: false
        ))
        let windowController = SettingsWindowController(settingsController: settingsController) { AnyView(EmptyView()) }
        defer { windowController.window?.close() } // review round 9, R9-6
        NSApp.mainMenu = nil

        let target = AppComposition.installAppMenu(windowController: windowController)

        let settingsItem = try #require(NSApp.mainMenu?.items.first?.submenu?.items.first { $0.keyEquivalent == "," })
        #expect(settingsItem.target === target, "the installed menu must carry the same target this call returned")
        _ = settingsItem.target?.perform(settingsItem.action, with: settingsItem)
        #expect(windowController.hasWindow, "invoking the item actually installed on NSApp.mainMenu must route to the real window controller")
    }

    /// ⌘Q had no item to carry it: the menu held "Settings…" alone, so the key equivalent the
    /// README promised did nothing (fix record 2026-12-18-no-way-to-quit). The action is asserted
    /// by selector and never performed — performing it would end the test host.
    @Test("the app menu carries a Quit FocusBar item on ⌘Q that sends terminate: up the responder chain")
    func appMenuCarriesQuit() throws {
        let target = SettingsMenuTarget {}
        let menu = AppComposition.makeAppMenu(target: target)

        let items = try #require(menu.items.first?.submenu?.items)
        let quitItem = try #require(items.first { $0.keyEquivalent == "q" }, "the app menu must carry a ⌘Q item")
        #expect(quitItem.keyEquivalentModifierMask == .command)
        #expect(quitItem.title == "Quit FocusBar")
        #expect(quitItem.action == #selector(NSApplication.terminate(_:)))
        #expect(quitItem.target == nil, "a nil target sends terminate: to NSApp through the responder chain")
        #expect(items.contains { $0.keyEquivalent == "," }, "the settings item must still be there")
    }
}

/// A session store whose history GROWS the first time `loadLiveSnapshot()` is called — i.e. during
/// `restore()`, modelling AC-08's own scenario: a focus that finished while the app was closed is
/// reconciled at launch and lands in history mid-restore.
///
/// This is what makes the note-prompt boundary's ordering observable. If the boundary is fixed
/// BEFORE `restore()` runs, it names the pre-existing session and the reconciled one stays eligible.
/// If it is fixed after, it swallows the reconciled session — exactly the AC-08 break R3-F3 was
/// raised for, and the one round 4 (R4-F1) found the production call site still exposed to.
actor ReconcilingDuringRestoreSessionStoring: SessionStoring {

    /// Explicit no-op (review round 4, R4-F3): the protocol no longer provides a default, because
    /// that default silently won dispatch over `SessionStore`'s real implementation and made AC-14's
    /// persisted intent a no-op in production. A double that genuinely does not care about title
    /// writes says so here, in one line, where it is visible.
    func updateSessionTitle(_ title: String, for sessionID: UUID) async throws {}
    let preExisting: FocusSession
    let reconciledDuringRestore: FocusSession
    private var history: [FocusSession]

    init(preExisting: FocusSession, reconciledDuringRestore: FocusSession) {
        self.preExisting = preExisting
        self.reconciledDuringRestore = reconciledDuringRestore
        self.history = [preExisting]
    }

    func loadLiveSnapshot() async throws -> Snapshot? {
        // restore()'s first read — the reconcile "discovers" the finished focus here.
        history = [preExisting, reconciledDuringRestore]
        return nil
    }

    func saveLiveSnapshot(_ snapshot: Snapshot, markingPending notice: PendingNotice?) async throws {}
    func recordCompletedFocus(
        _ session: FocusSession, advancingTo snapshot: Snapshot, markingPending notice: PendingNotice?
    ) async throws {}
    func loadHistory() async throws -> HistoryLoadResult {
        HistoryLoadResult(sessions: history, hadDamagedRecords: false)
    }
    func setNoticePending(_ notice: PendingNotice, _ isPending: Bool) async throws {}
    func pendingNotices() async throws -> Set<PendingNotice> { [] }
}

/// Counts how many times the boundary is actually ESTABLISHED — i.e. how many times a caller got
/// past the "once, ever" guard and wrote the cutoff.
///
/// Round 5 (R5-F1) needed this because the round-4 guard was a per-INSTANCE `Task`, while production
/// establishes the boundary from two different `NotePromptModel`s. Asserting the resulting id alone
/// cannot see that bug: both writers usually compute the same id, so the race is invisible until the
/// day one of them reads history after `restore()` has written to it. Counting the writes makes the
/// "once, ever" claim itself observable rather than its usual outcome.
final class CountingNotePromptBoundaryStoring: NotePromptBoundaryStoring {
    var notePromptBoundaryEstablished = false
    private(set) var establishmentWrites = 0
    private var storedSessionID: UUID?

    var notePromptBoundarySessionID: UUID? {
        get { storedSessionID }
        set {
            storedSessionID = newValue
            establishmentWrites += 1
        }
    }
}

/// A session store whose `loadHistory()` genuinely suspends, so a second caller reaching the
/// boundary guard DURING the first caller's history read is scheduled rather than hypothetical.
/// Not "the exact interleaving `applicationDidFinishLaunching` produces" (corrected, review round 7,
/// R7-F7 — R6-F15 corrected the using test's comment and left this one): the test using it reaches
/// the guard through `completeLaunchWiring` BEFORE `makeLaunchRestoreTask`'s Task is scheduled, the
/// mirror image of production's order. See
/// `LaunchRestoreBoundaryOrderingTests.concurrentLaunchEstablishmentsEstablishTheBoundaryOnce`.
actor SuspendingHistorySessionStoring: SessionStoring {
    func updateSessionTitle(_ title: String, for sessionID: UUID) async throws {}

    private let session: FocusSession

    init(session: FocusSession) { self.session = session }

    func loadLiveSnapshot() async throws -> Snapshot? { nil }
    func saveLiveSnapshot(_ snapshot: Snapshot, markingPending notice: PendingNotice?) async throws {}
    func recordCompletedFocus(
        _ session: FocusSession, advancingTo snapshot: Snapshot, markingPending notice: PendingNotice?
    ) async throws {}
    func loadHistory() async throws -> HistoryLoadResult {
        // Three real suspension points: long enough that a concurrent caller on the main actor
        // reaches the boundary guard before this read returns and sets the flag. Not instrumented
        // with a read counter (review round 6, R6-F15 removed one that was never asserted): both
        // the boundary establishment AND `restore()`'s own `checkHistoryForDamage()` (on this
        // fresh-install path) call `loadHistory()`, so a raw count cannot distinguish "the guard was
        // raced around" from "the ordinary second read `restore()` always makes" — `establishmentWrites`
        // below is the count that actually discriminates the defect this test pins.
        await Task.yield()
        await Task.yield()
        await Task.yield()
        return HistoryLoadResult(sessions: [session], hadDamagedRecords: false)
    }
    func setNoticePending(_ notice: PendingNotice, _ isPending: Bool) async throws {}
    func pendingNotices() async throws -> Set<PendingNotice> { [] }
}

@Suite("AppComposition.makeLaunchRestoreTask — note-prompt boundary ordering (AC-08/AC-12, review round 4 R4-F1)")
@MainActor
struct LaunchRestoreBoundaryOrderingTests {
    /// Round 5, R5-F1. The round-4 fix made `establishBoundaryIfNeeded()` reentrancy-safe with a
    /// per-instance in-flight `Task` — but production built TWO `NotePromptModel`s over one boundary
    /// store (`makeLaunchRestoreTask`'s own, and the one `wirePersistence` built), so that guard
    /// serialised nothing between them and both could pass.
    ///
    /// Drives `completeLaunchWiring` — the function the delegate's Task tail calls — rather than
    /// `wirePersistence` directly (review round 7, R7-F1): round 6's version called `wirePersistence`
    /// with `notePrompt:` passed by hand, so it sat one hop BELOW the forwarding that round 7 then
    /// deleted with the gate green. That hop can no longer be deleted (every parameter on it is now
    /// required); this keeps the test on the production path in case a later edit adds a model
    /// construction back inside either function.
    @Test("two concurrent production establishments over one boundary store establish it ONCE")
    func concurrentLaunchEstablishmentsEstablishTheBoundaryOnce() async throws {
        let originalMainMenu = NSApp.mainMenu
        defer { NSApp.mainMenu = originalMainMenu }

        let existing = FocusSession(
            id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero,
            title: "finished before this run"
        )
        let store = SuspendingHistorySessionStoring(session: existing)
        let boundaryStore = CountingNotePromptBoundaryStoring()
        let controller = SessionController(clock: TestClock())
        let menuBar = MenuBarController(controller: controller)
        let enrichmentStore = NoOpSessionEnrichmentStoring()
        let coordinator = SessionPersistenceCoordinator(store: store, enrichmentStore: enrichmentStore)
        coordinator.attach(to: controller)

        // Not "exactly what `applicationDidFinishLaunching` does" (review round 6, R6-F15): this
        // test `await`s `completeLaunchWiring` from its own synchronous body, so the wiring reaches
        // `establishBoundaryIfNeeded()` BEFORE `launchRestore.task` has ever been scheduled — the
        // mirror image of production, where the restore Task is enqueued first. Both orders converge
        // on one write (asserted below); the claim of identity did not hold, so it is not made.
        let launchRestore = AppComposition.makeLaunchRestoreTask(
            coordinator: coordinator, sessionStore: store, enrichmentStore: enrichmentStore,
            notePromptBoundaryStore: boundaryStore
        )
        let tail = await AppComposition.completeLaunchWiring(
            controller: controller, menuBar: menuBar, coordinator: coordinator,
            launchRestore: launchRestore, enrichmentStore: enrichmentStore,
            todayModel: AppComposition.makeTodayModelForTesting(coordinator: coordinator),
            appChrome: .forTesting(), globalShortcuts: .forTesting(), welcome: .forTesting()
        )
        defer { tail.settingsWindowController.window?.close() }
        await launchRestore.task.value

        #expect(
            boundaryStore.establishmentWrites == 1,
            "the boundary must be established ONCE, ever — \(boundaryStore.establishmentWrites) writes means two callers passed the guard, and the later one fixes the cutoff against a history that may already include a session reconciled by restore() (AC-08)"
        )
        #expect(
            boundaryStore.notePromptBoundarySessionID == existing.id,
            "the surviving boundary must still name the pre-restore session"
        )
    }

    /// The regression test round 4 (R4-F1) found missing. Round 3's own test called
    /// `establishBoundaryIfNeeded()` BY HAND and then swapped the stub history — its comment even
    /// conceded it "models" the wiring. That pins the model's arithmetic, not the wiring: deleting
    /// the production call left the whole app bundle green.
    ///
    /// This drives `AppComposition.makeLaunchRestoreTask`, the exact function
    /// `applicationDidFinishLaunching` now calls, and lets the store itself add the session during
    /// `restore()`. Nothing here orders anything by hand — the ordering under test is the
    /// production one.
    @Test("the boundary is fixed against PRE-restore history, so a focus reconciled during restore stays eligible")
    func boundaryIsEstablishedBeforeRestoreRuns() async throws {
        let preExisting = FocusSession(
            id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero,
            title: "finished before this run"
        )
        let reconciled = FocusSession(
            id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero,
            title: "reconciled during restore"
        )
        let store = ReconcilingDuringRestoreSessionStoring(
            preExisting: preExisting, reconciledDuringRestore: reconciled
        )
        let boundaryStore = FakeNotePromptBoundaryStoring(established: false)
        let controller = SessionController(clock: TestClock())
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        await AppComposition.makeLaunchRestoreTask(
            coordinator: coordinator,
            sessionStore: store,
            enrichmentStore: NoOpSessionEnrichmentStoring(),
            notePromptBoundaryStore: boundaryStore
        ).task.value

        #expect(
            boundaryStore.notePromptBoundaryEstablished,
            "makeLaunchRestoreTask must establish the boundary — deleting that call is what round 4 found the gate could not notice"
        )
        #expect(
            boundaryStore.notePromptBoundarySessionID == preExisting.id,
            "the boundary must name the session that predates this run; naming the reconciled one means it was fixed AFTER restore wrote, which permanently swallows AC-08's focus"
        )
        #expect(
            boundaryStore.notePromptBoundarySessionID != reconciled.id,
            "the focus reconciled during restore must NOT be inside the boundary — AC-08 requires it stay eligible for the note prompt"
        )
    }

    /// `makeLaunchRestoreTask` used to take a SECOND, optional `coordinatorForNotePrompt` parameter
    /// alongside its own non-optional `coordinator:` — every call site (production included) passed
    /// the same value to both, but both test call sites above omit the optional one, so production's
    /// shape (a note-prompt model that actually routes writes through the coordinator, counting
    /// failures for AC-10) ran in no test at all. Now that the note-prompt model is built from the
    /// one `coordinator:` parameter directly (review round 6, R6-F4), this drives a write through
    /// `makeLaunchRestoreTask(...).notePrompt` and proves it reaches THIS coordinator. (Since review
    /// round 7, R7-F2, `NotePromptModel` cannot be built without a coordinator at all; what this
    /// still pins is that it is the one passed in, not another instance whose counters nobody reads.)
    @Test("makeLaunchRestoreTask's note-prompt model routes writes through the SAME coordinator, counting a failure (AC-10, review round 6 R6-F4)")
    func noteModelFromMakeLaunchRestoreTaskRoutesThroughTheCoordinator() async throws {
        let session = FocusSession(
            id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "x"
        )
        let sessionStore = SpySessionStoring()
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [session], hadDamagedRecords: false))
        let enrichmentStore = ThrowingNotePromptEnrichmentStoring()
        let coordinator = SessionPersistenceCoordinator(store: sessionStore, enrichmentStore: enrichmentStore)

        let launchRestore = AppComposition.makeLaunchRestoreTask(
            coordinator: coordinator, sessionStore: sessionStore, enrichmentStore: enrichmentStore,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )
        await launchRestore.task.value
        await launchRestore.notePrompt.refresh()
        await launchRestore.notePrompt.submit("wrote the report")

        #expect(
            coordinator.consecutiveEnrichmentWriteFailures == 1,
            "a note-attach write that throws must be counted by the coordinator makeLaunchRestoreTask was given — a model wired to any other coordinator leaves this at 0 and AC-10's notice silent"
        )
        #expect(coordinator.pendingNotice == .enrichmentWriteFailure)
    }
}


/// What `wirePersistence` hands the two SwiftUI surfaces it installs, observed on those surfaces —
/// over a REAL on-disk enrichment store, because `NoOpSessionEnrichmentStoring` answers "resolved"
/// for every session and holds no history, so a test over it cannot tell a wired note prompt or
/// autocomplete from a missing one (review round 8, R8-F1/R8-F2).
///
/// Round 7 made every argument on the composition FUNCTIONS required, but the view initialisers
/// those functions call still defaulted their inputs: dropping `notePrompt:`, `enrichmentStore:` or
/// `persistence:` from the final `PopoverView` swap, or `notificationSoundModel:` / `persistence:`
/// from the settings window's `SettingsView`, each compiled with the full bundle green (mutations
/// B3b, B4, B5, B8, B9, executed round 8) — the note prompt, autocomplete, the popover's notice
/// banner, the Notifications & Sound section, or the settings banner silently gone. The
/// initialisers now make each of those a compile error; these tests pin what the production
/// wiring actually renders, which the compiler cannot.
@MainActor
@Suite("Composition — the enrichment-aware surfaces wirePersistence installs (AC-03/AC-05/AC-10/AC-11/AC-12, review round 8 R8-F1/R8-F2)", .timeLimit(.minutes(1)))
struct CompositionEnrichmentSurfaceTests {

    private struct Launch {
        let controller: SessionController
        let menuBar: MenuBarController
        let wiring: AppComposition.PersistenceWiring
    }

    /// One on-disk store, both adapters and the coordinator built the way
    /// `resolveLaunchStores` builds them, then the production `wirePersistence` over them.
    private func launch(
        in dir: URL, seed: (SessionStore, SessionEnrichmentStore) async throws -> Void
    ) async throws -> Launch {
        let resolved = try AppComposition.makeStoreContainer(url: dir.appendingPathComponent("store.sqlite"))
        #expect(resolved.isDurable, "sanity: the on-disk store must have opened, not the in-memory fallback")
        let stores = AppComposition.makeStores(from: resolved)
        try await seed(stores.session, stores.enrichment)
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock())
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar,
            store: stores.session, settingsStore: stores.settings, enrichmentStore: stores.enrichment,
            storeIsDurable: resolved.isDurable,
            // Private, for the same reason `wirePersistenceInstallsTheWholeLaunchWiring` gives (F51).
            notificationCenter: NotificationCenter(),
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring()
        )
        await wiring.restored.value
        return Launch(controller: controller, menuBar: menuBar, wiring: wiring)
    }

    private func makeTempDir() throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-surfaces-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("an unnoted completed focus is offered in the popover wirePersistence installs once it opens (AC-12, R8-F2)")
    func wiredPopoverOffersTheNotePrompt() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = try await launch(in: dir) { sessionStore, _ in
            try await sessionStore.recordCompletedFocus(
                makeFocusSession(title: "deep work"), advancingTo: makeSnapshot(state: .idle)
            )
        }

        let closed = try #require(app.menuBar.popoverContentHeight)
        let hook = try #require(app.menuBar.onWillShowPopover, "sanity: the pre-open hook must be wired")
        hook()

        // Polled: the hook's refresh reaches the store on its own main-actor hop.
        let offered = await eventually { (app.menuBar.popoverContentHeight ?? 0) > closed }
        #expect(app.wiring.coordinator.pendingNotice == nil, "sanity: no notice banner is pending, so any growth is the note prompt")
        #expect(
            offered,
            "the popover wirePersistence installs must render the note prompt for an unnoted session — it grows only if the swap handed it the model makeLaunchRestoreTask built over the real enrichment store"
        )
    }

    @Test("typing a prefix of a recorded task name into the wired popover's real field renders suggestions (AC-03, R8-F2)")
    func wiredPopoverOffersAutocompleteFromTheRealStore() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = try await launch(in: dir) { _, enrichmentStore in
            try await enrichmentStore.recordTaskName("deep-work block")
        }

        let contentView = try #require(app.menuBar.popoverContentView)
        // Hosted in a real window, as `popoverRenderedSettingsButtonOpensTheRealWindow` explains.
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 300, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = contentView
        contentView.layoutSubtreeIfNeeded()
        let baseline = contentView.fittingSize.height

        let taskField = try #require(
            findAllTextFields(in: contentView).first { $0.placeholderString == "Task (optional)" },
            "sanity: the idle popover must render the real 'Task (optional)' field"
        )
        taskField.stringValue = "deep"
        taskField.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: taskField))

        // Polled: the picker's `.task` loads the names from the store on its own hop, and the typed
        // prefix only produces suggestions once that load has landed.
        let suggested = await eventually {
            contentView.layoutSubtreeIfNeeded()
            return contentView.fittingSize.height > baseline
        }
        #expect(
            suggested,
            "the wired popover's picker must read the REAL enrichment store — with the swap's enrichmentStore missing it falls back to NoOpSessionEnrichmentStoring and offers nothing"
        )
    }

    /// AC-05: a removed name "never appears in autocomplete again" (review round 19, R19-S1). The
    /// popover's hosted content outlives each open (`MenuBarController.onWillShowPopover`'s doc). In
    /// this test's window, which is never closed, a picker that loaded its names once kept offering a
    /// name removed in Settings (the RED run of round 19); that the real `NSPopover` does the same is
    /// reasoned from that doc, not reproduced in the app (labelled, review round 20, R20-Q3). Every
    /// earlier AC-05 test stopped at the store or the settings model. Driven here through the wired
    /// popover and the real pre-open hook — and, since round 20, on the FIRST layout after the hook
    /// (R20-S1) and against which names are shown, not only how many (R20-T1).
    @Test("a task name removed in Settings is no longer suggested by the already-built popover picker after the next popover open (AC-05, R19-S1)")
    func removedNameIsNoLongerSuggestedAfterTheNextPopoverOpen() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        var enrichment: SessionEnrichmentStore?
        let app = try await launch(in: dir) { _, enrichmentStore in
            try await enrichmentStore.recordTaskName("clover")
            try await enrichmentStore.recordTaskName("client x")
            enrichment = enrichmentStore
        }
        let store = try #require(enrichment)

        let contentView = try #require(app.menuBar.popoverContentView)
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 300, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = contentView
        contentView.layoutSubtreeIfNeeded()
        let baseline = contentView.fittingSize.height

        let taskField = try #require(
            findAllTextFields(in: contentView).first { $0.placeholderString == "Task (optional)" },
            "sanity: the idle popover must render the real 'Task (optional)' field"
        )
        func type(_ text: String) {
            taskField.stringValue = text
            taskField.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: taskField))
        }
        func height() -> CGFloat {
            contentView.layoutSubtreeIfNeeded()
            return contentView.fittingSize.height
        }

        // Height alone cannot tell WHICH names are shown (review round 20, R20-T1: clearing the typed
        // title on each open emptied the list and passed this test with no reload at all). So the
        // test measures a ONE-row height against a name that must survive the removal — "clo" matches
        // only "clover" — and a TWO-row height for "cl", before removing anything.
        type("clo")
        let oneRowShown = await eventually { height() > baseline }
        try #require(oneRowShown, "sanity: 'clo' must suggest 'clover'")
        let oneRow = height()
        type("cl")
        let twoRowsShown = await eventually { height() > oneRow }
        try #require(twoRowsShown, "sanity: before the removal, 'cl' must suggest both 'client x' and 'clover'")

        // The Engineer removes the name in Settings (the same store call the settings model makes),
        // then opens the popover again — still idle, so the picker is the same one.
        try await store.removeTaskName("client x")
        let hook = try #require(app.menuBar.onWillShowPopover, "sanity: the pre-open hook must be wired")
        hook()

        // The FIRST layout after the hook, with no wait (review round 20, R20-S1): the reload is an
        // async store read and the popover shows straight after the hook, so the stale "client x"
        // row used to be rendered until the read landed (measured in round 20: ~6 ms). No layout may
        // show more than one row once the popover has reopened.
        let firstLayout = height()
        #expect(firstLayout <= oneRow, "the first layout after the reopen must not still show the removed name (height \(firstLayout), one row \(oneRow))")

        #expect(taskField.stringValue == "cl", "the typed prefix must survive the reopen — got '\(taskField.stringValue)'")
        let settled = await eventually { height() == oneRow }
        #expect(
            settled,
            "after the reopen, 'cl' must suggest exactly one name — 'clover' — with 'client x' withdrawn (height \(height()), one row \(oneRow), baseline \(baseline))"
        )
        type("cl") // typed again after the reopen
        let stillOne = await eventually { height() == oneRow }
        #expect(stillOne, "re-typing 'cl' after the reopen must still suggest only 'clover' (height \(height()), one row \(oneRow))")
    }

    @Test("the settings window wirePersistence builds renders the Notifications & Sound section (AC-05/AC-10/AC-11, R8-F1)")
    func wiredSettingsWindowRendersTheNotificationSoundSection() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = try await launch(in: dir) { _, _ in }
        let rhythm = try #require(app.controller.lastAppliedSettings, "sanity: launch seeds the applied rhythm")

        // Every other section the wired window renders is rendered here too, so the height can
        // differ only by the Notifications & Sound section: the Worklog, Global shortcuts and App sections each add
        // height of their own, and without them here the comparison held with that section gone.
        let withoutSection = NSHostingView(rootView: SettingsView(
            model: SettingsFormModel(controller: app.wiring.settingsController),
            sessionController: app.controller, storedRhythmAtLaunch: rhythm,
            persistence: app.wiring.coordinator, notificationSoundModel: nil,
            worklogModel: app.wiring.worklogSettingsModel,
            appChrome: AppChromeSection(model: app.wiring.appChromeModel, resetPrompt: app.wiring.localDataResetPrompt),
            globalShortcuts: app.wiring.globalShortcutsModel
        ))
        withoutSection.layout()

        defer { app.wiring.settingsWindowController.window?.close() }
        app.wiring.settingsWindowController.show()
        let content = try #require(app.wiring.settingsWindowController.window?.contentViewController?.view)
        content.layoutSubtreeIfNeeded()

        #expect(
            content.fittingSize.height > withoutSection.fittingSize.height,
            "the settings window wirePersistence builds must render NotificationSoundSectionView and RecentTaskHistoryView — they exist only when its SettingsView is handed the notificationSoundModel"
        )
    }

    /// `wiredSettingsWindowRendersTheNotificationSoundSection` seeds nothing, so it proves the
    /// section is handed A model, not that the model reads THIS launch's store: building
    /// `wirePersistence`'s `NotificationSoundSettingsModel` over `NoOpSessionEnrichmentStoring()`
    /// passed the full bundle (mutation NSM-noop, executed review round 9, R9-F2) — a shipped window
    /// with an always-empty history, so AC-05's removal is unreachable, and a mute toggle that reads
    /// back unmuted on every open. Seeding a recorded name and a saved mute tells the two apart.
    ///
    /// Positional, as `hostedRemovalButtonRemovesExactlyThatEntry` explains (no AppKit-visible
    /// identity headlessly): the form renders the three preset buttons and two rhythm checkboxes,
    /// then the mute checkbox, then one "×" per recent task, and last the "Worklog" section's
    /// overtime-as-focus checkbox (today-worklog T13: `SettingsView.body` renders that section after
    /// the history) — 8 with one seeded name, 7 with none, on a host where a checkbox `Toggle` is an
    /// `NSButton`. The mute checkbox is the sixth either way: the worklog checkbox comes after it.
    /// After all of them comes the "App" section (app-chrome-settings T12), whose buttons are
    /// measured on the host (`HostedToggleBridging.appChromeSectionButtons`) and added to every
    /// count in this doc. Before they were, its "Reset local data…" button — which bridges on the
    /// development host — stood in for the seeded task's "×", and the poll could end with the
    /// history not yet loaded and still match.
    ///
    /// Between the Worklog and the App sections sits the "Global shortcuts" section
    /// (global-hotkeys T10), measured the same way (`HostedToggleBridging.globalShortcutsSectionButtons`)
    /// and added too: its one switch bridges on CI's runner, which failed here with 13 against 12
    /// while it was left out (run 50607829599, 2026-12-20). It renders after the mute checkbox, so
    /// that checkbox stays the sixth.
    ///
    /// The count was 7 until the Worklog section was wired into this window, and this test was not
    /// updated with it: the development host does not bridge checkboxes, so the count there is 4
    /// before and after, and the gate stayed green. CI's runner does bridge them and failed here
    /// with 8 (run 50261770897, 2026-12-18) — the residual the next paragraph names, met in practice.
    ///
    /// Where it is not (`HostedToggleBridging`; macOS 27.2.1 is one), the four checkboxes are
    /// absent from the AppKit tree: 4 with one seeded name, 3 with none. The history half still
    /// tells a real store from a NoOp one there, so NSM-noop is still caught. The mute half is
    /// NOT asserted on such a host — there is no checkbox `state` to read — so a window whose
    /// history reads the real store while its mute toggle reads something else would pass there.
    /// Recorded with the other toggle render-site debt in
    /// `docs/features/settings-presets/sad.md` §11.
    @Test("the wired settings window's Notifications & Sound section reads this launch's enrichment store — seeded history and mute both show (AC-05/AC-11, review round 9 R9-F2)")
    func wiredSettingsWindowReadsTheRealEnrichmentStore() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = try await launch(in: dir) { _, enrichmentStore in
            try await enrichmentStore.recordTaskName("deep-work block")
            try await enrichmentStore.saveSoundMuted(true)
        }

        defer { app.wiring.settingsWindowController.window?.close() }
        app.wiring.settingsWindowController.show()
        let content = try #require(app.wiring.settingsWindowController.window?.contentView)

        // Polled on BOTH conditions: the section's model loads on the window's own refresh hop, and
        // `NotificationSoundSettingsModel.refresh()` assigns the names and the mute value across
        // two separate awaits — a poll on the names alone can end between them.
        let checkboxesBridge = HostedToggleBridging.checkboxToggleIsAnNSButton
        // The App section renders last (app-chrome-settings T12), after every control indexed below.
        let appSectionButtons = HostedToggleBridging.appChromeSectionButtons(AppChromeSection(
            model: app.wiring.appChromeModel, resetPrompt: app.wiring.localDataResetPrompt))
        #expect(appSectionButtons >= 1, "sanity: the section's \"Reset local data…\" button bridges")
        let shortcutsSectionButtons = HostedToggleBridging.globalShortcutsSectionButtons(app.wiring.globalShortcutsModel)
        let expectedButtonCount = 3 + HostedToggleBridging.checkboxButtons(for: 4) + 1 + shortcutsSectionButtons
            + appSectionButtons
        let loaded = await eventually {
            content.layoutSubtreeIfNeeded()
            let buttons = findAllButtons(in: content)
            guard buttons.count == expectedButtonCount else { return false }
            return !checkboxesBridge || buttons[5].state == .on
        }
        let buttons = findAllButtons(in: content)
        #expect(
            loaded,
            "the section's model must read the launch's real enrichment store, not a NoOp one — the seeded recent task renders its removal button and, where this host bridges checkboxes, the mute checkbox reads the seeded muted value (buttons: \(buttons.count), expected \(expectedButtonCount), states: \(buttons.map(\.state.rawValue)))"
        )
        try #require(
            buttons.count == expectedButtonCount,
            "presets ×3, one removal button for the seeded task, the Global shortcuts and App sections' own, and — where this host bridges checkboxes — rhythm checkboxes ×2, mute ×1 and the worklog checkbox ×1"
        )
        if checkboxesBridge {
            #expect(buttons[5].state == .on, "the mute checkbox must read the seeded muted value back from the launch's real enrichment store")
        }
    }

    @Test("a settings notice raised while the wired settings window is open renders its banner there (AC-10, R8-F1)")
    func wiredSettingsWindowRendersTheSettingsNotice() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = try await launch(in: dir) { _, _ in }

        defer { app.wiring.settingsWindowController.window?.close() }
        app.wiring.settingsWindowController.show()
        let content = try #require(app.wiring.settingsWindowController.window?.contentViewController?.view)
        content.layoutSubtreeIfNeeded()
        let quiet = content.fittingSize.height

        app.wiring.coordinator.noteSettingsCommitTimedOut()
        #expect(app.wiring.coordinator.pendingSettingsNotice == .settingsWriteFailure, "sanity: the coordinator raised the settings notice")

        let shown = await eventually {
            content.layoutSubtreeIfNeeded()
            return content.fittingSize.height > quiet
        }
        #expect(
            shown,
            "the settings window wirePersistence builds must render the coordinator's settings notice — its SettingsView shows a banner only when handed the coordinator as `persistence`"
        )
    }
}
