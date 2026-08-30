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

    /// Round 11 (R11-6) added a `displayText` property (`Self.text(for: notice)`) purely so a
    /// test could assert `body` "binds" to it — but `displayText == text(for:)` is true BY
    /// DEFINITION, so that test could never fail no matter what `body`'s `Text(...)` argument
    /// actually was; round 11's own mutation-proof (swap `body`'s content to a placeholder, whole
    /// gate stays green) survived that test entirely. Removed round 13 (R13-5's cleanup) along
    /// with the property itself — this hosts the REAL view and measures what SwiftUI
    /// actually lays out: each notice's copy is a different length, so `NSHostingView.fittingSize`
    /// — computed AppKit layout, not a string comparison — differs per kind; collapsing every
    /// kind's `Text` to one placeholder collapses every width to the same fixed value too.
    /// Residual, honestly (review round 13, R13-11): `Set(widths).count == allCases.count` only
    /// proves the 8 widths are PAIRWISE distinct — it cannot tell "every kind renders its own copy"
    /// from "two kinds' copy got SWAPPED", since a swap between two cases still leaves all 8 values
    /// distinct as a set, just reassigned. Mutation-confirmed: swapping `.restoreBanner` and
    /// `.writeFailure`'s rendered text at `body`'s own render site left this test green. Test-
    /// adequacy also flagged the 11pt minimum pairwise gap this measures as thin under font/display
    /// scaling. Both gaps are already closed by `hostedWidthMatchesAnIndependentlyComposedReference`
    /// below (added review round 13, R13-5), which compares each case's real width against a
    /// reference built from THAT SAME case's own `text(for:)` — the exact swap mutation above fails
    /// it for both `.restoreBanner` and `.writeFailure`, independent of pairwise distinctness. This
    /// test is kept for what it still adds on its own: a cheap, non-parameterized "nothing
    /// collapsed to empty/placeholder" smoke check across all 8 kinds at once.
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

    /// Closes what `hostedWidthReflectsEachNoticesOwnCopy` above could not (review round 13,
    /// R13-5): round 12's own resolution said "assert all three properties" but only fixed the
    /// `Text` half — a `Button` title placeholder shifts every notice's width by the SAME fixed
    /// amount, so `Set(widths).count == 8` still holds; mutation-proven three times independently
    /// (`Button("x", …)` in `body` left the whole app bundle green). This builds an INDEPENDENT
    /// reference view, out of the same two production constants `body` is supposed to bind to,
    /// with the identical layout `body` uses — if `body`'s own `Button` ever diverges from
    /// `Self.dismissButtonTitle` (or its `Text` from `Self.text(for:)`), the real hosted width no
    /// longer matches a reference honestly built from those same two constants.
    ///
    /// Residual, honestly (review round 14, stage-2/test-adequacy): this reference RE-IMPLEMENTS
    /// `body`'s layout modifiers (`.font`, `.fixedSize`, `.buttonStyle`, `.padding`, `.background`)
    /// verbatim, so a pure restyle of `body` (e.g. `.padding(10)` → `.padding(12)`, no copy
    /// touched) also fails this test — genuinely, not spuriously, since the reference and the real
    /// view WOULD then differ, but the failure message below only names the copy-divergence half of
    /// why. A restyle must update this reference alongside `body`.
    @Test("the banner's total hosted width matches an independently-composed reference built from the SAME two production constants — not a placeholder for either (review round 13, R13-5)", arguments: PendingNotice.allCases)
    func hostedWidthMatchesAnIndependentlyComposedReference(_ notice: PendingNotice) {
        let real = NSHostingView(rootView: NoticeBannerView(notice: notice, onDismiss: {}))
        real.layout()

        let reference = NSHostingView(rootView:
            HStack {
                Text(NoticeBannerView.text(for: notice))
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(NoticeBannerView.dismissButtonTitle, action: {})
                    .buttonStyle(.borderless)
            }
            .padding(10)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            .padding([.horizontal, .top], 12)
        )
        reference.layout()

        #expect(
            real.fittingSize.width == reference.fittingSize.width,
            "body's rendered width must match a reference honestly composed from text(for:) AND dismissButtonTitle, laid out identically to body — a placeholder swap on EITHER production argument would diverge from this reference even though it might not diverge from another notice's own real width; so would a layout restyle of body that isn't mirrored here"
        )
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
