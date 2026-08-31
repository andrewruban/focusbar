# FocusBar — Technical Report — Part 1

> **Milestone:** `v0.1.0` — **"Menu-bar MVP"** · **Status:** SHIPPED (merged to `main`, tag `v0.1.0`)
> **Feature:** `menu-bar-mvp` · **Size:** S · **Surface:** `desktop-app`
> **Head:** `02b34f8` (Merge PR #1) · **Feature range:** `1c67ad9..0d7cd50` (15 commits)
> This single file **is** this part's report — narrative + the curated key source code inline. Parts
> are numbered per shipped feature/release, not keyed to calendar time — see
> `docs/conventions/part-reports.md`.

---

## 1. Executive summary

July delivered FocusBar's **first runnable, clickable build**. The `timer-core` engine (shipped `v0.0.1`) was a headless state machine with no way to see or drive it; `v0.1.0` puts a **macOS menu-bar surface** over it. FocusBar now lives in the menu bar as an always-visible title, and a state-aware popover lets an engineer drive a **full `focus → overtime → break → next` deep-work loop by hand** — no main window, no Dock icon.

- **What shipped:** a thin `App/FocusBar` target (515 LOC) over the frozen engine — an observable `SessionController`, an async tick loop that runs *only while counting*, a menu-bar `TitleFormatter`, an ephemeral focus-duration picker with input validation, and a popover that renders exactly the commands valid in the current state.
- **How it's proven:** 45 app-layer tests (670 test LOC) driving the **real engine** through an **injected `Clock`** — deterministic, no mocks, no wall-clock waits.
- **Quality gate:** an independent clean-context review returned CHANGES REQUESTED (2 blocking findings); all 5 findings were fixed test-first before ship.
- **Released:** merged to `main` via PR #1, tagged `v0.1.0`.

All state is **in memory only** — durability is Month 2 (N1). This is an honest MVP: it runs the whole loop, but quitting mid-session loses it.

---

## 2. Product goal & the problem

**Goal.** Turn the finished engine into a clickable menu-bar app that runs a full focus→overtime session by hand — the MVP gate that makes the product demoable and shippable for the first time.

**Problem.** The launch-target **Engineer** wants the timer visible without a main window (v1 plan F1, pain #3 — "timer isn't always visible"), and wants the signature **overtime** behaviour (keep counting past zero) surfaced distinctly. Until this month nothing was usable: the engine had no surface. Everything downstream — persistence (M2), presets (M3), notifications (M4) — assumes a running app with a menu-bar loop already wired. This is that loop.

**Committed approach.** A thin app that holds the value-type engine behind an `@Observable` wrapper and drives it from a host loop advancing the timer at a ≤1 s cadence **only while counting** (zero wakeups when idle/paused/awaiting-next). The menu-bar title shows a per-state glyph + `mm:ss`, with overtime as a visibly distinct signed `+mm:ss`. A left-click popover exposes exactly the commands valid in the current state, plus an ephemeral focus-duration picker.

---

## 3. Feature overview — acceptance criteria delivered

| AC | Outcome | Where |
|----|---------|-------|
| **AC-01** | Start a focus of the picked length → counting focus, title shows focus glyph + `mm:ss`, popover shows running-focus controls | `SessionController.start`, `FocusPickerView`, `TitleFormatter` |
| **AC-02** | Crossing zero → title switches to the distinct signed `+mm:ss` overtime indicator, counting up | `TitleFormatter.timeText`, tick loop |
| **AC-03** | Empty / zero / negative / non-numeric / **non-finite** focus length blocked with "a positive focus length is required"; positive fractional minutes accepted | `FocusDurationValidator` |
| **AC-04** | Popover offers only the actions valid in the current state; an invalid action is never presented and is a no-op if triggered | `SessionAction.validActions`, `ControlsView`, `SessionController.perform` |
| **AC-05** | Menu bar + popover reflect the engine's real state within ≤1 s; a paused session shows a frozen time | `MenuBarController.observeState`, tick loop gating |
| **AC-06** | App shows only the engine's state and issues only its commands; advances at ≤1 s while counting, **0** wakeups while idle/paused/awaiting-next | `SessionController.syncTickLoop` |
| **AC-07** | Finish/convert overtime and start-next traverse the full loop by hand | `SessionController.{finishOvertime,convertToBreak,startNext}` |

---

## 4. Architecture & key decisions

Three feature ADRs (`docs/features/menu-bar-mvp/adr/`), all Accepted:

- **ADR-0001 — Observable `SessionController`.** A single `@Observable @MainActor` owner wraps the value-type `TimerEngine`, mutates it, and re-publishes `state` after every command. Confines all engine access to one actor (engine contract §4).
- **ADR-0002 — Async-`Task` tick loop.** The host advance is a cancellable async `Task`, held **only while a segment is counting**; cancelled and released the instant the state stops counting → no retained wakeups (the 0-idle-cost NFR).
- **ADR-0003 — `NSStatusItem` + `NSPopover`.** The menu-bar presence is an `NSStatusItem` whose button renders the attributed title; the popover hosts SwiftUI via `NSHostingController`. The core imports no AppKit.

**Module boundary held:** the engine package (`Packages/FocusCore`) was **not modified** this month — the app consumes its frozen public API only.

```
NSStatusItem ── button.attributedTitle ◀── TitleFormatter ◀─┐
     │ click                                                 │ observes state
     ▼                                                       │
  NSPopover ── NSHostingController ── PopoverView ──▶ SessionController ──▶ TimerEngine (frozen)
                                       (idle→picker,            ▲   │
                                        else→controls)          │   └─ async tick Task (only while counting)
                                                         injected Clock
```

---

## 5. Code — curated key sources

The complete `App/FocusBar` surface (515 LOC) plus the representative test suites. This is the heart of the report.

### 5.1 `SessionController` — the observation seam + tick loop (ADR-0001/0002)

The central owner: wraps the engine, re-publishes `state` after each command, gates the async tick loop on the counting boundary, and dispatches popover actions through `perform(_:)`.

```swift
// App/FocusBar/Session/SessionController.swift
import Foundation
import Observation
import FocusCore

/// The central observation seam (ADR-0001): a single `@Observable @MainActor` owner that mutates
/// the value-type `TimerEngine` and re-publishes `state` after every command. Confining all engine
/// access to the main actor satisfies the engine contract's one-actor rule (contract §4). The async
/// tick loop (T3), the state-valid action set (T4), and the display title (T5) attach in later tasks.
@Observable
@MainActor
final class SessionController {

    /// The engine's current state, re-read after each command. SwiftUI + the status item observe this.
    private(set) var state: TimerState

    /// The owned value-type engine. Private — callers drive it only through the wrappers below.
    private var engine: TimerEngine

    /// The tick cadence while counting (spec §6 NFR ≤1s). Injectable so tests use a short interval.
    private let tickInterval: Duration

    /// The async tick loop (ADR-0002). Non-nil **only** while a segment is counting; cancelled and
    /// released the instant the state stops counting, so no wakeup is retained (the 0-idle-cost NFR).
    @ObservationIgnored private var tickTask: Task<Void, Never>?

    init(clock: any Clock, tickInterval: Duration = .seconds(1)) {
        let engine = TimerEngine(clock: clock)
        self.engine = engine
        self.state = engine.state
        self.tickInterval = tickInterval
    }

    deinit { tickTask?.cancel() }

    // MARK: Commands — wrap the engine surface (contract §2): mutate, then re-read `state`.

    /// Start a focus of the picked duration, building `AppSettings` from the fixed MVP defaults
    /// (spec §1¶3 / sad §4). A non-positive duration is guarded in the picker (T7); should one slip
    /// through, the engine throws (AC-07) and the caught error leaves the state unchanged.
    func start(focusDuration: Duration, title: String?) {
        try? engine.start(settings: .mvpDefaults(focusDuration: focusDuration), title: title)
        refresh()
    }

    func pause() { engine.pause(); refresh() }
    func resume() { engine.resume(); refresh() }
    func startNext() { try? engine.startNext(); refresh() }
    func cancel() { engine.cancel(); refresh() }

    /// End the current segment early (AC-04 reconciled edge, sad §11): a running **focus** records a
    /// partial session (`endFocus`), a running **break** is discarded to idle (`cancel`, the engine
    /// has no end-break-record command). A no-op in any other state.
    func endEarly() {
        switch state {
        case .focus: endFocus()
        case .breakRunning: cancel()
        default: break
        }
    }

    /// Dispatch a state-valid action to its engine command. `start` is excluded — it needs the
    /// picked duration + title and is issued via `start(focusDuration:title:)` from the picker (T7).
    func perform(_ action: SessionAction) {
        switch action {
        case .start: break
        case .pause: pause()
        case .resume: resume()
        case .endEarly: endEarly()
        case .stop: cancel()
        case .finishOvertime: finishOvertime()
        case .convertToBreak: convertToBreak()
        case .startNext: startNext()
        }
    }

    /// The commands valid in the current state — the popover (T8) renders only these (AC-04).
    var validActions: Set<SessionAction> { SessionAction.validActions(for: state) }

    @discardableResult func tick() -> FocusSession? { defer { refresh() }; return engine.tick() }
    @discardableResult func endFocus() -> FocusSession? { defer { refresh() }; return engine.endFocus() }
    @discardableResult func finishOvertime() -> FocusSession? { defer { refresh() }; return engine.finishOvertime() }
    @discardableResult func convertToBreak() -> FocusSession? { defer { refresh() }; return engine.convertToBreak() }

    // MARK: Tick-loop gating

    /// Re-read the engine's state and re-gate the tick loop. Every command funnels through here, so
    /// the loop is (re)started or cancelled exactly when the state crosses the counting boundary.
    private func refresh() {
        state = engine.state
        syncTickLoop()
    }

    private var isCounting: Bool {
        switch state {
        case .focus, .overtime, .breakRunning: return true
        case .idle, .paused, .awaitingNext: return false
        }
    }

    /// Start the loop on entering a counting state; cancel and release it on leaving one. Idempotent:
    /// staying within counting (e.g. focus→overtime) keeps the same task; leaving retains nothing.
    private func syncTickLoop() {
        if isCounting {
            guard tickTask == nil else { return }
            let interval = tickInterval
            tickTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: interval)
                    if Task.isCancelled { break }
                    self?.tick()
                }
            }
        } else {
            tickTask?.cancel()
            tickTask = nil
        }
    }
}

/// The user-facing commands, decoupled from the engine's method names so the popover (T8) can
/// derive its controls from a state and dispatch back through `SessionController.perform`. The
/// valid set per state is the AC-04 table; the engine independently backstops any stray command as
/// a silent no-op (contract §2.1) — this map removes the *offering*, not the safety net.
enum SessionAction: Hashable, CaseIterable {
    case start, pause, resume, endEarly, stop, finishOvertime, convertToBreak, startNext

    static func validActions(for state: TimerState) -> Set<SessionAction> {
        switch state {
        case .idle:          return [.start]
        case .focus:         return [.pause, .endEarly, .stop]
        case .overtime:      return [.finishOvertime, .convertToBreak, .stop]
        case .breakRunning:  return [.pause, .stop]
        case .paused:        return [.resume, .stop]
        case .awaitingNext:  return [.startNext, .stop]
        }
    }
}

extension AppSettings {
    /// The five non-focus settings are fixed in the MVP (spec §1¶3 / sad §4): overtime **on**,
    /// auto-start **off**, 5-min short / 15-min long break, long break every **4** focuses. Only the
    /// focus duration is user-chosen (the picker, T7). Settings editing/persistence is a later feature.
    static func mvpDefaults(focusDuration: Duration) -> AppSettings {
        AppSettings(
            focusDuration: focusDuration,
            shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900),
            focusesBeforeLongBreak: 4,
            overtimeEnabled: true,
            autoStartEnabled: false
        )
    }
}
```

### 5.2 `TitleFormatter` — state → menu-bar title (AC-02/AC-05)

Pure, AppKit-free time logic (`timeText`) wrapped with monospaced digits + a per-state glyph. Overtime's distinctness is the signed `+`; minutes are unbounded (no `h:mm:ss` rollover).

```swift
// App/FocusBar/MenuBar/TitleFormatter.swift
import Foundation
import AppKit
import FocusCore

enum TitleFormatter {

    /// The bare title text for a state: fixed `mm:ss` with **unbounded minutes** for a countdown,
    /// a distinct **signed** `+mm:ss` counting up for overtime, and `"Ready"` for the time-less
    /// states. Never rolls over to `h:mm:ss`.
    static func timeText(for state: TimerState) -> String {
        switch state {
        case .idle, .awaitingNext:
            return "Ready"
        case .focus(let remaining), .breakRunning(_, let remaining):
            return clock(remaining)
        case .paused(let paused):
            return clock(paused.remaining)
        case .overtime(let elapsed):
            return "+" + clock(elapsed)
        }
    }

    /// The rendered status-item title: a per-state SF Symbol glyph, a space, then the time text,
    /// all in a monospaced-digit system font so the width never jitters as digits change.
    static func attributedTitle(for state: TimerState) -> NSAttributedString {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let result = NSMutableAttributedString()

        if let glyph = NSImage(systemSymbolName: symbolName(for: state), accessibilityDescription: nil) {
            let attachment = NSTextAttachment()
            attachment.image = glyph
            result.append(NSAttributedString(attachment: attachment))
            result.append(NSAttributedString(string: " "))
        }

        result.append(NSAttributedString(string: timeText(for: state)))
        result.addAttribute(.font, value: font, range: NSRange(location: 0, length: result.length))
        return result
    }

    /// `mm:ss` from a non-negative duration, minutes unbounded (≥ 2 digits), seconds zero-padded.
    private static func clock(_ duration: Duration) -> String {
        let total = max(0, Int(duration.components.seconds))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    /// Per-state SF Symbol glyph (spec §1¶3 "per-state glyph"). Overtime's distinctness is carried
    /// by the signed `+` text; the glyph reinforces the phase.
    private static func symbolName(for state: TimerState) -> String {
        switch state {
        case .idle, .awaitingNext: return "hourglass"
        case .focus:               return "timer"
        case .overtime:            return "flame"
        case .breakRunning:        return "cup.and.saucer"
        case .paused:              return "pause.circle"
        }
    }
}
```

### 5.3 `FocusPickerView` — ephemeral picker + AC-03 input guard

The validator is a pure function (testable without a view). Note the two review fixes: `minutes.isFinite` (F3 — the non-finite crash guard) and `startQuickPick` clearing a stale error (F5).

```swift
// App/FocusBar/Popover/FocusPickerView.swift
import SwiftUI
import FocusCore

/// The AC-03 input guard, isolated as a pure function so it is testable without any view. Accepts a
/// positive number of minutes (fractional allowed, e.g. `0.1` = 6 s); blocks empty / zero / negative
/// / non-numeric with the one plain-language message. Defence in depth: the engine also throws
/// `nonPositiveFocusDuration` (contract §2.1) — this is the friendlier first gate (sad §6 flow 3).
enum FocusDurationValidator {
    static let errorMessage = "a positive focus length is required"

    static func validate(_ text: String) -> ValidatedDuration {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let minutes = Double(trimmed), minutes > 0, minutes.isFinite else {
            return .invalid(errorMessage)
        }
        return .valid(.seconds(minutes * 60))
    }
}

/// The result of validating a custom focus length: a start-eligible duration, or the AC-03 message.
enum ValidatedDuration: Equatable {
    case valid(Duration)
    case invalid(String)
}

/// The testable seam behind the custom-minutes field: holds the field text + inline error and
/// commits at most one start on a valid value (AC-03 "issues no start" on a reject).
@MainActor
@Observable
final class FocusPickerModel {
    var customMinutes: String = ""
    var errorMessage: String?

    func commit(onStart: (Duration) -> Void) {
        switch FocusDurationValidator.validate(customMinutes) {
        case .valid(let duration):
            errorMessage = nil
            onStart(duration)
        case .invalid(let message):
            errorMessage = message
        }
    }

    /// A quick-pick starts a known-good preset immediately (no validation — a preset is always
    /// positive), but must still clear any stale AC-03 message left by a prior invalid custom entry
    /// so the running-focus popover never shows a lingering error.
    func startQuickPick(_ duration: Duration, onStart: (Duration) -> Void) {
        errorMessage = nil
        onStart(duration)
    }
}

/// The ephemeral focus-duration picker (spec §1¶3 / T7): quick-pick buttons + a custom-minutes
/// field with the inline AC-03 guard, plus an optional task title. The chosen length is not
/// persisted (Month 3). Reuses native SwiftUI primitives — no new design-system component.
struct FocusPickerView: View {

    /// Handed a validated positive duration + the optional title when the user commits a valid focus.
    let onStart: (Duration, String?) -> Void

    @State private var model = FocusPickerModel()
    @State private var title: String = ""

    private let quickPicks: [Int] = [15, 25, 45, 60]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Start a focus")
                .font(.headline)

            HStack {
                ForEach(quickPicks, id: \.self) { minutes in
                    Button("\(minutes)m") {
                        model.startQuickPick(.seconds(Double(minutes) * 60)) { onStart($0, titleOrNil) }
                    }
                    .buttonStyle(.bordered)
                }
            }

            TextField("Task (optional)", text: $title)
                .textFieldStyle(.roundedBorder)

            HStack {
                TextField("Custom minutes", text: $model.customMinutes)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                Button("Start") { model.commit { onStart($0, titleOrNil) } }
                    .buttonStyle(.borderedProminent)
            }

            if let error = model.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(12)
    }

    private var titleOrNil: String? {
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }
}
```

### 5.4 `ControlsView` — render exactly the state-valid controls (AC-04)

```swift
// App/FocusBar/Popover/ControlsView.swift
import SwiftUI
import FocusCore

/// Renders exactly the state-valid controls (AC-04) and wires each button to its `SessionController`
/// command. It never re-derives validity — the truth is `SessionAction.validActions` (T4); this view
/// only turns that set into a stably-ordered list of buttons.
struct ControlsView: View {

    let controller: SessionController

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Self.orderedActions(for: controller.state), id: \.self) { action in
                Button(Self.label(for: action)) { controller.perform(action) }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(12)
    }

    /// The state's valid actions in a stable display order — the exact list the view renders, so an
    /// invalid-for-state control can never appear (AC-04). Pure, hence unit-testable.
    static func orderedActions(for state: TimerState) -> [SessionAction] {
        let valid = SessionAction.validActions(for: state)
        return displayOrder.filter(valid.contains)
    }

    private static let displayOrder: [SessionAction] =
        [.start, .pause, .resume, .startNext, .finishOvertime, .convertToBreak, .endEarly, .stop]

    private static func label(for action: SessionAction) -> String {
        switch action {
        case .start:          return "Start"
        case .pause:          return "Pause"
        case .resume:         return "Resume"
        case .startNext:      return "Start Next"
        case .finishOvertime: return "Finish"
        case .convertToBreak: return "Convert to Break"
        case .endEarly:       return "End Early"
        case .stop:           return "Stop"
        }
    }
}
```

### 5.5 `PopoverView` — idle→picker, else→controls

```swift
// App/FocusBar/Popover/PopoverView.swift
import SwiftUI
import FocusCore

/// The popover root (T8): observes the single `SessionController` and switches on its state —
/// embedding the `FocusPickerView` when idle (to start a focus, AC-01) and the state-valid
/// `ControlsView` otherwise (to drive the loop, AC-04/AC-07). Bound to the live controller in T9.
struct PopoverView: View {

    let controller: SessionController

    var body: some View {
        VStack(spacing: 0) {
            if case .idle = controller.state {
                FocusPickerView { duration, title in
                    controller.start(focusDuration: duration, title: title)
                }
            } else {
                ControlsView(controller: controller)
            }
        }
        .frame(minWidth: 260)
    }
}
```

### 5.6 `MenuBarController` — the AppKit plumbing (ADR-0003)

Owns the `NSStatusItem` + `NSPopover`, binds the attributed title to observed state, and re-arms the single-shot Observation tracking on every change.

```swift
// App/FocusBar/MenuBar/MenuBarController.swift
import AppKit
import SwiftUI
import Observation
import FocusCore

@MainActor
final class MenuBarController {

    let statusItem: NSStatusItem

    private let controller: SessionController
    private let popover: NSPopover

    init(controller: SessionController, statusBar: NSStatusBar = .system) {
        self.controller = controller
        self.statusItem = statusBar.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        popover.behavior = .transient

        configureButton()
        syncTitle()
        observeState()
    }

    /// Host a SwiftUI view as the popover's content (type-erased so the popover isn't generic).
    func setPopoverContent(_ view: some View) {
        popover.contentViewController = NSHostingController(rootView: AnyView(view))
    }

    /// True once `setPopoverContent` has hosted a SwiftUI view via `NSHostingController`.
    var isPopoverHosted: Bool { popover.contentViewController is NSHostingController<AnyView> }

    /// Push the current state's monospaced attributed title (T5) onto the status-item button, plus a
    /// basic VoiceOver label/value so the timer is accessible (sad §8).
    func syncTitle() {
        guard let button = statusItem.button else { return }
        button.attributedTitle = TitleFormatter.attributedTitle(for: controller.state)
        button.setAccessibilityLabel("FocusBar timer")
        button.setAccessibilityValue(TitleFormatter.timeText(for: controller.state))
    }

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(togglePopover)
    }

    /// Re-arm an Observation tracking so the title refreshes imperatively whenever `state` changes
    /// (ADR-0003 neutral consequence). Each fire re-registers, since tracking is single-shot.
    private func observeState() {
        withObservationTracking {
            _ = controller.state
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.syncTitle()
                self?.observeState()
            }
        }
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }
}
```

### 5.7 Composition root + production `Clock` adapter

```swift
// App/FocusBar/FocusBarApp.swift
import AppKit
import FocusCore

/// App-wide launch configuration. The MVP is a **menu-bar-only agent** (spec §8): `.accessory`
/// activation policy + `LSUIElement` in `Info.plist` ⇒ a status-item presence with no Dock icon
/// and no default main window.
enum AppConfiguration {
    static let activationPolicy: NSApplication.ActivationPolicy = .accessory
}

/// Pure app assembly (no business logic): builds ONE `SessionController` over the given clock and
/// wires it into both the `MenuBarController` title and the popover's `PopoverView`, so the status
/// item and the popover always reflect the same single state (spec §5 / §7 full-loop KPI).
enum AppComposition {
    @MainActor
    static func makeMenuBar(clock: any Clock, statusBar: NSStatusBar = .system) -> (SessionController, MenuBarController) {
        let controller = SessionController(clock: clock)
        let menuBar = MenuBarController(controller: controller, statusBar: statusBar)
        menuBar.setPopoverContent(PopoverView(controller: controller))
        return (controller, menuBar)
    }
}

/// Composition root and app lifecycle owner. Holds the single `SessionController` +
/// `MenuBarController` for the app's lifetime; the popover hosts `PopoverView` bound to that same
/// controller, closing the focus → overtime → break → next loop end-to-end.
@main
final class AppDelegate: NSObject, NSApplicationDelegate {

    private var controller: SessionController?
    private var menuBar: MenuBarController?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(AppConfiguration.activationPolicy)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let (controller, menuBar) = AppComposition.makeMenuBar(clock: SystemClock())
        self.controller = controller
        self.menuBar = menuBar
    }
}
```

```swift
// App/FocusBar/System/SystemClock.swift
import Foundation
import FocusCore

/// The production `Clock` adapter (contract §4 / architecture-map §Ports): wall-clock "now".
/// `Instant` is `Date` in `FocusCore`, so `now` is simply the current `Date`. Tests inject a
/// controllable clock instead of this type, so all timing is deterministic under test.
struct SystemClock: Clock {
    var now: Instant { Date() }
}
```

### 5.8 Tests — the real engine driven by an injected `Clock`

Integration tests run the **real** `SessionController` + `TimerEngine`; time is a test input, so the whole loop is driven deterministically with no wall-clock waits.

```swift
// App/FocusBarTests/Support/TestClock.swift
import Foundation
import FocusCore

/// A controllable wall-clock stub for the app-layer tests — mirrors `FocusCoreTests.TestClock`.
final class TestClock: Clock, @unchecked Sendable {
    private var current: Instant

    init(now: Instant = Date(timeIntervalSince1970: 1_700_000_000)) { current = now }

    var now: Instant { current }
    func advance(by duration: Duration) { current = current.addingTimeInterval(duration.timeInterval) }
    func set(_ instant: Instant) { current = instant }
}

extension Duration {
    var timeInterval: TimeInterval {
        TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1e18
    }
}
```

The host-drive integration suite (cadence AC-05/06, overtime AC-02, 0-wakeup guarantee, the AC-07 loop closure) and the `perform`-dispatch table (AC-04/AC-07). The loop-closure + dispatch tests were added to close two review findings (see §7):

```swift
// App/FocusBarTests/SessionControllerTests.swift  (integration + dispatch, excerpt)
@MainActor
@Suite struct HostDriveIntegrationTests {

    private func makeSUT(_ clock: TestClock) -> SessionController {
        SessionController(clock: clock, tickInterval: .milliseconds(20))
    }

    @Test("crossing zero renders the distinct signed overtime indicator (AC-02)")
    func drivenOvertimeShowsSignedIndicator() async throws {
        let clock = TestClock()
        let sut = makeSUT(clock)
        sut.start(focusDuration: .seconds(1), title: nil)
        clock.advance(by: .seconds(3))
        try await Task.sleep(for: .milliseconds(120))
        guard case .overtime = sut.state else { Issue.record("expected overtime, got \(sut.state)"); return }
        #expect(TitleFormatter.timeText(for: sut.state).hasPrefix("+"))
    }

    @Test("no tick fires in any non-counting state — idle, awaitingNext, paused (AC-06, ADR-0002)")
    func zeroWakeupsWhenNotCounting() async throws {
        let pauseClock = TestClock()
        let paused = makeSUT(pauseClock)
        paused.start(focusDuration: .seconds(60), title: nil)
        paused.pause()
        guard case .paused(let before) = paused.state else { Issue.record("expected paused"); return }
        pauseClock.advance(by: .seconds(30))
        try await Task.sleep(for: .milliseconds(80))
        guard case .paused(let after) = paused.state else { Issue.record("expected still paused"); return }
        #expect(after.remaining == before.remaining)
    }

    // Loop closure (AC-07) — the focus → overtime → break → next traversal, driven end-to-end.

    @Test("finish overtime records the focus and rests in awaitingNext before the next break (AC-07)")
    func finishOvertimeRestsBeforeNextBreak() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.start(focusDuration: .seconds(1), title: "deep-work")
        clock.advance(by: .seconds(2))
        _ = sut.tick()                                       // → overtime
        guard case .overtime = sut.state else { Issue.record("expected overtime, got \(sut.state)"); return }
        let recorded = sut.finishOvertime()
        #expect(sut.state == .awaitingNext(next: .shortBreak))   // rests before the break, auto-start off
        #expect(recorded?.title == "deep-work")                  // the completed focus is emitted
    }

    @Test("start-next from awaitingNext opens the cycle's next segment — the short break (AC-07)")
    func startNextOpensNextSegment() {
        let clock = TestClock()
        let sut = SessionController(clock: clock)
        sut.start(focusDuration: .seconds(1), title: nil)
        clock.advance(by: .seconds(2))
        _ = sut.tick()
        _ = sut.finishOvertime()                             // → awaitingNext(next: .shortBreak)
        sut.startNext()
        #expect(sut.state == .breakRunning(.shortBreak, remaining: .seconds(300)))
    }
}

/// The `perform(_:)` dispatch seam. A mis-wired case would pass the action-*set* tests untouched,
/// so assert each action's real transition, and that an invalid-for-state action has no effect.
@MainActor
@Suite struct ActionDispatchTests {

    private func overtime(_ clock: TestClock) -> SessionController {
        let sut = SessionController(clock: clock)
        sut.start(focusDuration: .seconds(1), title: nil)
        clock.advance(by: .seconds(2)); _ = sut.tick()
        return sut
    }

    @Test("perform(.finishOvertime) rests; perform(.convertToBreak) opens the break immediately")
    func overtimeCommandsRouteCorrectly() {
        let finish = overtime(TestClock())
        finish.perform(.finishOvertime)
        #expect(finish.state == .awaitingNext(next: .shortBreak))

        let convert = overtime(TestClock())
        convert.perform(.convertToBreak)
        guard case .breakRunning = convert.state else { Issue.record("expected breakRunning, got \(convert.state)"); return }
    }

    @Test("an action invalid for the current state is a no-op (AC-04)")
    func invalidActionIsNoOp() {
        let sut = SessionController(clock: TestClock())
        sut.start(focusDuration: .seconds(60), title: nil)   // .focus
        let before = sut.state
        sut.perform(.resume); sut.perform(.startNext); sut.perform(.finishOvertime); sut.perform(.convertToBreak)
        #expect(sut.state == before)
    }
}
```

The AC-03 input guard, including the two review fixes (F3 non-finite, F5 quick-pick clears error):

```swift
// App/FocusBarTests/FocusPickerTests.swift  (excerpt)
@MainActor
@Suite struct FocusPickerTests {

    @Test("valid positive minutes (incl. fractional 0.1) yield a start-eligible duration")
    func acceptsPositive() {
        #expect(FocusDurationValidator.validate("25") == .valid(.seconds(1500)))
        #expect(FocusDurationValidator.validate("0.1") == .valid(.seconds(6)))
    }

    @Test("empty / zero / negative / non-numeric are blocked with the AC-03 message")
    func rejectsInvalid() {
        for bad in ["", "0", "-5", "abc", "   "] {
            #expect(FocusDurationValidator.validate(bad) == .invalid(FocusDurationValidator.errorMessage))
        }
    }

    @Test("non-finite input (inf / 1e400) is rejected — no Duration trap (§6.1, F3)")
    func rejectsNonFinite() {
        for bad in ["inf", "-inf", "1e400", "Infinity"] {
            #expect(FocusDurationValidator.validate(bad) == .invalid(FocusDurationValidator.errorMessage))
        }
    }

    @Test("a quick-pick start clears any stale validation error (F5)")
    func quickPickClearsStaleError() {
        let model = FocusPickerModel()
        model.errorMessage = FocusDurationValidator.errorMessage   // left over from a prior invalid custom entry
        var started: [Duration] = []
        model.startQuickPick(.seconds(1500)) { started.append($0) }
        #expect(started == [.seconds(1500)])
        #expect(model.errorMessage == nil)
    }
}
```

---

## 6. Testing / QA

- **Suites:** 45 `@Test` cases across 11 suites (`App/FocusBarTests/`), 670 test LOC vs 515 production LOC.
- **Levels:** unit (state→action map, title formatting, validator), component (rendered control sets), integration (real `SessionController` + real `TimerEngine` + injected `Clock` — no mocks; the whole loop driven deterministically).
- **Gate command:** `xcodebuild test -project FocusBar.xcodeproj -scheme FocusBar -destination 'platform=macOS'` → **`Test run with 45 tests in 11 suites passed`**.
- **Vet:** Swift 6 strict-concurrency compile clean; `swift build --package-path Packages/FocusCore` clean. **Lint:** N/A (no swiftlint configured).
- **Cleanup discipline:** each integration test builds its own `SessionController` and cancels the async tick `Task` on teardown, so no counting loop leaks between tests (a leaked tick Task is exactly what makes the AC-06 cadence assertions flaky).

---

## 7. Independent review + fixes

A clean-context reviewer traced the whole §4 user-story set + §5 AC set end-to-end and returned **CHANGES REQUESTED** (`docs/features/menu-bar-mvp/_review/review-2026-07-06.md`). Two stage-1 (blocking) gaps + three stage-2. All five were fixed test-first before ship:

| # | Stage | Finding | Fix |
|---|-------|---------|-----|
| **F1** | 1 | AC-07 loop closure wired but never asserted (every driven test stopped at `breakRunning`) | Added integration tests driving `finishOvertime()` → `.awaitingNext(.shortBreak)` and `startNext()` → `.breakRunning(.shortBreak)` |
| **F2** | 1 | `perform(_:)` dispatch seam untested — a mis-wire would pass every action-set test | Added `ActionDispatchTests` table: each action's real transition + invalid-action no-op |
| **F3** | 2 | Validator accepted `inf` → `Duration.seconds(inf)` **traps** (crash), contradicting §6.1 | Added `minutes.isFinite` to the guard |
| **F4** | 2 | No test tied the rendered control list to a live dispatch | Test asserting `ControlsView.orderedActions` → `perform` drives the engine |
| **F5** | 2 | Quick-pick left a stale AC-03 error on screen after a valid start | Route quick-picks through `startQuickPick`, which clears `errorMessage` |

F3 had a genuine observed RED (`Fatal error: Double value cannot be converted to _Int128`) → GREEN after the guard.

---

## 8. Verification — it actually runs

Beyond green tests, the real app was built and launched:

- Built `FocusBar.app` (Debug), launched it → **it starts, creates its menu-bar status item, stays alive, terminates cleanly** — no launch crash (stability metric §6 / MVP-ship KPI).
- AC outcomes verified via the deterministic real-engine integration tests — AC-01/02/03/04/05/06/07 each map to a named green assertion (see §5.8, §3).
- **Deferred (honest):** the on-screen **e2e-through-UI** confirmation (visually seeing the title in the menu bar and clicking through the popover) is not observable headlessly — the spec test plan assigns it to a human smoke run at the tag build. **This remains owed.**

---

## 9. Release

- **Merged:** PR #1 `sdd/menu-bar-mvp` → `main` (merge commit `02b34f8`); feature branch deleted (local + remote).
- **Tagged:** annotated `v0.1.0` on `02b34f8`.
- **Changelog:** `CHANGELOG.md` → `[v0.1.0] — Menu-bar MVP`. **Roadmap:** Month 1 marked ✅ implemented.
- **Migration / rollback:** none — in-memory only; revert the PR to remove the app target.

---

## 10. Evidence index

| Item | Value |
|------|-------|
| Milestone / tag | `v0.1.0` — Menu-bar MVP |
| Feature commit range | `1c67ad9..0d7cd50` (15 commits) — 11 test-first `SDD-Task` commits + 1 fix + 1 test + 2 docs |
| Merge | PR #1, merge commit `02b34f8` |
| App production code | 515 LOC (`App/FocusBar/*.swift`) |
| App tests | 670 LOC, 45 `@Test` in 11 suites (`App/FocusBarTests/`) |
| Engine | `Packages/FocusCore` — **unmodified** (frozen public API consumed) |
| SDD artifacts | `docs/features/menu-bar-mvp/` — spec, sad, 3 ADRs, sequences, tasks, test-plan, review record |
| Gate | `xcodebuild test … -scheme FocusBar` → 45 passed |

---

## 11. Known issues & what's next

- **Owed before a public `v0.1.0` build:** the on-screen e2e-through-UI smoke test (§8).
- **In-memory only:** quitting mid-session loses it (documented non-goal N1).
- **Next — Part 2, `v0.2.0` — Persistence & restore (trust gate):** wire the engine's existing `reconcile(snapshot, now)` to real persisted snapshots (SwiftData) so kill/relaunch and sleep/wake restore the correct state. The tick-loop + observation seam shipped this part is the foundation it builds on.
