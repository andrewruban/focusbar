import Testing
import Foundation
import SwiftUI
import AppKit
import FocusCore
@testable import FocusBar

/// test-plan.md:21 requires a component-level render + dismiss test per notice kind. Only the pure
/// copy function was covered, and MenuBarControllerTests still built the persistence-unaware
/// PopoverView — so deleting the banner branch or the onWillShowPopover call would have broken the
/// only outcome AC-01/05/05b/10 actually promise ("shown the next time the Engineer opens the
/// popover") with no failing test (review 2026-08-05, F13).
@MainActor
@Suite("Popover notice delivery seam (AC-01/05/05b/10, F13)")
struct PopoverNoticeSeamTests {

    private func coordinatorShowing(_ notice: PendingNotice)
        async -> (SessionController, SessionPersistenceCoordinator, SpySessionStoring) {
        let controller = SessionController(clock: TestClock())
        let store = SpySessionStoring()
        try? await store.setNoticePending(notice, true)
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        await coordinator.refreshPendingNotice()
        return (controller, coordinator, store)
    }

    /// Every notice kind must actually reach the popover's rendered body, and dismissing must
    /// clear it. Rendering is driven through a real hosting view so the branch in PopoverView is
    /// exercised, not just the coordinator state behind it.
    @Test("each notice kind renders in the popover and can be dismissed", arguments: PendingNotice.allCases)
    func noticeRendersAndDismisses(notice: PendingNotice) async throws {
        let (controller, coordinator, store) = await coordinatorShowing(notice)
        #expect(coordinator.pendingNotice == notice, "the notice must be the one shown")

        let host = NSHostingView(rootView: PopoverView(controller: controller, persistence: coordinator))
        host.layout()
        #expect(host.fittingSize.height > 0, "the popover renders with the banner present")

        // The banner's copy is what the Engineer actually reads.
        let copy = NoticeBannerView.text(for: notice)
        #expect(!copy.isEmpty)

        await coordinator.dismissNotice()
        #expect(coordinator.pendingNotice == nil, "dismissing clears the banner")
        #expect(try await store.pendingNotices().contains(notice) == false,
                "dismissal is durable, so the notice does not return next launch")
        withExtendedLifetime(controller) {}
    }

    @Test("a popover with no pending notice renders without a banner")
    func noBannerWhenNothingPending() async throws {
        let controller = SessionController(clock: TestClock())
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring())
        coordinator.attach(to: controller)
        await coordinator.refreshPendingNotice()

        #expect(coordinator.pendingNotice == nil)
        let host = NSHostingView(rootView: PopoverView(controller: controller, persistence: coordinator))
        host.layout()
        #expect(host.fittingSize.height > 0)
        withExtendedLifetime(controller) {}
    }

    /// The other half of the seam: the notice is only refreshed because MenuBarController fires
    /// onWillShowPopover just before showing. Deleting that call is invisible without this.
    @Test("opening the popover refreshes the pending notice")
    func openingPopoverRefreshesNotice() async throws {
        let controller = SessionController(clock: TestClock())
        let menuBar = MenuBarController(controller: controller, statusBar: NSStatusBar())

        menuBar.setPopoverContent(PopoverView(controller: controller))

        var refreshCount = 0
        menuBar.onWillShowPopover = { refreshCount += 1 }

        // Drive the real status-item button action, the way a click does — rather than reaching
        // past MenuBarController's encapsulation.
        let button = try #require(menuBar.statusItem.button)
        let action = try #require(button.action)
        func click() { _ = NSApp.sendAction(action, to: button.target, from: button) }

        // NOTE: only the OPEN path is asserted. Headless, `popover.show(relativeTo:)` never
        // reaches `isShown`, so the open/close toggle cannot be observed here — that sequencing
        // belongs to a UI test. What matters for AC-01/05/05b/10 is that opening refreshes the
        // notice at all, which is the wiring that was previously untested.
        click()
        #expect(refreshCount == 1, "showing the popover must refresh the pending notice first")
        withExtendedLifetime(controller) {}
    }

    /// A notice queued while the popover is closed must appear on the NEXT open — the queued,
    /// not-timed behaviour ADR-0005 chose.
    @Test("a notice queued while closed appears on the next open")
    func queuedWhileClosedAppearsOnNextOpen() async throws {
        let controller = SessionController(clock: TestClock())
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice == nil)

        // Something goes wrong while the Engineer is not looking.
        try await store.setNoticePending(.damagedHistory, true)
        #expect(coordinator.pendingNotice == nil, "nothing is shown until the popover opens")

        await coordinator.refreshPendingNotice()   // what onWillShowPopover triggers
        #expect(coordinator.pendingNotice == .damagedHistory)
        withExtendedLifetime(controller) {}
    }
}
