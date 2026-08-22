import Testing
import Foundation
import FocusCore
@testable import FocusBar

@MainActor
@Suite("SessionPersistenceCoordinator — pending-notice display (ADR-0005)")
struct SessionPersistenceNoticeTests {

    @Test("no notice is pending before anything queues one")
    func startsWithNoNotice() async throws {
        let controller = SessionController(clock: TestClock())
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice == nil)
    }

    @Test("a notice queued by restore is visible after refreshPendingNotice, and clears on dismiss")
    func restoreQueuesAndDismissClears() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_700_001_000))
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        await store.setStubbedSnapshot(makeSnapshot(
            state: .focus(remaining: .seconds(1500)),
            capturedAt: Date(timeIntervalSince1970: 1_700_000_500)
        ))
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        await coordinator.restore()
        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice == .restoreBanner)

        await coordinator.dismissNotice()
        #expect(coordinator.pendingNotice == nil)
        let notices = await store.noticeChanges
        #expect(notices.contains { $0.0 == .restoreBanner && $0.1 == false }, "dismiss must durably clear the flag, not just the in-memory value")
    }

    @Test("a notice never shown survives across a fresh refresh, as if surviving a relaunch")
    func unshownNoticeSurvives() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        await store.setStubbedLoadError(SpySessionStoring.UnreadableSnapshot())
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)
        await coordinator.restore() // queues .unrestorableState, never dismissed

        // A second coordinator instance, as a relaunch would construct — same underlying store.
        let controller2 = SessionController(clock: TestClock())
        let coordinator2 = SessionPersistenceCoordinator(store: store)
        coordinator2.attach(to: controller2)
        await coordinator2.refreshPendingNotice()

        #expect(coordinator2.pendingNotice == .unrestorableState)
    }

    @Test("when multiple notices are pending, dismissing one reveals the next")
    func dismissingRevealsNext() async throws {
        let controller = SessionController(clock: TestClock())
        let store = SpySessionStoring()
        try await store.setNoticePending(.unrestorableState, true)
        try await store.setNoticePending(.writeFailure, true)
        let coordinator = SessionPersistenceCoordinator(store: store)
        coordinator.attach(to: controller)

        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice != nil)
        let first = coordinator.pendingNotice

        await coordinator.dismissNotice()
        #expect(coordinator.pendingNotice != nil)
        #expect(coordinator.pendingNotice != first, "dismissing the first must reveal a different pending notice, not the same one")

        await coordinator.dismissNotice()
        #expect(coordinator.pendingNotice == nil)
    }
}

@Suite("NoticeBannerView — copy per notice kind")
struct NoticeBannerViewTests {

    @Test("every notice kind has distinct, non-empty copy (review round 2, G15: PendingNotice has grown past four cases)")
    func distinctCopyPerKind() {
        let texts = PendingNotice.allCases.map { NoticeBannerView.text(for: $0) }
        #expect(Set(texts).count == PendingNotice.allCases.count, "every kind must have distinct copy")
        for text in texts {
            #expect(!text.isEmpty)
        }
    }

    @Test("the restore banner copy confirms a resumed session, not an error")
    func restoreBannerCopyIsPositive() {
        let text = NoticeBannerView.text(for: .restoreBanner)
        #expect(text.localizedCaseInsensitiveContains("resum"))
    }
}
