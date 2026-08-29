import Testing
import Foundation
import SwiftUI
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

@MainActor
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

    @Test(
        "displayText — the exact property body BINDS Text(...) to, not a copy — routes through the same text(for:) every other copy test asserts against (review round 11, R11-6: every existing copy test called text(for:) directly, so body's own Text argument could be swapped to a placeholder with the whole gate green — mirrors SettingsView.timingNoteTexts' pattern for this exact reason)",
        arguments: PendingNotice.allCases
    )
    func displayTextRoutesThroughTheSameFunctionBodyWouldUse(_ notice: PendingNotice) {
        let sut = NoticeBannerView(notice: notice, onDismiss: {})
        #expect(sut.displayText == NoticeBannerView.text(for: notice))
    }

    /// Closes what the property test above cannot (review round 12, R12-3): `displayText ==
    /// text(for:)` is true BY DEFINITION (`displayText`'s own body is `Self.text(for: notice)`),
    /// so it cannot fail no matter what `body`'s `Text(...)` argument actually is — round 11's own
    /// mutation-proof (swap `body`'s `Text`/`Button` content to placeholders, whole gate stays
    /// green) survived that test entirely. This hosts the REAL view and measures what SwiftUI
    /// actually lays out: each notice's copy is a different length, so `NSHostingView.fittingSize`
    /// — computed AppKit layout, not a string comparison — differs per kind; collapsing every
    /// kind's `Text` to one placeholder collapses every width to the same fixed value too.
    @Test("each notice's real, hosted width reflects its own copy — not a shared placeholder's (review round 12, R12-3)")
    func hostedWidthReflectsEachNoticesOwnCopy() {
        let widths = PendingNotice.allCases.map { notice -> CGFloat in
            let hosting = NSHostingView(rootView: NoticeBannerView(notice: notice, onDismiss: {}))
            hosting.layout()
            return hosting.fittingSize.width
        }
        #expect(
            Set(widths).count == PendingNotice.allCases.count,
            "every notice kind must lay out to its OWN width — a shared placeholder in body would collapse every width to the same value, which is exactly what round 11's mutation-proof and round 12 found undetected"
        )
        for width in widths {
            #expect(width > 0)
        }
    }

    @Test("the Dismiss button's title states what it does, not a placeholder (review round 11, R11-6)")
    func dismissButtonTitleStatesItsAction() {
        #expect(NoticeBannerView.dismissButtonTitle == "Dismiss")
    }

    @Test("the restore banner copy confirms a resumed session, not an error")
    func restoreBannerCopyIsPositive() {
        let text = NoticeBannerView.text(for: .restoreBanner)
        #expect(text.localizedCaseInsensitiveContains("resum"))
    }

    @Test("AC-10's session-write-failure copy names the session, and is content-distinct from the settings-write-failure copy it must never be mistaken for (review round 10, R10 minors — B1)")
    func writeFailureCopyNamesSessionAndDiffersFromSettingsFailure() {
        // `distinctCopyPerKind` only proves the two strings differ character-for-character — a
        // mutation swapping which ROLE each string names (session vs settings) while keeping both
        // non-empty and distinct would still pass it. AC-10 requires the two be tellable apart by
        // what they actually SAY, not merely that they differ.
        let sessionText = NoticeBannerView.text(for: .writeFailure)
        let settingsText = NoticeBannerView.text(for: .settingsWriteFailure)
        #expect(
            sessionText.localizedCaseInsensitiveContains("session"),
            "must name what's at risk — the current SESSION, not the rhythm"
        )
        #expect(
            settingsText.localizedCaseInsensitiveContains("rhythm"),
            "must name what's at risk — the RHYTHM, not the session"
        )
        #expect(!sessionText.localizedCaseInsensitiveContains("rhythm"), "a session-loss warning must never mention the rhythm — that's what would let it be misread as a settings failure")
        #expect(!settingsText.localizedCaseInsensitiveContains("session"), "a settings-write failure must never mention the session — that's what would let it be misread as session loss")
    }

    @Test("AC-11's damaged-history copy names the actual fault — records unreadable, not the store closed or the app broken (review round 10, R10 minors — B1)")
    func damagedHistoryCopyNamesRecords() {
        let text = NoticeBannerView.text(for: .damagedHistory)
        #expect(text.localizedCaseInsensitiveContains("record") || text.localizedCaseInsensitiveContains("history"))
        #expect(
            text.localizedCaseInsensitiveContains("read") || text.localizedCaseInsensitiveContains("couldn't"),
            "must name the actual failure — records could not be read"
        )
    }

    @Test("the unrestorable-state copy names the actual fault — a prior session reset, not a generic failure (review round 10, R10 minors — B1)")
    func unrestorableStateCopyNamesTheReset() {
        let text = NoticeBannerView.text(for: .unrestorableState)
        #expect(text.localizedCaseInsensitiveContains("session"))
        #expect(text.localizedCaseInsensitiveContains("reset") || text.localizedCaseInsensitiveContains("restor"))
    }

    @Test("AC-11's history-unreadable copy states BOTH halves of the required claim, not just distinctness (review round 8, R8-5)")
    func historyUnavailableCopyStatesBothHalves() {
        // `distinctCopyPerKind` above only proves this string differs from every other kind's — a
        // mutation reducing it to any other non-empty placeholder ("x1") still passes that test.
        // AC-11 requires the message to say the history "could not be opened and has not been
        // discarded" — both halves, since the second is what tells the Engineer nothing was lost.
        let text = NoticeBannerView.text(for: .historyUnavailable)
        #expect(text.localizedCaseInsensitiveContains("history"))
        #expect(
            text.localizedCaseInsensitiveContains("open") || text.localizedCaseInsensitiveContains("read"),
            "must name the actual failure — the history couldn't be opened"
        )
        #expect(
            text.localizedCaseInsensitiveContains("discard") || text.localizedCaseInsensitiveContains("hasn't"),
            "must state the history was NOT discarded, distinguishing this from a session-loss warning (AC-11 vs AC-10)"
        )
    }

    @Test("AC-04b's total-read-failure copy names the rhythm and the fallback, not just distinctness (review round 8, R8-5)")
    func settingsUnreadableCopyNamesRhythmAndFallback() {
        let text = NoticeBannerView.text(for: .settingsUnreadable)
        #expect(text.localizedCaseInsensitiveContains("rhythm"))
        #expect(
            text.localizedCaseInsensitiveContains("read") || text.localizedCaseInsensitiveContains("couldn't"),
            "must name the actual failure — nothing could be read at all"
        )
        #expect(
            text.localizedCaseInsensitiveContains("deep work") || text.localizedCaseInsensitiveContains("default"),
            "must name the recovery value used, distinguishing a total read failure from .corruptedSettings' partial one"
        )
        #expect(
            text != NoticeBannerView.text(for: .corruptedSettings),
            "AC-04b: a total read failure ('nothing was read') is a distinct fault from a per-field fallback ('part of') and must not share copy (review round 3, H4)"
        )
    }
}
