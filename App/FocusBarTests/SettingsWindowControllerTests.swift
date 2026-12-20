import Testing
import AppKit
import SwiftUI
import FocusCore
@testable import FocusBar

/// T12 — the singleton settings NSWindow (AC-01b).
@MainActor
@Suite("SettingsWindowController")
struct SettingsWindowControllerTests {

    private func makeSettingsController() -> SettingsController {
        SettingsController(loaded: AppSettings(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: true, autoStartEnabled: false
        ))
    }

    @Test("no window exists before the first show()")
    func noWindowBeforeFirstShow() {
        let sut = SettingsWindowController(settingsController: makeSettingsController()) {
            AnyView(EmptyView())
        }
        #expect(!sut.hasWindow)
    }

    @Test("invoking show() twice reuses and brings forward the same window, not a second one")
    func showTwiceReusesTheSameWindow() {
        let sut = SettingsWindowController(settingsController: makeSettingsController()) {
            AnyView(EmptyView())
        }
        // Discard the window this case creates (review round 8, R8-10 — extends R7-17's fix,
        // previously applied to only one of these cases): `isReleasedWhenClosed = false` (the
        // production singleton-window guarantee) means the window otherwise stays alive, visible,
        // and activating the app for the rest of the run.
        defer { sut.window?.close() }

        sut.show()
        let first = sut.window
        #expect(first != nil)
        #expect(
            first?.title == "Settings",
            "AC-01b names the settings window by what it's for (review round 9, R9-9 — this string was placeholder-reducible with the gate green)"
        )

        sut.show()
        let second = sut.window
        #expect(first === second, "a second invocation must reuse the same NSWindow instance, never open a second one")
    }

    @Test("show() actually takes keyboard focus, not merely a window that COULD (review 2026-08-22, F19)")
    func windowBecomesKeyOnShow() {
        let sut = SettingsWindowController(settingsController: makeSettingsController()) {
            AnyView(EmptyView())
        }
        defer { sut.window?.close() } // review round 8, R8-10
        // Counts `activateApp` invocations rather than reading `NSApp.isActive` (review round 11,
        // R11-5 — R10's C4 fix read `NSApp.isActive`, which is process-global and stays `true`
        // once ANY earlier test in the run has activated the app, so neither call site was
        // actually guarded, even run in isolation). Counting per `show()` call isolates each of
        // `show()`'s two branches — `activateCount` below is self-contained and mutation-proven:
        // a no-op override makes it fail on its own, independent of everything else in this test.
        var activateCount = 0
        sut.activateApp = {
            activateCount += 1
            NSApp.activate(ignoringOtherApps: true)
        }

        sut.show()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        // `isKeyWindow` — the actual outcome AC-01b requires ("taking focus"), not merely
        // `canBecomeKey`'s static eligibility — was asserted here through rounds 12-13, credited to
        // this test's own `NSApp.activate` call and `RunLoop` spin (round 12, R12-7), then corrected
        // to "actually caused by cumulative activation from earlier tests in the same suite" (round
        // 13, R13-7). Neither premise held under mutation (review round 14, R14-2): explicitly
        // priming activation BEFORE `sut` even exists, with its own spin, still measured
        // `isKeyWindow == false` when this suite ran as the full 15-case group — this headless test
        // host does not reliably become the OS's genuinely active/frontmost app AT ALL, priming or
        // no priming, and round 14's own `make test` run hit the resulting false failure directly.
        // Removed rather than patched a fourth time: AC-01b's "takes focus" claim is instead proven
        // by `activateCount` below — that `show()` calls the seam through which real activation
        // happens (`SettingsWindowController.activateApp`, wired to a real `NSApp.activate` by
        // default) — which is deterministic and mutation-proven, unlike `isKeyWindow` here.
        #expect(sut.window?.isVisible == true)
        #expect(activateCount == 1, "the first-show branch must activate the app")

        sut.show() // the reuse branch — a SEPARATE call site
        #expect(activateCount == 2, "the reuse branch must activate the app too")

        // The reuse branch's OWN `makeKeyAndOrderFront` call, isolated (review round 15, test-
        // adequacy): `isVisible` above was only ever checked once, right after the FIRST `show()`
        // — round 14's removal of `isKeyWindow` left NOTHING checking whether the reuse branch
        // still brings a hidden window back forward. Mutation-proven: deleting
        // `window.makeKeyAndOrderFront(nil)` from `show()`'s reuse branch entirely left the whole
        // app bundle green. `orderOut(nil)`, not `close()` — this isolates the window-ordering
        // behavior from the whole commit-on-close state machine `close()` would also exercise.
        sut.window?.orderOut(nil)
        #expect(sut.window?.isVisible == false, "sanity: orderOut must actually hide the window, or the check below proves nothing")
        sut.show()
        #expect(
            sut.window?.isVisible == true,
            "the reuse branch's own makeKeyAndOrderFront must bring a hidden window back forward — dropping it would leave a reopened settings window invisible with the gate green"
        )
        #expect(activateCount == 3, "this third show() call must also activate the app")
    }

    @Test("closing the window runs the SettingsController commit-on-close path exactly once")
    func closingRunsCommitOnClose() async throws {
        let settingsController = makeSettingsController()
        var commitCount = 0
        settingsController.onCommit = { _ in commitCount += 1; return true }
        let sut = SettingsWindowController(settingsController: settingsController) {
            AnyView(EmptyView())
        }
        defer { sut.window?.close() } // review round 9, R9-10
        sut.show()

        sut.window?.performClose(nil)
        try await Task.sleep(for: .milliseconds(50))

        #expect(commitCount == 1)
    }

    @Test("typed-but-never-committed field text does not reach commit-on-close (review round 2, G14; hosts the REAL SettingsView, review round 3, H13)")
    func unsubmittedFieldTextIsNotCommitted() async throws {
        let settingsController = makeSettingsController()
        let model = SettingsFormModel(controller: settingsController)
        var committed: AppSettings?
        settingsController.onCommit = { committed = $0; return true }
        // Hosts the REAL `SettingsView`, bound to the SAME model the test drives below — the
        // round-2 version of this test built a `SettingsFormModel` that `AnyView(EmptyView())`
        // never rendered, so it proved nothing about the view's own `$model.focusText` binding
        // (review round 3, H13). This test drives `model.focusText` directly rather than a real
        // field's own `stringValue`/`sendAction` (corrected, review round 16, stage-2: the prior
        // claim here — "a genuine keystroke/Return commit still can't be simulated headlessly" —
        // is false as a general statement and contradicted the sibling claim
        // `SettingsViewTests.rhythmFieldRealHostedTextFieldDisplaysAndCommits`'s own doc comment
        // already made; that test drives a real, hosted `NSTextField`'s `stringValue` AND
        // `sendAction` for exactly this commit). This test's own narrower point stands unchanged:
        // it closes the "never rendered" gap specifically, not the full manual-only focus-loss
        // check `SettingsViewTests` already documents as such.
        let sut = SettingsWindowController(settingsController: settingsController) {
            AnyView(SettingsView(
                model: model, sessionController: SessionController(clock: TestClock()),
                storedRhythmAtLaunch: settingsController.stagedSettings,
                persistence: nil, notificationSoundModel: nil, worklogModel: nil, appChrome: nil, globalShortcuts: nil
            ))
        }
        defer { sut.window?.close() } // review round 9, R9-10
        sut.show()

        // Typed, but `onCommit`/`commitFocusText()` never fires — the field's own `TextField`
        // commits on Return, not on every keystroke or on focus loss, so this text never reaches
        // `SettingsController.stagedSettings` at all (CONTEXT.md "Commit-on-close" scopes closing to
        // the ACCUMULATED STAGED edits, not raw field text). Setting it through the SAME model the
        // rendered view binds via `$model.focusText` in `durationField`.
        model.focusText = "99"

        sut.window?.performClose(nil)
        try await Task.sleep(for: .milliseconds(50))

        #expect(
            committed?.focusDuration == .seconds(1500),
            "unsubmitted text must not silently become the committed rhythm — only an explicit commitFocusText() stages it"
        )
    }

    // MARK: The window is as large as its content (fix 2026-12-18-settings-window-collapsed)

    private func realContent(_ settingsController: SettingsController) -> SettingsView {
        SettingsView(
            model: SettingsFormModel(controller: settingsController),
            sessionController: SessionController(clock: TestClock()),
            storedRhythmAtLaunch: settingsController.stagedSettings,
            persistence: nil, notificationSoundModel: nil, worklogModel: nil, appChrome: nil, globalShortcuts: nil
        )
    }

    /// The real app opened this window about a hundred points wide: field labels gone, toggle
    /// titles cut to "Auto-sta…", the title bar reading "…". A window takes the smallest size its
    /// hosted content accepts, and the content accepted nearly none — a `Text` gives all of its
    /// width up. Every other test here reads `fittingSize`, which is the size the content asks
    /// for, not the size the window gave it.
    ///
    /// Asked of the hosting controller `show()` itself installed, so a `show()` that hosts the
    /// content without `SettingsWindowController.sized` fails here. The window's own frame is not
    /// asserted: in this headless host `show()` leaves the content view one point wide whatever
    /// the content asks for (measured while writing this test), so a frame read here says nothing
    /// about the real window.
    @Test("what show() hosts accepts no size smaller than the one it asks for")
    func shownContentDoesNotShrinkBelowItsFittingSize() throws {
        let settingsController = makeSettingsController()
        let content = realContent(settingsController)
        let sut = SettingsWindowController(settingsController: settingsController) { AnyView(content) }
        defer { sut.window?.close() }
        sut.show()
        let hosting = try #require(
            sut.window?.contentViewController as? NSHostingController<AnyView>,
            "show() must host its content in an NSHostingController"
        )

        let smallest = hosting.sizeThatFits(in: .zero)
        let largest = hosting.sizeThatFits(in: NSSize(width: 10_000, height: 10_000))

        #expect(abs(smallest.width - SettingsWindowController.contentWidth) < 0.5,
                "offered no width the hosted content is \(smallest.width) pt wide, not its \(SettingsWindowController.contentWidth) pt")
        #expect(abs(largest.width - smallest.width) < 0.5 && abs(largest.height - smallest.height) < 0.5,
                "the hosted content's size must not depend on the size offered: \(smallest) against \(largest)")
    }

    @Test("sized() leaves the content's own height alone: an error row still makes it taller")
    func sizedContentStillGrowsWithItsContent() {
        let settingsController = makeSettingsController()
        let model = SettingsFormModel(controller: settingsController)
        let hosting = NSHostingController(rootView: SettingsWindowController.sized(AnyView(SettingsView(
            model: model, sessionController: SessionController(clock: TestClock()),
            storedRhythmAtLaunch: settingsController.stagedSettings,
            persistence: nil, notificationSoundModel: nil, worklogModel: nil, appChrome: nil, globalShortcuts: nil
        ))))
        let before = hosting.sizeThatFits(in: .zero).height

        model.focusText = "-5"
        model.commitFocusText()
        hosting.view.layoutSubtreeIfNeeded()

        #expect(hosting.sizeThatFits(in: .zero).height > before, "a fixed height would hide the error row")
    }

    @Test("the hosted window's REAL content re-renders off the SAME model the test drives — not a detached copy (review round 3, H13; review round 4, F14)")
    func hostedWindowContentRespondsToTheDrivenModel() throws {
        // H13's fix hosted the real `SettingsView` instead of `AnyView(EmptyView())`, but the test
        // above never asserted anything only a genuinely-rendered, genuinely-bound view could
        // produce — reverting the content closure back to `AnyView(EmptyView())` left the whole
        // gate green (F14, mutation-verified). This closes that: driving an INVALID commit through
        // the SAME `model` the window was built with must grow the hosted window's own content —
        // `EmptyView()` cannot grow, and a model that were merely a same-shaped COPY (not the one
        // actually bound via `$model.focusText`) would leave the window's content unchanged.
        let settingsController = makeSettingsController()
        let model = SettingsFormModel(controller: settingsController)
        let sut = SettingsWindowController(settingsController: settingsController) {
            AnyView(SettingsView(
                model: model, sessionController: SessionController(clock: TestClock()),
                storedRhythmAtLaunch: settingsController.stagedSettings,
                persistence: nil, notificationSoundModel: nil, worklogModel: nil, appChrome: nil, globalShortcuts: nil
            ))
        }
        defer { sut.window?.close() } // review round 8, R8-10
        sut.show()
        let contentView = try #require(sut.window?.contentView)
        contentView.layoutSubtreeIfNeeded()
        let baselineHeight = contentView.fittingSize.height

        model.focusText = "-5"
        model.commitFocusText()
        #expect(model.focusError != nil, "the model itself must have refused the value")
        contentView.layoutSubtreeIfNeeded()
        let heightAfterInvalidCommit = contentView.fittingSize.height

        #expect(
            heightAfterInvalidCommit > baselineHeight,
            "the window's hosted content must actually grow from the inline error — proving it renders the SAME model instance the test drove, not a detached one"
        )
    }

    @Test("closing and reopening the window resyncs stale invalid field text back to the stored rhythm, clearing the error (AC-03/AC-01b, round 6, RD6-11)")
    func reopeningResyncsStaleInvalidFieldText() async throws {
        let settingsController = makeSettingsController() // focusDuration: .seconds(1500)
        settingsController.onCommit = { _ in true }
        let model = SettingsFormModel(controller: settingsController)
        let sut = SettingsWindowController(settingsController: settingsController) {
            AnyView(SettingsView(
                model: model, sessionController: SessionController(clock: TestClock()),
                storedRhythmAtLaunch: settingsController.stagedSettings,
                persistence: nil, notificationSoundModel: nil, worklogModel: nil, appChrome: nil, globalShortcuts: nil
            ))
        }
        sut.resyncContent = { model.resyncFromController() }
        defer { sut.window?.close() } // review round 9, R9-10
        sut.show()

        // An invalid entry, left uncommitted-to-the-controller (it never passes validation) but
        // still sitting in the model's own text/error state.
        model.focusText = "-5"
        model.commitFocusText()
        #expect(model.focusError != nil, "sanity: the model must have refused the value")

        sut.window?.performClose(nil)
        try await Task.sleep(for: .milliseconds(50))

        sut.show()

        #expect(
            model.focusText == "25",
            "reopening must resync the field text from the stored rhythm (25 min), not keep showing the rejected \"-5\""
        )
        #expect(model.focusError == nil, "reopening must clear the stale inline error along with the stale text")
    }

    @Test("a failed commit keeps the settings window open rather than closing on the failure (AC-10, review round 3, H15)")
    func failedCommitKeepsWindowOpen() async throws {
        let settingsController = makeSettingsController()
        settingsController.onCommit = { _ in false } // simulates a write that could not be made durable
        let sut = SettingsWindowController(settingsController: settingsController) {
            AnyView(EmptyView())
        }
        defer { sut.window?.close() } // review round 8, R8-10 — the assertions below leave it open by design
        sut.show()

        sut.window?.performClose(nil)
        try await Task.sleep(for: .milliseconds(50))

        #expect(sut.hasWindow, "the window must still exist after a failed commit")
        #expect(sut.window?.isVisible == true, "the window must still be visible, not closed, so the Engineer sees the failure where it happened")
    }

    @Test("a second close attempt after a failed commit is allowed to close, rather than trapping the window forever (AC-01b, AC-11, review round 4, F1)")
    func secondCloseAttemptAfterFailureProceeds() async throws {
        let settingsController = makeSettingsController()
        var commitCount = 0
        settingsController.onCommit = { _ in commitCount += 1; return false } // persistently non-durable
        let sut = SettingsWindowController(settingsController: settingsController) {
            AnyView(EmptyView())
        }
        defer { sut.window?.close() } // review round 9, R9-10
        sut.show()

        sut.window?.performClose(nil)
        try await Task.sleep(for: .milliseconds(50))
        #expect(sut.hasWindow, "the first failed attempt must still keep the window open so the notice is seen")
        #expect(commitCount == 1)

        sut.window?.performClose(nil)
        try await Task.sleep(for: .milliseconds(50))

        #expect(
            sut.window?.isVisible == false,
            "a second close attempt, after the failure has already been surfaced once, must not trap the window forever (AC-11: the app does not block)"
        )
        #expect(
            commitCount == 1,
            "the second close attempt must not retry the commit against a store already known to be failing, so the AC-10 failure counter is not inflated per close attempt"
        )
    }

    @Test("a commit that never resolves is treated as a failure once the injected timeout elapses, keeping the window open and letting a second close attempt through (review round 7, R7-6)")
    func hungCommitTimesOutAsAFailure() async throws {
        let settingsController = makeSettingsController()
        var commitCount = 0
        settingsController.onCommit = { _ in
            commitCount += 1
            // Never resolves — models a write that genuinely hangs (round 5, F56's premise,
            // applied to the settings-close path).
            await withCheckedContinuation { (_: CheckedContinuation<Void, Never>) in }
            return true
        }
        let sut = SettingsWindowController(settingsController: settingsController, commitTimeout: .milliseconds(30)) {
            AnyView(EmptyView())
        }
        defer { sut.window?.close() } // review round 9, R9-10
        sut.show()

        sut.window?.performClose(nil)
        try await Task.sleep(for: .milliseconds(100)) // past the 30ms injected timeout

        #expect(sut.hasWindow, "a timed-out commit must be treated as a failure — the window stays open, not closed on unconfirmed data")
        #expect(sut.window?.isVisible == true)
        #expect(commitCount == 1)

        // The timeout already surfaced the failure — a second close attempt must be let through
        // (AC-11), exactly as a fast failure already is.
        sut.window?.performClose(nil)
        try await Task.sleep(for: .milliseconds(50))
        #expect(
            sut.window?.isVisible == false,
            "a second close attempt after the timeout-surfaced failure must not trap the window forever"
        )
    }

    @Test("re-opening the window after a discarded failed commit resets the surfaced-failure state, so a fresh edit gets its own first attempt kept open")
    func reopeningAfterDiscardResetsSurfacedFailureState() async throws {
        let settingsController = makeSettingsController()
        var commitCount = 0
        settingsController.onCommit = { _ in commitCount += 1; return false }
        let sut = SettingsWindowController(settingsController: settingsController) {
            AnyView(EmptyView())
        }
        defer { sut.window?.close() } // review round 9, R9-10
        sut.show()
        sut.window?.performClose(nil)
        try await Task.sleep(for: .milliseconds(50))
        sut.window?.performClose(nil) // discards, closes
        try await Task.sleep(for: .milliseconds(50))
        #expect(sut.window?.isVisible == false)

        sut.show()
        sut.window?.performClose(nil)
        try await Task.sleep(for: .milliseconds(50))

        #expect(sut.hasWindow, "a fresh open must get its own first kept-open attempt, not inherit the prior visit's discard state")
        #expect(commitCount == 2, "the fresh visit's first close attempt must retry the commit")
    }

    @Test("a second, genuinely different edit made after a surfaced failure gets its own commit attempt, not silent discard (AC-11, review round 5, NEW-1)")
    func secondDifferentEditAfterFailureGetsItsOwnAttempt() async throws {
        let settingsController = makeSettingsController()
        var committedValues: [AppSettings] = []
        settingsController.onCommit = { settings in committedValues.append(settings); return false } // persistently non-durable
        let sut = SettingsWindowController(settingsController: settingsController) {
            AnyView(EmptyView())
        }
        defer { sut.window?.close() } // review round 9, R9-10
        sut.show()

        sut.window?.performClose(nil)
        try await Task.sleep(for: .milliseconds(50))
        #expect(committedValues.count == 1, "the first failure must be surfaced exactly once")

        // A genuinely different edit, made in the still-open window, after the failure was shown.
        settingsController.setFocusDuration(.seconds(1800))
        sut.window?.performClose(nil)
        try await Task.sleep(for: .milliseconds(50))

        #expect(
            committedValues.count == 2,
            "a second edit that differs from the one already surfaced as failed must get its own commit attempt, not be silently discarded"
        )
        #expect(
            committedValues.last?.focusDuration == .seconds(1800),
            "the second attempt must carry the NEW staged value, not a repeat of the first"
        )
    }

    @Test("a repeated close attempt with NO further edit still discards silently, without inflating the failure counter (AC-11, review round 4, F1 — unchanged by NEW-1's fix)")
    func repeatedCloseWithNoFurtherEditStillDiscards() async throws {
        let settingsController = makeSettingsController()
        var commitCount = 0
        settingsController.onCommit = { _ in commitCount += 1; return false }
        let sut = SettingsWindowController(settingsController: settingsController) {
            AnyView(EmptyView())
        }
        defer { sut.window?.close() } // review round 9, R9-10
        sut.show()

        sut.window?.performClose(nil)
        try await Task.sleep(for: .milliseconds(50))
        #expect(commitCount == 1)

        // No edit in between — the same staged value as the failed attempt.
        sut.window?.performClose(nil)
        try await Task.sleep(for: .milliseconds(50))

        #expect(commitCount == 1, "an unchanged staged value after the surfaced failure must not retry the commit")
    }

    @Test("a successful commit closes the window normally (AC-01b, review round 3, H15)")
    func successfulCommitClosesWindow() async throws {
        let settingsController = makeSettingsController()
        settingsController.onCommit = { _ in true }
        let sut = SettingsWindowController(settingsController: settingsController) {
            AnyView(EmptyView())
        }
        defer { sut.window?.close() } // review round 9, R9-10
        sut.show()

        sut.window?.performClose(nil)
        try await Task.sleep(for: .milliseconds(50))

        #expect(sut.window?.isVisible == false, "a successful commit must let the window close as before")
    }

    @Test("the app's activation policy (no Dock icon) is unaffected by the window opening or closing")
    func activationPolicyUnaffected() {
        let app = NSApplication.shared
        // Restore the process-global activation policy on the way out (review round 7, R7-17):
        // this test previously left it at `.accessory` for the rest of the run, an
        // ordering-dependent state leak that reads as a product bug in a LATER, unrelated test
        // rather than in this one.
        let originalPolicy = app.activationPolicy()
        defer { app.setActivationPolicy(originalPolicy) }
        app.setActivationPolicy(.accessory)
        let sut = SettingsWindowController(settingsController: makeSettingsController()) {
            AnyView(EmptyView())
        }

        sut.show()
        #expect(app.activationPolicy() == .accessory)

        sut.window?.performClose(nil)
        #expect(app.activationPolicy() == .accessory)

        // Discard the window this case created (review round 7, R7-17) rather than leaving it
        // alive for the rest of the run — `isReleasedWhenClosed = false` (the production
        // singleton-window guarantee) means `performClose` above did not deallocate it.
        sut.window?.close()
    }
}
