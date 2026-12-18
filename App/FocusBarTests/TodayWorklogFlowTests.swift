import Testing
import Foundation
import AppKit
import SwiftUI
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// today-worklog T14, e2e-through-UI rows of test-plan.md (AC-01, AC-04, AC-09, AC-10, AC-16, AC-17).
///
/// Every test drives the REAL launch wiring (`AppComposition.wirePersistenceForTesting`, ending in the
/// production `wirePersistence`) over a real `MenuBarController`, and interacts through the view the
/// wiring installed (`menuBar.popoverContentView`), hosted in a window. The storage is a real
/// `WorklogStore` over an ephemeral SwiftData container (`TodayModelRig(.real)`); the only doubles are
/// the pasteboard (`RecordingPasteboard`, so nothing here can touch the machine's clipboard) and the
/// day-boundary sleeper (`ManualSleeper`). A focus is completed by the real `SessionController`
/// through `TodayModelRig.completeOneFocus`, and the setting is changed through the wired
/// `WorklogSettingsModel`.
///
/// NAMED RESIDUALS:
/// - R-DRAWN: SwiftUI `Text` is drawn, not hosted, so what the Today side SHOWS is observed as the
///   model state the view renders (`TodayModel.state`, `copyStatus`) and as `TodayView.summaryRows`
///   and `TodayView.lineTexts` (the view's own wording functions), plus real buttons. That the
///   rendered pixels carry those strings is not observed here; `TodayViewTests` owns the wording.
/// - R-SEGMENT: the real `NSSegmentedControl` is driven by setting `selectedSegment` and sending its
///   action (how AppKit delivers a click, not a mouse click).
/// - R-CLOSE: a popover cannot be shown headlessly, so `onWillShowPopover` / `onDidClosePopover` are
///   invoked by the test. That AppKit calls them at the right moments is not observed.
/// - R-COPYBUTTON: the copy control is found positionally — the first real `NSButton` of the hosted
///   tree, because the Today view renders before the Settings… footer (the convention
///   `PopoverSideSwitchViewTests.composedPopoverEndToEnd` uses). The checkbox-style `Toggle`s are not
///   bridged on this host, so none is involved.
/// - R-KEYBOARD: no keyboard equivalent for the copy control is offered, so none is exercised. A
///   shortcut added later would need its own row.
/// - R-REAL-PASTEBOARD: `SystemPasteboard` is never exercised; whether `NSPasteboard.general`
///   accepts the text is outside the test host's remit (the source check in `TodayWorklogEgressTests`
///   pins where it is used).
@MainActor
@Suite("Today worklog: flows through the hosted popover", .timeLimit(.minutes(3)))
struct TodayWorklogFlowTests {

    // MARK: Rig

    /// The composed popover for one test: real wiring, real menu-bar controller, the installed
    /// content view hosted in a window. `close()` must run on every path.
    @MainActor
    private final class Flow {
        let rig: TodayModelRig
        let menuBar: MenuBarController
        let wiring: AppComposition.PersistenceWiring
        let window: NSWindow
        let host: NSView

        init(rig: TodayModelRig, menuBar: MenuBarController, wiring: AppComposition.PersistenceWiring, content: NSView) {
            self.rig = rig
            self.menuBar = menuBar
            self.wiring = wiring
            host = content
            window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 300, height: 500),
                styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = content
            content.layoutSubtreeIfNeeded()
        }

        /// A Flow over a real store holding the mixed day (`WorklogFixtures.mixedDay`) unless told not to.
        static func make(seedMixedDay: Bool = true) async throws -> Flow {
            let rig = try TodayModelRig(.real)
            if seedMixedDay { try await seed(rig.container!) }
            let menuBar = MenuBarController(controller: rig.controller, statusBar: NSStatusBar())
            let wiring = await AppComposition.wirePersistenceForTesting(
                controller: rig.controller, menuBar: menuBar, store: rig.backed,
                enrichmentStore: NoOpSessionEnrichmentStoring(), storeIsDurable: true,
                coordinator: rig.coordinator, notePromptBoundaryStore: FakeNotePromptBoundaryStoring(),
                todayModel: rig.model)
            await wiring.restored.value
            // `wirePersistence` re-seeds the controller with the stored rhythm (Deep Work, overtime
            // on, since this wiring has no settings store), which would turn the rig's one-second
            // focus into an overtime phase that never completes by itself. Put the rig's rhythm back
            // so a focus started by a test completes on one tick, as in `TodayModelRig` alone.
            rig.controller.applyCommittedSettings(
                AppSettings(
                    focusDuration: .seconds(1), shortBreakDuration: .seconds(1),
                    longBreakDuration: .seconds(1), focusesBeforeLongBreak: 4,
                    overtimeEnabled: false, autoStartEnabled: false
                ),
                isLaunchSeed: true
            )
            let content = try #require(menuBar.popoverContentView, "the wiring must install the popover content")
            return Flow(rig: rig, menuBar: menuBar, wiring: wiring, content: content)
        }

        /// The mixed day as stored rows, notes through a real `SessionEnrichmentStore`. Written
        /// before anything is shown, so no revision-driven read is involved in seeding.
        private static func seed(_ container: ModelContainer) async throws {
            let enrichment = SessionEnrichmentStore(container: container)
            for entry in WorklogFixtures.mixedDay {
                try seedFocusRow(
                    in: container, id: entry.id,
                    plannedSeconds: entry.planned.timeInterval, actualSeconds: entry.actual.timeInterval,
                    overtimeSeconds: entry.overtime.timeInterval,
                    title: entry.title, completedAt: entry.recordedAt)
                if let note = entry.note { try await enrichment.attachNote(note, to: entry.id) }
            }
        }

        func close() {
            window.close()
            rig.model.hide()
        }

        var model: TodayModel { rig.model }
        var pasteboard: RecordingPasteboard { rig.pasteboard }

        var buttons: [NSButton] {
            host.layoutSubtreeIfNeeded()
            return findAllButtons(in: host)
        }

        var segmented: NSSegmentedControl? {
            host.layoutSubtreeIfNeeded()
            return Self.firstSegmented(in: host)
        }

        private static func firstSegmented(in root: NSView) -> NSSegmentedControl? {
            if let control = root as? NSSegmentedControl { return control }
            for subview in root.subviews { if let found = firstSegmented(in: subview) { return found } }
            return nil
        }

        /// Chooses a segment on the real control and delivers its action, as AppKit does (R-SEGMENT).
        func choose(_ side: PopoverSide) throws {
            let control = try #require(segmented, "the popover must render its Timer | Today switch")
            control.selectedSegment = PopoverSide.allCases.firstIndex(of: side)!
            _ = control.sendAction(control.action, to: control.target)
        }

        /// Opens the popover the way the status item does, then the test's own switch to Today, and
        /// waits for the first load.
        func openAndShowToday() async throws {
            try fire(menuBar.onWillShowPopover)
            try choose(.today)
            try #require(await eventually { model.state != .notLoaded }, "the Today side never loaded")
        }

        /// The Today view's copy control (R-COPYBUTTON), after checking it is there and enabled.
        func copyControl() async throws -> NSButton {
            try #require(await eventually { buttons.count == 3 }, "Today side: the copy control and the footer's two, quit and Settings…; got \(buttons.count) buttons")
            let copy = try #require(buttons.first)
            try #require(await eventually { copy.isEnabled }, "the copy control must be enabled for a day with sessions")
            return copy
        }

        func loadedDay() -> WorklogDay? { model.state.loadedDay }
    }

    private static let mixedRows = [
        "Focus time: 2h 02m",
        "Sessions: 5 · Pomodoros: 3",
        "Overtime: 10m (included in focus time)",
    ]

    // MARK: AC-01, AC-17

    @Test("the popover opens on Timer; switching to Today through the hosted control shows the mixed day's four figures")
    func switchingToTodayShowsTheFourFigures() async throws {
        let flow = try await Flow.make()
        defer { flow.close() }

        try fire(flow.menuBar.onWillShowPopover)
        #expect(flow.wiring.popoverSides.side == .timer, "AC-17: the popover opens on the Timer side")
        #expect(flow.segmented?.selectedSegment == 0)
        #expect(flow.model.state == .notLoaded, "AC-17: nothing is read before the Engineer switches")
        #expect(flow.pasteboard.strings.isEmpty)

        try flow.choose(.today)

        #expect(flow.wiring.popoverSides.side == .today)
        try #require(await eventually { flow.model.state != .notLoaded }, "the Today side never loaded")
        let day = try #require(flow.loadedDay(), "the read must succeed, state = \(flow.model.state)")
        #expect(day.summary.focusMinutes == 122)
        #expect(day.summary.sessionCount == 5)
        #expect(day.summary.pomodoroCount == 3)
        #expect(day.summary.overtimeMinutes == 10)
        #expect(day.lines.count == 5)
        #expect(!day.isIncomplete)
        #expect(TodayView.summaryRows(for: day.summary) == Self.mixedRows)
    }

    // MARK: AC-09

    @Test("a real click on the copy control puts exactly the mixed day's Markdown on the pasteboard, once, and confirms")
    func clickingCopyDeliversTheSnapshot() async throws {
        let flow = try await Flow.make()
        defer { flow.close() }
        try await flow.openAndShowToday()
        try #require(flow.loadedDay()?.lines.count == 5, "sanity: the mixed day is on screen")
        let copy = try await flow.copyControl()
        #expect(flow.pasteboard.strings.isEmpty, "nothing is copied before the click")

        copy.performClick(nil)

        #expect(await eventually { flow.pasteboard.strings.count >= 1 }, "the click never reached the model")
        #expect(await eventually { flow.model.copyStatus == .copied }, "the confirmation must follow the accepted write")
        await flow.rig.settle()
        #expect(flow.pasteboard.strings == [WorklogFixtures.mixedDayMarkdown])
    }

    // MARK: AC-04

    @Test("a focus completed through the real controller appears on the visible Today side with no further interaction")
    func completedFocusAppearsOnTheVisibleSide() async throws {
        let flow = try await Flow.make()
        defer { flow.close() }
        try await flow.openAndShowToday()
        try #require(flow.loadedDay()?.summary.sessionCount == 5, "sanity: five sessions before")

        await flow.rig.startFocus(title: "write the report")
        await flow.rig.coordinator.drainPendingOperations()
        #expect(flow.loadedDay()?.summary.sessionCount == 5, "a running focus contributes nothing")
        await flow.rig.finishRunningPhase()

        #expect(await eventually { flow.loadedDay()?.summary.sessionCount == 6 },
                "the completed focus never appeared; state = \(flow.model.state)")
        let day = try #require(flow.loadedDay())
        #expect(day.lines.map(\.title).contains("write the report"))
        #expect(day.summary.pomodoroCount == 4, "a focus that ran its planned length is a pomodoro")
        #expect(day.summary.focusMinutes == 122, "a one-second focus adds no whole minute")
        #expect(flow.wiring.popoverSides.side == .today, "no side switch was needed")
    }

    // MARK: AC-16

    @Test("changing the setting through the settings model changes the visible Today side, and a copy follows it")
    func settingChangeShowsOnTheVisibleSide() async throws {
        let flow = try await Flow.make()
        defer { flow.close() }
        try await flow.openAndShowToday()
        try #require(flow.loadedDay()?.summary.focusMinutes == 122, "sanity: setting on, 122 min")

        await flow.wiring.worklogSettingsModel.setOvertimeCountsAsFocus(false)

        #expect(await eventually { flow.loadedDay()?.summary.focusMinutes == 112 },
                "focus time must drop by the 10 min of overtime; state = \(flow.model.state)")
        let day = try #require(flow.loadedDay())
        #expect(day.summary.overtimeMinutes == 10, "the overtime figure itself does not change")
        let rows = TodayView.summaryRows(for: day.summary)
        #expect(rows.first == "Focus time: 1h 52m")
        #expect(rows.last == "Overtime: 10m (not included in focus time)")
        #expect(rows.last?.hasSuffix("(not included in focus time)") == true)

        let copy = try await flow.copyControl()
        copy.performClick(nil)

        #expect(await eventually { flow.pasteboard.strings.count >= 1 }, "the click never reached the model")
        await flow.rig.settle()
        #expect(flow.pasteboard.strings == [WorklogFixtures.mixedDayMarkdownSettingOff])
    }

    // MARK: AC-10

    @Test("nothing reaches the pasteboard through open, switch, load, live refresh, setting change, switch back and close; the click writes once")
    func onlyTheCopyControlWrites() async throws {
        let flow = try await Flow.make()
        defer { flow.close() }
        func expectNoWrites(_ step: String, sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(flow.pasteboard.strings.isEmpty, "a write happened during: \(step)", sourceLocation: sourceLocation)
        }

        try fire(flow.menuBar.onWillShowPopover)
        expectNoWrites("open")

        try flow.choose(.today)
        try #require(await eventually { flow.model.state != .notLoaded })
        try #require(flow.loadedDay()?.summary.sessionCount == 5)
        expectNoWrites("switch to Today and load")

        await flow.rig.completeOneFocus(title: "write the report")
        try #require(await eventually { flow.loadedDay()?.summary.sessionCount == 6 }, "the live refresh never landed")
        expectNoWrites("live refresh after a completed focus")

        await flow.wiring.worklogSettingsModel.setOvertimeCountsAsFocus(false)
        try #require(await eventually { flow.loadedDay()?.summary.focusMinutes == 112 }, "the setting change never reached the view")
        expectNoWrites("setting change")

        try flow.choose(.timer)
        #expect(flow.wiring.popoverSides.side == .timer)
        expectNoWrites("switch back to Timer")

        try fire(flow.menuBar.onDidClosePopover)
        await flow.rig.settle()
        expectNoWrites("close")

        // The one way in: open again, switch, and click the real control.
        try await flow.openAndShowToday()
        let copy = try await flow.copyControl()
        expectNoWrites("showing the copy control, before its click")
        copy.performClick(nil)

        #expect(await eventually { flow.pasteboard.strings.count >= 1 }, "the click never reached the model")
        await flow.rig.settle()
        #expect(flow.pasteboard.strings.count == 1, "exactly one write, by the click")
        let text = try #require(flow.pasteboard.strings.first)
        #expect(text.hasPrefix("## Worklog — 2026-12-17\n"))
        #expect(text.contains("- Sessions: 6 · Pomodoros: 4\n"), "the copy describes the day as it stands now")
        #expect(text.contains("write the report"))
    }

    // MARK: AC-17

    @Test("after the close hook and the pre-open hook the popover is on Timer again and the Today model is not reading")
    func reopeningReturnsToTimerAndStopsReading() async throws {
        let flow = try await Flow.make()
        defer { flow.close() }
        try await flow.openAndShowToday()
        try #require(flow.model.state != .notLoaded)

        try fire(flow.menuBar.onDidClosePopover)
        try fire(flow.menuBar.onWillShowPopover)

        #expect(flow.wiring.popoverSides.side == .timer)
        #expect(flow.model.state == .notLoaded, "AC-17: the Today model drops its day and stops reading")
        #expect(await eventually { flow.segmented?.selectedSegment == 0 }, "the hosted switch must follow the model back to Timer")
        // Not reading: a store change while hidden produces no load.
        await flow.rig.completeOneFocus(title: "while hidden")
        await flow.rig.settle()
        #expect(flow.model.state == .notLoaded, "a hidden Today model must not follow the store")
        #expect(flow.pasteboard.strings.isEmpty)
    }
}

/// Unwraps a menu-bar hook and calls it: `try #require(hook)()` (calling the macro result directly)
/// crashes this toolchain's type checker.
@MainActor
private func fire(_ hook: (() -> Void)?, sourceLocation: SourceLocation = #_sourceLocation) throws {
    let hook = try #require(hook, sourceLocation: sourceLocation)
    hook()
}
