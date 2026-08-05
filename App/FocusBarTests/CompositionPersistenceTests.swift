import Testing
import Foundation
import AppKit
import SwiftUI
import FocusCore
import FocusData
@testable import FocusBar

/// T11 — proves the composition-root wiring end to end: a real (non-mock) SessionStore, a real
/// coordinator, restore before the UI renders, and the existing Observation-driven title sync
/// (MenuBarController.observeState) picking up the restored state with no extra glue.
@MainActor
@Suite("Composition — persistence wiring")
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
        let coordinator = AppComposition.makePersistence(controller: controller, store: store)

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
        let wiring = AppComposition.wirePersistence(
            controller: controller, menuBar: menuBar, store: store, storeIsDurable: true,
            notificationCenter: notificationCenter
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
        //    notice now pending: the plain PopoverView has no banner branch at all, so it cannot
        //    grow. This is what fails if the swap at wirePersistence is deleted.
        let hosted = try #require(menuBar.popoverContentHeight)
        let plain = NSHostingView(rootView: PopoverView(controller: controller))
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
        let wiring = AppComposition.wirePersistence(
            controller: controller, menuBar: menuBar, store: store, storeIsDurable: true
        )

        var replyCount = 0
        var repliedWith: Bool?
        let outcome = AppComposition.terminate(coordinator: wiring.coordinator, awaiting: wiring.restored) { success in
            replyCount += 1
            repliedWith = success
        }
        #expect(outcome == .terminateLater)

        // ⌘Q landed immediately — the restore's disk read is still in flight, well before either
        // its reconcile or its write. Nothing must have been reported back yet.
        #expect(replyCount == 0, "must not reply before the launch restore's own write has landed")

        // The restore's read (100 ms) + its write (100 ms) + margin for the flush's own instant write.
        try await Task.sleep(for: .milliseconds(280))

        #expect(replyCount == 1, "reply must fire exactly once")
        #expect(repliedWith == true)

        // And the retained session's real state — never idle — is what ended up durable.
        let idleWrites = await store.savedSnapshots.filter {
            if case .idle = $0.state { return true }
            return false
        }
        #expect(idleWrites.isEmpty, "terminate must never let idle land over the restored session")
        withExtendedLifetime(controller) {}
    }

    @Test("terminate returns .terminateNow and never replies when there is no persistence coordinator")
    func terminateWithNoCoordinatorReturnsTerminateNow() async throws {
        var replyCount = 0
        let outcome = AppComposition.terminate(coordinator: nil, awaiting: nil) { _ in replyCount += 1 }
        #expect(outcome == .terminateNow)
        try await Task.sleep(for: .milliseconds(20))
        #expect(replyCount == 0, "terminateNow must never be paired with a reply call")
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
        let coordinator = AppComposition.makePersistence(controller: controller, store: store)
        _ = coordinator

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(100))

        let restored = try await store.loadLiveSnapshot()
        #expect(restored != nil, "starting a focus through the wired controller must persist via the real store")
    }
}
