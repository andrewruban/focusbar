# FocusBar — Technical Report — Part 10

> **Milestone:** `v0.5.0` — **"Today view & worklog"** · **Status:** REVIEWED, PR #10 OPEN — not merged, not tagged, **not yet run as a real app** (see §8, §9)
> **Feature:** `today-worklog` · **Size:** M · **Surface:** `desktop-app`
> **Head:** `aab1e27` — the feature's source as one committed step, squashed from `sdd/today-worklog`
> at `2d67e7b` (35 commits, 3 review rounds) onto `523df3d` · **Feature range:** `HEAD^..HEAD`
> This single file **is** this part's report — narrative + the curated key source code inline. Parts
> are numbered per shipped feature/release, not keyed to calendar time — see
> `docs/conventions/part-reports.md`.

---

## 1. Executive summary

Until this part, FocusBar recorded every completed focus and showed none of it. The store held the
day; the Engineer could not see it and could not take it anywhere. This part turns the stored day
into a worklog, in three pieces:

- **A Today side in the popover.** A Timer | Today switch; the popover always opens on Timer. Today
  shows the current calendar day in the Mac's time zone: focus time, sessions, pomodoros and
  overtime, then one line per completed focus with the time it was recorded, its length, any
  overtime, its task name (or "Untitled") and its note. It follows the store while it is showing
  and moves to the new day at local midnight.
- **Copy as Markdown.** One action that re-reads the day at the click and puts it on the clipboard
  in a fixed grammar. The text does not depend on the Mac's language or region. What the Engineer
  typed is escaped so that it renders as typed. It is the only way worklog text leaves the app.
- **One setting.** Settings → Worklog → *Count overtime as focus time* (on by default). It changes
  how one figure is added up and nothing that is stored.

When the day's record may be missing something — a damaged row, a store that could not be opened,
a completed focus whose record failed to save — Today and the copied text say so. When the day or
the setting cannot be read at all, Today says that instead and shows no figures. Break figures, on
the roadmap's list for this month, are **not** included: the store keeps no break records.

**How it's proven:** `make vet && make test` is green on the applied patch chain at `aab1e27` and
on the feature branch at `2d67e7b`: FocusCore **89**, FocusData **83**, app bundle **778** tests
(777 passed, 1 skipped on the development machine; **+283 tests** over the previous part). CI run
50263831840 on the branch passed all 778 with none skipped. Review ran **3 rounds** and ended
**PASS**; every one of its 27 findings was fixed.

**What is not proven:** **nothing was observed in a running FocusBar.** The app was not launched
for this feature (§8 gives the reason and the checklist that is owed). And CI caught one test the
local gate could not: the first run on the PR failed, and the fix is in this part (§7).

**NFR headline:** the three spec budgets pass with a wide margin on the CI runner — worst p95
**3.60 ms** against 100 ms (§6).

---

## 2. Product goal & the problem

Month 5 of the roadmap (`v0.5.0`, "Today view & worklog"): turn the sessions FocusBar already
records into a lightweight worklog. Four things about the existing code shaped what could be built
([spec](../../../docs/features/today-worklog/spec.md) §1):

- **A stored session has one timestamp, and it is not a start time.** `completedAt` is stamped when
  the record is written. A focus that ends while the Mac sleeps is recorded at wake. So a session
  belongs to the day it was *recorded* in, and the line shows that time. The feature says so rather
  than inventing a start time it does not have.
- **`FocusCore` is frozen and carries no note and no timestamp.** The day could not be read through
  the engine's own record type or its `SessionStoring` port.
- **The persistence coordinator is the only path to the store.** That rule existed for writes. A
  Today view needs reads, and a read that went around the coordinator would also go around the one
  type that knows whether the day is complete.
- **The store keeps no breaks.** The roadmap listed "breaks taken, skipped breaks". There is
  nothing to count, so they were cut from this release instead of being approximated.

**The committed approach:** read-only over what is already stored, one new setting, one new store
entity for that setting, and no data leaving the app except through an explicit copy.

**What breaks downstream if it doesn't land:** nothing that exists. The risk runs the other way —
this is the first feature whose output the Engineer pastes somewhere else, so a wrong total or a
note that turns into a Markdown heading is visible outside the app. That is why most of the review
effort went into the formatter (§7).

---

## 3. Feature overview — acceptance criteria delivered

All 19 criteria of spec §5. **Every one is covered by tests only; none was observed in the running
app** (§8).

| AC | Outcome | Where |
|----|---------|-------|
| **AC-01** | Four figures that agree with the day's sessions; an early-ended session counts as a session, not a pomodoro | `WorklogAggregator.day` · `TodayView.summaryRows(for:)` |
| **AC-02** | A session belongs to exactly one day, the one it was recorded in; one recorded at midnight belongs to the new day | `DayWindow` · the half-open predicate in `WorklogStore.entries(recordedFrom:before:)` |
| **AC-03** | An empty day says so, shows zeros, and the copy action is unavailable | `TodayView.statements(for:)` · `TodayModel.canCopy` |
| **AC-03b** | An empty day known to be incomplete shows the incomplete statement, not "no sessions" | `TodayView.statements(for:)` |
| **AC-04** | A focus that completes while Today is showing appears within one second, without reopening | `SessionPersistenceCoordinator.storeRevision` · `TodayModel.followStoreRevision` |
| **AC-05** | A visible Today moves to the new day by itself; a copy always describes the current day | `TodayModel.reloadAndWaitForBoundary` · `observeDayNotices` · the re-read in `TodayModel.copy()` |
| **AC-06** | One line per session, oldest first, written exactly as the worklog writes it; the list scrolls, figures and copy stay in view | `TodayView.sessionList` · `TodayView.lineTexts(for:timeZone:)` |
| **AC-07** | No intent → "Untitled"; no note → nothing; a zero-minute session is still listed and counted | `WorklogAggregator.cleaned` · `WorklogFormatter.untitled` |
| **AC-08** | A note or an inherited intent saved later shows on its line within one second | `storeRevision` advanced by the note write in `performEnrichmentWrite` and by `performTitleWrite` |
| **AC-09** | The clipboard holds the Markdown worklog; a two-second confirmation only once the pasteboard accepted it; the same text on any locale | `TodayModel.copy()` · `WorklogFormatter.markdown(for:timeZone:)` |
| **AC-10** | Nothing leaves the app without the copy action; no text selection; no file, no network | `SystemPasteboard` is the only `NSPasteboard` user and `TodayModel.copy()` its only caller · `TodayWorklogEgressTests` |
| **AC-11** | Typed text stays on one line and renders as typed; a plain web address is written `<address>` | `WorklogFormatter.singleLine` · `escape` · `autolink` |
| **AC-12** | A failed read says the day could not be loaded, shows no figures, disables copy | `SessionPersistenceCoordinator.readWorklogDay` (`.failed`) · `TodayModel.State.failed` |
| **AC-13** | An incomplete day is stated in the view and as its own line in the worklog, also after the banner is dismissed | `readWorklogDay`'s `WorklogIncompleteness` set · the `Note:` row in `WorklogFormatter.markdown` |
| **AC-14** | By default overtime is included in focus time, and the summary always says which way the setting stands | `WorklogStore.loadOvertimeCountsAsFocus` (missing row → `true`) · `WorklogFormatter.overtimeQualifier` |
| **AC-15** | Turning the setting off changes one figure; nothing stored changes; turning it back restores the total exactly | `WorklogAggregator.day` · `SessionPersistenceCoordinator.saveOvertimeCountsAsFocus` |
| **AC-16** | The setting takes effect without a restart and survives a relaunch | `WorklogSettingsModel` · `WorklogSectionView` · `StoredWorklogPreference` |
| **AC-17** | The popover opens on Timer; the banner and the note prompt stay usable on both sides | `PopoverSideModel.resetToTimer` from the pre-open hook · their position above the switch in `PopoverView.body` |
| **AC-18** | Switching sides never touches a running session | `PopoverSideModel.select` reaches only `TodayModel`, which holds no `SessionController` |

---

## 4. Architecture & key decisions

Six ADRs, all Accepted ([`docs/features/today-worklog/adr/`](../../../docs/features/today-worklog/adr/)),
by consequence:

- **ADR-0001 — a dedicated read port.** The day is read through a new `WorklogReading` port in
  `FocusData` that returns its own value type. Consequence: `FocusCore` and the frozen
  `SessionStoring` contract did not change by a line, and a port with no write method cannot be
  used to write around the coordinator.
- **ADR-0002 — the coordinator reads the day and judges it.** `SessionPersistenceCoordinator` stays
  the only path to the store for reads too, and it decides whether the day is complete.
  Consequence: the "may be incomplete" statement does not depend on a banner the Engineer can
  dismiss. *As built*, a setting that cannot be read is a failed read, not the default.
- **ADR-0003 — a revision counter for live refresh.** The coordinator advances one observed integer
  after each write that changes what Today shows. Consequence: no polling and no timer; and a write
  path added later that forgets to advance it leaves the view silently stale (§11).
- **ADR-0004 — the setting is a row in a new schema version.** `SchemaV4` adds one entity behind
  its own `WorklogPreferenceStoring` port. Consequence: a migration, and no way back once a v4
  build has opened a store (§9).
- **ADR-0005 — aggregation and formatting are pure app-layer types.** A day and a time zone in,
  values or text out. Consequence: they are tested without a store, a clock or a view, and the view
  and the copied text are built from the same functions.
- **ADR-0006 — a fixed, escaped Markdown grammar.** The formatter never asks the system how to
  write a date or a number. Consequence: locale independence holds by construction. *As built*, the
  escaping rules changed twice in review: they work per Unicode scalar, and a plain web address is
  written in angle brackets.

**Module boundaries — what was not allowed to change, and did not:**

- `Packages/FocusCore`: **untouched** (0 files in the patch).
- `Packages/FocusData`: the only place SwiftData appears outside the app target, still. It gains
  two ports, one adapter and one schema version.
- `App/FocusBar`: `TodayModel` and `WorklogSettingsModel` hold the coordinator and no store.
  `WorklogStore` is constructed in one place, `AppComposition.makeStores(from:)`.

```
   PopoverView ── PopoverSideModel ── TodayModel ──┐
                                                   │ reads, copy
   SettingsView ── WorklogSettingsModel ───────────┤
                                                   ▼
                              SessionPersistenceCoordinator   (only path to the store;
                                 readWorklogDay · storeRevision   judges completeness)
                                                   │
                                                   ▼
                    WorklogStore : WorklogReading & WorklogPreferenceStoring   (FocusData)
                                                   │
                                          ModelContainer (SchemaV4)
```

---

## 5. Code — curated key sources

> **Coverage — read this before assuming you're seeing everything.** This section embeds
> **745 of this part's 8,108 changed source lines (~9.2 %)**, counted by lines inside the fenced
> Swift blocks below (the wiring sketch in §4 excluded), not estimated. The denominator is the
> patch's insertions + deletions: +8,009 / −99. The excerpts are taken from the files as they stand
> after the patch and include some unchanged context lines, so the ratio is an upper bound on the
> share of the changed lines shown. The diff is test-heavy: 6,395 test lines added against 1,614
> production lines. Every new production module appears at least in outline. What is not shown is
> mostly test code, the test doubles, and the mechanical edits that thread new required arguments
> through existing call sites. **The complete diff is archived** at
> [`../diffs/code.diff`](../diffs/code.diff), mapped in [`../15-patch.md`](../15-patch.md).

### 5.1 The two new ports in `FocusData` (ADR-0001, ADR-0004)

`FocusCore` has no change to show: the patch does not touch it. The boundary moved here instead.
The read port's doc carries the decision — it has no write method on purpose.

```swift
/// The result of reading one interval: what could be read, and how many rows inside the interval
/// could not. The count is limited to the interval so that a damaged row of an earlier day does
/// not mark today as incomplete (spec AC-13).
public struct WorklogDayRead: Sendable, Equatable {
    /// Oldest first by `recordedAt`.
    public let entries: [WorklogEntry]
    public let damagedCount: Int

    public init(entries: [WorklogEntry], damagedCount: Int) {
        self.entries = entries
        self.damagedCount = damagedCount
    }
}

/// The read side of the worklog (today-worklog ADR-0001). It has no write method on purpose: a
/// port that cannot write cannot be used to write around `SessionPersistenceCoordinator`.
public protocol WorklogReading: Sendable {
    /// The sessions recorded in the half-open interval — a row belongs to the result when
    /// `start <= completedAt < end` — joined with their notes.
    func entries(recordedFrom start: Date, before end: Date) async throws -> WorklogDayRead
}
```

```swift
/// The overtime-as-focus preference (today-worklog ADR-0004). A port of its own rather than two
/// more requirements on `SessionEnrichmentStoring`: that protocol has many conformers that have
/// nothing to do with the worklog, and it has no default implementations to hide behind.
public protocol WorklogPreferenceStoring: Sendable {
    /// `true` when overtime counts towards the focus-time total. A store that has never saved the
    /// preference reads as `true` (spec AC-14).
    func loadOvertimeCountsAsFocus() async throws -> Bool

    /// Upserts the single preference row. Never creates a second one.
    func saveOvertimeCountsAsFocus(_ value: Bool) async throws
}
```

### 5.2 `SchemaV4` and the migration stage that turns it on (ADR-0004)

One wholly new entity and no change to any existing model, which is what lets the stage be
`.lightweight`.

```swift
// MARK: - StoredWorklogPreference (exactly one row — does overtime count as focus time)

/// Singleton, like `StoredNotificationSoundPreference`, and in its own table for the same reason
/// that one is: the value is never consulted by `TimerEngine`. A missing row reads as `true` at
/// the adapter (spec AC-14) — the default below only covers a row created without a value.
@Model
public final class StoredWorklogPreference {
    @Attribute(.unique) public var id: UUID
    public var overtimeCountsAsFocus: Bool

    public init(id: UUID = WorklogStoreIdentifiers.worklogPreference, overtimeCountsAsFocus: Bool = true) {
        self.id = id
        self.overtimeCountsAsFocus = overtimeCountsAsFocus
    }
}

// MARK: - SchemaV4

/// Purely additive — one wholly new `@Model` type, zero property changes to any existing model —
/// so the stage below is `.lightweight`, like the two before it.
public enum SchemaV4: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(4, 0, 0) }
    public static var models: [any PersistentModel.Type] {
        [
            StoredLiveSnapshot.self, StoredFocusSession.self, StoredSettings.self,
            StoredSessionNote.self, StoredRecentTask.self, StoredNotificationSoundPreference.self,
            StoredWorklogPreference.self,
        ]
    }
}
```

The plan is a shared component, so its change is shown in full:

```swift
public enum SessionSchemaMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self]
    }
    public static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
            .lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self),
        ]
    }
}
```

### 5.3 `WorklogStore`: the day read (AC-02, AC-13)

A half-open interval, one fetch for the notes instead of one per session, and a damaged row that
is counted rather than thrown.

```swift
    // MARK: Day read

    public func entries(recordedFrom start: Date, before end: Date) async throws -> WorklogDayRead {
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<StoredFocusSession>(
            predicate: #Predicate { $0.completedAt >= start && $0.completedAt < end }
        )
        descriptor.sortBy = [SortDescriptor(\.completedAt, order: .forward)]
        let rows = try context.fetch(descriptor)

        // One fetch for the interval's notes rather than one per session. A note is joined by
        // equal id — the schema has no relationship between the two models.
        let ids = rows.map(\.id)
        let noteRows = try context.fetch(
            FetchDescriptor<StoredSessionNote>(predicate: #Predicate { ids.contains($0.id) })
        )
        var noteByID: [UUID: String] = [:]
        for row in noteRows {
            if let text = row.noteText { noteByID[row.id] = text }
        }

        var entries: [WorklogEntry] = []
        var damagedCount = 0
        for row in rows {
            // The same validation `SessionStore.loadHistory` applies. A row failing it is skipped
            // and counted — never an error that would hide the rest of the day.
            guard let session = row.asDomainRecord() else {
                damagedCount += 1
                continue
            }
            entries.append(WorklogEntry(
                id: session.id,
                recordedAt: row.completedAt,
                planned: session.planned,
                actual: session.actual,
                overtime: session.overtime,
                title: row.title,
                note: noteByID[row.id]
            ))
        }
        return WorklogDayRead(entries: entries, damagedCount: damagedCount)
    }
```

### 5.4 The coordinator: read, completeness, and the revision counter (ADR-0002, ADR-0003)

The change to the shared component the project guards most closely. The doc comments are kept at
the density that file requires; they record which review finding forced each shape. Note
`loadOvertimeCountsAsFocus()`: it returned `true` on a failed read until review round 1.

```swift
    /// Reads the sessions recorded in `[start, end)` and says what is known to be missing from
    /// them (today-worklog ADR-0002, spec AC-12/AC-13).
    ///
    /// The completeness judgement lives here because this is the one type that knows all three
    /// reasons: the read itself reports damaged rows, `isStoreDurable` says whether anything
    /// written this launch will survive, and `lastUnsavedCompletionAt` remembers a completed focus
    /// whose record never landed. It does not consult `pendingNotice`: a banner the Engineer has
    /// dismissed is gone, while the day is exactly as incomplete as before.
    ///
    /// A read that throws — or a coordinator built without a worklog store — is `.failed`, never
    /// an empty `.loaded`: showing zeros for a day that could not be read is the one thing the
    /// Today view must not do. A read failure is not a write failure and feeds none of the AC-10
    /// counters, for the reason `checkHistoryForDamage` gives.
    ///
    /// Not chained behind `pendingWrite`: the caller re-reads whenever a write lands, so a read
    /// that overtakes an in-flight write is corrected by the read that write triggers.
    func readWorklogDay(from start: Date, before end: Date) async -> WorklogDayOutcome {
        guard let worklogStore else { return .failed }
        let read: WorklogDayRead
        do {
            read = try await worklogStore.entries(recordedFrom: start, before: end)
        } catch {
            return .failed
        }
        var incomplete: Set<WorklogIncompleteness> = []
        if read.damagedCount > 0 { incomplete.insert(.damagedRecord) }
        if !isStoreDurable { incomplete.insert(.storeNotDurable) }
        if let failedAt = lastUnsavedCompletionAt, start <= failedAt, failedAt < end {
            incomplete.insert(.unsavedCompletion)
        }
        return .loaded(read, incomplete: incomplete)
    }

    /// When the most recent completed-focus record failed to save, by the injected clock — `nil`
    /// until one does. Stamped by `noteUnsavedCompletion()`.
    ///
    /// Held in memory only: after a relaunch the day reads as complete although a session is
    /// missing from it. That is a named, accepted risk (today-worklog sad.md §11); the durable
    /// `.writeFailure` notice is what still tells the Engineer a write failed. Only the latest
    /// failure is kept, which is enough for the one question asked of it — "is today missing a
    /// session?" — since a later failure can only be at a later time.
    /// `@ObservationIgnored` — no view reads it; see `lastCase`'s doc below for the rule.
    @ObservationIgnored
    private var lastUnsavedCompletionAt: Date?

    /// Called from every path that tried to record a completed focus and failed: the live
    /// transition write, and the restore and wake writes when `reconcile` emitted a session.
    /// Never from a snapshot-only write — losing a snapshot loses no session.
    ///
    /// Advances `storeRevision` as well, although nothing was stored: a visible Today view has to
    /// re-read to learn that the day is now incomplete (today-worklog ADR-0003).
    private func noteUnsavedCompletion() {
        lastUnsavedCompletionAt = clock.now
        storeRevision += 1
    }

    /// Advances by one after each write that changes what the Today view shows (today-worklog T8,
    /// ADR-0003), so a visible view re-reads exactly when the stored day changed — and not on a
    /// tick, a pause or any other transition that stores a snapshot only. The same shape as
    /// `PopoverOpenSignal.count`: the value means nothing, a change means "read again".
    ///
    /// Deliberately observed (no `@ObservationIgnored`, unlike the counters above): `TodayModel`
    /// tracks it. Nothing else may read it inside a view body, or that view would re-render on
    /// every completed focus.
    ///
    /// The sites, each pinned by a test in `SessionPersistenceStoreRevisionTests`, or in
    /// `SessionPersistenceWorklogReconcileTests` for the restore and wake paths:
    /// - a completed-focus record that landed — `performTransitionWrite`, and the restore and wake
    ///   writes when `reconcile` emitted a session;
    /// - a title write that landed — `performTitleWrite`;
    /// - a note or an overtime-preference write that saved — `performEnrichmentWrite`;
    /// - a completed-focus record that FAILED — `noteUnsavedCompletion()`.
    /// A write path added later that changes a session, a note or the preference must advance it
    /// too, or the view goes silently stale; that is the risk sad.md §11 names.
    private(set) var storeRevision = 0

    /// Whether overtime counts towards the focus-time total. Read through the coordinator so that
    /// no model holds a store (CLAUDE.md).
    ///
    /// `nil` when the preference could not be read — the read threw, or there is no worklog store.
    /// It used to answer `true` there, the never-saved default (spec AC-14), and that was wrong:
    /// "never saved" and "could not read" are different facts. An Engineer who had turned the
    /// setting off would have been shown, and would have copied, a focus total that includes
    /// overtime, labelled as including it, with nothing saying so (review of 2026-12-17). The
    /// caller decides what an unknown preference means: `TodayModel` shows the day as not loaded,
    /// `WorklogSettingsModel` keeps the value it shows. A store with no preference row still
    /// answers `true` — that IS the never-saved case. A failed read is not a write failure: it
    /// raises no notice and moves no counter.
    func loadOvertimeCountsAsFocus() async -> Bool? {
        guard let worklogStore else { return nil }
        return try? await worklogStore.loadOvertimeCountsAsFocus()
    }
```

### 5.5 `DayWindow`: what "today" is (AC-02, AC-05)

```swift
/// The local calendar day that contains an instant, as a half-open interval (today-worklog
/// sad.md §5). The only place the feature turns "now" into a day.
///
/// The interval comes from the calendar, never from adding 24 hours: a daylight-saving day is 23
/// or 25 hours long, and a changed time zone moves both edges
/// (`DayWindowTests` covers both transition days and two zones for one instant). Callers build a
/// fresh window for every read and every copy; no window is reused for a later read. A read is
/// asynchronous, so local midnight can pass while it runs. `TodayModel`'s boundary wait therefore
/// keeps the window a read used for one purpose only — to sleep until that window's end, or to
/// re-read at once if the end has already passed
/// (`TodayModelRefreshTests.readSpanningMidnightIsRepeatedForTheNewDay`).
struct DayWindow: Equatable, Sendable {
    /// Start of the local day containing the instant. Inclusive.
    let start: Date
    /// Start of the next local day — exclusive, and also the next day boundary to wait for.
    let end: Date

    init(containing instant: Date, calendar: Calendar) {
        if let interval = calendar.dateInterval(of: .day, for: instant) {
            start = interval.start
            end = interval.end
        } else {
            // `dateInterval(of:for:)` is optional by signature; for `.day` in the calendars this
            // app uses it has a value. If it ever had none, a 24-hour window from the calendar's
            // start of day keeps the view working rather than trapping on a recoverable path.
            start = calendar.startOfDay(for: instant)
            end = start.addingTimeInterval(86_400)
        }
    }

    /// `start <= instant < end` — a session recorded at exactly midnight belongs to the new day.
    func contains(_ instant: Date) -> Bool {
        start <= instant && instant < end
    }
}
```

### 5.6 `WorklogAggregator`: two kinds of number (ADR-0005, AC-01, AC-15)

Counts are decided on exact durations; displayed totals are sums of the displayed minutes, so the
worklog always adds up.

```swift
/// Turns the day's stored entries into the figures and lines the Engineer sees (today-worklog
/// ADR-0005). Pure: no store, no clock, no view — everything it needs is an argument.
///
/// Two kinds of number, kept apart on purpose (spec §8, rounding):
/// - **Counts** are decided on exact stored durations. A session that ran 24 m 40 s of a planned
///   25 m is shown as 25 minutes and is still not a pomodoro.
/// - **Displayed durations** are whole minutes, and every total is the sum of the values shown on
///   the lines — so a total can differ from the exact stored sum by up to half a minute per value,
///   and in exchange the worklog always adds up.
enum WorklogAggregator {

    static func day(
        entries: [WorklogEntry],
        dayStart: Date,
        overtimeCountsAsFocus: Bool,
        isIncomplete: Bool
    ) -> WorklogDay {
        // The store already returns oldest first; sorting here keeps the order a property of this
        // function rather than of its caller. The sort is stable, so equal times keep input order.
        let ordered = entries.sorted { $0.recordedAt < $1.recordedAt }

        var lines: [WorklogLine] = []
        lines.reserveCapacity(ordered.count)
        var pomodoroCount = 0
        var exactFocusPortion = Duration.zero
        var exactOvertime = Duration.zero

        for entry in ordered {
            // On the overtime path the store guarantees actual == planned + overtime, and on an
            // early end overtime is zero — so this is the planned length or the shorter actual.
            let focusPortion = entry.actual - entry.overtime
            exactFocusPortion += focusPortion
            exactOvertime += entry.overtime
            if entry.actual >= entry.planned { pomodoroCount += 1 }

            lines.append(WorklogLine(
                id: entry.id,
                recordedAt: entry.recordedAt,
                focusMinutes: wholeMinutes(focusPortion),
                overtimeMinutes: wholeMinutes(entry.overtime),
                title: cleaned(entry.title),
                note: cleaned(entry.note)
            ))
        }

        let focusPortionMinutes = lines.reduce(0) { $0 + $1.focusMinutes }
        let overtimeMinutes = lines.reduce(0) { $0 + $1.overtimeMinutes }

        // The setting changes one figure only. The overtime total, the counts and every line are
        // identical either way, which is what makes switching it back restore the earlier total
        // exactly (spec AC-15).
        let summary = WorklogSummary(
            focusMinutes: focusPortionMinutes + (overtimeCountsAsFocus ? overtimeMinutes : 0),
            sessionCount: lines.count,
            pomodoroCount: pomodoroCount,
            overtimeMinutes: overtimeMinutes,
            overtimeCountsAsFocus: overtimeCountsAsFocus,
            exactFocus: exactFocusPortion + (overtimeCountsAsFocus ? exactOvertime : .zero),
            exactOvertime: exactOvertime
        )
        return WorklogDay(dayStart: dayStart, summary: summary, lines: lines, isIncomplete: isIncomplete)
    }
```

### 5.7 `WorklogFormatter`: one line, escaped per Unicode scalar (ADR-0006, AC-09, AC-11)

The part of the feature that took all three review rounds. Folding white space:

```swift
    /// Folds every run of white space — line breaks, tabs, non-breaking and Unicode separators
    /// included — into one space, so the text occupies one line. No escaping: this is what the
    /// view shows, as plain text.
    ///
    /// Works on Unicode scalars, like everything else here that decides what a character is.
    /// Unicode joins some characters to their neighbours into one `Character` — a "prepend"
    /// character such as U+0600 takes the space after it, a space takes a combining mark after it —
    /// and a `Character` is judged by its first scalar only. Folding by `Character` therefore left
    /// the first kind of space unfolded and dropped the mark of the second
    /// (review round 2 of 2026-12-17; `WorklogEscapingTests.singleLineFoldsPerScalar`).
    static func singleLine(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        var pendingSpace = false
        for scalar in text.unicodeScalars {
            if scalar.properties.isWhitespace {
                pendingSpace = true
            } else {
                if pendingSpace { result.append(" ") }
                pendingSpace = false
                result.append(scalar)
            }
        }
        if pendingSpace { result.append(" ") }
        return String(result)
    }
```

Escaping, and the angle-bracket form for a plain web address:

```swift
    /// The ten characters that could start or close an inline Markdown construct.
    private static let escapedScalars: Set<Unicode.Scalar> = ["\\", "`", "*", "_", "[", "]", "<", ">", "~", "&"]
    /// A web address containing any of these is not written as a link: they are what a link with
    /// a hidden target, an inline code span or an HTML tag would be built from, and the last two
    /// would end the link early.
    private static let addressBreakers: Set<Unicode.Scalar> = ["\\", "`", "*", "[", "]", "<", ">"]
    /// Sentence punctuation that ends a token is written after the link, not inside it, so
    /// "see https://a.test/x." links to the address and not to the address plus a full stop.
    private static let trailingPunctuation: Set<Unicode.Scalar> = [".", ",", ";", ":", "!", "?"]

    /// `singleLine`, then each of the ten characters is preceded by a backslash so the text
    /// renders exactly as typed (spec AC-11). A plain web address is written as a link instead —
    /// see `autolink(_:)`.
    ///
    /// The text is split into words at the single spaces `singleLine` left, scalar by scalar — so
    /// a word, and with it an address, can never contain white space.
    static func escape(_ text: String) -> String {
        var escaped = String.UnicodeScalarView()
        let words = Array(singleLine(text).unicodeScalars).split(separator: " ", omittingEmptySubsequences: false)
        for (index, word) in words.enumerated() {
            if index > 0 { escaped.append(" ") }
            escaped.append(contentsOf: autolink(word) ?? escapedText(word))
        }
        return String(escaped)
    }

    /// Walks Unicode scalars, not `Character`s. Swift joins `*` with a following variation
    /// selector, joiner or combining mark into one `Character`, which is not equal to `"*"`, so a
    /// per-`Character` check let the keycap emoji `*️⃣` and `*` + an invisible joiner through
    /// unescaped — and a Markdown renderer reads the scalar, not Swift's grouping (review of
    /// 2026-12-17; `WorklogEscapingTests.escapesPerScalar`).
    private static func escapedText(_ word: ArraySlice<Unicode.Scalar>) -> [Unicode.Scalar] {
        var escaped: [Unicode.Scalar] = []
        escaped.reserveCapacity(word.count)
        for scalar in word {
            if escapedScalars.contains(scalar) { escaped.append("\\") }
            escaped.append(scalar)
        }
        return escaped
    }

    /// `<address>` for a word that is a plain web address, `nil` for anything else.
    ///
    /// The angle-bracket form is used rather than the bare address because only it reads as typed
    /// in every CommonMark renderer: inside it no emphasis and no backslash is read, so the underscores, tildes and
    /// ampersands of an address need no backslash (which would corrupt the address wherever the
    /// text is pasted as plain text) and cannot become emphasis — a bare
    /// `…/blob/main/__init__.py` renders "init" in bold where bare addresses are not linked. The
    /// link's target is its visible text, so it cannot hide where it leads.
    private static func autolink(_ word: ArraySlice<Unicode.Scalar>) -> [Unicode.Scalar]? {
        let scalars = Array(word)
        guard isPlainWebAddress(scalars) else { return nil }
        var end = scalars.count
        while end > 0, trailingPunctuation.contains(scalars[end - 1]) { end -= 1 }
        return ["<"] + scalars[..<end] + [">"] + scalars[end...]
    }

    /// Starts with `http://` or `https://`, and holds nothing that would end the link early, be
    /// interpreted inside it, or make it not a link at all: none of `addressBreakers`, no control
    /// character, no white space, and nothing shaped like a character reference (`&copy;`,
    /// `&#42;`) — a renderer decodes those even inside a link, so the text would not read as typed.
    /// `escape` never hands this a word with white space in it; the check is here so that the
    /// rule "no space inside the brackets" does not rest on how the caller split the text.
    private static func isPlainWebAddress(_ scalars: [Unicode.Scalar]) -> Bool {
        guard scalars.starts(with: "http://".unicodeScalars) || scalars.starts(with: "https://".unicodeScalars) else {
            return false
        }
        for (index, scalar) in scalars.enumerated() {
            if addressBreakers.contains(scalar) || scalar.properties.generalCategory == .control { return false }
            if scalar.properties.isWhitespace { return false }
            if scalar == "&", startsCharacterReference(scalars[(index + 1)...]) { return false }
        }
        return true
    }
```

The document itself:

```swift
    /// The whole worklog. Line feeds only, and exactly one at the end.
    static func markdown(for day: WorklogDay, timeZone: TimeZone) -> String {
        let summary = day.summary
        var rows: [String] = [
            "## Worklog — \(dateText(day.dayStart, timeZone: timeZone))",
            "",
            "- Focus time: \(durationText(minutes: summary.focusMinutes))",
            "- Sessions: \(summary.sessionCount) · Pomodoros: \(summary.pomodoroCount)",
            "- Overtime: \(durationText(minutes: summary.overtimeMinutes)) "
                + overtimeQualifier(countsAsFocus: summary.overtimeCountsAsFocus),
        ]
        if day.isIncomplete {
            rows.append("- Note: \(incompleteNote)")
        }
        rows.append("")
        for line in day.lines {
            rows.append(sessionRow(line, timeZone: timeZone))
        }
        return rows.joined(separator: "\n") + "\n"
    }

    /// User text is always placed after the fixed `- HH:mm · …` prefix, so it never starts a
    /// line — which is why line-start constructs (a heading, a list marker, a quote) need no
    /// escaping of their own.
    private static func sessionRow(_ line: WorklogLine, timeZone: TimeZone) -> String {
        var row = "- \(timeText(line.recordedAt, timeZone: timeZone)) · \(durationText(minutes: line.focusMinutes))"
        if line.overtimeMinutes >= 1 {
            row += " +\(durationText(minutes: line.overtimeMinutes)) overtime"
        }
        row += " — " + (line.title.map(escape) ?? untitled)
        if let note = line.note {
            row += " — " + escape(note)
        }
        return row
    }
```

### 5.8 `TodayModel`: copy, load, and the day boundary (AC-05, AC-09, AC-12)

The copy reads before it writes, and writes only a day that was read and has a session:

```swift
    /// Copies today's worklog. Reads first, so the text describes the day, the notes and the
    /// setting as they stand at this moment rather than as they stood when the view loaded — in
    /// particular the day that is current now, if midnight has passed since (spec AC-05, AC-08).
    ///
    /// Writes only a successfully read day that has at least one session. A failed read or an
    /// empty day leaves the pasteboard exactly as it was and shows that state instead.
    func copy() async {
        guard isShowing else { return }
        let shownAt = showGeneration
        copyGeneration += 1
        let thisCopy = copyGeneration
        confirmationTask?.cancel()
        confirmationTask = nil

        loadGeneration += 1
        let thisLoad = loadGeneration
        let loaded = await loadDay()
        // Hidden while reading: the Engineer is no longer looking at what would be copied.
        guard isShowing, showGeneration == shownAt else { return }
        if thisLoad == loadGeneration { apply(loaded) }

        guard let day = loaded.day, !day.isEmpty else {
            if thisCopy == copyGeneration { copyStatus = .idle }
            return
        }
        // The text is built from the day just read, whether or not a newer load has since taken
        // over `state`: a copy the Engineer asked for must not be silently dropped because a
        // store change happened to land during it.
        let text = WorklogFormatter.markdown(for: day, timeZone: loaded.timeZone)
        let accepted = pasteboard.setString(text)
        guard thisCopy == copyGeneration else { return }
        guard accepted else {
            copyStatus = .failed
            return
        }
        copyStatus = .copied
        confirmationTask = Task { [weak self, sleeper] in
            do { try await sleeper(Self.copyConfirmationDuration) } catch { return }
            guard let self, self.copyGeneration == thisCopy, self.copyStatus == .copied else { return }
            self.copyStatus = .idle
        }
    }
```

One read of today. A setting that cannot be read fails the whole read:

```swift
    /// One read of today. The window is computed here, from the clock and the calendar as they
    /// are now, and is never reused for a later read. It is returned with the result so that
    /// `reloadAndWaitForBoundary()` can sleep to its end (see `DayWindow`'s doc).
    ///
    /// A preference that could not be read fails the whole read, like an unreadable day (spec
    /// AC-12): without it the focus total cannot be stated either way, and a guess would be shown
    /// and copied as fact. `SessionPersistenceCoordinator.loadOvertimeCountsAsFocus()` has the
    /// history.
    private func loadDay() async -> LoadedDay {
        let calendar = calendar()
        let window = DayWindow(containing: clock.now, calendar: calendar)
        let failed = LoadedDay(day: nil, timeZone: calendar.timeZone, window: window)
        guard let overtimeCountsAsFocus = await coordinator.loadOvertimeCountsAsFocus() else { return failed }
        switch await coordinator.readWorklogDay(from: window.start, before: window.end) {
        case .failed:
            return failed
        case .loaded(let read, let incomplete):
            let day = WorklogAggregator.day(
                entries: read.entries,
                dayStart: window.start,
                overtimeCountsAsFocus: overtimeCountsAsFocus,
                isIncomplete: !incomplete.isEmpty
            )
            return LoadedDay(day: day, timeZone: calendar.timeZone, window: window)
        }
    }
```

The boundary wait, with the comment that records the midnight-spanning read found in review:

```swift
    /// Reads now and starts a fresh wait for the next local midnight, replacing any wait already
    /// in flight.
    ///
    /// The wait is the primary mechanism for the day change: the system's day-change notice
    /// carries no promise about when it is delivered (see `observeDayNotices()`), and the spec
    /// requires the view to move on within a minute (spec AC-05).
    private func reloadAndWaitForBoundary() {
        let shownAt = showGeneration
        boundaryTask?.cancel()
        boundaryTask = Task { [weak self] in
            var readWindow = await self?.reload()
            while true {
                guard let self, self.isShowing, self.showGeneration == shownAt, !Task.isCancelled else { return }
                // The wait runs to the end of the day that was READ, not of the day it is now. A
                // read is asynchronous: if local midnight passed while it ran, the day on screen
                // is already yesterday, and a wait computed from the clock as it is now would
                // sleep through the whole new day with yesterday still showing. In that case the
                // end is not after now, there is nothing to wait for, and the read is repeated at
                // once — for a window computed after midnight, whose end is ahead again.
                let now = self.clock.now
                if let end = readWindow?.end, end > now {
                    let sleeper = self.sleeper
                    do { try await sleeper(.seconds(end.timeIntervalSince(now))) } catch { return }
                    guard self.isShowing, self.showGeneration == shownAt, !Task.isCancelled else { return }
                }
                readWindow = await self.reload()
            }
        }
    }
```

### 5.9 The user-facing surface: the switch, the Today view and its copy

Every string the Engineer meets on the Today side:

```swift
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
```

```swift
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
```

The switch, placed below the banner and the note prompt so that neither side can hide them
(AC-17):

```swift
            // The banner and the note prompt above are outside either side on purpose: that is what
            // keeps them visible and usable on both (spec AC-17). Nothing below this line can
            // hide, dismiss or answer them.
            if let sides {
                Picker("", selection: sideBinding) {
                    ForEach(PopoverSide.allCases, id: \.self) { side in
                        Text(side.title).tag(side)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 12)
                .padding(.top, 10)
                if sides.side == .today {
                    TodayView(model: sides.today)
                } else {
                    timerSide
                }
            } else {
                timerSide
            }
```

Why the side is a model and not view state:

```swift
/// Which side the popover shows, and the one place the Today model is told whether it is visible.
///
/// A model rather than `@State` in `PopoverView` for two reasons. `NSPopover` keeps its hosted
/// content alive across opens, so view-local state would survive a close and the popover would
/// reopen on whichever side it was left on; `wirePersistence`'s pre-open hook calls
/// `resetToTimer()` instead, which makes "always opens on the Timer side" (spec AC-17) a call
/// rather than a hope about view lifecycle. And `.onAppear` / `.onDisappear` on the Today view are
/// not reliable signals inside a reused popover (`MenuBarController.onWillShowPopover`'s doc), so
/// showing and hiding the Today model is done here, on the selection itself.
@MainActor
@Observable
final class PopoverSideModel {
    let today: TodayModel
    private(set) var side: PopoverSide = .timer

    init(today: TodayModel) {
        self.today = today
    }

    func select(_ side: PopoverSide) {
        guard side != self.side else { return }
        self.side = side
        switch side {
        case .today: today.show()
        case .timer: today.hide()
        }
    }

    /// Called before every popover open and after every close. After a close it stops the Today
    /// model reading for a popover nobody is looking at.
    func resetToTimer() {
        select(.timer)
    }
```

### 5.10 The setting (AC-14, AC-16)

```swift
    /// `true` until `refresh()` — the value a store that never saved the preference reads as.
    /// Only meaningful once `isKnown`.
    private(set) var overtimeCountsAsFocus = true

    /// Whether `overtimeCountsAsFocus` is the stored value: a read or a save has succeeded. Until
    /// then the value above is a placeholder, and `WorklogSectionView` disables the toggle rather
    /// than show it as the Engineer's choice — a first read that fails would otherwise present a
    /// stored "off" as "on" (review round 2 of 2026-12-17). Every opening of the settings window
    /// reads again.
    private(set) var isKnown = false

    init(coordinator: SessionPersistenceCoordinator) {
        self.coordinator = coordinator
    }

    /// Called when the settings window opens. A preference that could not be read leaves the
    /// shown value alone: replacing it with the default would show a choice the Engineer did not
    /// make.
    func refresh() async {
        guard let stored = await coordinator.loadOvertimeCountsAsFocus() else { return }
        overtimeCountsAsFocus = stored
        isKnown = true
    }

    /// Assigns the displayed value only when the save succeeded — the rule
    /// `NotificationSoundSettingsModel.setSoundMuted` learned the hard way: showing the new value
    /// after a failed write tells the Engineer a choice is in effect that the next read will not
    /// find. The coordinator has already counted the failure and raised its notice.
    func setOvertimeCountsAsFocus(_ value: Bool) async {
        guard await coordinator.saveOvertimeCountsAsFocus(value) else { return }
        overtimeCountsAsFocus = value
        isKnown = true
    }
```

### 5.11 What turned it on: the composition root

There is no build or configuration change in this part: `project.yml` and `Makefile` are untouched,
because the project picks new source files up by directory. What turned the feature on is the
launch wiring. The production Today model, built in one function so that no test can reach the
system pasteboard:

```swift
    /// The production Today model (today-worklog T12): the system pasteboard, the autoupdating
    /// calendar (so a time-zone or calendar change is seen at the next read without a relaunch),
    /// and a continuous-clock sleeper for the wait until the day boundary. Separate from
    /// `wirePersistence` so that function can take the model as a required argument and tests can
    /// pass one built on doubles — nothing reachable from a test constructs `SystemPasteboard`.
    @MainActor
    static func makeTodayModel(coordinator: SessionPersistenceCoordinator, clock: any Clock) -> TodayModel {
        TodayModel(
            coordinator: coordinator, clock: clock,
            calendar: { Calendar.autoupdatingCurrent },
            pasteboard: SystemPasteboard(),
            sleeper: { try await Task.sleep(for: $0) }
        )
    }
```

And the two popover hooks that make "always opens on Timer" a call:

```swift
        // One instance for both popover swaps and both hooks below, for the reason `popoverOpens`
        // is shared: the side the Engineer sees must be the side the hooks reset.
        let popoverSides = PopoverSideModel(today: todayModel)
        let worklogSettingsModel = WorklogSettingsModel(coordinator: coordinator)
        menuBar.setPopoverContent(PopoverView.persistenceAware(
            controller: controller, persistence: coordinator, notePrompt: notePrompt,
            enrichmentStore: enrichmentStore, onOpenSettings: nil, popoverOpens: popoverOpens,
            sides: popoverSides
        ))
        // today-worklog AC-17: a closed popover stops reading, and (below) every open starts on the
        // Timer side. Both go through the same call; the pre-open one is what the guarantee rests
        // on, since it does not depend on the close having been observed.
        menuBar.onDidClosePopover = { popoverSides.resetToTimer() }
        menuBar.onWillShowPopover = { [weak coordinator] in
            // AC-05: the picker re-reads the recent-task names on every open, so a name removed in
            // Settings since the last one is no longer suggested (review round 19, R19-S1). Bumped
            // synchronously, before the popover shows.
            popoverOpens.bump()
            // Synchronously too, so the popover is never shown on the Today side even for a frame.
            popoverSides.resetToTimer()
```

### 5.12 Two real tests

The read that straddles midnight (AC-05, review round 1):

```swift
    @Test("a read that straddles midnight is followed at once by a read of the new day, and the next wait runs to the end of the new day")
    func readSpanningMidnightIsRepeatedForTheNewDay() async throws {
        let calendar = WorklogFixtures.calendar
        let lastSecond = calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 23, minute: 59, second: 59))!
        let rig = try TodayModelRig(.scripted, now: lastSecond)
        let oldWindow = rig.todayWindow
        rig.scripted.holdNextReads(1)
        rig.model.show()
        try #require(await eventually { rig.scripted.heldReadCount == 1 }, "the first read never started")

        // Midnight passes while the read is in flight. The test fires no sleeper wait.
        rig.clock.set(nextDay(hour: 0, minute: 0, second: 1))
        let newWindow = rig.todayWindow
        try #require(newWindow.start == nextDay(hour: 0, minute: 0), "sanity: the 18th")
        rig.scripted.releaseHeldRead()

        #expect(await eventually { rig.scripted.readIntervals.count >= 2 },
                "the read of yesterday's window was applied and nothing re-read the new day")
        let intervals = rig.scripted.readIntervals
        #expect(intervals.first?.start == oldWindow.start, "sanity: the first read used the 17th's window")
        #expect(intervals.first?.end == oldWindow.end)
        if intervals.count >= 2 {
            #expect(intervals[1].start == newWindow.start, "the second read must ask for the new day")
            #expect(intervals[1].end == newWindow.end)
        }
        #expect(await eventually { rig.model.state.loadedDay?.dayStart == newWindow.start },
                "the view stays on yesterday; state = \(rig.model.state)")

        #expect(await eventually { !rig.sleeper.requested.isEmpty }, "the model never waited for the next boundary")
        let expectedWait = Duration.seconds(newWindow.end.timeIntervalSince(rig.clock.now))
        #expect(rig.sleeper.requested.last == expectedWait, "the wait must run to the end of the new day")
        #expect(rig.sleeper.requested.allSatisfy { $0 > .zero }, "a wait computed for a day already over is not a wait")
        #expect(rig.sleeper.requested.allSatisfy { $0 == expectedWait })
        rig.model.hide()
    }
```

And the case that reopened the escaping in round 2 — a space that Unicode joins to the character
before it:

```swift
    /// Review round 2. Unicode joins a "prepend" character (U+0600 here) with the space after it
    /// into one `Character`, whose first scalar is not white space. Folding and splitting by
    /// `Character` therefore left that space inside the token — inside the angle brackets, where a
    /// space makes the link not a link, so the brackets showed and the text after it was parsed.
    @Test("a space joined to the character before it still ends the address and still separates words")
    func spaceJoinedToAPrependCharacter() {
        let escaped = WorklogFormatter.escape("https://a.test/x\u{0600} _y_ ~~z~~")
        let expected = "<https://a.test/x\u{0600}> \\_y\\_ \\~\\~z\\~\\~"
        #expect(Array(escaped.unicodeScalars) == Array(expected.unicodeScalars))
    }
```

### 5.13 The count the local gate could not check

From the doc of `wiredSettingsWindowReadsTheRealEnrichmentStore`, as corrected after the PR's first
CI run (§7):

```swift
    /// then the mute checkbox, then one "×" per recent task, and last the "Worklog" section's
    /// overtime-as-focus checkbox (today-worklog T13: `SettingsView.body` renders that section after
    /// the history) — 8 with one seeded name, 7 with none, on a host where a checkbox `Toggle` is an
    /// `NSButton`. The mute checkbox is the sixth either way: the worklog checkbox comes after it.
    ///
    /// The count was 7 until the Worklog section was wired into this window, and this test was not
    /// updated with it: the development host does not bridge checkboxes, so the count there is 4
    /// before and after, and the gate stayed green. CI's runner does bridge them and failed here
    /// with 8 (run 50261770897, 2026-12-18) — the residual the next paragraph names, met in practice.
```

---

## 6. Testing / QA

- **Counts:** FocusCore **89** tests / 16 suites (unchanged), FocusData **83** / 16 (+20 over the
  previous part's 63), app bundle **778** / 94 suites (+263 over 515). **+283 tests** in all, 950
  in total.
- **Test code:** +6,395 / −45 lines across 34 test files. Production code is +1,614 / −54 across
  20 files.
- **Levels:**
  - unit: the day window, the aggregator, the formatter and its escaping, the view's wording;
  - integration against real on-disk SwiftData containers: `SchemaV4` and its migration from a
    `SchemaV3` store, the day read, the preference;
  - app-level integration through the coordinator: the read, the completeness judgement, the
    revision counter at each write site, including the restore and wake paths;
  - hosted-view tests: the segmented switch as a real `NSSegmentedControl`, the copy control as a
    real button, the popover's height on each side;
  - flows through the launch wiring with real clicks on the hosted controls
    (`TodayWorklogFlowTests`), against a pasteboard double;
  - an egress check that scans the feature's sources for a second pasteboard, file or network use
    (`TodayWorklogEgressTests`). It was mutation-checked once: a second `NSPasteboard.general` use
    added to `TodayModel.swift` failed two tests, and the change was reverted.
- **Gate command:** `make vet && make test`, packages *and* the app bundle, then
  `scripts/check-test-run.sh`.
  - Development machine (Apple M4 Pro, macOS 27.2.1, Xcode 26.6), at `aab1e27` on the applied patch
    chain and at `2d67e7b` on the feature branch: exit 0; 89 + 83 passed; app bundle 777 passed,
    0 failed, **1 skipped** (the checkbox-state test that only runs where a checkbox is an
    `NSButton`); no test-host restart.
  - CI, run 50263831840 at `2d67e7b` (`macos-26` runner, macOS 26.7.3, Xcode 26.6 build 17F113):
    both jobs successful; `Test run with 778 tests in 94 suites passed`; no test-host restart.

**Measured NFRs (spec §6).** `TodayWorklogBudgetTests`: an on-disk store of 1,500 sessions with 50
today, one warm-up, then p95 over the measured iterations. The spec closes these rows on the CI
runner; the CI figures are from the log of run 50263831840.

| Aspect | Target | Measured on CI (closes the row) | Measured on the development machine (2026-12-17) |
|---|---|---|---|
| Today ready: show request → the model holds the aggregated day | ≤ 100 ms p95 | **3.35 ms** p95 (p50 2.77, max 3.51) | 2.27 ms p95 (p50 1.79, max 2.55) |
| Copy: request → the pasteboard double holds the text, including the re-read | ≤ 100 ms p95 | **3.60 ms** p95 (p50 3.02, max 3.67) | 2.11 ms p95 (p50 1.90, max 4.56) |
| Setting write through the coordinator | ≤ 50 ms p95 | **0.89 ms** p95 (p50 0.69, max 0.95) | 0.58 ms p95 (p50 0.38, max 0.63) |
| `WorklogStore.saveOvertimeCountsAsFocus`, adapter alone | ≤ 50 ms p95 | 0.45 ms p95 (p50 0.36) | not recorded separately |
| Day fetch alone (measured once in `data-model`, to decide against an index) | none set | not measured | 0.98 ms p95 |
| SwiftUI drawing time of the Today side | none set | **unmeasured** | **unmeasured** |
| The real `NSPasteboard` write | inside the copy row | **unmeasured** — every test uses the double | **unmeasured** |
| `SchemaV3 → SchemaV4` migration time on an existing store | none set | **unmeasured** | **unmeasured** |
| Aggregation: displayed totals against exact stored sums | within half a minute per displayed value | asserted by `WorklogAggregatorTests`, not a timing | same |

---

## 7. Independent review — 3 rounds, then one finding from CI

Record: [`_review/review-2026-12-17.md`](../../../docs/features/today-worklog/_review/review-2026-12-17.md).
Verdict **PASS** at the end of round 3. All 27 findings were fixed; none was deferred or dismissed.

| Round | Reviewers | Findings | What it found |
|---|---|---|---|
| 1 | two clean-context passes in parallel over the whole diff: one traced all 19 criteria end to end, one read for correctness | 17 (2 major) | below |
| 2 | one pass over the round-1 fixes; ran the escaping code standalone | 6 (1 major) | the round-1 escaping fix was incomplete |
| 3 | one pass over the round-2 fixes; ran old and new escaping over every Unicode scalar | 4 (nits) | stale sentences and one weak assertion |

**The substantive defects:**

| Finding | What was wrong | Fix |
|---|---|---|
| S2-1 (major) | `escape` compared whole `Character`s. Swift joins `*` with a following variation selector or joiner into one `Character` that is not equal to `"*"`, so a keycap emoji went out unescaped and rendered as emphasis | Escaping walks Unicode scalars (§5.7) |
| R2-1 (major) | Same class, one layer down: folding white space and splitting into words still worked per `Character`. Unicode joins a "prepend" character with the space after it, so that space ended up inside an address's angle brackets | Folding, splitting and escaping all walk scalars; the address check rejects white space itself (§5.7, §5.12) |
| S1-F1 (major) | The user guide said a session belongs to the day it finished in. It belongs to the day it was recorded in | Guide corrected; two missing known limits added |
| S1-F3 / S2-4 | The boundary wait was computed from the clock *after* an asynchronous read. A read that straddled midnight left yesterday on screen for a whole day | The wait runs to the end of the window that was read (§5.8, §5.12) |
| S2-2 | A failed read of the setting answered the default. A stored "off" was shown and copied as "included in focus time" | `loadOvertimeCountsAsFocus()` returns `Bool?`; Today shows the could-not-load state (§5.4) |
| R2-2 | Before its first read the settings toggle showed a placeholder as the Engineer's choice | The toggle is disabled until a read or a save has succeeded (§5.10) |
| S2-3 | Timer → Today → Timer dropped a typed task name | `PopoverSideModel` keeps the picker's draft |
| S1-F4, F5, F6, F7 | Four tests the test plan promised were missing or too weak | Added or tightened |

**Why it took three rounds.** One class of defect, found twice. Round 1 found that the escaping
judged `Character`s where a Markdown renderer reads scalars, and the fix was applied to the one
function the finding named. Round 2 found the same mistake in the two functions that feed it. The
fix that closed it was to make every function in the formatter that decides what a character is
work on scalars, and round 3 checked that claim over the whole Unicode range instead of by example.

**What the review did not catch, and CI did.** The first CI run on the PR (50261770897,
2026-12-18) failed one test of 778: `wiredSettingsWindowReadsTheRealEnrichmentStore` found 8
buttons in the launch-wired settings window and expected 7. This feature had added a fourth
checkbox to that window and the count was not updated. Neither the author nor any reviewer could
have seen it fail locally: the development machine does not render a checkbox `Toggle` as an
`NSButton`, so the count there is 4 before and after. The fix (`2d67e7b`, in this part) corrects
the count and its doc (§5.13). **It was verified by CI only** — run 50263831840 passed — and by no
reviewer.

**Limits of the review itself.** The reviewers were read-only and did not run the test suite; they
took the gate result as reported. The four round-3 fixes were checked by the author and the gate,
not by a further reviewer. Five reviewer suspicions were not verified and not acted on; they are
listed in the review record under "Noted, not changed" and restated in §11.

---

## 8. Verification — it actually runs

**Run against the real app: nothing.** FocusBar was not launched for this feature, by the author's
decision. A build from this branch opens the store at `SchemaV4` and migrates it. The only store on
the development machine is the owner's real one, in the app's sandbox container, and a build from
`main` cannot open a v4 store. Launching the app would have changed the owner's data in a way that
cannot be undone, without the owner having asked for it. The run is owed (§11) and needs a copy of
the store first.

So none of the following has been seen by anyone:

- the Timer | Today switch and the Today side in a real `NSPopover`;
- the popover's height when the side changes (`sad.md` §11 names this as a risk);
- Today reloading after a real close and reopen, and always opening on Timer;
- the settings toggle, drawn and clicked;
- the real clipboard holding the text;
- the migration of an existing store to `SchemaV4`;
- the copied text in a Markdown renderer. The escaping rules are argued from the CommonMark
  specification and tested as strings; the text was never pasted anywhere.

**Covered by tests only:** all 19 acceptance criteria (§3), the three budgets (§6), the migration
on a synthetic `SchemaV3` store (`SchemaV4Tests`: every pre-existing row unchanged).

**Deferred (honest), beyond the app run:**

- **What the test host cannot do.** Drawn SwiftUI text is not readable, so the view's wording is
  asserted through the functions that produce it. A real popover cannot be shown, so the open and
  close hooks are invoked by the test, or the close notification is posted by it. On the
  development machine a checkbox cannot be clicked, so the setting is driven through its binding.
- **The worklog toggle's rendered value is read by no test on any host.** On a host that bridges
  checkboxes, the launch-wired window test counts the toggle; it does not read its state.
- **The earlier parts' gates were not re-run.** The stored series was checked for structure (every
  patch applies in order and reproduces its archived diff, §9) with the gates skipped. The gates of
  this part and of the one before it were run on the applied chain.
- **Spec §7's KPIs** need a 14-day dogfood log. None exists.

**The checklist that is owed**, for whoever runs it (copy
`~/Library/Containers/com.focusbar.app/Data/Library/Application Support/default.store*` aside
first):

1. Launch the signed build; the existing sessions are still there after the migration.
2. The popover opens on Timer. Switch to Today and back; the height follows the side.
3. With Today showing, finish a focus: its line appears. Close and reopen: Timer again.
4. Settings → Worklog: the toggle changes the focus total and survives a relaunch.
5. Copy as Markdown, paste into a Markdown renderer: a note with `*`, `_` and a web address reads
   as typed.

---

## 9. Release status — **not merged, not tagged**

| Step | State |
|---|---|
| Implementation | ✅ complete: 15 tasks (T1–T15) on `sdd/today-worklog` |
| Review | ✅ PASS at round 3 (`_review/review-2026-12-17.md`); one CI-found test fix after it (§7) |
| Gate (`make vet && make test`) | ✅ exit 0 at `aab1e27` on the applied chain and at `2d67e7b` on the branch; ✅ CI run 50263831840 |
| Real-app run | ❌ **not done** (§8) |
| Changelog | ✅ `docs/features/today-worklog/changelog.md` + root `CHANGELOG.md` `[Unreleased]` |
| PR | ✅ **PR #10**, `sdd/today-worklog` → `main`, open |
| Merge to `main` | ❌ not merged — the owner's decision |
| Tag `v0.5.0` | ❌ does not exist |
| Patch series | ✅ structure verified through this part with the earlier gates skipped (§8) |

- **Migration:** `SchemaV3` → `SchemaV4` is one additive `.lightweight` stage in
  `SessionSchemaMigrationPlan`, adding `StoredWorklogPreference`. It runs automatically on first
  launch after upgrade and touches no existing row. Its duration on a real store is unmeasured.
- **Rollback:** SwiftData cannot downgrade a store. Before any user runs a `SchemaV4` build,
  reverting is clean. After that, a build whose plan stops at `SchemaV3` **fails to open** the
  store, so a pull-back must keep `SchemaV4` in the plan and leave the entity unread
  (`migrations/01_add_worklogpreference.down.md`).
- **Blocking whoever merges:** the real-app run above. Everything else on the PR is green.
- **About this part's commit:** `aab1e27` is a squash of the feature's source, made for this report
  because the feature branch's own head is a docs commit. It is based on `523df3d`, the state the
  preceding parts reconstruct. `App`, `Packages` and `project.yml` are byte-identical to
  `sdd/today-worklog` at `2d67e7b`. As in the preceding parts, it does not carry `main`'s
  report-tooling `Makefile` targets or `.github/workflows/ci.yml`. The PR ships the branch, not
  this commit.

---

## 10. Evidence index

| Item | Value |
|------|-------|
| Milestone | `v0.5.0`: Today view & worklog (**PR #10 open; not merged, not tagged**, §9) |
| Feature branch | `sdd/today-worklog` at `2d67e7b`: 35 commits over `main` (`6eb83d7`), 15 tasks |
| This part's commit | `aab1e27` (squash, base `523df3d`), 54 files, +8,009 / −99 |
| **Archived patch** | [`../patches/part10.patch`](../patches/part10.patch) · [`../diffs/code.diff`](../diffs/code.diff) (App, Packages, project.yml, Makefile: 9,126 lines) · [`../15-patch.md`](../15-patch.md) |
| New schema version | `SchemaV4` (`FocusData`): 1 entity, 45 LOC; adapter `WorklogStore` 83 LOC; ports `WorklogReading` 61 LOC and `WorklogPreferenceStoring` 13 LOC |
| Core change | none — `Packages/FocusCore` is not in the patch |
| App additions | `Today/TodayModel` (293), `Today/WorklogFormatter` (215), `Today/TodayView` (156), `Today/WorklogAggregator` (85), `Settings/WorklogSettingsModel` (47), `Today/WorklogDay` (44), `Today/DayWindow` (37), `Settings/WorklogSectionView` (35), `Today/Pasteboarding` (24); coordinator +182 / −11; `PopoverView` +138 / −8; composition root +81 / −18 |
| Tests | 950 total (89 / 83 / 778), +283 this part; test code +6,395 / −45 |
| ADRs | 6 Accepted (`docs/features/today-worklog/adr/`) |
| Review record | `docs/features/today-worklog/_review/review-2026-12-17.md`: 3 rounds, 27 findings, PASS |
| CI | run 50261770897 (2026-12-18): failed, 1 test of 778 · run 50263831840 at `2d67e7b`: success, both jobs, 778 passed |
| Budgets | §6; CI figures from the log of run 50263831840 |
| Real-app runs | **none** (§8) |
| SDD artifacts | `docs/features/today-worklog/`: spec, sad, 6 ADRs, data-model, staged migration, API sync report, test plan, tasks, review record, changelog; user guide `docs/user-guide/worklog.md` |
| Gate | `make vet && make test` → exit 0; `check-test-run: no test-host restart` |

---

## 11. Known issues & what's next

**Owed from this part:**

- **The real-app run** (§8). Nothing in this feature has been observed in a running FocusBar. It is
  owed before the release is tagged.
- **Decisions taken by the author, not by the owner.** The owner's standing instruction for this
  pipeline was to take the recommended option at each decision. These were resolved under it and
  can be reopened (spec §1, §8):
  - overtime inflated by a sleeping Mac is reported as stored and counts towards the focus total
    when the setting is on;
  - a plain web address is written `<address>`, so the raw text gains two brackets;
  - a setting that cannot be read gives the could-not-load state, not the default;
  - break figures were cut from this release;
  - the copied text is not marked for clipboard-history tools;
  - no index on the recording time.
- **A completed focus whose record failed to save is remembered in memory only.** After a relaunch
  the day reads as complete although that session is missing. Pinned as a known limitation by
  `relaunchForgetsTheUnsavedCompletion`.
- **A session that finishes while the Mac sleeps or the app is closed is dated when it is
  recorded**, not when it ended. The user guide says so.
- **A write path added later that does not advance `storeRevision` leaves Today silently stale.**
  Nothing enforces it but the doc on that property and the tests of today's sites.
- **Five unverified reviewer suspicions, not acted on:**
  - a NUL in a title passes through unescaped;
  - U+001C–U+001E are kept, and some tools treat them as line endings;
  - bidirectional controls are allowed inside an address's brackets, so the displayed order can
    differ from the target;
  - `TodayModel.timeZone` may be an auto-updating zone rather than a snapshot;
  - it is not known whether the auto-updating calendar already reports a new zone when the
    time-zone notice arrives.
- **Unmeasured:** drawing time of the Today side, the real pasteboard write, the migration's
  duration on a real store (§6).
- **Spec §7's KPIs** need a 14-day dogfood log.
- **The report contract's later-part check did not run on the development machine.**
  `scripts/reports/test-report-contract.sh` calls `rg`, which is not installed there; the check
  passes when the command is missing. This part's files were checked by hand with `grep` instead.

**Carried forward from earlier parts, still open:**

- **Toggle render sites are proven in CI only** (preceding part). This part met that debt in
  practice (§7) and widened it: there are now four checkbox toggles, and the fourth one's rendered
  value is read on no host.
- **Why CI was red from August is not known** (preceding part).
- **`.github/workflows/ci.yml` is outside the patch sequence** (preceding part).
- **The on-screen click-through and VoiceOver pass.** Owed since Part 1. This part adds a new
  surface to it and removes nothing from it: **still open, and overdue across every part so far**.
- **Notification delivery latency is unmeasured.**
- **`NotePromptModel.refresh()` is unbounded** (session-flow R2-F16).
- **Three untestable seams, accepted:** the notification delegate method bodies, the focus picker's
  rendered start buttons, the note prompt's Save click.
- **⌘Q during an in-flight `attachNote` can lose that note.**
- **A failed automatic `recordTaskName` pins the enrichment banner.**
- **session-flow's spec §7 KPIs:** the 14-day dogfood window has not run.
- **Real-app gaps in session-flow:** its AC-08 sleep/wake and relaunch path and its AC-10
  permission prompt were not reproduced by hand.
- **No code-level timeout on the store open.** This part adds a fourth migration stage behind it,
  unmeasured.
- **The app-bundle wall-clock benchmarks are not isolated from cross-suite interleaving.** This
  part adds three more of them.
- **settings-presets AC-12 residency test residuals:** three named gaps, unchanged.
- **Settings-window first paint and the accessibility pass are unmeasured.** The window gained a
  section in this part.
- **The `v0.2.0` dogfood KPI is unmet.** Tags `v0.2.0` and `v0.3.0` do not exist: only `v0.1.0` and
  `v0.4.0` are tagged (checked 2026-12-18).
- **`session-persistence` spec §8 open questions** (F18, F19, F20/F63, F161): still open.
- **Two FocusBar instances at once remains undefined.**

Not re-verified item by item in this pass: the carried code-level debts are restated from the
preceding parts' §11. Where this part's diff touches one, the line says how.
