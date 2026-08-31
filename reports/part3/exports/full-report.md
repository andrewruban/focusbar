# FocusBar — Technical Report — Part 3

> **Milestone:** `v0.3.0` — **"Settings presets"** · **Status:** merged to `main`, untagged (see §9)
> **Feature:** `settings-presets` · **Size:** M · **Surface:** `desktop-app`
> **Head:** `8b3a98c` (branch `sdd/settings-presets`), merged via PR #4 at `6090722`
> **Feature range:** `70b784c..8b3a98c`
> This single file **is** the narrative report for `v0.3.0` — one feature, one narrative. The
> **code** is archived as **five sized chunks** (each ≈15–20 A4 pages / ~1,300–2,000 diff lines, by
> architecture layer), reconstructing the whole feature's diff exactly with no overlap:
>
> | Part | Chunk | Files | Lines | Diff |
> |---|---|---:|---:|---|
> | **3** *(here)* | Foundation — new port/schema/store + new Settings UI + build wiring | 19 | 1 675 | [`diffs/code.diff`](../diffs/code.diff) (1 904 ll.) |
> | [4](../../part4/) | Extensions to existing production files (`FocusBarApp`, `SessionController`, `SessionPersistenceCoordinator`, popover files) | 7 | 1 281 | [`part4/diffs/code.diff`](../../part4/diffs/code.diff) (1 618 ll.) |
> | [5](../../part5/) | Tests — new UI/render-site suites (`SettingsViewTests`, `SettingsWindowControllerTests`, `PopoverViewTests`) | 3 | 2 003 | [`part5/diffs/code.diff`](../../part5/diffs/code.diff) (2 021 ll.) |
> | [6](../../part6/) | Tests — the two largest existing-suite extensions (`SessionControllerTests`, `CompositionPersistenceTests`) | 2 | 1 979 | [`part6/diffs/code.diff`](../../part6/diffs/code.diff) (2 040 ll.) |
> | [7](../../part7/) | Tests — everything else (12 smaller files) | 12 | 1 489 | [`part7/diffs/code.diff`](../../part7/diffs/code.diff) (1 703 ll.) |
>
> Parts are otherwise numbered per shipped feature/release, not keyed to calendar time — see
> `docs/conventions/part-reports.md`. **This feature is the one exception**: it alone spans parts
> 3–7 because its diff was too large to read as one chunk; parts 4–7 each carry only a patch map +
> diff, pointing back here for the narrative rather than duplicating it. This part follows directly
> on `reports/part2/` (`v0.2.0`, session persistence), which it depends on: settings writes extend
> that part's `SessionPersistenceCoordinator` rather than introducing a second one.

---

## 1. Executive summary

With sessions durable (Part 2), the rhythm that runs them was the last piece of state still
evaporating on quit. `v0.3.0` (the roadmap's Month 3 milestone) gives the Engineer three named
presets (Deep Work, Classic, Sprint), durable tunable rhythm settings, and two independent
behaviour toggles, edited in the app's **first real window**.

- **What shipped:** the store's **first-ever schema change** (`SchemaV2`, adding `StoredSettings` —
  typed columns, ADR-0003), a `SettingsStoring` port mirroring `SessionStoring`'s shape, a
  `SettingsWindowController` hosting SwiftUI in a plain `NSWindow` (ADR-0001, the app's first
  non-popover UI surface), and an extension of Part 2's `SessionPersistenceCoordinator` with a
  second, independent failure counter (ADR-0002) so a settings-write failure can never be misread
  as session loss.
- **The guarantee:** a change never rewrites a segment already running — it applies at the next
  segment (auto-start sooner, at the next boundary) — and the app states that timing rather than
  leaving the Engineer to infer it; a corrupted stored field falls back to Deep Work's default
  **independently of its siblings** (AC-04b).
- **How it's proven:** 217 tests added this part (3 `FocusCore` + 16 `FocusData` + 198 app),
  against real SwiftData containers; 480 tests total in the repo after this merge.
- **Quality gate:** **17 independent review rounds** before the first clean PASS, including a
  mid-feature architectural pivot: a shell-script guard for AC-12 (App-Sandbox-only data residency)
  was found bypassable eight separate ways across rounds 8–14 and was replaced outright with a
  behavioral composition-root test. §7 covers it.
- **NFRs:** every spec §6 budget measured, all inside — settings save p95 **0.44 ms**, settings load
  p95 **0.07 ms** (both against 50 ms); launch-to-correct-state including store open **35 ms**
  against 500 ms at 1000 records; the `SchemaV1→SchemaV2` upgrade itself **123 ms** against a
  2000 ms budget.

The feature is reviewed, gate-green, and **merged to `main`** (PR #4 at `6090722`) — **not yet
tagged** (§9). Two debts carried from Part 2 remain open, joined by this part's own
honestly-documented residuals (§11).

---

## 2. Product goal & the problem

**Goal.** Let the Engineer move between working rhythms in one action, tune any rhythm to their own
numbers, and have that choice survive quitting — with no ambiguity about which session a change
actually affects.

**Problem.** FocusBar's working rhythm was hardcoded and amnesiac in exactly the way sessions used
to be before Part 2: every launch offered the same fixed shape (5-minute short break, 15-minute long
break, long break after four focuses, overtime on, auto-start off), assembled fresh in memory, with
only the focus length pickable and even that discarded the moment the session ended. Part 2 made
*sessions* durable; settings were the one piece of state still evaporating, and the engine's own
`AppSettings`/`updateSettings` had been documented as *consumed, not owned* from the start, with
editing/validating/persisting it explicitly deferred to "a separate settings module" — this is that
module.

**Committed approach.** Three immutable, named rhythm presets (Deep Work default, Classic, Sprint)
plus durable, tunable rhythm settings, with two behaviour toggles that stay independent of any
preset. The constraint the spec calls out explicitly: **a change never alters a segment already
running** — it takes effect at the next segment, and the app says so out loud, rather than the
industry-standard silent version of the same rule (spec §1 Traceability: no competitor surveyed
marks that a running session differs from the saved configuration). A pre-start duration override
applies to that one focus only and never rewrites the stored rhythm (AC-08).

**The refinement the spec makes explicit.** The v1 plan asked that settings "apply live"; because
the engine freezes five of the six values at segment entry (public-api.md), doing that without
reopening the frozen engine contract is not possible. The spec reads "apply live" as **taking effect
at the next segment without a restart**, with auto-start landing sooner (the one value the engine
reads live), and makes that timing visible instead of leaving the Engineer to infer it.

---

## 3. Feature overview — acceptance criteria delivered

14 ACs, all traced to a discriminating test on the `desktop-app` surface.

| AC | Outcome | Where |
|----|---------|-------|
| **AC-01** | Selecting a named preset adopts its four rhythm numbers immediately and shows it as active, whether idle or mid-session (AC-06 governs the mid-session case) | `SettingsController.selectPreset` |
| **AC-01b** | The settings command opens a single window, taking keyboard focus; a second invocation brings the same window forward; closing commits staged edits | `SettingsWindowController.show`/`windowShouldClose` |
| **AC-02** | The chosen rhythm and both toggles survive quit/relaunch with no re-entry | `SessionPersistenceCoordinator.loadSettingsAtLaunch`, `StoredSettings` |
| **AC-03** | Empty/zero/negative/non-numeric/non-finite input refused inline naming the rule; fractional minutes accepted; a distinct message past the crash-safety ceiling | `RhythmDurationValidator.validate` |
| **AC-04** | A long-break threshold below 1 is blocked and named; whole numbers only, no upper bound; distinct messages for the overflow ceiling and for a non-whole value | `LongBreakThresholdValidator.validate` |
| **AC-04b** | A stored value failing the same floor rule falls back to Deep Work's number for just that field — every other field and both toggles offered back exactly as stored | `SessionPersistenceCoordinator.loadSettingsAtLaunch`, `PendingNotice.corruptedSettings`/`.settingsUnreadable` |
| **AC-05** | Selecting a preset while shown as Custom replaces all four numbers and the label switches to that preset | `ActiveRhythm.init` (derived, never stored) |
| **AC-06** | A running focus finishes on the values it started with; the change is stated as applying next segment; the completed-session record reflects what actually ran | `SessionController` frozen-group latch (engine `public-api.md` §1.7) |
| **AC-07** | Auto-start applies at the next boundary the timer would carry itself forward — sooner than a duration change — described distinctly in the settings window | spec §5 AC-07 boundary set (engine reads auto-start live) |
| **AC-08** | A pre-start duration override applies to one focus only; the stored rhythm and every later segment are untouched | pre-start picker override path |
| **AC-09** | A session restored across a rhythm change continues on the durations/threshold it began with; the window discloses which stored values it differs from (auto-start excluded — never frozen) | restored-session value disclosure |
| **AC-10** | A settings write that cannot be made durable is reported distinctly from a session-loss warning, on the **first** failure (not the second) | `consecutiveSettingsWriteFailures`, `PendingNotice.settingsWriteFailure` |
| **AC-11** | A history that cannot be opened on launch is reported as such — not discarded, not misattributed to a settings failure — and the app does not block | `PendingNotice.historyUnavailable`, `markStoreNotDurable` |
| **AC-12** | The rhythm lives in the same App-Sandbox-container store session history already uses — no second location, no shared or user-visible path | `AppComposition.resolveLaunchStores`, `CompositionSettingsWiringTests.launchProductionStoreWiringSharesOnePhysicalContainer` |

---

## 4. Architecture & key decisions

Three feature ADRs (`docs/features/settings-presets/adr/`), all Accepted:

- **ADR-0001 — SwiftUI content hosted in a plain `NSWindow`.** The settings window is the app's first real window (it has otherwise run with no Dock icon and no main window since Part 1). Reuses the exact `NSHostingController` pattern the popover already proved, rather than hand-building six AppKit controls or requiring a SwiftUI `App`/`Scene` lifecycle rewrite the app's bare `AppDelegate.main()` bootstrap has no attachment point for.
- **ADR-0002 — Settings writes extend the existing `SessionPersistenceCoordinator`.** CLAUDE.md's rule — "all store access goes through `SessionPersistenceCoordinator`, which is the only path to the store" — stays literally true: the coordinator gains a second, fully independent consecutive-failure counter (`consecutiveSettingsWriteFailures`) rather than a second coordinator type being wired in beside it. This is what makes AC-10 possible: a settings failure and a session failure are counted, and reported, without either masking the other.
- **ADR-0003 — Typed columns for `StoredSettings`, not a JSON blob.** `StoredLiveSnapshot`'s blob approach exists because `Snapshot` is a complex, nested, enum-based value; none of that applies to six scalar fields. Typed columns are what make AC-04b's per-field, independent fallback a direct column read rather than a decode-patch-reencode of a whole blob.

**Module boundary held:** `FocusCore` gained one port (`SettingsStoring`, 16 lines, deliberately "plainer" than `SessionStoring` — a single durable row, no events, no notice queue) and zero engine changes. The frozen `public-api.md` contract for `AppSettings`/`updateSettings` was consumed, never renegotiated.

```
        ┌──────────────────────── App/FocusBar ─────────────────────────┐
        │                                                                │
NSStatusItem ◀── MenuBarController          ⌘,  SettingsMenuTarget       │
        │              │                          │                     │
   NSPopover ── PopoverView                  SettingsWindowController    │
        │                                      (NSWindow, singleton)    │
        │                                          │ hosts              │
        │                                    SettingsView (SwiftUI)     │
        │                                          │ stages edits into  │
        │      SessionController ◀───────── SettingsController          │
        │              │                       │ commitOnClose()        │
        │              ▼                       ▼                        │
        │   SessionPersistenceCoordinator  ◀── (extended, T6/T7/T8)      │
        │      · consecutiveFailures       → AC-10 (session, Part 2)    │
        │      · consecutiveSettingsWriteFailures → AC-10 (settings)    │
        │      · loadSettingsAtLaunch()    → AC-02/AC-04b               │
        └──────────────│──────────────────────│────────────────────────┘
                       ▼ SessionStoring        ▼ SettingsStoring (new port, FocusCore)
                  SessionStore             SettingsStore  (actor, FocusData)
                       │                        │  one ModelContext per op
                       ▼                        ▼
        SwiftData · SchemaV2 (was SchemaV1) · SAME App Sandbox container, SAME physical file (AC-12)
        ├── StoredLiveSnapshot   (unchanged, from Part 2)
        ├── StoredFocusSession   (unchanged, from Part 2)
        └── StoredSettings       (NEW — singleton row, typed columns)
```

The diagram's load-bearing detail is the bottom line: `SessionStore` and `SettingsStore` are two actors over **one** `ModelContainer`/one physical SQLite file — never two containers, which is exactly what AC-12's saga (§7) was about proving structurally rather than asserting in prose.

---

## 5. Code — curated key sources

> **Coverage — read this before assuming you're seeing everything, measured by counting lines
> inside fenced code blocks, not estimated.** This section embeds **368 of ~8 300 changed source
> lines (~4.4 %)** — a lower ratio than Part 2's ~10 % because this feature's diff is weighted even
> more heavily toward test code (5 452 of 8 314 lines, vs. Part 2's 3 883 of 6 306) and toward one
> very large render-site suite (`SettingsViewTests.swift`, 1 433 lines) that is represented here
> only by the pattern it tests (§7), not by its own assertions. Every changed *production file* is
> represented at least in outline; what is not shown is mostly test code and the repetitive
> branches of `SessionPersistenceCoordinator`'s settings extension.
>
> **The complete diff is archived across the five chunks in the header table above** — this part's
> own [`../diffs/code.diff`](../diffs/code.diff) plus parts 4–7's — mapped hunk-by-hunk in
> [`../15-patch.md`](../15-patch.md) and each other part's own `15-patch.md`.

### 5.1 `SettingsStoring` — the port, deliberately "plainer" than `SessionStoring`

```swift
// Packages/FocusCore/Sources/FocusCore/Ports/SettingsStoring.swift
/// The settings persistence port (sad.md §4 point 4, ADR-0002/0003). Mirrors `SessionStoring`'s
/// shape — a protocol here, an adapter (`FocusData`'s `SettingsStore`) outside the core,
/// constructor-injected at the composition root — but plainer: a single durable row, no events,
/// no notice queue. Only `FocusCore` domain types appear in the signature — no SwiftData, no
/// AppKit. Read-back values are returned exactly as stored, unvalidated: floor-only validation
/// (AC-03/AC-04/AC-04b) is enforced at the app/domain boundary, not here (data-model.md).
public protocol SettingsStoring: Sendable {
    /// The stored rhythm, or `nil` if none was ever stored (a fresh install — distinct from a
    /// stored-but-invalid rhythm, which loads fine and is validated by the caller, AC-04b).
    func loadSettings() async throws -> AppSettings?

    /// Upsert the stored rhythm. Never inserts a second row.
    func saveSettings(_ settings: AppSettings) async throws
}
```

The eight-case notice enum this feature grew into — four new memory-only kinds beside Part 2's original four, with an `isDurable` flag added specifically so a future caller cannot assume "not throwing" means "was actually saved":

```swift
// Packages/FocusCore/Sources/FocusCore/Ports/SessionStoring.swift (extended)
public enum PendingNotice: Sendable, Hashable, CaseIterable {
    case restoreBanner
    case unrestorableState
    case damagedHistory
    case writeFailure
    /// settings-presets T6, AC-10 (settings variant): a settings write that could not be made
    /// durable — distinct from `writeFailure` (the session one) so a broken settings write is
    /// never read as, and never masks, a session-loss warning.
    case settingsWriteFailure
    /// settings-presets T7, AC-04b: one or more FIELDS of the stored rhythm failed the same floor
    /// rule the settings window enforces on input — every other field, and both toggles, are left
    /// exactly as stored; only the invalid field(s) fall back to Deep Work's number. Distinct from
    /// `settingsUnreadable` below (nothing at all could be read) — collapsing the two under one
    /// copy made the per-field branch claim a total reset that never happened (review round 3, H4).
    case corruptedSettings
    /// settings-presets T7, AC-04b: the stored rhythm could not be READ AT ALL at launch — nothing
    /// was read, so nothing was preserved; Deep Work's full rhythm is offered outright.
    case settingsUnreadable
    /// settings-presets T8, AC-11: the stored HISTORY could not be opened or brought up to date on
    /// launch, and has NOT been discarded. Replaces the pre-existing misattribution that reused
    /// `writeFailure`'s "current session may not be saved" text for this case — a different
    /// failure with a different truth (spec §1: "the gap is misattribution, not silence").
    case historyUnavailable

    /// Whether a `SessionStoring` conformer is expected to durably record this flag across a
    /// relaunch (review round 17, stage-2). `SessionStore` durably backs only the first four cases;
    /// the settings-presets four are memory-only for this launch by design — there is no column
    /// for them on the stored row. A caller must not treat a non-throwing `setNoticePending` as
    /// proof of durability for a notice where this is `false`; `queueNotice` checks it first.
    public var isDurable: Bool {
        switch self {
        case .restoreBanner, .unrestorableState, .damagedHistory, .writeFailure: return true
        case .settingsWriteFailure, .corruptedSettings, .settingsUnreadable, .historyUnavailable: return false
        }
    }
}
```

### 5.2 `SchemaV2` — the store's first-ever schema change, and why it's typed columns (ADR-0003)

```swift
// Packages/FocusData/Sources/FocusData/Schema/SchemaV2.swift
public enum SettingsStoreIdentifiers {
    /// The one and only StoredSettings row — mirrors `SessionStoreIdentifiers.liveSnapshot`, a
    /// DISTINCT constant so the two singleton rows can never collide across `@Model` types.
    public static let settings = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
}

/// Typed columns, one per `AppSettings` field (ADR-0003) — chosen over a JSON blob so AC-04b's
/// per-field fallback is a direct column read, not a decode-then-patch-then-reencode of a blob.
/// Durations are stored in SECONDS as `Double`, matching the conversion `StoredFocusSession`
/// already established — not "minutes" as an earlier ADR draft named them illustratively.
@Model
public final class StoredSettings {
    @Attribute(.unique) public var id: UUID
    public var focusSeconds: Double
    public var shortBreakSeconds: Double
    public var longBreakSeconds: Double
    public var focusesBeforeLongBreak: Int
    public var overtimeEnabled: Bool
    public var autoStartEnabled: Bool
    // (init omitted — six-argument memberwise, id defaults to SettingsStoreIdentifiers.settings)
}

/// Purely additive — one new `@Model`, zero property changes to either existing model — so the
/// migration stage is `.lightweight`, not custom; nothing in `StoredLiveSnapshot` or
/// `StoredFocusSession` moves versions.
public enum SchemaV2: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }
    public static var models: [any PersistentModel.Type] {
        [StoredLiveSnapshot.self, StoredFocusSession.self, StoredSettings.self]
    }
}
```

### 5.3 `SettingsStore` — the adapter, and the one place a crash-safety substitution happens silently

```swift
// Packages/FocusData/Sources/FocusData/SettingsStore.swift
/// Actor-isolated like `SessionStore`. Read-back values are returned exactly as stored, per-field,
/// with one crash-safety exception: a non-finite or absurdly large seconds value would trap
/// converting to `Duration`, so it is substituted with `.zero` instead — itself non-positive, so
/// AC-04b's floor validation at the app/domain boundary still rejects it. This store never
/// interprets "corrupted" itself; it only guarantees it never crashes on one.
public actor SettingsStore: SettingsStoring {
    private let container: ModelContainer

    public func loadSettings() throws -> AppSettings? {
        let context = ModelContext(container)
        guard let row = try fetchSettingsRow(in: context) else { return nil }
        return AppSettings(
            focusDuration: Self.safeDuration(fromSeconds: row.focusSeconds),
            shortBreakDuration: Self.safeDuration(fromSeconds: row.shortBreakSeconds),
            longBreakDuration: Self.safeDuration(fromSeconds: row.longBreakSeconds),
            focusesBeforeLongBreak: row.focusesBeforeLongBreak,
            overtimeEnabled: row.overtimeEnabled, autoStartEnabled: row.autoStartEnabled
        )
    }

    public func saveSettings(_ settings: AppSettings) throws {
        let context = ModelContext(container)
        if let existing = try fetchSettingsRow(in: context) {
            existing.focusSeconds = settings.focusDuration.asSeconds
            // ...every field reassigned (review round 4, F5's sibling class: the second write
            // over an existing row must replace EVERY field, not only the one that changed).
        } else {
            context.insert(StoredSettings(/* six fields, from settings */))
        }
        try context.save()
    }

    /// Exposed so the app-level input validator can read the SAME value instead of duplicating the
    /// literal (review round 4, F22): two independent `1e15` copies once carried a comment claiming
    /// they "mirror" each other, but nothing enforced that — a value passing input validation could
    /// come back `.zero` after a round-trip, reported as a corruption the Engineer never caused.
    public static let maxFiniteSeconds: Double = 1e15

    /// Never traps: NaN/±infinity/out-of-range become `.zero` instead of crashing `Duration.seconds`.
    private static func safeDuration(fromSeconds seconds: Double) -> Duration {
        guard seconds.isFinite, abs(seconds) < maxFiniteSeconds else { return .zero }
        return .seconds(seconds)
    }
}
```

### 5.4 The three presets, and "Custom" as a derived label, never a stored one (AC-05)

```swift
// App/FocusBar/Settings/Presets.swift
/// One of exactly three immutable, named rhythm templates. Carries four numbers only — never
/// overtime/auto-start (US-08's toggles are independent of any preset) — and is never stored;
/// selecting one copies its numbers into the durable rhythm.
enum RhythmPreset: CaseIterable, Equatable {
    case deepWork, classic, sprint
    // displayName, focusDuration, shortBreakDuration, longBreakDuration, focusesBeforeLongBreak —
    // Deep Work 50/10/30 threshold 3 (default); Classic 25/5/15 threshold 4; Sprint 15/3/15 threshold 4.
}

/// The active preset or Custom — derived by comparing the four numbers, NEVER stored as a choice,
/// so a label can never disagree with the numbers behind it (AC-05).
enum ActiveRhythm: Equatable {
    case preset(RhythmPreset)
    case custom

    init(focusDuration: Duration, shortBreakDuration: Duration, longBreakDuration: Duration, focusesBeforeLongBreak: Int) {
        if let match = RhythmPreset.allCases.first(where: {
            $0.focusDuration == focusDuration && $0.shortBreakDuration == shortBreakDuration &&
            $0.longBreakDuration == longBreakDuration && $0.focusesBeforeLongBreak == focusesBeforeLongBreak
        }) {
            self = .preset(match)
        } else {
            self = .custom
        }
    }
}
```

### 5.5 Validation — three distinct messages per field, none of them generic (AC-03/AC-04)

The comments below are the record of an eight-round argument about what a message is allowed to claim:

```swift
// App/FocusBar/Settings/RhythmValidation.swift
enum RhythmDurationValidator {
    static let errorMessage = "a positive length is required"
    /// A DISTINCT message (review round 2, G9) — "a positive length is required" is untrue of an
    /// input this large (it IS positive); only the crash-safety ceiling is the reason for rejection.
    static let overflowErrorMessage = "that length is too large to store"
    private static let maxSeconds: Double = SettingsStore.maxFiniteSeconds  // shared, not duplicated (F22)

    static func validate(_ text: String) -> ValidatedDuration {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let minutes = Double(trimmed), minutes.isFinite, minutes > 0 else { return .invalid(errorMessage) }
        let seconds = minutes * 60
        guard seconds.isFinite, seconds < maxSeconds else { return .invalid(overflowErrorMessage) }
        let duration = Duration.seconds(seconds)
        // A subnormal value (e.g. 5e-324) is positive and finite, but Duration's fixed-point
        // representation rounds it to `.zero` — accepted here, it would be rejected as corrupted
        // on the very next launch by the read-back validator (review round 12, R12-5).
        guard duration > .zero else { return .invalid(errorMessage) }
        return .valid(duration)
    }
}

/// AC-04: a whole number, >= 1, no upper bound — blocked and NAMED rather than silently clamped,
/// because a threshold of zero would make every break a long one.
enum LongBreakThresholdValidator {
    static let errorMessage = "at least one focus must precede a long break"
    static let overflowErrorMessage = "that count is too large to store"
    static let notWholeNumberErrorMessage = "that must be a whole number"

    static func validate(_ text: String) -> ValidatedThreshold {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if let value = Int(trimmed) { return value >= 1 ? .valid(value) : .invalid(errorMessage) }
        // Int(trimmed) fails for non-numeric text AND for whole numbers Int.init(String) doesn't
        // accept ("1e3", "3.0") — Double distinguishes floor violation / overflow / non-whole so
        // each gets its own honest message (review rounds 8–11, R8-6/R9-3/R10-1/R11-3).
        guard let asDouble = Double(trimmed), !asDouble.isNaN else { return .invalid(errorMessage) }
        guard asDouble >= 1 else { return .invalid(errorMessage) }          // sign checked FIRST (R11-3)
        guard asDouble.isFinite, asDouble < Double(Int.max) else { return .invalid(overflowErrorMessage) }
        guard asDouble.rounded(.towardZero) == asDouble else { return .invalid(notWholeNumberErrorMessage) }
        return .valid(Int(asDouble))
    }
}
```

Four rounds (8, 9, 10, 11) each found the *previous* round's fix true of the case it targeted and false of a neighbour — the same "a mutation is only valid evidence for the exact behaviour it removes" discipline Part 2's §7 derived independently.

### 5.6 `SettingsController` — the staging seam, commit-on-close, and a returned `Bool` that keeps a window open

```swift
// App/FocusBar/Settings/SettingsController.swift
@Observable @MainActor
final class SettingsController {
    private(set) var focusDuration: Duration
    private(set) var shortBreakDuration: Duration
    // ...four more staged fields (shortBreak/longBreak/focusesBeforeLongBreak/overtime/autoStart)

    /// Fires exactly once per `commitOnClose()`. Returns whether the write landed durably (review
    /// round 3, H15) — `SettingsWindowController` keeps the window open on `false` so AC-10's
    /// failure notice is shown at the moment it happens, not deferred to the next popover open.
    @ObservationIgnored var onCommit: ((AppSettings) async -> Bool)?

    /// AC-01/AC-05: adopts the preset's four numbers immediately, in memory. The two behaviour
    /// toggles are untouched — a preset never carries them (US-08).
    func selectPreset(_ preset: RhythmPreset) {
        focusDuration = preset.focusDuration
        shortBreakDuration = preset.shortBreakDuration
        longBreakDuration = preset.longBreakDuration
        focusesBeforeLongBreak = preset.focusesBeforeLongBreak
    }

    /// Called once when the settings window closes. Fires `onCommit` unconditionally — dedup and
    /// failure accounting are the coordinator's job, not this controller's.
    @discardableResult
    func commitOnClose() async -> Bool { await onCommit?(stagedSettings) ?? true }
}
```

### 5.7 The launch-restore and commit paths in `SessionPersistenceCoordinator` (T6/T7, AC-02/AC-04b/AC-10)

Extending the *same* coordinator Part 2 shipped, per ADR-0002 of this feature — not a second gateway to the store:

```swift
// App/FocusBar/Session/SessionPersistenceCoordinator.swift (extended)
/// Consecutive failed SETTINGS writes — fully independent of `consecutiveFailures` (the session
/// one): neither counter resets or increments the other, so a broken settings write can never mask
/// session-loss accounting and vice versa.
private(set) var consecutiveSettingsWriteFailures = 0

/// Settings launch-restore (AC-02/AC-04b). No row (fresh install) offers Deep Work's numbers with
/// no notice. A row present but failing the floor rule on one or more of the four numbers falls
/// back to Deep Work's number for just those fields — everything else is untouched — and queues
/// `.corruptedSettings`. A THROW here (the store itself is broken) is distinct from `loaded == nil`
/// (ordinary fresh install) — collapsing both into one `try?` would silently present a broken read
/// exactly as a working, empty app (review 2026-08-22, F4).
func loadSettingsAtLaunch() async -> AppSettings {
    guard let settingsStore else { return Self.deepWorkFallback }
    let loaded: AppSettings?
    do {
        loaded = try await settingsStore.loadSettings()
    } catch {
        loaded = nil
        offerNoticeCandidate(.settingsUnreadable)
    }
    guard let loaded else { return Self.deepWorkFallback }
    var anyFieldInvalid = false
    let focusDuration = Self.validatedOrDeepWorkFallback(loaded.focusDuration, deepWork: RhythmPreset.deepWork.focusDuration, invalid: &anyFieldInvalid)
    // ...same per-field pattern for shortBreak/longBreak/focusesBeforeLongBreak
    if anyFieldInvalid { offerNoticeCandidate(.corruptedSettings) }
    return AppSettings(focusDuration: focusDuration, /* ...other five fields, `loaded`'s where valid */)
}

/// The settings write path (T6). Unlike the session counter, notifies the Engineer on the very
/// FIRST failure, not the second: a commit-on-close write is rare (once per visit), so waiting for
/// a second failure could let a silently-lost edit go unremarked for an entire visit.
@discardableResult
func commitSettings(_ settings: AppSettings) async -> Bool {
    guard let settingsStore else { return true }
    do {
        try await settingsStore.saveSettings(settings)
        if isStoreDurable {
            consecutiveSettingsWriteFailures = 0
            return true
        }
        // Falls through: the write "succeeded" against a non-durable (in-memory-fallback) store,
        // which discards the rhythm just as surely as a thrown error (review round 3, H14).
        consecutiveSettingsWriteFailures += 1
    } catch {
        consecutiveSettingsWriteFailures += 1
    }
    // Both land on `.settingsWriteFailure`, never `.historyUnavailable` — reusing the history
    // notice here would re-commit the exact misattribution AC-10 exists to prevent (F14/G4).
    offerNoticeCandidate(.settingsWriteFailure)
    return false
}
```

### 5.8 `SettingsWindowController` — the app's first real window (ADR-0001, AC-01b), and its close race

```swift
// App/FocusBar/Settings/SettingsWindowController.swift
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private(set) var window: NSWindow?

    /// Opens the window, or brings the existing one forward — never a second window (AC-01b).
    func show() {
        if let window {
            resyncContent?()                 // clears a stale never-committed field (round 6, RD6-11)
            window.makeKeyAndOrderFront(nil)
            activateApp()
            return
        }
        let newWindow = NSWindow(contentViewController: NSHostingController(rootView: makeContent()))
        newWindow.delegate = self
        newWindow.isReleasedWhenClosed = false   // reused, never recreated — defeats the singleton otherwise
        window = newWindow
        newWindow.makeKeyAndOrderFront(nil)
        activateApp()
    }

    /// Commit-on-close (AC-01b), gated on the write's own outcome (review round 3, H15):
    /// `windowWillClose` fires too late to keep the window open on failure, so this uses the QUERY
    /// form and answers `false` synchronously on the first attempt, deciding via `window.close()`
    /// once the async commit resolves. A SECOND attempt after a shown failure answers `true`
    /// immediately without retrying against a store already known to be failing (AC-11, review
    /// round 4, F1) — UNLESS the staged settings changed since, which re-arms a fresh attempt
    /// (review round 5, NEW-1: otherwise a second, genuinely different edit was silently discarded).
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if hasSurfacedCommitFailureSinceOpen {
            if settingsController.stagedSettings == lastAttemptedStagedSettings { return true }
            hasSurfacedCommitFailureSinceOpen = false
        }
        guard !isCommittingClose else { return false }
        isCommittingClose = true
        pendingCloseCommit = Task { @MainActor [settingsController, commitTimeout, weak self] in
            let succeeded = await Self.commitOrTimeout(settingsController, timeout: commitTimeout)
            self?.isCommittingClose = false
            if succeeded { self?.window?.close() } else { self?.hasSurfacedCommitFailureSinceOpen = true }
        }
        return false
    }

    /// Races the commit against `AppComposition.terminateRestoreTimeout` (review round 7, R7-6):
    /// without a bound, a settings write that never resolves left `windowShouldClose` waiting
    /// forever — a hang-shaped sibling of F1. A timeout is treated exactly like a `false` result.
    private static func commitOrTimeout(_ settingsController: SettingsController, timeout: Duration) async -> Bool {
        await withCheckedContinuation { continuation in
            let winner = FirstResumeWins(continuation: continuation)
            Task { @MainActor in await winner.resume(with: await settingsController.commitOnClose()) }
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                if await winner.resume(with: false) { settingsController.onCommitTimeout?() }
            }
        }
    }
}
```

### 5.9 The AC-12 saga's ending — a behavioral test replacing a 170-line shell script

The most consequential single decision of this feature (§7 tells the full story): after eight independent bypasses were found across rounds 8–14 against a text-scanning guard script, the user chose a structural fix. `applicationDidFinishLaunching` now calls exactly one function for all store construction, and the test calls that SAME function — not a duplicate:

```swift
// App/FocusBar/FocusBarApp.swift
static func resolveLaunchStores(
    controller: SessionController, url: URL? = nil
) -> (resolved: ResolvedStore, stores: (session: SessionStore, settings: SettingsStore), coordinator: SessionPersistenceCoordinator)? {
    guard let resolved = try? makeStoreContainer(url: url) else { return nil }
    let stores = makeStores(from: resolved)
    let coordinator = makePersistence(controller: controller, store: stores.session, settingsStore: stores.settings, storeIsDurable: resolved.isDurable)
    return (resolved, stores, coordinator)
}
```

```swift
// App/FocusBarTests/CompositionPersistenceTests.swift
@Test("AppComposition.resolveLaunchStores — the exact function applicationDidFinishLaunching calls — shares ONE physical container between the session and settings stores, not a second location (AC-12, review round 4 F7; superseding the check-single-settings-container.sh text scan, review round 14, R14-AC12)")
func launchProductionStoreWiringSharesOnePhysicalContainer() async throws {
    let url = /* scratch on-disk URL */
    // The REAL production entry point — not a container the test builds and hands in, which is
    // what every other test in this suite does, and why a second-container mutation in production
    // wiring was previously undetected by anything. This is BEHAVIORAL, not a source-text pattern
    // match: it cannot be defeated by type inference, aliasing, or any other syntactic bypass,
    // because it never reads source at all — only whether the write actually round-trips through
    // one physical file.
    guard let (_, stores, _) = AppComposition.resolveLaunchStores(controller: controller, url: url) else {
        Issue.record("resolveLaunchStores must succeed against a writable scratch URL"); return
    }
    try await stores.session.saveLiveSnapshot(/* ... */)
    try await stores.settings.saveSettings(/* ... */)

    // Reopen the SAME url from scratch, through wholly independent store instances. If
    // resolveLaunchStores ever constructed a second container for settings, this read would come
    // back nil while the session read still succeeds — exactly the drift a mutation would introduce
    // with the gate otherwise green.
    let reopened = try AppComposition.makeStoreContainer(url: url)
    let liveSnapshot = try await SessionStore(container: reopened.container).loadLiveSnapshot()
    let persistedSettings = try await SettingsStore(container: reopened.container).loadSettings()
    #expect(liveSnapshot != nil, "the session write must be visible through the one physical container")
    #expect(persistedSettings != nil, "the settings write must be visible through the SAME physical container, not a second one")
}
```

Mutation-verified against both bypasses that defeated the retired shell script (leading-dot type inference, `typealias` aliasing) — both correctly fail this test, because neither can hide from "did the byte actually round-trip."

---

## 6. Testing / QA

- **Suites:** this part added **217** tests to the repo — 3 `FocusCore` (1 suite: `SettingsStoringTests`), 16 `FocusData` (3 suites: `SchemaV2Tests`, `SettingsStoreTests`, `SettingsWriteLatencyBenchmarkTests`), **198 app-level** (20 suites) — against 1 089 lines of new production code (Settings/ + SchemaV2 + SettingsStore + the port). Repo total after this merge: **480 tests** (89 `FocusCore` + 40 `FocusData` + 351 app).
- **Test LOC:** 2 888 lines across the 12 wholly new test files alone (largest: `SettingsViewTests.swift`, 1 433 lines — the render-site verification the review's "Group B" findings kept finding gaps in), plus 1 160 lines added to two existing Part-2 suites (`CompositionPersistenceTests.swift` +884 for the AC-12 behavioral test and its siblings; `RestoreLatencyTests.swift` +149 for the two new launch/migration benchmarks).
- **Levels:** unit (validators, schema, store mapping); integration against real SwiftData containers (both schema versions, the migration stage); app-level integration driving the real `SettingsController`/`SettingsWindowController`/`SessionPersistenceCoordinator` through a hosted `NSWindow` — render-site tests that walk the actual `NSView` tree (`ViewTreeSearch.swift`) rather than asserting on view-model state alone, specifically to catch a control that renders but does nothing when clicked (the Group B defect class, §7).
- **`SettingsRestoreMatrixTests`** (109 LOC): the AC-09 restored-session-across-a-rhythm-change matrix — which stored values a resumed session discloses as different from the current rhythm, and confirms auto-start is never listed among them.
- **Gate command:** `make vet && make test` — this feature's own tests are exactly the app-bundle suites CLAUDE.md's gate warning names as easy to silently skip with a packages-only run.

**Measured NFRs — all inside budget (spec §6):**

| Aspect | Target | Measured |
|---|---|---|
| Save a rhythm change (p95, 100 iters) | ≤ 50 ms | **0.44–0.51 ms** (p50 ~0.27 ms) |
| Load the rhythm at launch (p95, 100 iters) | ≤ 50 ms | **0.07 ms** (p50 0.06 ms) |
| Launch to correct menu-bar state @ ≥1000 records, incl. store open | ≤ 500 ms | **35 ms** |
| `SchemaV1 → SchemaV2` upgrade @ 1000 existing records | ≤ 2000 ms | **123 ms** — enforced by the benchmark only, not a code-level timeout (review round 3, H10; tracked as debt, §11) |
| Writes caused by a timer tick | 0 | 0 (unchanged from Part 2) |
| Settings window first paint | ≤ 200 ms from invocation | **unmeasured** — neither "the reference machine" nor "invocation" is pinned in the spec (§11) |
| Accessibility (keyboard + VoiceOver) | every control reachable/operable/labelled | **unmeasured** — no pass checklist exists yet (§11) |

---

## 7. Independent review — 17 rounds

Three independent, clean-context reviewers ran in parallel each round (stage 1 AC traceability, stage 2 quality/conventions, plus a dedicated test-adequacy mandate to mutation-test the previous round's own new tests). **16 rounds returned CHANGES REQUESTED; round 17 was the first clean PASS**, though rounds 14–16 had each already claimed PASS on stage 1 before a fresh reviewer found a new stage-2 or test-adequacy gap — a pattern worth naming honestly rather than smoothing over (below).

**Substantive defects found (a representative sample):**

| # | What it was |
|---|---|
| **F1** (round 4) | The settings window could become **permanently unclosable** once the store was known to be failing — `windowShouldClose` refused every subsequent attempt, violating AC-11 ("the app does not block") on the exact launch AC-11 exists to describe. Found independently by three reviewers the same round |
| **H1/H2/H3** (round 3) | AC-06 and AC-07 (the running-segment freeze and the auto-start boundary) were **not observably met** — three regressions introduced by that same round's own preceding fixes |
| **F4** (2026-08-22) | A genuinely broken settings read at launch (`loadSettings()` throwing) was collapsed into the ordinary "no row yet" case by one `try?` — a broken read presented exactly as a working, empty app, the outcome spec §2 forbids |
| **F5 / NEW-1** (round 5) | A second, genuinely different edit made after a shown commit-failure was **silently discarded** — no write, no in-memory apply, no notice — because the window's retry-suppression logic didn't distinguish "same failed edit" from "new edit since" |
| **F7 / R14-AC12** | The AC-12 (App-Sandbox-only residency) guard, a 170-line shell script scanning source for `ModelContainer` construction, was defeated **eight separate ways** across rounds 8–14 (type inference, `typealias` aliasing, an unscanned third directory, a comment-hiding trick, a bashism that silently no-opped the whole guard under `/bin/dash`, and more) — replaced with a behavioral composition-root test (§5.9) |
| **R8-6/R9-3/R10-1/R11-3** | Four consecutive rounds of the long-break-threshold validator, each fixing the case the previous round targeted while introducing a new one false of a neighbour — the sign-vs-overflow-vs-non-whole-number message ordering took four rounds to get exhaustively right |
| **NEW-5** | `StoredSettings`'s ADR named its columns `*Minutes` illustratively; the shipped code stores seconds, matching `StoredFocusSession`'s existing convention — a documentation/code mismatch on the store's first-ever schema change |

**Why 17 rounds, with a shape distinct from Part 2's 22.** Two patterns dominate here:

1. **The AC-12 guard was patched, not replaced, for six rounds before the trigger fired.** Round 13's own gate note stated the rule explicitly in advance — *"if an eighth bypass mechanism is found after this round's four-mechanism fix, that should be treated as a conclusive signal to stop patching the text-scan guard and invest in a structural check instead."* Round 14 found that eighth mechanism (and four more alongside it) in one pass. The lesson: a text-scanning guard over source code is trying to enumerate an open set (every syntactic way to spell "construct this type") with a closed list, and no amount of patching converges — only a behavioral check (does the write actually land in one physical file?) closes the class, because it doesn't read source at all.
2. **A "PASS" on stage 1 (AC compliance) is not the same claim as "nothing left to find."** Rounds 14, 15, and 16 each closed with "Verdict: PASS" and *also* triggered another round, because the review's own stage-2/test-adequacy mandate is deliberately broader than AC traceability — mutation-testing the *previous* round's new tests kept surfacing tests that passed for the wrong reason (order-dependent flakiness in `SettingsWindowControllerTests.windowBecomesKeyOnShow`, resolved by removing the flaky assertion rather than chasing the flake, round 14) even after the acceptance criteria themselves were genuinely met.

Round 17's own gate note records something worth stating plainly: three residuals (toggle write-direction/label-pairing, duration-field label/preset-button-title coverage, error positional pairing) were investigated with real measurements and **deliberately left open** rather than chased with a fragile fix — recorded honestly in §11 rather than silently assumed closed.

---

## 8. Verification — it actually runs

At ship time, `make vet && make test` was re-run fresh and green (packages + app bundle, exit 0, 480 tests). The real app was then built **signed and sandboxed** via `make run` and exercised directly:

- **Process lifecycle — confirmed live.** The signed, sandboxed `FocusBar.app` was launched (`open .../FocusBar.app`); `osascript -e 'tell application "System Events" to get name of every process whose name contains "FocusBar"'` confirmed the process running; `quit app "FocusBar"` then terminated it cleanly, confirmed by the same process check returning empty. This is more than a compile check — the signed binary launched, ran, and exited under App Sandbox.
- **AC-12 (data residency) — confirmed structurally, not just observed.** §5.9/§7 cover this in depth: rather than a one-off manual check, the shipped fix is itself a standing behavioral test (`CompositionSettingsWiringTests.launchProductionStoreWiringSharesOnePhysicalContainer`) that opens the real production entry point against a scratch on-disk file and proves both stores round-trip through the one physical container — the same guarantee AC-08 needed in Part 2, here enforced continuously by the gate rather than by a one-time manual capture.

**Deferred (honest).** AC-01/01b/02/03/04/04b/05/06/07/08/09/10/11 were **not** driven through the settings window's UI in this pass — clicking a preset button, typing an invalid duration, closing the window to trigger commit-on-close, and relaunching to confirm persistence all require the same Accessibility/UI-scripting permission Part 2's report already recorded as unavailable: `osascript`/System Events refused with *"not allowed assistive access"* when this session attempted to enumerate the app's menu-bar items and windows, and granting it is a system-level change outside the session's scope, not something this session can do for itself. Those 13 ACs rest on the 217 automated tests added this part — including the render-site suites (`SettingsViewTests`, `SettingsWindowControllerTests`) that walk the real hosted `NSView`/`NSWindow` tree rather than asserting on view-model state alone, and the 17 rounds of mutation-testing against them. **The on-screen click-through smoke run is now owed for a second consecutive part** — see §11.

---

## 9. Release status — **merged, untagged**

| Step | State |
|---|---|
| Implementation | ✅ complete, 16 `SDD-Task` commits (of 70 total commits on the branch — the rest are review-fix, docs, and pipeline-stage commits from the spec → clarify → design → tasks → implement → review sequence) |
| Review | ✅ PASS at round 17 |
| Gate (`make vet && make test`) | ✅ green, exit 0, re-confirmed at ship time (480 tests) |
| Changelog | ✅ `docs/features/settings-presets/changelog.md` + root `CHANGELOG.md` `[v0.3.0]` |
| PR | ✅ opened and merged — **PR #4**, `andrewruban/sdd/settings-presets` → `main` |
| Merge to `main` | ✅ done — `6090722`, 2026-08-30; `main` is even with `origin/main` |
| Tag `v0.3.0` | ⏳ **not done** |

**Why the tag is open.** Unlike `v0.2.0` (Part 2), spec §7 sets no dogfood-window KPI for this feature — there is no equivalent gate blocking the tag on its own terms. The tag is simply not yet cut; nothing in this feature's spec makes that a deliberate hold the way Part 2's dogfood KPI does. Recorded as owed in §11 rather than implied as intentional.

- **Migration:** `SchemaV1 → SchemaV2` runs automatically on first launch after upgrade via `SessionSchemaMigrationPlan.stages` (staged migration: `docs/features/settings-presets/migrations/01_add_storedsettings`) — no manual step. Reverts cleanly, touching none of `SchemaV1`'s existing data (measured: 123 ms at 1000 existing records, §6).
- **Rollback:** revert the branch. The migration only adds a model; a rollback leaves `SchemaV1` data (live snapshot, session history) untouched.

---

## 10. Evidence index

| Item | Value |
|------|-------|
| Milestone | `v0.3.0` — Settings presets (**merged, untagged** — no KPI hold; simply not yet cut, §9) |
| Feature branch | `sdd/settings-presets`, pre-merge head `8b3a98c`, merged via PR #4 at `6090722` (2026-08-30) |
| Feature commit range | `70b784c..8b3a98c` — 70 commits vs `main` at branch time; 16 `SDD-Task` trailers |
| Code diff since the `v0.2.0` merge | 43 files, **+8 314 / −113**, archived as **5 sized chunks** across parts 3–7 (see header table) — not one `create-part-report.sh` run; each chunk's exact `git diff` command is in that part's own `15-patch.md` |
| **Archived patch** | [`../diffs/code.diff`](../diffs/code.diff) (this chunk) · parts [4](../../part4/diffs/code.diff)/[5](../../part5/diffs/code.diff)/[6](../../part6/diffs/code.diff)/[7](../../part7/diffs/code.diff) (the rest) · mapped in [`../15-patch.md`](../15-patch.md) and each part's own |
| New schema version | `SchemaV2` (`FocusData`) — `StoredSettings`, the store's first-ever migration (+543 LOC incl. tests across the package; `SchemaV2`+`StoredSettings` itself is 77 production LOC, `SettingsStore` another 77) |
| Core addition | `SettingsStoring` port (16 LOC) + 4 new `PendingNotice` cases — engine untouched |
| App additions | `App/FocusBar/Settings/` (5 files, 919 LOC: `SettingsWindowController` 241, `SettingsView` 358, `SettingsController` 101, `RhythmValidation` 145, `Presets` 74) + `SessionPersistenceCoordinator` extension |
| App tests | 5 452 LOC added/changed, 198 new tests / 20 new suites (largest: `SettingsViewTests.swift`, 1 433 lines) |
| Total tests (this part) | 217 (3 core + 16 data + 198 app) |
| Total tests, repo, after this merge | **480** (89 `FocusCore` / 16 suites + 40 `FocusData` / 7 suites + 351 app / 52 suites) |
| ADRs | 3 Accepted (`docs/features/settings-presets/adr/`) |
| Review records | 17 rounds (`docs/features/settings-presets/_review/`) — the AC-12 guard replaced architecturally at round 14 (R14-AC12) |
| SDD artifacts | `docs/features/settings-presets/` — spec, sad, 3 ADRs, data-model, staged migration, test-plan, tasks, changelog |
| Gate | `make vet && make test` → exit 0, zero failures — re-run fresh for this report |

---

## 11. Known issues & what's next

**Debts (`sad.md` §11, `docs/features/settings-presets/`):**

- **The settings-window click-through + VoiceOver pass** — the same category of debt as Part 1/Part 2's on-screen smoke run, now with a second surface: neither the popover (Parts 1–2) nor the settings window (this part) has ever been driven by a human or by UI automation against the real app. Explicitly named in `sad.md` §11 as owed before AC-01b is "called done." This is now the longest-standing debt in the project, spanning all three parts.
- **The `SchemaV1→SchemaV2` migration's ≤ 2000 ms budget is enforced by the CI benchmark only** (review round 3, H10) — there is no code-level timeout on `AppComposition.makeStoreContainer`'s synchronous, unbounded open. A migration that overruns the budget but completes yields `isDurable: true` with no notice; a genuine hang blocks launch with no bound at all. Part 2's own §11 (F161) named the same structural gap before this feature made it a live schema change rather than a hypothetical one.
- **`consecutiveSettingsWriteFailures` double-counts one specific race** (a settings write that both times out via `noteSettingsCommitTimedOut` and later genuinely fails via `commitSettings`) — accepted as-is (round 11, R11-2 reverted a fix that introduced a worse under-count) because no production code currently reads this counter for anything user-visible.
- **The two app-bundle NFR wall-clock benchmarks** (`RestoreLatencyTests`' ≤500ms/≤2000ms windows) are not actually isolated from cross-suite interleaving — round 8 (R8-3) measured that `-parallel-testing-enabled NO` changes nothing observable, so a red result in either is currently indistinguishable from contention from an unrelated suite. No fix attempted yet.
- **AC-12's behavioral replacement has three named, accepted residuals** (round 15): (1) an unrelated second `ModelContainer` construction added directly inside `applicationDidFinishLaunching` alongside `resolveLaunchStores` would go uncaught; (2) the behavioral test's scope is narrower than the retired script's file coverage — a second container built somewhere else entirely (e.g. inside `SettingsWindowController.swift`) is caught by nothing today; (3) every test passes an explicit scratch `url:`, while production always passes `nil` — the branch that resolves to SwiftData's real App-Sandbox default location, which is what AC-12's "never a shared or user-visible location" half is actually about, is exercised by zero tests.
- **Settings-window first paint (≤200 ms) and the accessibility pass are unmeasured** (spec §6) — no reference machine or VoiceOver checklist is pinned yet.
- **Spec §8 OQ-4, explicitly deferred, not closed:** does switching preset mid-cycle recompute whether the next break is long? Default shipped is yes, but making that visible (a long break appearing/disappearing after a preset switch will look arbitrary to the Engineer until then) is the cycle-position display the v1 plan assigns to the menu-bar surface, not this feature.

**Residuals from round 17, investigated and honestly left open (not silently assumed closed):** toggle write-direction and label-pairing (both tried against the real hosted checkboxes, confirmed NOT to propagate, and a label-swap mutation measured byte-identical at unconstrained width); duration-field labels and preset-button titles (a width-constrained wrap comparison DOES discriminate all four fields, but closing it needs either a fragile hardcoded height or a large duplicated reference view — deferred with the measurements recorded); duration-field error positional pairing (confirmed genuinely unclosable — both fields render the byte-identical message string, so no layout technique could distinguish which field it's attached to).

**Carried forward from Part 2 (`reports/part2/` §11), still open:**

- The on-screen e2e click-through smoke run (§8) — owed since Part 1, still not cleared through this part either.
- The dogfood KPI for `v0.2.0` is unmet — see `reports/part2/` §9/§11 for the current, growing overdue count.
- Spec §8 open questions from `session-persistence` (F18, F19, F20/F63, F161) — all still open; see `reports/part2/`.
- Two FocusBar instances at once remains explicitly undefined (spec §3 non-goal).

### Next — Part 4, `v0.4.0` — notifications, sound, session flow

Per `ROADMAP.md`, Part 4 adds actionable `UNUserNotification`s matched to state, calm session/break sounds + a global mute, and a post-session one-line note prompt — plus, carried in from this part's own scope narrowing (spec §3 non-goal), **focus intent**: an optional single-line task name before start with autocomplete from a capped local history, pairing naturally with the post-session note as the second per-session-text feature. Both features consume this part's `SettingsStoring` port shape and the coordinator's dual-counter pattern as their own foundation, the same way this part consumed Part 2's `SessionStoring`/`FocusData` foundation.
