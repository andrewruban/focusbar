import Testing
import Foundation
import AppKit
import SwiftUI
import FocusData
@testable import FocusBar

/// today-worklog T11 (AC-01, AC-03, AC-03b, AC-06, AC-10, AC-12, AC-13): `TodayView`.
///
/// Two layers, and the line between them is the point of this file.
///
/// - The pure statics (`summaryRows`, `statements`, `lineTexts`, `copyStatusText`)
///   carry every WORDING and every which-statement-when decision, and are asserted exactly.
/// - The hosted tests prove what a headless `NSHostingView` can show: a SwiftUI `Button` bridges to
///   a real `NSButton` (so its enabled state and a real `performClick` are observable), a segmented
///   `Picker` to an `NSSegmentedControl`, a `ScrollView` to an `NSScrollView`, and geometry
///   (`fittingSize`, frames) is real.
///
/// NAMED RESIDUALS — things this host cannot observe, so nothing below claims them:
/// - R-TEXT: a SwiftUI `Text` is drawn, not hosted (see `findAllButtons`' doc), so the string a
///   `Text` shows cannot be read back. No test here proves that the render site passes
///   `statements(for:)`, `summaryRows(for:)` or `lineTexts(for:timeZone:)` to the right place; it
///   proves only that something with HEIGHT renders where a statement or a confirmation belongs
///   (a complete day and an incomplete day differ in size, an idle copy and a confirmed one
///   differ). A view that rendered the wrong sentence in the right place passes.
/// - R-CONFIRM: that "Copied" / "Couldn't copy" appear on screen. The text is a `Text` (R-TEXT), and
///   where it sits (beside the button or under it) is the implementation's choice, so the view's
///   size does not necessarily change when it appears — measured against a stub that put it beside
///   the button: the fitting size did not move. The tests below therefore prove that a real click
///   drives the model into `.copied` / `.failed` and back, and `copyStatusTexts` pins the strings;
///   nothing here proves the view draws them. Deliberately not a size assertion that would only
///   look like proof.
/// - R-ORDER: the position of the summary rows relative to the list is not observable, for the
///   same reason. What IS observable is the copy control's frame and that it is not inside the
///   scroll view; `summaryRowsAreOutsideTheList` says what that does and does not cover.
/// - R-SELECT: "list text is not selectable" is observed as the absence of the AppKit views a
///   selectable `Text` is bridged to on this host (`AppKitTextInteractionView`, an `NSTextView`, a
///   selectable `NSTextField`). It is a proxy: it is only as good as that list of views, which is
///   why `selectableTextDetectorSeesSelectableText` exists, to go red if the detector goes blind.
///   It does not exercise a drag-select with a mouse.
/// - R-FOCUS: keyboard focus, VoiceOver reading order and the accessibility label of the copy
///   control are not computed outside a window-server connection and are not covered.
@MainActor
@Suite("TodayView (AC-01, AC-03, AC-03b, AC-06, AC-10, AC-12, AC-13)", .timeLimit(.minutes(2)))
struct TodayViewTests {

    // MARK: Fixtures

    private func day(
        _ entries: [WorklogEntry], overtimeCountsAsFocus: Bool = true, incomplete: Bool = false
    ) -> WorklogDay {
        WorklogAggregator.day(
            entries: entries, dayStart: WorklogFixtures.dayStart,
            overtimeCountsAsFocus: overtimeCountsAsFocus, isIncomplete: incomplete)
    }

    /// `count` distinct sessions, one per minute from 06:00.
    private func manyEntries(_ count: Int) -> [WorklogEntry] {
        (0..<count).map { index in
            WorklogFixtures.entry(
                recordedAt: WorklogFixtures.at(hour: 6 + index / 60, minute: index % 60),
                title: "Session \(index)")
        }
    }

    /// The three summary lines of the worklog document, without their `- ` prefix.
    private func summaryLinesOfDocument(for day: WorklogDay) -> [String] {
        let rows = WorklogFormatter.markdown(for: day, timeZone: WorklogFixtures.timeZone)
            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let summary = Array(rows[2...4])
        #expect(summary.allSatisfy { $0.hasPrefix("- ") }, "sanity: rows 2...4 of the document are the summary bullets")
        return summary.map { String($0.dropFirst(2)) }
    }

    private func loadedRig(_ entries: [WorklogEntry], damaged: Int = 0) async throws -> TodayModelRig {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.dayRead = WorklogDayRead(entries: entries, damagedCount: damaged)
        try #require(await rig.showAndWaitForLoad(), "sanity: the first load never landed")
        return rig
    }

    // MARK: summaryRows

    @Test("summaryRows are the worklog document's three summary lines, setting on")
    func summaryRowsMatchDocumentSettingOn() {
        let mixed = day(WorklogFixtures.mixedDay)
        #expect(TodayView.summaryRows(for: mixed.summary) == summaryLinesOfDocument(for: mixed))
        #expect(TodayView.summaryRows(for: mixed.summary) == [
            "Focus time: 2h 02m",
            "Sessions: 5 · Pomodoros: 3",
            "Overtime: 10m (included in focus time)",
        ])
    }

    @Test("summaryRows are the worklog document's three summary lines, setting off")
    func summaryRowsMatchDocumentSettingOff() {
        let mixed = day(WorklogFixtures.mixedDay, overtimeCountsAsFocus: false)
        #expect(TodayView.summaryRows(for: mixed.summary) == summaryLinesOfDocument(for: mixed))
        #expect(TodayView.summaryRows(for: mixed.summary) == [
            "Focus time: 1h 52m",
            "Sessions: 5 · Pomodoros: 3",
            "Overtime: 10m (not included in focus time)",
        ])
    }

    @Test("summaryRows for an empty day show zeros and still say which way the setting stands")
    func summaryRowsForAnEmptyDay() {
        let empty = day([])
        #expect(TodayView.summaryRows(for: empty.summary) == summaryLinesOfDocument(for: empty))
        #expect(TodayView.summaryRows(for: empty.summary) == [
            "Focus time: 0m",
            "Sessions: 0 · Pomodoros: 0",
            "Overtime: 0m (included in focus time)",
        ])
    }

    @Test("an incomplete day's summaryRows are still exactly three: the incompleteness is a statement, not a row")
    func incompleteDayHasThreeSummaryRows() {
        let incomplete = day(WorklogFixtures.mixedDay, incomplete: true)
        #expect(TodayView.summaryRows(for: incomplete.summary).count == 3)
    }

    // MARK: statements

    @Test("statements: a state that has not loaded says it is loading")
    func statementsNotLoaded() {
        #expect(TodayView.statements(for: .notLoaded) == [TodayView.loadingStatement])
    }

    @Test("statements: a failed read says so (AC-12)")
    func statementsFailed() {
        #expect(TodayView.statements(for: .failed) == [TodayView.failedStatement])
    }

    @Test("statements: an empty complete day says there are no sessions (AC-06)")
    func statementsEmptyComplete() {
        #expect(TodayView.statements(for: .loaded(day([]))) == [TodayView.emptyStatement])
    }

    @Test("statements: an empty INCOMPLETE day says the figures may be incomplete and never that there are no sessions (AC-13)")
    func statementsEmptyIncomplete() {
        let statements = TodayView.statements(for: .loaded(day([], incomplete: true)))
        #expect(statements == [TodayView.incompleteStatement])
        #expect(!statements.contains(TodayView.emptyStatement),
                "an empty day whose record may be missing something must not claim there were no sessions")
    }

    @Test("statements: an incomplete day with sessions says so (AC-13)")
    func statementsIncompleteWithLines() {
        #expect(TodayView.statements(for: .loaded(day(WorklogFixtures.mixedDay, incomplete: true)))
                == [TodayView.incompleteStatement])
    }

    @Test("statements: a complete day with sessions needs no statement")
    func statementsCompleteWithLines() {
        #expect(TodayView.statements(for: .loaded(day(WorklogFixtures.mixedDay))).isEmpty)
    }

    @Test("the statement wording is the specified wording")
    func statementWording() {
        #expect(TodayView.emptyStatement == "No sessions yet today.")
        #expect(TodayView.incompleteStatement == "Today's figures may be incomplete.")
        #expect(TodayView.failedStatement == "Today's sessions couldn't be loaded.")
        #expect(TodayView.loadingStatement == "Loading today…")
        #expect(TodayView.copyButtonTitle == "Copy as Markdown")
        #expect(TodayView.copiedText == "Copied")
        #expect(TodayView.copyFailedText == "Couldn't copy")
        #expect(TodayView.listMaxHeight == 220)
    }

    // MARK: lineTexts

    @Test("lineTexts: every fixture line, with overtime shown only from one whole minute, Untitled, folded text and no Markdown escaping")
    func lineTextsForTheMixedDay() throws {
        let lines = day(WorklogFixtures.mixedDay).lines
        try #require(lines.count == 5)
        let texts = lines.map { TodayView.lineTexts(for: $0, timeZone: WorklogFixtures.timeZone) }

        #expect(texts[0] == ("10:25", "25m", "Review PR 482", "merged after two fixes"))
        #expect(texts[1] == ("11:10", "25m +10m overtime", "Draft the migration plan", nil))
        #expect(texts[2] == ("14:02", "12m", "Untitled", nil))
        // 20 seconds of overtime is not a whole minute: no overtime on the line.
        // The title's inner white space (a run, a line break) is folded; the blank note is nil.
        #expect(texts[3] == ("15:30", "50m", "Deep work block", nil))
        // As typed: the view shows plain text, so nothing is backslash-escaped (that is the
        // Markdown document's business).
        #expect(texts[4] == ("16:00", "0m", "x_y", "see https://example.test/a_b?c=1&d=2 *now*"))
        #expect(!texts[4].title.contains("\\"))
        #expect(texts[4].note?.contains("\\") == false)
    }

    @Test("lineTexts: time and duration are exactly WorklogFormatter's strings")
    func lineTextsUseTheFormatterStrings() {
        for line in day(WorklogFixtures.mixedDay).lines {
            let texts = TodayView.lineTexts(for: line, timeZone: WorklogFixtures.timeZone)
            #expect(texts.time == WorklogFormatter.timeText(line.recordedAt, timeZone: WorklogFixtures.timeZone))
            let focus = WorklogFormatter.durationText(minutes: line.focusMinutes)
            let expectedDuration = line.overtimeMinutes >= 1
                ? focus + " +" + WorklogFormatter.durationText(minutes: line.overtimeMinutes) + " overtime"
                : focus
            #expect(texts.duration == expectedDuration)
        }
    }

    @Test("lineTexts: the time is rendered in the zone it is given")
    func lineTextsUseTheGivenZone() throws {
        let line = try #require(day(WorklogFixtures.mixedDay).lines.first)
        let utc = TodayView.lineTexts(for: line, timeZone: TimeZone(identifier: "UTC")!)
        #expect(utc.time == "09:25", "10:25 in Berlin in December is 09:25 UTC")
    }

    @Test("lineTexts: an hour-long overtime, a one-minute overtime, and text with runs of white space")
    func lineTextsEdges() {
        func line(focus: Int, overtime: Int, title: String?, note: String?) -> WorklogLine {
            WorklogLine(
                id: UUID(), recordedAt: WorklogFixtures.at(hour: 9, minute: 5),
                focusMinutes: focus, overtimeMinutes: overtime, title: title, note: note)
        }
        let long = TodayView.lineTexts(
            for: line(focus: 65, overtime: 90, title: "a\t b", note: "p\n\nq"), timeZone: WorklogFixtures.timeZone)
        #expect(long.time == "09:05")
        #expect(long.duration == "1h 05m +1h 30m overtime")
        #expect(long.title == "a b")
        #expect(long.note == "p q")

        let one = TodayView.lineTexts(
            for: line(focus: 25, overtime: 1, title: nil, note: nil), timeZone: WorklogFixtures.timeZone)
        #expect(one.duration == "25m +1m overtime")
        #expect(one.title == "Untitled")
        #expect(one.note == nil)

        let none = TodayView.lineTexts(
            for: line(focus: 25, overtime: 0, title: "t", note: nil), timeZone: WorklogFixtures.timeZone)
        #expect(none.duration == "25m")
    }

    // MARK: copyStatusText

    @Test("copyStatusText: nothing while idle, the confirmation or the failure otherwise")
    func copyStatusTexts() {
        #expect(TodayView.copyStatusText(for: .idle) == nil)
        #expect(TodayView.copyStatusText(for: .copied) == TodayView.copiedText)
        #expect(TodayView.copyStatusText(for: .failed) == TodayView.copyFailedText)
    }

    // MARK: Hosting

    /// A real window around the view, as the existing hosted suites use: a bare `NSHostingView`
    /// never placed in a window does not fully materialize SwiftUI's AppKit backing store.
    @MainActor
    private final class Hosted {
        let host: NSHostingView<TodayView>
        let window: NSWindow
        static let size = NSSize(width: 300, height: 400)

        init(_ model: TodayModel) {
            host = NSHostingView(rootView: TodayView(model: model))
            window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            host.layoutSubtreeIfNeeded()
        }

        func close() { window.close() }

        var fittingSize: NSSize {
            host.layoutSubtreeIfNeeded()
            return host.fittingSize
        }
    }

    private func scrollViews(in root: NSView) -> [NSScrollView] {
        var result: [NSScrollView] = []
        if let scroll = root as? NSScrollView { result.append(scroll) }
        for subview in root.subviews { result.append(contentsOf: scrollViews(in: subview)) }
        return result
    }

    /// Views a selectable `Text` is bridged to on this host. `AppKitTextInteractionView` was
    /// measured: a `Text` with `.textSelection(.enabled)` leaves one per text in the tree, and a
    /// plain `Text` leaves none. It is a private SwiftUI class, matched by name — see R-SELECT and
    /// `selectableTextDetectorSeesSelectableText`.
    private func selectableTextViews(in root: NSView) -> [NSView] {
        var result: [NSView] = []
        let typeName = String(describing: type(of: root))
        if root is NSTextView
            || (root as? NSTextField)?.isSelectable == true
            || typeName.contains("TextInteraction") {
            result.append(root)
        }
        for subview in root.subviews { result.append(contentsOf: selectableTextViews(in: subview)) }
        return result
    }

    // MARK: The copy control

    @Test("a loaded mixed day hosts exactly one NSButton, the copy control, and it is enabled")
    func loadedDayHostsOneEnabledButton() async throws {
        let rig = try await loadedRig(WorklogFixtures.mixedDay)
        defer { rig.model.hide() }
        let hosted = Hosted(rig.model)
        defer { hosted.close() }

        let buttons = findAllButtons(in: hosted.host)
        try #require(buttons.count == 1, "the Today view renders exactly one button; any other would be a second control")
        #expect(buttons[0].isEnabled)
    }

    @Test("a real click on the hosted copy button writes the mixed day's worklog to the pasteboard exactly once")
    func realClickCopiesTheWorklog() async throws {
        let rig = try await loadedRig(WorklogFixtures.mixedDay)
        defer { rig.model.hide() }
        let hosted = Hosted(rig.model)
        defer { hosted.close() }
        let button = try #require(findAllButtons(in: hosted.host).first)

        button.performClick(nil)

        #expect(await eventually { rig.pasteboard.strings.count >= 1 }, "the click never reached the model")
        await rig.settle()
        #expect(rig.pasteboard.strings == [WorklogFixtures.mixedDayMarkdown])
    }

    @Test("copyAction, the closure the button is given, starts the model's copy")
    func copyActionStartsTheCopy() async throws {
        let rig = try await loadedRig(WorklogFixtures.mixedDay)
        defer { rig.model.hide() }

        TodayView(model: rig.model).copyAction()

        #expect(await eventually { rig.pasteboard.strings.count >= 1 })
        await rig.settle()
        #expect(rig.pasteboard.strings == [WorklogFixtures.mixedDayMarkdown])
    }

    /// The hosted button is disabled and a click on it writes nothing.
    private func expectInert(_ rig: TodayModelRig, _ what: String) async throws {
        let hosted = Hosted(rig.model)
        defer { hosted.close() }
        let buttons = findAllButtons(in: hosted.host)
        try #require(buttons.count == 1, "\(what): the copy control must still be rendered, disabled")
        #expect(!buttons[0].isEnabled, "\(what): nothing to copy, so the control must be disabled")

        buttons[0].performClick(nil)
        await rig.settle()

        #expect(rig.pasteboard.strings.isEmpty, "\(what): a click must not write to the pasteboard")
    }

    @Test("an empty day: the copy button is disabled and a click writes nothing (AC-03)")
    func emptyDayIsInert() async throws {
        let rig = try await loadedRig([])
        defer { rig.model.hide() }
        try await expectInert(rig, "empty day")
    }

    @Test("a failed read: the copy button is disabled and a click writes nothing (AC-12)")
    func failedReadIsInert() async throws {
        let rig = try TodayModelRig(.scripted)
        rig.scripted.readError = WorklogTestFailure()
        try #require(await rig.showAndWaitForLoad())
        defer { rig.model.hide() }
        try #require(rig.model.state == .failed, "sanity: the read failed")
        try await expectInert(rig, "failed read")
    }

    @Test("before the first load: the copy button is disabled and a click writes nothing")
    func notLoadedIsInert() async throws {
        let rig = try TodayModelRig(.scripted)
        try #require(rig.model.state == .notLoaded)
        try await expectInert(rig, "not loaded")
    }

    // MARK: Confirmation and failure texts

    @Test("a real click on the hosted button drives the model to the confirmation, and the confirmation expires (AC-09; the drawing is R-CONFIRM)")
    func clickDrivesTheConfirmation() async throws {
        let rig = try await loadedRig(WorklogFixtures.mixedDay)
        defer { rig.model.hide() }
        let hosted = Hosted(rig.model)
        defer { hosted.close() }
        let button = try #require(findAllButtons(in: hosted.host).first)

        button.performClick(nil)
        #expect(await eventually { rig.model.copyStatus == .copied }, "the click never confirmed")
        #expect(findAllButtons(in: hosted.host).count == 1, "the confirmation must not add a second control")

        // `TodayModel.copy()` sets `.copied` and only then starts the task that asks the sleeper
        // to wait, so `.copied` being visible does not mean a wait is parked yet. Firing before it
        // is parked resumes nothing, the wait then parks for good, and the confirmation never
        // expires — which is how this test failed once on the CI runner (run 50265109429,
        // 2026-12-18) after passing there twice. `confirmationClearsOnTheSleeper` waits the same way.
        try #require(
            await eventually { rig.sleeper.pendingCount(duration: TodayModel.copyConfirmationDuration) == 1 },
            "the model never asked the sleeper for the confirmation duration"
        )
        rig.sleeper.fireNext(duration: TodayModel.copyConfirmationDuration)
        #expect(await eventually { rig.model.copyStatus == .idle }, "the confirmation never expired")
    }

    @Test("a real click on the hosted button against a refusing pasteboard drives the model to the failure (AC-10; the drawing is R-CONFIRM)")
    func clickDrivesTheFailure() async throws {
        let rig = try await loadedRig(WorklogFixtures.mixedDay)
        defer { rig.model.hide() }
        rig.pasteboard.accepts = false
        let hosted = Hosted(rig.model)
        defer { hosted.close() }
        let button = try #require(findAllButtons(in: hosted.host).first)

        button.performClick(nil)

        #expect(await eventually { rig.model.copyStatus == .failed }, "the refusal never registered")
        #expect(TodayView.copyStatusText(for: rig.model.copyStatus) == TodayView.copyFailedText)
    }

    // MARK: Statements render

    private func fittingHeight(_ rig: TodayModelRig) -> CGFloat {
        let hosted = Hosted(rig.model)
        defer { hosted.close() }
        return hosted.fittingSize.height
    }

    @Test("an incomplete day renders taller than the same complete day: its statement is at its render site (AC-13)")
    func incompleteStatementRenders() async throws {
        let complete = try await loadedRig(WorklogFixtures.mixedDay)
        defer { complete.model.hide() }
        let incomplete = try await loadedRig(WorklogFixtures.mixedDay, damaged: 1)
        defer { incomplete.model.hide() }
        try #require(incomplete.model.state.loadedDay?.isIncomplete == true, "sanity: the day is incomplete")
        try #require(complete.model.state.loadedDay?.isIncomplete == false)

        #expect(fittingHeight(incomplete) > fittingHeight(complete))
    }

    @Test("an empty day renders its figures beside a statement; a failed read renders no figures")
    func emptyStatementRenders() async throws {
        let empty = try await loadedRig([])
        defer { empty.model.hide() }

        // A failed read shows a statement and no figures; an empty day shows the three summary rows
        // AND a statement. So the empty day is taller than the failed one only if the figures
        // render for it -- this hosted height comparison is the check that a loaded empty day shows
        // figures and a failed one does not -- and its own statement is what keeps it from being
        // the bare summary. (Which sentence is drawn is R-TEXT.)
        let failed = try TodayModelRig(.scripted)
        failed.scripted.readError = WorklogTestFailure()
        try #require(await failed.showAndWaitForLoad())
        defer { failed.model.hide() }

        #expect(fittingHeight(empty) > fittingHeight(failed),
                "an empty day shows the figures and a statement; a failed read shows only a statement")
    }

    // MARK: A long day scrolls

    @Test("the session list is one scroll view, and the copy control is not inside it")
    func listIsAScrollViewAndCopyIsOutsideIt() async throws {
        let rig = try await loadedRig(manyEntries(60))
        defer { rig.model.hide() }
        let hosted = Hosted(rig.model)
        defer { hosted.close() }

        let scrolls = scrollViews(in: hosted.host)
        try #require(scrolls.count == 1, "the session list must be a single scroll view")
        let button = try #require(findAllButtons(in: hosted.host).first)
        #expect(!button.isDescendant(of: scrolls[0]), "a copy control inside the list would scroll away with it")
    }

    @Test("with more sessions than fit, the list is capped at listMaxHeight and its content scrolls")
    func longListIsCappedAndScrolls() async throws {
        let rig = try await loadedRig(manyEntries(60))
        defer { rig.model.hide() }
        let hosted = Hosted(rig.model)
        defer { hosted.close() }

        let scroll = try #require(scrollViews(in: hosted.host).first)
        #expect(scroll.frame.height <= TodayView.listMaxHeight + 0.5, "the list must not grow past its cap")
        let content = try #require(scroll.documentView)
        #expect(content.frame.height > scroll.frame.height,
                "60 sessions must overflow the capped list, i.e. the list scrolls instead of growing")
    }

    @Test("60 sessions and 100 sessions fit in the same height, and 60 is no more than the 3-session height plus the cap")
    func fittingHeightIsBoundedByTheCap() async throws {
        let three = try await loadedRig(manyEntries(3))
        defer { three.model.hide() }
        let sixty = try await loadedRig(manyEntries(60))
        defer { sixty.model.hide() }
        let hundred = try await loadedRig(manyEntries(100))
        defer { hundred.model.hide() }

        let h3 = fittingHeight(three)
        let h60 = fittingHeight(sixty)
        let h100 = fittingHeight(hundred)

        #expect(h60 > h3, "sanity: more sessions do show more of the list, until the cap")
        #expect(h60 <= h3 + TodayView.listMaxHeight, "growing from 3 to 60 sessions may add at most the cap")
        #expect(abs(h100 - h60) < 0.5, "past the cap more sessions add nothing: the list scrolls")
    }

    // MARK: The list keeps its height in a popover

    /// The smallest and the largest height the view accepts at `Hosted.size.width`.
    ///
    /// Why these two and not `fittingSize`: a shown `NSPopover` sizes its hosted content to the
    /// SMALLEST height that content accepts, and every other hosted test here gives the view a
    /// 300x400 window, i.e. more than it needs. A list that takes whatever height it is offered
    /// looks right in that window and is zero points high in the popover — which is how the real
    /// app showed "Sessions: 1" with no session under it (fix record 2026-12-18).
    private func acceptedHeights(_ rig: TodayModelRig) -> (smallest: CGFloat, largest: CGFloat) {
        let controller = NSHostingController(rootView: TodayView(model: rig.model))
        let width = Hosted.size.width
        return (
            controller.sizeThatFits(in: NSSize(width: width, height: 0)).height,
            controller.sizeThatFits(in: NSSize(width: width, height: 10_000)).height
        )
    }

    @Test("the view's height does not depend on the height it is offered, for 1, 3 and 60 sessions")
    func heightIsTheSameWhateverIsOffered() async throws {
        for count in [1, 3, 60] {
            let rig = try await loadedRig(manyEntries(count))
            defer { rig.model.hide() }
            let heights = acceptedHeights(rig)
            let fitting = fittingHeight(rig)

            #expect(abs(heights.smallest - fitting) < 0.5,
                    "\(count) sessions: offered no height the view shrinks to \(heights.smallest), below its fitting \(fitting) — the list gives its height up")
            #expect(abs(heights.largest - fitting) < 0.5,
                    "\(count) sessions: offered spare height the view grows to \(heights.largest), past its fitting \(fitting)")
        }
    }

    @Test("at the smallest height the view accepts, one session's line still has its height")
    func listIsVisibleAtTheSmallestAcceptedHeight() async throws {
        let rig = try await loadedRig(manyEntries(1))
        defer { rig.model.hide() }
        let hosted = Hosted(rig.model)
        defer { hosted.close() }

        hosted.window.setContentSize(NSSize(width: Hosted.size.width, height: acceptedHeights(rig).smallest))
        hosted.host.layoutSubtreeIfNeeded()

        let scroll = try #require(scrollViews(in: hosted.host).first)
        let content = try #require(scroll.documentView)
        try #require(content.frame.height > 1, "sanity: one session's line has a height of its own")
        #expect(scroll.frame.height >= content.frame.height - 0.5,
                "the list is \(scroll.frame.height) pt high for a \(content.frame.height) pt line")
    }

    /// What this proves and what it does not. It proves the copy NSButton's frame lies inside the
    /// visible bounds of a 300x400 host when 60 sessions are loaded, and that the button is not a
    /// descendant of the scroll view (`listIsAScrollViewAndCopyIsOutsideIt`). Together those say
    /// the control stays in view however long the list is. It does NOT prove the three summary rows
    /// are in view or above the list: a `Text`'s frame is not observable (R-ORDER). The summary
    /// rows being outside the scroll view is established by construction in the stub-free reading
    /// of the view source, and by the bound on the fitting height above, not by a frame.
    @Test("the copy control stays inside the visible bounds with 60 sessions loaded")
    func copyControlStaysInView() async throws {
        let rig = try await loadedRig(manyEntries(60))
        defer { rig.model.hide() }
        let hosted = Hosted(rig.model)
        defer { hosted.close() }
        let button = try #require(findAllButtons(in: hosted.host).first)

        let frame = button.convert(button.bounds, to: hosted.host)
        #expect(hosted.host.bounds.contains(frame),
                "copy control at \(frame) is outside the visible \(hosted.host.bounds)")
    }

    // MARK: Selection

    @Test("the detector for selectable text sees a selectable Text (the control for the next test)")
    func selectableTextDetectorSeesSelectableText() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let selectable = NSHostingView(rootView: Text("selectable").textSelection(.enabled))
        window.contentView = selectable
        selectable.layoutSubtreeIfNeeded()
        #expect(!selectableTextViews(in: selectable).isEmpty,
                "if this fails the detector is blind on this host and `noSelectableTextInTheView` proves nothing (R-SELECT)")

        let plain = NSHostingView(rootView: Text("plain"))
        window.contentView = plain
        plain.layoutSubtreeIfNeeded()
        #expect(selectableTextViews(in: plain).isEmpty, "a plain Text must not trip the detector")
    }

    @Test("no selectable text anywhere in a loaded day's view (R-SELECT: a proxy, see the suite doc)")
    func noSelectableTextInTheView() async throws {
        let rig = try await loadedRig(WorklogFixtures.mixedDay, damaged: 1)
        defer { rig.model.hide() }
        let hosted = Hosted(rig.model)
        defer { hosted.close() }

        #expect(selectableTextViews(in: hosted.host).isEmpty,
                "list or summary text is selectable: \(selectableTextViews(in: hosted.host).map { String(describing: type(of: $0)) })")
    }
}
