import SwiftUI

/// The Today side of the popover (today-worklog spec US-01, US-02, US-03, US-05): the day's
/// figures, one line per session, what could not be read, and the copy action.
///
/// Every string here that the worklog also carries comes from `WorklogFormatter`, so the view and
/// the copied text cannot drift apart (spec AC-06). The wording is exposed as statics and pure
/// functions because a hosted SwiftUI `Text` is not readable in the test host — the same
/// convention `NoticeBannerView.text(for:)` follows.
///
/// Reuses the popover's existing conventions — `NoticeBannerView`'s callout text, the `.borderless`
/// button the "Settings…" footer uses — and introduces no shared component.
struct TodayView: View {
    let model: TodayModel

    static let emptyStatement = "No sessions yet today."
    static let incompleteStatement = "Today's figures may be incomplete."
    static let failedStatement = "Today's sessions couldn't be loaded."
    static let loadingStatement = "Loading today…"
    static let copyButtonTitle = "Copy as Markdown"
    static let copiedText = "Copied"
    static let copyFailedText = "Couldn't copy"
    /// The session list scrolls inside this height; the figures and the copy action sit outside
    /// it, so they stay in view however many sessions the day holds (spec AC-06).
    static let listMaxHeight: CGFloat = 220

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Figures only for a day that was read, zeros included. A failed read shows none: zeros
            // there would read as an empty day (spec AC-12).
            if case .loaded(let day) = model.state {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Self.summaryRows(for: day.summary), id: \.self) { row in
                        Text(row)
                            .font(.callout)
                            .monospacedDigit()
                    }
                }
            }
            ForEach(Self.statements(for: model.state), id: \.self) { statement in
                Text(statement)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if case .loaded(let day) = model.state, !day.isEmpty {
                sessionList(day)
            }
            HStack {
                Button(Self.copyButtonTitle, action: copyAction)
                    .buttonStyle(.borderless)
                    .disabled(!model.canCopy)
                if let status = Self.copyStatusText(for: model.copyStatus) {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// No `.textSelection(.enabled)` here or anywhere in this view: the copy action is the only
    /// way session text reaches the clipboard (spec AC-10).
    private func sessionList(_ day: WorklogDay) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(day.lines) { line in
                    let texts = Self.lineTexts(for: line, timeZone: model.timeZone)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(texts.time)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Text(texts.duration)
                                .monospacedDigit()
                            // The view may shorten a long line to fit; the copied worklog always
                            // carries the full text (spec AC-06).
                            Text(texts.title)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        if let note = texts.note {
                            Text(note)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .truncationMode(.tail)
                        }
                    }
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxHeight: Self.listMaxHeight)
        // Without this the list takes whatever height it is offered, down to none — and a shown
        // popover offers its content the least it accepts, so the list was zero points high there
        // while the figures above it counted the sessions (fix record 2026-12-18). `fixedSize`
        // makes the height the content's own, which the frame above still caps.
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Starts the copy. A property rather than an inline closure so a test can invoke exactly what
    /// the button is given.
    var copyAction: () -> Void {
        { [model] in Task { await model.copy() } }
    }

    // MARK: Wording

    /// The worklog's three summary lines without their list marker.
    static func summaryRows(for summary: WorklogSummary) -> [String] {
        [
            "Focus time: \(WorklogFormatter.durationText(minutes: summary.focusMinutes))",
            "Sessions: \(summary.sessionCount) · Pomodoros: \(summary.pomodoroCount)",
            "Overtime: \(WorklogFormatter.durationText(minutes: summary.overtimeMinutes)) "
                + WorklogFormatter.overtimeQualifier(countsAsFocus: summary.overtimeCountsAsFocus),
        ]
    }

    /// What the view says besides the figures. An empty day whose record is known to be incomplete
    /// gets the incomplete statement and NOT the empty one: the view must not claim there were no
    /// sessions when it only knows it could not see them all (spec AC-03b).
    static func statements(for state: TodayModel.State) -> [String] {
        switch state {
        case .notLoaded:
            return [loadingStatement]
        case .failed:
            return [failedStatement]
        case .loaded(let day):
            if day.isIncomplete { return [incompleteStatement] }
            return day.isEmpty ? [emptyStatement] : []
        }
    }

    /// One session's texts, as plain text: folded to one line, not Markdown-escaped.
    static func lineTexts(
        for line: WorklogLine, timeZone: TimeZone
    ) -> (time: String, duration: String, title: String, note: String?) {
        var duration = WorklogFormatter.durationText(minutes: line.focusMinutes)
        if line.overtimeMinutes >= 1 {
            duration += " +\(WorklogFormatter.durationText(minutes: line.overtimeMinutes)) overtime"
        }
        return (
            time: WorklogFormatter.timeText(line.recordedAt, timeZone: timeZone),
            duration: duration,
            title: line.title.map(WorklogFormatter.singleLine) ?? WorklogFormatter.untitled,
            note: line.note.map(WorklogFormatter.singleLine)
        )
    }

    static func copyStatusText(for status: TodayModel.CopyStatus) -> String? {
        switch status {
        case .idle: return nil
        case .copied: return copiedText
        case .failed: return copyFailedText
        }
    }
}
