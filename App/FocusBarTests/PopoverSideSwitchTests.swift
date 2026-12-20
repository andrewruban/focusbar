import Testing
import Foundation
import AppKit
import SwiftUI
import FocusCore
import FocusData
@testable import FocusBar

/// today-worklog T12 (AC-17, AC-18; sad.md §6, "The popover opens and the Engineer switches sides"):
/// the Timer | Today switch.
///
/// The first suite drives `PopoverSideModel` alone; the second drives the hosted `PopoverView` and the
/// launch wiring (`wirePersistence`, both menu-bar hooks).
///
/// NAMED RESIDUALS:
/// - R-CLOSE: `MenuBarController` closes its `NSPopover` only through a real window server (see
///   `PopoverNoticeSeamTests.openingPopoverRefreshesNotice`: headless, `show` never reaches `isShown`).
///   `onDidClosePopover` is therefore invoked by the test, as `onWillShowPopover` is in the existing
///   suites, or reached by posting `NSPopover.didCloseNotification` by hand
///   (`closeNoticeReachesTheHook`); that AppKit posts it when the popover actually closes is not
///   observed here. Same for the pre-open hook being called on a real status-item click beyond what
///   `openingPopoverRefreshesNotice` already pins.
/// - R-DRAWN: a banner, a prompt or the Today view being on screen is observed as height and as real
///   buttons, never as text (a SwiftUI `Text` is drawn, not hosted).
/// - R-SEGMENT: the real `NSSegmentedControl` is driven by setting `selectedSegment` and sending its
///   action. That is how AppKit delivers a click, but it is not a mouse click.
@MainActor
@Suite("PopoverSideModel (AC-17)", .timeLimit(.minutes(2)))
struct PopoverSideModelTests {

    @Test("the sides are Timer and Today, in that order, with those titles")
    func sidesAndTitles() {
        #expect(PopoverSide.allCases == [.timer, .today])
        #expect(PopoverSide.timer.title == "Timer")
        #expect(PopoverSide.today.title == "Today")
    }

    @Test("a new model is on the Timer side and has made no worklog read")
    func startsOnTimerWithZeroReads() async throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)

        await rig.settle()

        #expect(sides.side == .timer)
        #expect(sides.today === rig.model)
        #expect(rig.model.state == .notLoaded)
        #expect(rig.scripted.readCalls == 0)
    }

    @Test("selecting Today shows the Today model: it reads and loads")
    func selectTodayShows() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        let sides = PopoverSideModel(today: rig.model)
        defer { rig.model.hide() }

        sides.select(.today)

        #expect(sides.side == .today)
        #expect(await eventually { rig.model.state != .notLoaded }, "the Today model never loaded")
        #expect(rig.model.state.loadedDay?.lines.count == 5)
        #expect(rig.scripted.readCalls == 1)
    }

    @Test("selecting Timer hides the Today model: it drops its day and stops following the store")
    func selectTimerHides() async throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        sides.select(.today)
        try #require(await eventually { rig.model.state != .notLoaded })
        let readsWhileShown = rig.scripted.readCalls

        sides.select(.timer)

        #expect(sides.side == .timer)
        #expect(rig.model.state == .notLoaded)
        // A store change while hidden: a saved preference advances `storeRevision`.
        let revision = rig.coordinator.storeRevision
        await rig.coordinator.saveOvertimeCountsAsFocus(false)
        try #require(rig.coordinator.storeRevision == revision + 1, "sanity: the revision moved")
        await rig.settle()
        #expect(rig.scripted.readCalls == readsWhileShown, "a hidden Today model must not read on a revision change")
    }

    @Test("selecting the side that is already selected does nothing: one read, not two")
    func selectingTheSameSideTwiceIsANoOp() async throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        defer { rig.model.hide() }

        sides.select(.timer)
        #expect(rig.scripted.readCalls == 0, "Timer while on Timer must not touch the Today model")

        sides.select(.today)
        try #require(await eventually { rig.model.state != .notLoaded })
        sides.select(.today)
        await rig.settle()

        #expect(rig.scripted.readCalls == 1)
        #expect(sides.side == .today)
    }

    @Test("resetToTimer returns to Timer and hides the Today model; on Timer already it changes nothing")
    func resetToTimer() async throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        sides.select(.today)
        try #require(await eventually { rig.model.state != .notLoaded })

        sides.resetToTimer()

        #expect(sides.side == .timer)
        #expect(rig.model.state == .notLoaded)

        let reads = rig.scripted.readCalls
        sides.resetToTimer()
        await rig.settle()
        #expect(sides.side == .timer)
        #expect(rig.scripted.readCalls == reads)
    }

    @Test("a Today -> Timer -> Today round trip loads afresh rather than showing the earlier day")
    func roundTripReloads() async throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        defer { rig.model.hide() }
        sides.select(.today)
        try #require(await eventually { rig.model.state != .notLoaded })
        sides.select(.timer)

        sides.select(.today)

        #expect(await eventually { rig.scripted.readCalls == 2 }, "the second show must read again")
    }

}

@MainActor
@Suite("Popover side switch: view and composition (AC-17, AC-18)", .timeLimit(.minutes(3)))
struct PopoverSideSwitchViewTests {

    // MARK: Helpers

    private func height(of view: PopoverView) -> CGFloat {
        let host = NSHostingView(rootView: view)
        host.layout()
        return host.fittingSize.height
    }

    /// Hosts `view` in a real window, as the existing hosted suites do, and keeps both alive.
    @MainActor
    private final class HostedPopover {
        let host: NSView
        let window: NSWindow
        init(contentView: NSView) {
            host = contentView
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = contentView
            contentView.layoutSubtreeIfNeeded()
        }
        convenience init(_ view: PopoverView) { self.init(contentView: NSHostingView(rootView: view)) }
        func close() { window.close() }
        var buttons: [NSButton] {
            host.layoutSubtreeIfNeeded()
            return findAllButtons(in: host)
        }
        var segmented: [NSSegmentedControl] {
            host.layoutSubtreeIfNeeded()
            return Self.segmentedControls(in: host)
        }
        static func segmentedControls(in root: NSView) -> [NSSegmentedControl] {
            var result: [NSSegmentedControl] = []
            if let control = root as? NSSegmentedControl { result.append(control) }
            for subview in root.subviews { result.append(contentsOf: segmentedControls(in: subview)) }
            return result
        }
    }

    private func pendingPrompt() async throws -> (NotePromptModel, FakeNotePromptEnrichmentStoring) {
        let session = FocusSession(id: UUID(), planned: .seconds(1500), actual: .seconds(1500), overtime: .zero, title: "deep work")
        let sessionStore = SpySessionStoring()
        await sessionStore.setStubbedHistory(HistoryLoadResult(sessions: [session], hadDamagedRecords: false))
        let enrichment = FakeNotePromptEnrichmentStoring()
        let model = NotePromptModel.forTesting(
            sessionStore: sessionStore, enrichmentStore: enrichment, boundaryStore: FakeNotePromptBoundaryStoring())
        return (model, enrichment)
    }

    private func showToday(_ sides: PopoverSideModel) async throws {
        sides.select(.today)
        try #require(await eventually { sides.today.state != .notLoaded }, "the Today model never loaded")
    }

    // MARK: PopoverView.sides and sideBinding

    @Test("sideBinding reads the model's side and its setter selects it")
    func sideBindingDrivesTheModel() async throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        let view = PopoverView(controller: rig.controller, sides: sides)
        defer { rig.model.hide() }
        #expect(view.sideBinding.wrappedValue == .timer)

        view.sideBinding.wrappedValue = .today
        #expect(sides.side == .today)
        #expect(view.sideBinding.wrappedValue == .today)
        #expect(await eventually { rig.model.state != .notLoaded }, "the binding's setter must go through select, which shows the model")

        view.sideBinding.wrappedValue = .timer
        #expect(sides.side == .timer)
        #expect(rig.model.state == .notLoaded)
    }

    @Test("without a PopoverSideModel the binding reads Timer and setting it does nothing")
    func sideBindingWithoutSides() {
        let view = PopoverView(controller: SessionController(clock: TestClock()))
        #expect(view.sides == nil)
        #expect(view.sideBinding.wrappedValue == .timer)

        view.sideBinding.wrappedValue = .today

        #expect(view.sideBinding.wrappedValue == .timer)
    }

    @Test("PopoverView.persistenceAware forwards the sides it requires onto the view")
    func persistenceAwareForwardsSides() async throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        let notePrompt = NotePromptModel.forTesting(
            sessionStore: SpySessionStoring(), enrichmentStore: FakeNotePromptEnrichmentStoring(),
            boundaryStore: FakeNotePromptBoundaryStoring())
        let popoverOpens = PopoverOpenSignal()
        var opened = 0

        let popover = PopoverView.persistenceAware(
            controller: rig.controller, persistence: rig.coordinator, notePrompt: notePrompt,
            enrichmentStore: NoOpSessionEnrichmentStoring(), onOpenSettings: { opened += 1 }, onQuit: {},
            popoverOpens: popoverOpens, sides: sides, shortcutHints: nil)

        #expect(popover.sides === sides)
        #expect(popover.persistence === rig.coordinator)
        #expect(popover.notePrompt === notePrompt)
        #expect(popover.popoverOpens === popoverOpens)
        let openSettings = try #require(popover.onOpenSettings)
        openSettings()
        #expect(opened == 1)
    }

    // MARK: The rendered switch

    @Test("with sides the popover renders a two-segment control titled Timer and Today; without sides it renders none")
    func segmentedControlRenders() async throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        let withSides = HostedPopover(PopoverView(controller: rig.controller, sides: sides))
        defer { withSides.close() }
        let without = HostedPopover(PopoverView(controller: rig.controller))
        defer { without.close() }

        let controls = withSides.segmented
        try #require(controls.count == 1, "exactly one switch")
        #expect(controls[0].segmentCount == 2)
        #expect(controls[0].label(forSegment: 0) == PopoverSide.timer.title)
        #expect(controls[0].label(forSegment: 1) == PopoverSide.today.title)
        #expect(controls[0].selectedSegment == 0)
        #expect(without.segmented.isEmpty, "no sides, no switch: today's behaviour")
    }

    @Test("choosing the Today segment selects the Today side, and the segment follows the model (R-SEGMENT)")
    func segmentedControlDrivesAndFollows() async throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        let hosted = HostedPopover(PopoverView(controller: rig.controller, sides: sides))
        defer { hosted.close(); rig.model.hide() }
        let control = try #require(hosted.segmented.first)

        control.selectedSegment = 1
        _ = control.sendAction(control.action, to: control.target)
        #expect(sides.side == .today, "the control's action never reached the binding")

        sides.select(.timer)
        #expect(await eventually { hosted.segmented.first?.selectedSegment == 0 }, "the control must follow the model back to Timer")
    }

    // MARK: Banner and prompt on both sides (AC-17)

    @Test("a pending notice renders its banner on the Today side, can be dismissed there, and switching sides neither dismisses nor raises it")
    func bannerOnTheTodaySide() async throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        let view = PopoverView(controller: rig.controller, persistence: rig.coordinator, sides: sides)
        defer { rig.model.hide() }
        try await showToday(sides)
        let baseline = height(of: view)

        try await rig.spy.setNoticePending(.restoreBanner, true)
        await rig.coordinator.refreshPendingNotice()
        try #require(rig.coordinator.pendingNotice == .restoreBanner)
        let withBanner = height(of: view)
        #expect(withBanner > baseline + 20, "the banner must render on the Today side: \(withBanner)pt with it, \(baseline)pt without")

        sides.select(.timer)
        #expect(rig.coordinator.pendingNotice == .restoreBanner, "switching to Timer must not dismiss the notice")
        sides.select(.today)
        #expect(rig.coordinator.pendingNotice == .restoreBanner, "switching to Today must not dismiss the notice")

        await rig.coordinator.dismissNotice()
        try #require(await eventually { sides.today.state != .notLoaded })
        #expect(sides.side == .today)
        #expect(rig.coordinator.pendingNotice == nil)
        #expect(height(of: view) == baseline, "a dismissed notice leaves no banner on the Today side")
    }

    @Test("a pending note prompt renders on the Today side, can be answered there, and switching sides neither answers nor drops it")
    func notePromptOnTheTodaySide() async throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        let (notePrompt, enrichment) = try await pendingPrompt()
        let view = PopoverView(controller: rig.controller, notePrompt: notePrompt, sides: sides)
        defer { rig.model.hide() }
        try await showToday(sides)
        let baseline = height(of: view)

        await notePrompt.refresh()
        let pending = try #require(notePrompt.pendingSession)
        #expect(height(of: view) > baseline + 20, "the prompt must render on the Today side")

        sides.select(.timer)
        #expect(notePrompt.pendingSession?.id == pending.id, "switching to Timer must not answer the prompt")
        sides.select(.today)
        #expect(notePrompt.pendingSession?.id == pending.id, "switching to Today must not answer the prompt")
        // Leaving the Today side hides its model, so coming back starts a fresh read. Wait for it:
        // the closing height comparison is against a baseline taken with the day loaded.
        try #require(await eventually { rig.model.state != .notLoaded })

        await notePrompt.submit("merged")
        #expect(notePrompt.pendingSession == nil)
        #expect(await enrichment.attachedNotes.map(\.0) == [pending.id], "the note was saved for that session")
        #expect(sides.side == .today, "answering does not change the side")
        #expect(height(of: view) == baseline)
    }

    @Test("a real click on the prompt's Skip button, rendered on the Today side, answers it (positional: Skip is the first button)")
    func skipButtonOnTheTodaySide() async throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        let (notePrompt, enrichment) = try await pendingPrompt()
        defer { rig.model.hide() }
        try await showToday(sides)
        await notePrompt.refresh()
        let pending = try #require(notePrompt.pendingSession)
        let hosted = HostedPopover(PopoverView(controller: rig.controller, notePrompt: notePrompt, sides: sides))
        defer { hosted.close() }
        let buttons = hosted.buttons
        try #require(buttons.count >= 2, "the prompt's buttons and the Today view's copy control must render")

        buttons[0].performClick(nil)

        #expect(await eventually { notePrompt.pendingSession == nil }, "Skip never reached the model")
        #expect(await enrichment.attachedNotes.map(\.0) == [pending.id])
        #expect(sides.side == .today)
    }

    // MARK: Settings footer on both sides

    @Test("the Settings… footer renders on both sides: the Today side has the copy control plus the footer, and the footer button opens settings")
    func settingsFooterOnBothSides() async throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        var opened = 0
        let hosted = HostedPopover(PopoverView(controller: rig.controller, onOpenSettings: { opened += 1 }, sides: sides))
        let bare = HostedPopover(PopoverView(controller: rig.controller, sides: sides))
        defer { hosted.close(); bare.close(); rig.model.hide() }

        #expect(hosted.buttons.count == 1, "Timer side, idle: only the Settings… footer")

        sides.select(.today)
        #expect(await eventually { hosted.buttons.count == 2 }, "Today side: the copy control and the Settings… footer")
        #expect(await eventually { bare.buttons.count == 1 }, "Today side without a footer: the copy control alone")

        let footer = try #require(hosted.buttons.last)
        footer.performClick(nil)
        #expect(opened == 1, "the footer's button, rendered on the Today side, must open settings")
    }

    // MARK: AC-18 — the timer is untouched

    /// Switches timer -> today -> timer through the view's own binding and compares the controller
    /// and the status item's REAL button title before, during and after. `TimerState` is compared
    /// whole, so a pause, a stop or a restart on the way would show; the snapshot count shows that no
    /// command reached the persistence path either. A TestClock that is never advanced keeps the
    /// remaining time fixed, so equality means "no command", not "no time passed".
    ///
    /// The title is read off a real `MenuBarController`'s status-item button, not recomputed from
    /// the state: `TitleFormatter.timeText(for: controller.state)` on both sides of a comparison
    /// can never differ. The menu bar is built after the timer is running (its initializer pushes
    /// the title), so the "before" title is what the Engineer sees.
    private func switchingLeavesTheTimerAlone(_ rig: TodayModelRig, expecting isExpectedState: (TimerState) -> Bool) async throws {
        let menuBar = MenuBarController(controller: rig.controller, statusBar: NSStatusBar())
        func shownTitle() -> String? { menuBar.statusItem.button?.attributedTitle.string }
        let sides = PopoverSideModel(today: rig.model)
        let view = PopoverView(controller: rig.controller, persistence: rig.coordinator, sides: sides)
        defer { rig.model.hide() }
        let before = rig.controller.state
        try #require(isExpectedState(before), "sanity: the controller is in the state under test, not \(before)")
        let beforeTitle = try #require(shownTitle(), "the status item has no button")
        try #require(!beforeTitle.isEmpty && !beforeTitle.contains("Ready"), "sanity: the status item shows a running timer, not '\(beforeTitle)'")
        let snapshots = await rig.spy.savedSnapshots.count

        view.sideBinding.wrappedValue = .today
        try #require(await eventually { rig.model.state != .notLoaded })
        await rig.coordinator.drainPendingOperations()
        #expect(rig.controller.state == before, "the timer changed while Today was showing")
        #expect(shownTitle() == beforeTitle, "the menu-bar title changed while Today was showing")

        view.sideBinding.wrappedValue = .timer
        await rig.coordinator.drainPendingOperations()
        #expect(rig.controller.state == before, "the timer changed after switching back")
        #expect(shownTitle() == beforeTitle, "the menu-bar title changed after switching back")
        #expect(await rig.spy.savedSnapshots.count == snapshots, "switching sides must not store a snapshot: no command reached the controller")
    }

    @Test("switching Timer -> Today -> Timer leaves a running focus untouched (AC-18)")
    func focusUntouched() async throws {
        let rig = try TodayModelRig(.scripted)
        await rig.startFocus()
        try await switchingLeavesTheTimerAlone(rig) { if case .focus = $0 { true } else { false } }
    }

    @Test("switching Timer -> Today -> Timer leaves a running break untouched (AC-18)")
    func breakUntouched() async throws {
        let rig = try TodayModelRig(.scripted)
        await rig.completeOneFocus()
        await rig.startNext()
        try await switchingLeavesTheTimerAlone(rig) { if case .breakRunning = $0 { true } else { false } }
    }

    // MARK: Composition (AC-17)

    private func wire(
        _ rig: TodayModelRig, passingTodayModel: Bool = true
    ) async -> (AppComposition.PersistenceWiring, MenuBarController) {
        let menuBar = MenuBarController(controller: rig.controller, statusBar: NSStatusBar())
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: rig.controller, menuBar: menuBar, store: rig.spy,
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            coordinator: rig.coordinator, notePromptBoundaryStore: FakeNotePromptBoundaryStoring(),
            todayModel: passingTodayModel ? rig.model : nil)
        return (wiring, menuBar)
    }

    @Test("the wiring hands out the Today model it was given, and the side model is built over it")
    func wiringUsesTheGivenTodayModel() async throws {
        let rig = try TodayModelRig(.scripted)
        let (wiring, _) = await wire(rig)
        #expect(wiring.todayModel === rig.model)
        #expect(wiring.popoverSides.today === rig.model)
        #expect(wiring.popoverSides.side == .timer)
    }

    @Test("with no Today model passed, the testing wiring builds one and still hands the same one to the side model")
    func wiringBuildsADefaultTodayModel() async throws {
        let rig = try TodayModelRig(.scripted)
        let (wiring, _) = await wire(rig, passingTodayModel: false)
        #expect(wiring.popoverSides.today === wiring.todayModel)
        #expect(wiring.todayModel !== rig.model)
    }

    @Test("the pre-open hook returns the popover to Timer and hides the Today model (AC-17)")
    func preOpenHookResetsToTimer() async throws {
        let rig = try TodayModelRig(.scripted)
        let (wiring, menuBar) = await wire(rig)
        wiring.popoverSides.select(.today)
        try #require(await eventually { rig.model.state != .notLoaded })
        let hook = try #require(menuBar.onWillShowPopover, "onWillShowPopover must be wired")

        hook()

        // Synchronous, like the hook's own `popoverOpens.bump()`: the reset must be done before the
        // popover is shown, or the Engineer sees Today for a frame.
        #expect(wiring.popoverSides.side == .timer, "reopening must start on the Timer side")
        #expect(rig.model.state == .notLoaded, "the Today model must be hidden again")
    }

    @Test("the popover's close hook returns it to Timer and hides the Today model (AC-17; R-CLOSE: invoked by the test)")
    func closeHookResetsToTimer() async throws {
        let rig = try TodayModelRig(.scripted)
        let (wiring, menuBar) = await wire(rig)
        wiring.popoverSides.select(.today)
        try #require(await eventually { rig.model.state != .notLoaded })
        let hook = try #require(menuBar.onDidClosePopover, "onDidClosePopover must be wired")

        hook()

        #expect(wiring.popoverSides.side == .timer)
        #expect(rig.model.state == .notLoaded)
    }

    @Test("the popover's did-close notice, posted as AppKit addresses it, reaches the hook and resets the side")
    func closeNoticeReachesTheHook() async throws {
        let rig = try TodayModelRig(.scripted)
        let (wiring, menuBar) = await wire(rig, passingTodayModel: true)
        wiring.popoverSides.select(.today)

        NotificationCenter.default.post(name: NSPopover.didCloseNotification, object: menuBar.popoverNotificationObject)
        #expect(wiring.popoverSides.side == .timer)

        // Another popover's close is not this controller's.
        wiring.popoverSides.select(.today)
        NotificationCenter.default.post(name: NSPopover.didCloseNotification, object: NSPopover())
        #expect(wiring.popoverSides.side == .today)
        wiring.popoverSides.resetToTimer()
    }

    @Test("with the default Today model, the hooks reset the side too")
    func hooksResetTheDefaultModel() async throws {
        let rig = try TodayModelRig(.scripted)
        let (wiring, menuBar) = await wire(rig, passingTodayModel: false)
        wiring.popoverSides.select(.today)
        try #require(await eventually { wiring.todayModel.state != .notLoaded })

        try fire(menuBar.onWillShowPopover)
        #expect(wiring.popoverSides.side == .timer)
        #expect(wiring.todayModel.state == .notLoaded)

        wiring.popoverSides.select(.today)
        try #require(await eventually { wiring.todayModel.state != .notLoaded })
        try fire(menuBar.onDidClosePopover)
        #expect(wiring.popoverSides.side == .timer)
        #expect(wiring.todayModel.state == .notLoaded)
    }

    @Test("in the composed popover, the Today side shows the copy control and a click copies the worklog; reopening shows Timer")
    func composedPopoverEndToEnd() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: WorklogFixtures.mixedDay, damagedCount: 0)
        let (wiring, menuBar) = await wire(rig)
        let content = try #require(menuBar.popoverContentView)
        let hosted = HostedPopover(contentView: content)
        defer { hosted.close(); rig.model.hide() }
        #expect(hosted.buttons.count == 2, "Timer side, idle: only the footer's two controls, quit and Settings…")

        wiring.popoverSides.select(.today)
        try #require(await eventually { rig.model.canCopy })
        try #require(await eventually { hosted.buttons.count == 3 }, "Today side: the copy control and the footer's two")
        let copy = try #require(hosted.buttons.first, "render order: the Today view comes before the footer")
        #expect(copy.isEnabled)
        copy.performClick(nil)

        #expect(await eventually { rig.pasteboard.strings.count >= 1 }, "the click never reached the model")
        await rig.settle()
        #expect(rig.pasteboard.strings == [WorklogFixtures.mixedDayMarkdown])

        try fire(menuBar.onWillShowPopover)
        #expect(await eventually { hosted.buttons.count == 2 }, "reopening must render the Timer side again")
        #expect(await eventually { hosted.segmented.first?.selectedSegment == 0 })
    }

    // MARK: Zero reads on a Timer-side open (sad.md §6)

    @Test("opening on the Timer side and closing makes no worklog read; showing Today does")
    func timerSideOpenAndCloseReadNoWorklog() async throws {
        let rig = try TodayModelRig(.scripted)
        let (wiring, menuBar) = await wire(rig)
        await wiring.restored.value
        defer { rig.model.hide() }

        try fire(menuBar.onWillShowPopover)
        await rig.settle()
        try fire(menuBar.onDidClosePopover)
        await rig.settle()
        #expect(rig.scripted.readCalls == 0, "an open and a close on the Timer side must not read the worklog")

        wiring.popoverSides.select(.today)
        #expect(await eventually { rig.scripted.readCalls >= 1 }, "sanity: the counter is live, Today does read")
    }

    @Test("the Today feature adds no history read to a popover open")
    func todayAddsNoHistoryRead() async throws {
        let counting = CountingSessionStoring()
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: TestClock(), statusBar: NSStatusBar())
        let wiring = await AppComposition.wirePersistenceForTesting(
            controller: controller, menuBar: menuBar, store: counting,
            enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
            notePromptBoundaryStore: FakeNotePromptBoundaryStoring())
        await wiring.restored.value
        defer { wiring.todayModel.hide() }

        /// The history-read count once it has stopped moving: sampled every 25 ms until four
        /// samples in a row (100 ms of quiet) agree. A single sample after a fixed sleep flaked
        /// under load, when the open's reads were still in flight; waiting for quiet needs no
        /// guess about how long they take. The negative check below (Today adds none) can only
        /// show "nothing within the quiet window", so that 100 ms is its fixed grace period.
        func settledHistoryReads() async -> Int {
            var last = await counting.loadHistoryCalls
            var quietSamples = 0
            await eventually(timeout: .seconds(5), pollInterval: .milliseconds(25)) {
                let now = await counting.loadHistoryCalls
                if now == last { quietSamples += 1 } else { last = now; quietSamples = 0 }
                return quietSamples >= 4
            }
            return last
        }

        func open() async -> Int {
            menuBar.onWillShowPopover?()
            await wiring.coordinator.drainPendingOperations()
            return await settledHistoryReads()
        }

        let afterFirstOpen = await open()
        let afterSecondOpen = await open()
        let perOpen = afterSecondOpen - afterFirstOpen
        #expect(perOpen >= 1, "sanity: an open does read history today (the note prompt's), so the counter is live")

        try await showToday(wiring.popoverSides)
        #expect(await settledHistoryReads() == afterSecondOpen, "showing Today must not read history")

        try fire(menuBar.onDidClosePopover)
        let afterThirdOpen = await open()
        #expect(afterThirdOpen - afterSecondOpen == perOpen,
                "an open after Today was used must cost exactly what an open costs without it")
    }

    // MARK: Production builder

    @Test("AppComposition.makeTodayModel builds a model that has not read and has nothing to copy (never copy() here: it uses the system pasteboard)")
    func makeTodayModelBuildsAnIdleModel() async throws {
        let rig = try TodayModelRig(.scripted)

        let model = AppComposition.makeTodayModel(coordinator: rig.coordinator, clock: rig.clock)
        await rig.settle()

        #expect(model.state == .notLoaded)
        #expect(model.copyStatus == .idle)
        #expect(!model.canCopy)
        #expect(rig.scripted.readCalls == 0)
    }
}

/// Unwraps a menu-bar hook and calls it. A helper rather than `try #require(hook)()` inline: that
/// spelling — calling the result of the `#require` macro directly — crashes this toolchain's type
/// checker (an assertion in its constraint system) instead of compiling.
@MainActor
private func fire(_ hook: (() -> Void)?, sourceLocation: SourceLocation = #_sourceLocation) throws {
    let hook = try #require(hook, sourceLocation: sourceLocation)
    hook()
}

/// today-worklog review fix: the focus picker's draft (a typed task title, custom minutes, an
/// inline error) survives a Timer -> Today -> Timer switch.
///
/// `PopoverView.body` removes the Timer side from the hierarchy while Today shows, and
/// `FocusPickerView` keeps its `FocusPickerModel` in `@State`, so the model used to be rebuilt on
/// every return to Timer. The draft now lives in `PopoverSideModel` (`timerDraft(orMake:)`) and is
/// dropped only when a start actually leaves idle (`discardTimerDraft`).
@MainActor
@Suite("Popover side switch: the focus picker's draft (AC-18)", .timeLimit(.minutes(2)))
struct PopoverTimerDraftTests {

    private func makeModel() -> FocusPickerModel { FocusPickerModel(onStart: { _, _ in }) }

    @Test("timerDraft(orMake:) returns the same model on every call and builds it once")
    func draftIsBuiltOnce() throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        var made = 0

        let first = sides.timerDraft { made += 1; return makeModel() }
        let second = sides.timerDraft { made += 1; return makeModel() }

        #expect(first === second)
        #expect(made == 1, "the factory must not run while a draft exists")
    }

    @Test("after discardTimerDraft the next call builds a new model")
    func discardMakesANewDraft() throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        let first = sides.timerDraft(orMake: makeModel)
        first.title = "typed"

        sides.discardTimerDraft()
        let second = sides.timerDraft(orMake: makeModel)

        #expect(second !== first)
        #expect(second.title.isEmpty)
        #expect(sides.timerDraft(orMake: makeModel) === second, "the new draft is kept in turn")
    }

    @Test("a title and custom minutes typed on the Timer side are still there after Today and back")
    func draftSurvivesASideSwitch() throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        let view = PopoverView(controller: rig.controller, sides: sides)
        defer { rig.model.hide() }
        let model = view.focusPicker.model
        #expect(view.focusPicker.model === model, "the same draft is offered each time the view is evaluated")
        model.title = "write the report"
        model.customMinutes = "37"

        sides.select(.today)
        sides.select(.timer)

        let after = view.focusPicker.model
        #expect(after === model, "the picker's model was rebuilt across the side switch")
        #expect(after.title == "write the report")
        #expect(after.customMinutes == "37")
    }

    @Test("the draft also survives resetToTimer, which a popover close and reopen performs while idle")
    func draftSurvivesResetToTimer() throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        let view = PopoverView(controller: rig.controller, sides: sides)
        defer { rig.model.hide() }
        let model = view.focusPicker.model
        model.title = "keep me"
        sides.select(.today)

        sides.resetToTimer()

        #expect(view.focusPicker.model === model)
        #expect(view.focusPicker.model.title == "keep me")
        sides.resetToTimer()
        #expect(view.focusPicker.model.title == "keep me", "a reset while already on Timer changes nothing")
    }

    @Test("a valid commit starts the focus with the title and discards the draft once the timer is idle again")
    func validCommitDiscardsTheDraft() throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        let view = PopoverView(controller: rig.controller, sides: sides)
        let model = view.focusPicker.model
        model.title = "ship it"
        model.customMinutes = "25"

        model.commit()

        #expect(rig.controller.state == .focus(remaining: .seconds(25 * 60)), "sanity: the start happened")
        #expect(rig.controller.displayedIntent == "ship it")
        rig.controller.cancel()
        try #require(rig.controller.state == .idle, "sanity: the timer is idle again")
        let next = view.focusPicker.model
        #expect(next !== model, "a started focus must not leave its title in the next idle picker")
        #expect(next.title.isEmpty)
        #expect(next.customMinutes.isEmpty)
    }

    /// The production popover always has a side model, so the model the picker shows is the one
    /// `PopoverView.focusPicker` builds for `PopoverSideModel.timerDraft(orMake:)` — a second
    /// construction site beside `FocusPickerView.init`. A quick pick through it must carry the
    /// title too (review round 2).
    @Test("a quick pick through the draft model starts the focus with the typed title")
    func quickPickThroughTheDraftCarriesTheTitle() throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        let view = PopoverView(controller: rig.controller, sides: sides)
        let model = view.focusPicker.model
        model.title = "review"

        model.startQuickPick(.seconds(15 * 60))

        #expect(rig.controller.state == .focus(remaining: .seconds(15 * 60)))
        #expect(rig.controller.displayedIntent == "review")
        rig.controller.cancel()
        #expect(view.focusPicker.model !== model, "the started draft is discarded")
    }

    @Test("the side model does not keep itself alive through its draft")
    func draftDoesNotRetainTheSideModel() throws {
        let rig = try TodayModelRig(.scripted)
        weak var weakSides: PopoverSideModel?
        do {
            let sides = PopoverSideModel(today: rig.model)
            weakSides = sides
            _ = PopoverView(controller: rig.controller, sides: sides).focusPicker.model
        }
        #expect(weakSides == nil, "PopoverSideModel -> draft -> start closure -> PopoverSideModel is a cycle")
    }

    @Test("an invalid commit leaves the timer idle and keeps the draft, its text and its error message")
    func invalidCommitKeepsTheDraft() throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        let view = PopoverView(controller: rig.controller, sides: sides)
        let model = view.focusPicker.model
        model.title = "still typing"
        model.customMinutes = "not a number"

        model.commit()

        #expect(rig.controller.state == .idle)
        #expect(model.errorMessage == FocusDurationValidator.errorMessage)
        let again = view.focusPicker.model
        #expect(again === model, "a rejected start must not throw the draft away")
        #expect(again.title == "still typing")
        #expect(again.customMinutes == "not a number")
        #expect(again.errorMessage == FocusDurationValidator.errorMessage)
    }

    @Test("without sides every focusPicker builds its own model, so nothing leaks between placeholder popovers")
    func withoutSidesNothingIsShared() {
        let controller = SessionController(clock: TestClock())
        let view = PopoverView(controller: controller)

        let first = view.focusPicker.model
        first.title = "typed"

        #expect(view.focusPicker.model !== first)
        #expect(view.focusPicker.model.title.isEmpty)
        #expect(PopoverView(controller: controller).focusPicker.model !== first)
    }

    // MARK: Hosted

    private func taskField(in host: NSView) -> NSTextField? {
        host.layoutSubtreeIfNeeded()
        return findAllTextFields(in: host).first { $0.placeholderString == "Task (optional)" }
    }

    /// Text fields DO bridge to `NSTextField` on this host (`PopoverViewTests` types into the
    /// 'Task (optional)' field the same way), so the rendered field itself can be checked.
    @Test("hosted: the rendered task field shows the typed title again after Today and back")
    func hostedFieldKeepsItsTitle() async throws {
        let rig = try TodayModelRig(.scripted)
        let sides = PopoverSideModel(today: rig.model)
        let host = NSHostingView(rootView: PopoverView(controller: rig.controller, sides: sides))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close(); rig.model.hide() }
        try #require(await eventually { taskField(in: host) != nil }, "sanity: the idle Timer side must render the task field")
        let field = try #require(taskField(in: host))
        field.stringValue = "deep"
        field.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: field))

        sides.select(.today)
        try #require(await eventually { taskField(in: host) == nil }, "sanity: the Timer side is out of the hierarchy while Today shows")
        sides.select(.timer)

        try #require(await eventually { taskField(in: host) != nil }, "the task field never came back")
        #expect(taskField(in: host)?.stringValue == "deep", "the field came back empty: the draft was lost on the side switch")
    }
}
