# FocusBar — Technical Report — Part 16

> **Milestone:** Month 6 of the roadmap (`v1.0.0`), not released — listed under `[Unreleased]` in
> `CHANGELOG.md` · **Status:** REVIEWED, READY TO SHIP — PR #1 open, not merged. No test of this feature failed on
> any CI run; whether a run is green depends on an earlier part's flaky reset budget (see §6, §9)
> **Feature:** `global-hotkeys` · **Size:** M · **Surface:** `desktop-app` — two system-wide key
> combinations, a confirmation panel, the settings window's new Global shortcuts section, hints on
> the popover's controls
> **Head:** `679112b` — the feature's source as one committed step, taken from
> `sdd/global-hotkeys` at `86d3515` onto `0b4b47b` · **Feature range:** `HEAD^..HEAD`
> This single file **is** this part's report — narrative + the curated key source code inline. Parts
> are numbered per shipped feature/release, not keyed to calendar time — see
> `docs/conventions/part-reports.md`.

---

## 1. Executive summary

Two system-wide shortcuts control FocusBar from any app. Both are on by default:

1. **⌃⌥⌘P — start, pause or resume.** It does exactly what the popover's button for the moment
   does: from idle it starts a focus of the stored length with the task name typed in the popover,
   during a segment it pauses, while paused it resumes, between segments it starts the next one. In
   overtime it refuses and says why.
2. **⌃⌥⌘F, pressed twice within two seconds — finish.** A running focus ends early and is recorded
   as a partial focus; overtime ends and is recorded with its overtime. The first press only asks
   for the second. The request lapses after two seconds, or on a pause, the roll into overtime, a
   new segment (a wake included) or a ⌃⌥⌘P press. On a break, a paused focus or with nothing
   running, the press refuses with the reason.

Every press FocusBar receives shows a short confirmation on the screen that holds the pointer. It
never takes focus, VoiceOver reads it, and it never shows the task name. A held key acts once.
Presses are handled in arrival order, and after a wake only once the timer has caught up; a press
still waiting after 2 s is refused with "catching up after sleep". **Settings → Global shortcuts** has one switch, labels the combinations in
the current keyboard layout, and names an unavailable combination with its reason. The popover's
controls name their combination. Quitting releases both, and nothing takes them back during the
quit. No permission is requested.

**51 files, +3305 / −74: +1557 / −43 in production code (23 files), +1748 / −31 in tests (28
files).** `FocusCore` and `FocusData` are untouched. No schema change, no new entitlement, one new
preference key.

**How it's proven:**

- 15 acceptance criteria, each traced to code and a test (§3).
- FocusBar's own share of a press and of a claim, measured in the test host against a recording
  registrar: on the CI runner, press p95 **0.17–0.35 ms** (budget 100 ms) and claim p95 **0.002–0.005 ms**
  (budget 20 ms) (§6). The system service's own delivery and registration are
  unmeasured.
- Three clean-context review rounds: **PASS**. Round 1 found 10 issues (2 major), round 2 found 1
  more in the fixes, round 3 was clean. Five fixes (F1, F4, F5, F7, N1) each have a test that fails
  without them — a good red before the fix or a mutation after it (§7).
- `make vet && make test` at `679112b`: exit 0. FocusCore 89, FocusData 88, app bundle 988 (987
  passed, 1 skipped). On PR #1's CI no test of this feature failed on any run. Run 50616313127
  (`875b8d3`) passed in full; every other run failed only on the 2 s reset budget of
  `app-chrome-settings`, whose margin the new repository's runner does not always leave. In run
  50615133275 the app bundle ran all 988 tests and only that budget failed (§6).

**What it does not prove:** none of it was seen in the running app. A real press from another app,
the panel over a full-screen app, VoiceOver, protected typing, a non-US layout, the absence of a
permission prompt and a clash with a system shortcut are all owed a manual pass (§8). Whether the
shortcuts work during protected typing is not known, and every text that mentions it says "may".

---

## 2. Product goal & the problem

The roadmap's Month 6 is the `v1.0.0` milestone, and this is its second slice: system-wide hot keys
for start / pause-resume and finish (plan F15/R21 — sensible defaults, no remapping in v1, register
cleanly and release on quit, App Sandbox, no Accessibility permission).

What made it more than a key binding:

- **Privacy.** A focus app that can see every key press is a keylogger by capability. The feature
  had to receive its two combinations and nothing else, with no permission prompt, inside the App
  Sandbox.
- **No new behaviour.** A shortcut that could do something the popover does not offer in that state
  would be a second, untested way to drive the engine. Every command had to be one of the popover's
  own.
- **A stray key must not end a focus.** Finish is destructive in the sense that matters to the
  Engineer — it ends the session being measured — so it needs a second press, in the same segment,
  within two seconds.
- **Timing.** A press can arrive before the launch restore, during a wake's catch-up, while the
  timer moves on by itself, or during the quit. Each of those had to resolve to the state the
  Engineer would see, not a stale one.

The Month 6 slicing, and every decision taken under the owner's standing instruction to take the
recommended option, are the author's choices, not owner decisions. The spec, the SAD and the review
record mark them so.

---

## 3. Feature overview — acceptance criteria delivered

| AC | Outcome | Where |
|----|---------|-------|
| **AC-01** | ⌃⌥⌘P does what the popover's control does — start (stored length, typed task name, form emptied), pause, resume, start next — and the active app stays active | `ShortcutPressInterpreter` (from `SessionAction.validActions(for:)`), `GlobalShortcutController.perform` |
| **AC-02** | ⌃⌥⌘F twice within 2 s ends a running focus early (partial) or finishes overtime; one press alone lapses | `PendingFinish`, `ShortcutPressInterpreter`, `GlobalShortcutController.watchPendingFinish` |
| **AC-03** | Each press shows a confirmation on the pointer's screen for 2 s (4 s with the history notice), replaced by a newer one, never focused, announced | `ShortcutConfirmation`, `ShortcutConfirmationPanel`, `ShortcutConfirmationText` |
| **AC-04** | A press the popover has no control for changes nothing and says why | `ShortcutRefusal`, `ShortcutConfirmationText.refused` |
| **AC-05** | A held key acts once; a second finish press finishes only in the same segment, unpaused, within 2 s of the first key-down, with no ⌃⌥⌘P between | `ShortcutPressFilter`, `SessionController.segmentGeneration`, the deferred lapse in `GlobalShortcutController` |
| **AC-06** | The settings section lists both with their combinations and one switch, on by default; off releases both within 1 s; the popover's controls carry the hints | `GlobalShortcutsSettingsModel`, `GlobalShortcutsSectionView`, `ShortcutHints` |
| **AC-07** | A combination macOS will not give is named unavailable with the reason, and never shown available | `ShortcutAvailability`, `SystemHotKeyRegistrar.claim` |
| **AC-08** | No permission, no prompt; FocusBar receives only its two combinations; protected typing *may* withhold them | `SystemHotKeyRegistrar` (`RegisterEventHotKey` only), `KeyPrivacyTests` |
| **AC-09** | Released at quit and never re-claimed during it; claimed only after the launch restore; after a wake a press waits for the catch-up | `GlobalShortcutController.releaseAll`, the claim task in `AppComposition`, `SessionPersistenceCoordinator.awaitWakeSettled` / `beginWakeRealignment` |
| **AC-10** | During a reset a start refuses with "Starting waits for the reset to finish" | `ShortcutRefusal.startWaitsForReset`, the start-latch backstop in `GlobalShortcutController.perform` |
| **AC-11** | A reset turns the shortcuts back on and claims them again without a relaunch | `GlobalShortcutsSettingsModel.reloadFromPreferences`, `LocalDataReset` |
| **AC-12** | The switch works and is kept in a launch whose store could not be opened | the preferences key `global-hotkeys.enabled` (`AppChromePreferences`) |
| **AC-13** | A shortcut that leaves a focus running never raises the notification-permission request | `NotificationManager.observationPlan` (`.shortcut`) |
| **AC-14** | In a launch without the history, a shortcut start carries the popover's notice and stays 4 s | `ShortcutConfirmationText.withHistoryNotice`, `ShortcutConfirmation` |
| **AC-15** | Each shortcut stays on its physical key in any layout; labels follow the Latin layout, else the US letter | `GlobalShortcut.keyCode`, `SystemKeyLabelProvider`, `ShortcutLabels` |

---

## 4. Architecture & key decisions

Five ADRs, each in one line of consequence:

- **ADR-0001:** the combinations are claimed from the system hot-key service (`RegisterEventHotKey`)
  behind a `GlobalShortcutRegistering` port. The service delivers only registered combinations and
  needs no permission. There is no event tap and no key monitor, and `KeyPrivacyTests` fails the
  build-time suite if one appears. The cost: the adapter cannot run in the test host.
- **ADR-0002:** a pure `ShortcutPressInterpreter` turns presses into commands, and derives them from
  `SessionAction.validActions(for:)` — the set the popover's buttons come from. A shortcut cannot
  issue a command the popover does not offer; `ShortcutCommand` has no Stop and no Convert to Break.
- **ADR-0003:** a third `StateChangeOrigin`, `.shortcut`. Every consumer switches over the origin
  exhaustively, so each had to say what a shortcut means: the Engineer's own action (no completion
  sound), but no notification-permission request over another app.
- **ADR-0004:** `GlobalShortcutController` queues presses behind the launch restore and the wake
  realignment, with a 2 s bound on the wake. The realignment now becomes pending inside the wake
  notification's own delivery (`beginWakeRealignment()`), so no press can slip in before it.
- **ADR-0005:** the switch lives in the preferences domain, as the Dock and format choices do
  (`app-chrome-settings` ADR-0001), and is re-applied after Reset local data.

**Boundaries held:**

- `Packages/FocusCore` is untouched: `git diff 0b4b47b 679112b --stat -- Packages` is empty. The
  origin and `segmentGeneration` are on `SessionController`, which commands the engine.
- No store access bypasses `SessionPersistenceCoordinator`. The feature writes nothing to the store
  (its one preference is in the preferences domain); it reads two facts from the coordinator — the
  wake has settled, the history is reachable.

```
 system hot-key service ──▶ SystemHotKeyRegistrar ──▶ ShortcutPressFilter (drops repeats)
   (RegisterEventHotKey,       (GlobalShortcutRegistering)            │
    no event tap)                                                     ▼
                              GlobalShortcutController — one queue, arrival order
                                │ 1 launch: claimed only after the restore
                                │ 2 wake:  coordinator.awaitWakeSettled(), ≤ 2 s
                                │ 3 switch re-checked (off / quitting → nothing)
                                ▼
                              ShortcutPressInterpreter (pure; validActions)
                                │ command                 │ refusal / press again
                                ▼                         ▼
              SessionController.issuingFromShortcut   ShortcutConfirmation ──▶ panel
                (origin .shortcut)                      (2 s / 4 s, replaced, announced)
```

---

## 5. Code — curated key sources

> **Coverage — read this before assuming you're seeing everything.** **1898 embedded lines**,
> counted inside the fenced code blocks below. The patch changes **3379 lines** (+3305 / −74).
> **1600** of them are production code (+1557 / −43), the rest tests. The embedded lines include
> unchanged code around the changes and seven tests, so the figure is not the share of the diff
> shown.
>
> Every new production file under `App/FocusBar/Shortcuts/` is shown in full except
> `ShortcutHints`. The changes beside the frozen engine — `SessionController` — and on the
> persistence path — `SessionPersistenceCoordinator`, `AppLifecycleObserver` — are shown in full.
>
> **Not shown:**
> - `ShortcutHints` and its three call sites (`ControlsView`, `FocusPickerView`, `PopoverView`);
> - the preferences key in `AppChromePreferences` and the re-apply in `LocalDataReset`;
> - the section's place in `SettingsView`;
> - the test doubles, and 24 of the 28 test files (four are excerpted in §5.12).
>
> **The complete diff is archived** at [`../diffs/code.diff`](../diffs/code.diff), mapped in
> [`../15-patch.md`](../15-patch.md).

### 5.1 The two shortcuts and the registrar port

Both files in full. A shortcut is a **key code**, not a character, so a layout switch never changes which key acts (AC-15); only its label follows the layout. The port speaks the feature's terms — claim, release, availability, raw events — and the adapter is the only code that talks to the system service (ADR-0001).

`App/FocusBar/Shortcuts/GlobalShortcut.swift`

```swift
import Foundation

/// FocusBar's two global shortcuts (global-hotkeys spec AC-06). Fixed in v1 — there is no remap UI
/// (spec §3) — so the combinations are constants here rather than a stored preference.
///
/// Each shortcut is a **virtual key code**, not a character. A key code names a physical key
/// position, so switching input source — to AZERTY, Dvorak or a layout with no Latin letters —
/// never changes which key acts (AC-15). What the key is *called* in the settings window and the
/// popover is a separate question answered by `KeyLabelProviding`.
enum GlobalShortcut: CaseIterable, Hashable, Sendable {
    case startPause
    case finish

    /// The modifier keys both shortcuts use. Control-Option-Command was chosen from the spec's
    /// competitive scan: Control-Option and Option-Command are crowded by window managers,
    /// launchers and macOS itself (spec §1).
    struct Modifiers: OptionSet, Hashable, Sendable {
        let rawValue: Int
        static let control = Modifiers(rawValue: 1 << 0)
        static let option = Modifiers(rawValue: 1 << 1)
        static let command = Modifiers(rawValue: 1 << 2)
    }

    /// The key's position on a US (ANSI) keyboard — `kVK_ANSI_P` and `kVK_ANSI_F` in the system's
    /// key-code table. Spelled as literals so this type needs no system framework; the registrar
    /// adapter is the only place that talks to the system.
    var keyCode: UInt32 {
        switch self {
        case .startPause: return 0x23
        case .finish: return 0x03
        }
    }

    var modifiers: Modifiers { [.control, .option, .command] }

    /// The letter on that key on a US keyboard — the label used when the Engineer has no Latin
    /// layout (AC-15), and the one the spec and user guide name.
    var usLetter: String {
        switch self {
        case .startPause: return "P"
        case .finish: return "F"
        }
    }
}
```

`App/FocusBar/Shortcuts/GlobalShortcutRegistering.swift`

```swift
import Foundation

/// Whether FocusBar holds a shortcut's combination (global-hotkeys AC-07, ADR-0001). Only
/// `.available` means FocusBar receives the presses; the other two are the reasons the settings
/// window can name.
enum ShortcutAvailability: Equatable, Sendable {
    case available
    /// The system hot-key service refused the combination — another app holds it exclusively.
    case refusedBySystem
    /// An enabled macOS system shortcut (System Settings › Keyboard › Keyboard Shortcuts) uses the
    /// same combination, so FocusBar does not claim it.
    case clashesWithSystemShortcut
}

/// A raw key event for a held shortcut. What counts as a press — a key-down after a key-up — is
/// decided by `ShortcutPressFilter`, not by the registrar.
enum ShortcutKeyEvent: Equatable, Sendable {
    case down(GlobalShortcut, at: ContinuousClock.Instant)
    case up(GlobalShortcut)

    var shortcut: GlobalShortcut {
        switch self {
        case .down(let shortcut, _), .up(let shortcut): return shortcut
        }
    }
}

/// The port over the system hot-key service (global-hotkeys ADR-0001), in the feature's own terms:
/// claim or release a `GlobalShortcut`, learn its availability, receive its raw key events. The
/// adapter, `SystemHotKeyRegistrar`, does the service-specific work and nothing else; tests drive
/// `RecordingShortcutRegistrar`.
@MainActor
protocol GlobalShortcutRegistering: AnyObject {
    /// Called on the main actor for every key-down and key-up of a HELD shortcut. The service never
    /// delivers any other key, which is what AC-08's privacy promise rests on.
    var onEvent: ((ShortcutKeyEvent) -> Void)? { get set }
    /// Claims the combination. Claiming a held shortcut again is harmless and reports `.available`
    /// unless a system shortcut now clashes with it, in which case it is released.
    func claim(_ shortcut: GlobalShortcut) -> ShortcutAvailability
    /// Releases the combination so it reaches other apps. Releasing one not held is harmless.
    func release(_ shortcut: GlobalShortcut)
}
```

### 5.2 The system adapter — `RegisterEventHotKey`, no event tap

The whole file. It is the only file that uses the hot-key service, and the test host never runs it (it would claim the owner's real combinations), so everything it decides is kept small: a failed registration is never shown available (AC-07), an enabled system shortcut is a clash, and releasing the last combination removes the event handler (review F9). The doc's protected-typing sentence was softened in review (F2): whether the service delivers under secure input is unverified.

`App/FocusBar/Shortcuts/SystemHotKeyRegistrar.swift`

```swift
import Carbon.HIToolbox
import Foundation

/// The `GlobalShortcutRegistering` adapter over the macOS hot-key service (`RegisterEventHotKey`)
/// — global-hotkeys ADR-0001. That service delivers only the registered combinations, needs no
/// permission and works in the App Sandbox (AC-08). Whether it delivers anything while another app
/// has secure keyboard entry on (a password field) is not verified — FocusBar neither relies on it
/// nor tries to get round it; the shortcuts may not work there (manual check in the test plan).
///
/// Its only jobs: translate a `GlobalShortcut` to the service's key code and modifier mask, turn the
/// service's status into a `ShortcutAvailability`, check the enabled system shortcuts for a clash,
/// and forward raw key-down / key-up events. Every rule about what those events mean lives in the
/// pure types the suite tests. Not exercised by the test host (it would claim the owner's real
/// combinations); covered by the real-app checks in the feature's test plan.
@MainActor
final class SystemHotKeyRegistrar: GlobalShortcutRegistering {
    var onEvent: ((ShortcutKeyEvent) -> Void)?

    private var refs: [GlobalShortcut: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?

    /// "FcsB" — tags our hot keys so the handler ignores any other registration in the process.
    private static let signature: OSType = 0x4663_7342

    func claim(_ shortcut: GlobalShortcut) -> ShortcutAvailability {
        if Self.clashesWithEnabledSystemShortcut(shortcut) {
            release(shortcut)
            return .clashesWithSystemShortcut
        }
        if refs[shortcut] != nil { return .available }
        guard installHandlerIfNeeded() else { return .refusedBySystem }
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode, Self.carbonModifiers(shortcut.modifiers),
            EventHotKeyID(signature: Self.signature, id: Self.id(of: shortcut)),
            GetApplicationEventTarget(), 0, &ref
        )
        // Any failure — `eventHotKeyExistsErr` (another app holds it exclusively) or otherwise —
        // means FocusBar does not hold it, so it must never be shown available (AC-07).
        guard status == noErr, let ref else { return .refusedBySystem }
        refs[shortcut] = ref
        return .available
    }

    /// Releasing the last held combination also removes the event handler, so a released adapter
    /// (the quit path, or the user turning the shortcuts off) leaves nothing installed;
    /// `claim(_:)` installs it again when needed.
    func release(_ shortcut: GlobalShortcut) {
        guard let ref = refs.removeValue(forKey: shortcut) else { return }
        UnregisterEventHotKey(ref)
        if refs.isEmpty, let handler {
            RemoveEventHandler(handler)
            self.handler = nil
        }
    }

    // MARK: Events

    private func installHandlerIfNeeded() -> Bool {
        if handler != nil { return true }
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        let status = InstallEventHandler(
            GetApplicationEventTarget(), systemHotKeyEventHandler, specs.count, &specs,
            Unmanaged.passUnretained(self).toOpaque(), &handler
        )
        return status == noErr
    }

    /// Called by the C handler on the main thread (the application event target dispatches there).
    fileprivate func deliver(id: UInt32, pressed: Bool) {
        guard let shortcut = GlobalShortcut.allCases.first(where: { Self.id(of: $0) == id }) else { return }
        onEvent?(pressed ? .down(shortcut, at: .now) : .up(shortcut))
    }

    fileprivate static func isOurs(signature candidate: OSType) -> Bool { candidate == signature }

    // MARK: Translation

    private static func id(of shortcut: GlobalShortcut) -> UInt32 {
        switch shortcut {
        case .startPause: return 1
        case .finish: return 2
        }
    }

    private static func carbonModifiers(_ modifiers: GlobalShortcut.Modifiers) -> UInt32 {
        var mask = 0
        if modifiers.contains(.control) { mask |= controlKey }
        if modifiers.contains(.option) { mask |= optionKey }
        if modifiers.contains(.command) { mask |= cmdKey }
        return UInt32(mask)
    }

    /// Whether an ENABLED macOS system shortcut uses the same key and modifiers. Disabled entries
    /// are ignored: they reach nobody, so FocusBar may take the combination.
    private static func clashesWithEnabledSystemShortcut(_ shortcut: GlobalShortcut) -> Bool {
        var unmanaged: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&unmanaged) == noErr, let array = unmanaged?.takeRetainedValue() else {
            return false
        }
        let relevant = UInt32(controlKey | optionKey | cmdKey | shiftKey)
        let wanted = carbonModifiers(shortcut.modifiers)
        for case let entry as [String: Any] in array as NSArray {
            guard (entry[kHISymbolicHotKeyEnabled as String] as? Bool) == true,
                  let code = (entry[kHISymbolicHotKeyCode as String] as? NSNumber)?.uint32Value,
                  let mods = (entry[kHISymbolicHotKeyModifiers as String] as? NSNumber)?.uint32Value
            else { continue }
            if code == shortcut.keyCode, mods & relevant == wanted { return true }
        }
        return false
    }
}

/// The C callback the hot-key service calls. Reads the hot key's id and hands it to the registrar.
private func systemHotKeyEventHandler(
    _: EventHandlerCallRef?, event: EventRef?, userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else { return OSStatus(eventNotHandledErr) }
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
        MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
    )
    guard status == noErr else { return status }
    let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
    // Plain integers cross into the main-actor closure: a raw pointer and the Carbon struct are not
    // `Sendable`. The application event target calls this on the main thread, which is what
    // `assumeIsolated` asserts.
    let registrarAddress = UInt(bitPattern: userData)
    let (signature, id) = (hotKeyID.signature, hotKeyID.id)
    return MainActor.assumeIsolated {
        guard SystemHotKeyRegistrar.isOurs(signature: signature),
              let pointer = UnsafeMutableRawPointer(bitPattern: registrarAddress)
        else { return OSStatus(eventNotHandledErr) }
        Unmanaged<SystemHotKeyRegistrar>.fromOpaque(pointer).takeUnretainedValue()
            .deliver(id: id, pressed: pressed)
        return noErr
    }
}
```

### 5.3 What counts as a press

The whole file: a key-down while the same key is already down is a repeat and is dropped, so a held key acts once (AC-04).

`App/FocusBar/Shortcuts/ShortcutPressFilter.swift`

```swift
import Foundation

/// One press of a global shortcut: its key going down after it was last up, and when that happened.
/// The time is the key-down's, not the moment FocusBar handles the press — finish's two-second
/// window is measured between the Engineer's presses (spec AC-05, ADR-0004), however long a press
/// waits in the queue.
struct ShortcutPress: Equatable, Sendable {
    let shortcut: GlobalShortcut
    let at: ContinuousClock.Instant
}

/// Turns the raw key-down / key-up events the registrar forwards into presses (SAD §8, "What counts
/// as a press").
///
/// A key-down while that shortcut is already down is a repeat and is dropped: holding a combination
/// acts once and shows nothing more (AC-05). Whether the system's hot-key service sends repeats at
/// all is not something the app relies on — the rule holds either way. The rule lives here, in a
/// value type the suite tests, rather than in the system adapter, which only the running app
/// exercises (ADR-0001).
///
/// A new press is the letter key going down again; the modifiers do not have to be released in
/// between, because the service reports a key-up when the letter is released.
struct ShortcutPressFilter {
    private var held: Set<GlobalShortcut> = []

    /// The press this key-down makes, or `nil` for a repeat.
    mutating func keyDown(_ shortcut: GlobalShortcut, at time: ContinuousClock.Instant) -> ShortcutPress? {
        guard held.insert(shortcut).inserted else { return nil }
        return ShortcutPress(shortcut: shortcut, at: time)
    }

    mutating func keyUp(_ shortcut: GlobalShortcut) {
        held.remove(shortcut)
    }

    /// Forgets every held key. Called when the combinations are released (switch off, quit): a
    /// key-up that arrives after the release would never be delivered, and a stale "held" entry
    /// would swallow the first press after the combinations are taken again.
    mutating func releaseAll() {
        held.removeAll()
    }
}
```

### 5.4 The pure interpreter — only the popover's own actions (ADR-0002)

The whole file. It has no clock and no actor: the press carries its key-down time, state changes arrive through `observe(_:)` and time through `expire(at:)`, so every rule of AC-02, AC-04 and AC-05 is a table test. Start/pause is derived from `SessionAction.validActions(for:)`, the same set the popover's buttons are built from, so a shortcut can never do what the popover could not.

`App/FocusBar/Shortcuts/ShortcutPressInterpreter.swift`

```swift
import FocusCore

/// What a global-shortcut press can make FocusBar do. Deliberately has no Stop and no Convert to
/// Break: a shortcut only ever does what the popover's matching control does (global-hotkeys AC-04,
/// ADR-0002), and those two are not behind either shortcut.
enum ShortcutCommand: Equatable, Sendable {
    /// Start a focus of the stored focus length — the popover start form's button for it.
    case startStoredLength
    case pause
    case resume
    case startNext
    case endEarly
    case finishOvertime

    /// The popover action this command is. The interpreter derives every command FROM
    /// `SessionAction.validActions(for:)`, so a command the popover does not offer in the current
    /// state cannot be produced at all.
    var sessionAction: SessionAction {
        switch self {
        case .startStoredLength: return .start
        case .pause: return .pause
        case .resume: return .resume
        case .startNext: return .startNext
        case .endEarly: return .endEarly
        case .finishOvertime: return .finishOvertime
        }
    }

    fileprivate init?(_ action: SessionAction) {
        switch action {
        case .start: self = .startStoredLength
        case .pause: self = .pause
        case .resume: self = .resume
        case .startNext: self = .startNext
        case .endEarly: self = .endEarly
        case .finishOvertime: self = .finishOvertime
        case .stop, .convertToBreak: return nil
        }
    }
}

/// Why a press changed nothing (global-hotkeys AC-04, AC-10). The confirmation turns each into
/// plain language; the interpreter only names the reason.
enum ShortcutRefusal: Equatable, Sendable {
    /// Start/pause during overtime: overtime is ended with Finish or Convert to Break.
    case overtimeEndsWithFinishOrConvert
    /// Finish while idle or resting between segments.
    case noFocusToFinish
    /// Finish on a paused focus: it is resumed before it is finished.
    case resumeBeforeFinishing
    /// Finish on a break, running or paused: a break is paused, resumed or stopped, never finished.
    case breakIsNotFinished
    /// A start while a reset of local data holds the start latch (`app-chrome-settings` AC-12).
    case startWaitsForReset
}

/// The interpreter's answer to one press.
enum ShortcutOutcome: Equatable, Sendable {
    /// Issue `command`. `showsHistoryNotice` is true when the history is unavailable this launch
    /// and the command leaves a focus running (AC-14).
    case perform(ShortcutCommand, showsHistoryNotice: Bool)
    /// The first finish press: nothing changes; a second press within the window issues `command`.
    case armFinish(ShortcutCommand)
    case refuse(ShortcutRefusal)
}

/// The timer facts a press is interpreted against, read from `SessionController` and the
/// persistence coordinator at the moment the press is handled.
struct ShortcutTimerFacts: Equatable, Sendable {
    var state: TimerState
    /// `SessionController.segmentGeneration` — tells two segments of the same case apart.
    var segmentGeneration: Int
    /// A reset of local data holds `SessionController`'s start latch.
    var isStartLatchHeld: Bool
    /// The stored history could not be opened this launch, so nothing recorded will be kept.
    var isHistoryUnavailable: Bool
}

/// A first finish press waiting for its second (global-hotkeys AC-02, AC-05).
struct PendingFinish: Equatable, Sendable {
    let armedAt: ContinuousClock.Instant
    /// `.endEarly` for a running focus, `.finishOvertime` for overtime — which also records the
    /// state case the request was armed in.
    let command: ShortcutCommand
    let segmentGeneration: Int
}

/// Turns a press plus the timer facts into an outcome (global-hotkeys ADR-0002). A value type with
/// no clock and no actor: the press carries its own key-down time, and the caller feeds it state
/// changes through `observe(_:)` and the passing of time through `expire(at:)`, so every rule of
/// AC-04 and AC-05 is a plain table test.
struct ShortcutPressInterpreter {
    /// How long after the first press's key-down a second may still finish — inclusive.
    static let finishWindow: Duration = .seconds(2)

    private(set) var pendingFinish: PendingFinish?

    mutating func interpret(_ press: ShortcutPress, facts: ShortcutTimerFacts) -> ShortcutOutcome {
        switch press.shortcut {
        case .startPause:
            // Any start/pause press, accepted or refused, lapses a pending finish (AC-05).
            pendingFinish = nil
            return startPause(facts)
        case .finish:
            if let pending = pendingFinish {
                pendingFinish = nil
                if isStillCompletable(pending, at: press.at, facts: facts) {
                    return .perform(pending.command, showsHistoryNotice: false)
                }
                // Lapsed: the press is handled afresh in whatever state the timer is now in.
            }
            return firstFinishPress(press, facts)
        }
    }

    /// Feeds a state change seen between presses. Returns true when it lapsed the pending request,
    /// so the caller can dismiss the "press again" confirmation at once. A pause lapses it even if
    /// a resume follows before the next press, because the caller observes the paused state here.
    mutating func observe(_ facts: ShortcutTimerFacts) -> Bool {
        guard let pending = pendingFinish, !isSameSegment(pending, facts) else { return false }
        pendingFinish = nil
        return true
    }

    /// Lapses the pending request once the window has passed. Returns true only on the call that
    /// lapsed it.
    mutating func expire(at now: ContinuousClock.Instant) -> Bool {
        guard let pending = pendingFinish, now - pending.armedAt > Self.finishWindow else { return false }
        pendingFinish = nil
        return true
    }

    /// Drops the pending request outright — the shortcuts were turned off. Returns true when there
    /// was one.
    mutating func lapse() -> Bool {
        guard pendingFinish != nil else { return false }
        pendingFinish = nil
        return true
    }

    // MARK: Private

    private func startPause(_ facts: ShortcutTimerFacts) -> ShortcutOutcome {
        let offered = SessionAction.validActions(for: facts.state)
        guard let action = ([.start, .pause, .resume, .startNext] as [SessionAction]).first(where: offered.contains),
              let command = ShortcutCommand(action) else {
            // Overtime is the only state offering none of the four (`validActions(for:)`).
            return .refuse(.overtimeEndsWithFinishOrConvert)
        }
        if facts.isStartLatchHeld, command == .startStoredLength || command == .startNext {
            return .refuse(.startWaitsForReset)
        }
        return .perform(command, showsHistoryNotice: facts.isHistoryUnavailable && leavesAFocusRunning(command, facts.state))
    }

    private mutating func firstFinishPress(_ press: ShortcutPress, _ facts: ShortcutTimerFacts) -> ShortcutOutcome {
        let offered = SessionAction.validActions(for: facts.state)
        guard let action = ([.endEarly, .finishOvertime] as [SessionAction]).first(where: offered.contains),
              let command = ShortcutCommand(action) else {
            return .refuse(finishRefusal(for: facts.state))
        }
        pendingFinish = PendingFinish(armedAt: press.at, command: command, segmentGeneration: facts.segmentGeneration)
        return .armFinish(command)
    }

    private func isStillCompletable(_ pending: PendingFinish, at instant: ContinuousClock.Instant,
                                    facts: ShortcutTimerFacts) -> Bool {
        instant - pending.armedAt <= Self.finishWindow && isSameSegment(pending, facts)
    }

    /// Same state case (a running focus, or overtime) and same segment. The roll into overtime
    /// changes the case; a pause changes it too; a new segment of the same case changes the
    /// generation.
    private func isSameSegment(_ pending: PendingFinish, _ facts: ShortcutTimerFacts) -> Bool {
        guard facts.segmentGeneration == pending.segmentGeneration else { return false }
        switch (pending.command, facts.state) {
        case (.endEarly, .focus), (.finishOvertime, .overtime): return true
        default: return false
        }
    }

    private func leavesAFocusRunning(_ command: ShortcutCommand, _ state: TimerState) -> Bool {
        switch (command, state) {
        case (.startStoredLength, _): return true
        case (.startNext, .awaitingNext(let next)): return next == .focus
        case (.resume, .paused(let paused)): return paused.segment == .focus
        default: return false
        }
    }

    private func finishRefusal(for state: TimerState) -> ShortcutRefusal {
        switch state {
        case .paused(let paused) where paused.segment == .focus: return .resumeBeforeFinishing
        case .paused, .breakRunning: return .breakIsNotFinished
        // `.focus`/`.overtime` never reach here — both offer a finish — but are listed so the
        // switch stays exhaustive over the engine's states.
        case .idle, .awaitingNext, .focus, .overtime: return .noFocusToFinish
        }
    }
}
```

### 5.5 The controller — queue, wake race, pending finish, quit latch

The whole file. Four review findings shaped it: the quit latch `isTerminating` (F1), the queued finish key-downs that hold the window's lapse open for a press already received (F5), the switch checked again after the wake wait (N1), and `isFinishPending` for the test that pins F5's deferred lapse.

`App/FocusBar/Shortcuts/GlobalShortcutController.swift`

```swift
import FocusCore
import Foundation
import Observation

/// Owns the global shortcuts at run time (global-hotkeys SAD §5): the registrar, the press filter
/// and interpreter, the press queue, the confirmation, and what the settings window shows as each
/// shortcut's availability.
///
/// A press goes: raw key-down → `ShortcutPressFilter` (repeats dropped) → the queue, in arrival
/// order → wait for any wake realignment, at most `wakeSettleTimeout` (ADR-0004) →
/// `ShortcutPressInterpreter` against the timer facts of that moment (ADR-0002) → a popover action
/// issued through `SessionController.issuingFromShortcut(_:)` (ADR-0003) → a confirmation.
@MainActor
@Observable
final class GlobalShortcutController {
    /// How long a press waits for a wake realignment before it is refused (ADR-0004, AC-09).
    static let wakeSettleTimeout: Duration = .seconds(2)

    @ObservationIgnored private let session: SessionController
    @ObservationIgnored private let persistence: SessionPersistenceCoordinator
    @ObservationIgnored private let registrar: any GlobalShortcutRegistering
    @ObservationIgnored private weak var sides: PopoverSideModel?
    @ObservationIgnored private let confirmation: ShortcutConfirmation
    @ObservationIgnored private let scheduler: any DelayScheduling
    @ObservationIgnored private let wakeSettleTimeout: Duration

    @ObservationIgnored private var filter = ShortcutPressFilter()
    @ObservationIgnored private var interpreter = ShortcutPressInterpreter()
    @ObservationIgnored private var queueTail: Task<Void, Never>?
    @ObservationIgnored private var pendingExpiry: ScheduledDelay?
    /// Identifies the current observation of the armed request; an older one that fires after a
    /// newer arm simply stops, so a re-armed request is never watched twice.
    @ObservationIgnored private var observationToken = 0
    /// Key-down times of finish presses received but not yet interpreted, in arrival order. The
    /// window's lapse waits for any of them inside the window: the key-down time decides a press,
    /// not when its turn in the queue comes (ADR-0004, review F5).
    @ObservationIgnored private var queuedFinishKeyDowns: [ContinuousClock.Instant] = []
    /// The window's lapse fired while such a press was queued; applied once it has been handled.
    @ObservationIgnored private var isLapseDeferred = false

    /// Whether the shortcuts are on in this run — set by `setEnabled(_:)`.
    private(set) var isEnabled = false
    /// Set for good by `releaseAll()`: the app is quitting, and nothing may claim again — not the
    /// launch claim still waiting on the restore `terminate` also waits on, nor a reset finishing
    /// during the quit (global-hotkeys review F1).
    @ObservationIgnored private var isTerminating = false
    /// The outcome of the last claim per shortcut, kept only while on.
    private var availabilities: [GlobalShortcut: ShortcutAvailability] = [:]

    init(
        session: SessionController, persistence: SessionPersistenceCoordinator,
        registrar: any GlobalShortcutRegistering, sides: PopoverSideModel?,
        confirmation: ShortcutConfirmation, scheduler: any DelayScheduling,
        wakeSettleTimeout: Duration = GlobalShortcutController.wakeSettleTimeout
    ) {
        self.session = session
        self.persistence = persistence
        self.registrar = registrar
        self.sides = sides
        self.confirmation = confirmation
        self.scheduler = scheduler
        self.wakeSettleTimeout = wakeSettleTimeout
        registrar.onEvent = { [weak self] event in self?.receive(event) }
    }

    // MARK: On, off, availability

    /// `nil` while the shortcuts are off; otherwise the outcome of the last claim. Only
    /// `.available` means FocusBar holds the combination (AC-07): the value comes straight from
    /// the registrar's answer to the claim, never assumed.
    func availability(of shortcut: GlobalShortcut) -> ShortcutAvailability? {
        isEnabled ? availabilities[shortcut] : nil
    }

    /// Whether `shortcut` is on and held — what the popover's hints show the combination for (AC-06).
    func isActive(_ shortcut: GlobalShortcut) -> Bool { availability(of: shortcut) == .available }

    /// Whether a first finish press is waiting for its second. Tests read it; the app shows the
    /// same fact through the "press again" confirmation.
    var isFinishPending: Bool { interpreter.pendingFinish != nil }

    /// On: claims both combinations — again each time, so turning on retries one that was refused
    /// (AC-07) — except after `releaseAll()`, when it stays off. Off: releases both, forgets any key
    /// held down and lapses a pending finish request.
    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled && !isTerminating
        if isEnabled {
            var claimed: [GlobalShortcut: ShortcutAvailability] = [:]
            for shortcut in GlobalShortcut.allCases { claimed[shortcut] = registrar.claim(shortcut) }
            availabilities = claimed
        } else {
            releaseHeld()
        }
    }

    /// The quit path (AC-09): releases both and refuses every later claim, so neither combination
    /// is held for the rest of the quit, whatever finishes during it.
    func releaseAll() {
        isTerminating = true
        isEnabled = false
        releaseHeld()
    }

    private func releaseHeld() {
        for shortcut in GlobalShortcut.allCases { registrar.release(shortcut) }
        availabilities = [:]
        filter.releaseAll()
        if interpreter.lapse() { lapsePendingFinish() }
    }

    // MARK: Presses

    /// Waits until every press received so far has been handled. Tests use it; nothing in the app
    /// needs to.
    func awaitPressesHandled() async {
        while let tail = queueTail {
            await tail.value
            if queueTail == tail { return }
        }
    }

    private func receive(_ event: ShortcutKeyEvent) {
        switch event {
        case .down(let shortcut, let instant):
            // A press delivered after the switch went off (the release races the service) is ignored.
            guard isEnabled, let press = filter.keyDown(shortcut, at: instant) else { return }
            if press.shortcut == .finish { queuedFinishKeyDowns.append(press.at) }
            let previous = queueTail
            queueTail = Task { @MainActor [weak self] in
                await previous?.value
                await self?.handle(press)
            }
        case .up(let shortcut):
            filter.keyUp(shortcut)
        }
    }

    private func handle(_ press: ShortcutPress) async {
        let settled = await wakeSettles()
        // From here on the press is handled synchronously, so it no longer holds the lapse back.
        if press.shortcut == .finish, !queuedFinishKeyDowns.isEmpty { queuedFinishKeyDowns.removeFirst() }
        // Checked again here, after the wait: `receive` checked the switch when the key went down,
        // but turning it off, or the quit's `releaseAll()`, may have come while this press waited
        // for a realignment (review round 2, N1). After the line above, so the queued key-downs
        // stay in step with the queue.
        guard isEnabled else { return }
        defer { applyDeferredLapse() }
        guard settled else {
            confirmation.show(ShortcutConfirmationText.catchingUpAfterSleep)
            return
        }
        let wasPending = interpreter.pendingFinish != nil
        let outcome = interpreter.interpret(press, facts: facts())
        if wasPending, interpreter.pendingFinish == nil { pendingExpiry?.cancel() }
        switch outcome {
        case .perform(let command, let showsHistoryNotice):
            perform(command, showsHistoryNotice: showsHistoryNotice)
        case .armFinish(let command):
            confirmation.showPressAgain(ShortcutConfirmationText.pressAgain(command))
            watchPendingFinish(armedAt: press.at)
        case .refuse(let reason):
            confirmation.show(ShortcutConfirmationText.refused(reason))
        }
    }

    private func facts() -> ShortcutTimerFacts {
        ShortcutTimerFacts(
            state: session.state, segmentGeneration: session.segmentGeneration,
            isStartLatchHeld: session.isStartLatched, isHistoryUnavailable: !persistence.canReachStoredData
        )
    }

    private func perform(_ command: ShortcutCommand, showsHistoryNotice: Bool) {
        let generationBefore = session.segmentGeneration
        session.issuingFromShortcut {
            switch command {
            case .startStoredLength:
                // The popover's "Start (N m)" button uses the stored focus length; production
                // seeds it before shortcuts are claimed, so the fallback mirrors
                // `SessionController.start`'s own un-seeded default rather than a real path.
                let duration = session.lastAppliedSettings?.focusDuration ?? RhythmPreset.deepWork.focusDuration
                session.start(focusDuration: duration, title: sides?.draftTitle)
                // As `PopoverView.focusPicker`: the form empties only after a start that left idle.
                if case .idle = session.state { return }
                sides?.discardTimerDraft()
            case .pause, .resume, .startNext, .endEarly, .finishOvertime:
                session.perform(command.sessionAction)
            }
        }
        if command == .startStoredLength || command == .startNext, session.segmentGeneration == generationBefore {
            // A start that began no segment was refused by the start latch. The interpreter already
            // refuses while the latch is held, so this is a backstop for a refusal it could not
            // see — say why, as AC-10 asks, rather than confirm a start that did not happen.
            confirmation.show(ShortcutConfirmationText.refused(.startWaitsForReset))
            return
        }
        let text = ShortcutConfirmationText.performed(command, newState: session.state)
        confirmation.show(showsHistoryNotice ? ShortcutConfirmationText.withHistoryNotice(text) : text,
                          carriesHistoryNotice: showsHistoryNotice)
    }

    // MARK: Wake

    /// Races the coordinator's `awaitWakeSettled()` against `wakeSettleTimeout`. Unstructured
    /// tasks, because awaiting a task's value cannot be cancelled: a task group would wait for the
    /// realignment anyway before returning.
    private func wakeSettles() async -> Bool {
        let race = WakeRace()
        let persistence = self.persistence
        let timeout = wakeSettleTimeout
        return await withCheckedContinuation { continuation in
            race.continuation = continuation
            Task { @MainActor in
                await persistence.awaitWakeSettled()
                race.finish(true)
            }
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                race.finish(false)
            }
        }
    }

    // MARK: Pending finish

    /// Watches the armed request so its "press again" text goes the moment it lapses (AC-05):
    /// at the end of the window — or, if a finish press that went down inside it is still queued,
    /// once that press has been handled — and on any state change that ends it (a pause, the roll
    /// into overtime, a new segment), seen through observation tracking.
    private func watchPendingFinish(armedAt: ContinuousClock.Instant) {
        pendingExpiry?.cancel()
        isLapseDeferred = false
        let remaining = ShortcutPressInterpreter.finishWindow - (ContinuousClock.now - armedAt)
        pendingExpiry = scheduler.schedule(after: max(remaining, .zero) + .milliseconds(1)) { [weak self] in
            guard let self else { return }
            if hasQueuedFinishPressInWindow(of: armedAt) {
                isLapseDeferred = true
                return
            }
            expirePendingFinish(armedAt: armedAt)
        }
        observationToken += 1
        observeSegment(token: observationToken)
    }

    private func hasQueuedFinishPressInWindow(of armedAt: ContinuousClock.Instant) -> Bool {
        queuedFinishKeyDowns.contains { $0 - armedAt <= ShortcutPressInterpreter.finishWindow }
    }

    private func expirePendingFinish(armedAt: ContinuousClock.Instant) {
        if interpreter.expire(at: armedAt.advanced(by: ShortcutPressInterpreter.finishWindow + .milliseconds(1))) {
            lapsePendingFinish()
        }
    }

    /// After a press is handled: a lapse the window deferred for it applies now, unless another
    /// queued press inside the window still holds it. A press that finished or re-armed left
    /// nothing to lapse; one refused while the wake was catching up leaves the request, which
    /// lapses here.
    private func applyDeferredLapse() {
        guard isLapseDeferred, let pending = interpreter.pendingFinish,
              !hasQueuedFinishPressInWindow(of: pending.armedAt) else { return }
        isLapseDeferred = false
        expirePendingFinish(armedAt: pending.armedAt)
    }

    private func observeSegment(token: Int) {
        guard token == observationToken, interpreter.pendingFinish != nil else { return }
        withObservationTracking {
            _ = session.state
            _ = session.segmentGeneration
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, token == observationToken else { return }
                if interpreter.observe(facts()) {
                    lapsePendingFinish()
                } else {
                    observeSegment(token: token)
                }
            }
        }
    }

    private func lapsePendingFinish() {
        isLapseDeferred = false
        pendingExpiry?.cancel()
        pendingExpiry = nil
        confirmation.requestLapsed()
    }
}

/// Resumes its continuation once, with whichever result arrives first.
@MainActor
private final class WakeRace {
    var continuation: CheckedContinuation<Bool, Never>?
    func finish(_ settled: Bool) {
        continuation?.resume(returning: settled)
        continuation = nil
    }
}
```

### 5.6 Beside the frozen engine — `SessionController`

The whole diff. `FocusCore` is untouched; these are the app-side commander's changes: the third state-change origin (ADR-0003), `issuingFromShortcut(_:)`, and `segmentGeneration`, which lets the interpreter tell two segments of the same case apart (ADR-0002). Its doc names the `reconcile` exception the review asked for (F10).

`App/FocusBar/Session/SessionController.swift`

```diff
--- a/App/FocusBar/Session/SessionController.swift
+++ b/App/FocusBar/Session/SessionController.swift
@@ -36,13 +36,49 @@ final class SessionController {
     /// see `SessionPersistenceCoordinator.owedWriteGeneration` / `userCommandGeneration`
     /// (review 2026-08-06 round 10, F112).
     ///
-    /// Only these two cases exist: a controlled `reconcile` is filtered out earlier by the
-    /// coordinator's `isApplyingControlledReconcile` flag, so it never reaches an origin check.
+    /// A controlled `reconcile` has no case here: it is filtered out earlier by the coordinator's
+    /// `isApplyingControlledReconcile` flag, so it never reaches an origin check. Every consumer
+    /// switches over this enum exhaustively rather than comparing with `==`, so adding a case is a
+    /// compile error at each place that must decide what it means (global-hotkeys ADR-0003).
     enum StateChangeOrigin {
-        /// An Engineer-issued command — every `SessionController` method except `tick()`.
+        /// An Engineer-issued command from the popover or a notification action — every
+        /// `SessionController` method except `tick()`, called outside `issuingFromShortcut(_:)`.
         case command
         /// The tick loop firing. Advances state truthfully, but nobody asked it to.
         case timer
+        /// An Engineer-issued command from a global-shortcut press — the same methods as
+        /// `.command`, called inside `issuingFromShortcut(_:)`. Still the Engineer acting (the
+        /// coordinator counts it for the restore arbitration), but it must not raise the
+        /// notification-permission request (global-hotkeys AC-13).
+        case shortcut
+    }
+
+    /// Names the segment the timer is in: moves once whenever a new segment begins (or the current
+    /// one ends), on every path — a command, a tick, a `reconcile` — and never on a command or a
+    /// tick within a segment (a tick counting down, a pause, a resume, a focus rolling into
+    /// overtime). The one exception is `reconcile` (launch restore, wake): it always moves it, even
+    /// when it lands back in the segment it left, because it cannot tell that apart from a new
+    /// segment of the same case — so a pending finish lapses across a wake. A global-shortcut
+    /// "press again to finish" request records it when armed and lapses when it moves
+    /// (global-hotkeys ADR-0002, AC-05), so a second press can never finish a segment the first
+    /// press did not see. Observable — not `@ObservationIgnored` — because the shortcut controller
+    /// watches it through observation tracking to dismiss a lapsed request at once.
+    private(set) var segmentGeneration = 0
+
+    /// The origin a command's `refresh()` reports when it does not name one. `.command` except for
+    /// the synchronous extent of `issuingFromShortcut(_:)`. `@ObservationIgnored`: no view reads it.
+    @ObservationIgnored private var commandOrigin: StateChangeOrigin = .command
+
+    /// Runs `body` — one or more ordinary commands — with their state changes reported as
+    /// `.shortcut`. Scoped rather than a per-method parameter so no command method needs a second
+    /// signature, and restored by `defer` so a command that is refused (and emits nothing) cannot
+    /// leak the origin into the next popover command.
+    @discardableResult
+    func issuingFromShortcut<T>(_ body: () -> T) -> T {
+        let previous = commandOrigin
+        commandOrigin = .shortcut
+        defer { commandOrigin = previous }
+        return body()
     }
 
     /// The persistence observation seam (session-persistence, T6): called after every `refresh()`
@@ -528,7 +564,11 @@ final class SessionController {
     /// entry point (AC-09: the engine is the authority; the app never recomputes or overrides).
     @discardableResult func reconcile(_ snapshot: Snapshot) -> FocusSession? {
         let emitted = engine.reconcile(snapshot)
-        refresh(emitting: emitted)
+        // Always a new segment: a wake that crossed whole segments while asleep can land on the
+        // very case it left (`.focus → … → .focus`), so the case alone cannot prove continuity.
+        // Over-counting only lapses a pending finish request; under-counting could finish the
+        // wrong segment (global-hotkeys AC-05).
+        refresh(emitting: emitted, beginsNewSegment: true)
         return emitted
     }
 
@@ -591,9 +631,11 @@ final class SessionController {
     }
 
     private func refresh(
-        emitting session: FocusSession? = nil, origin: StateChangeOrigin = .command,
-        consultsAutoStart: Bool = false
+        emitting session: FocusSession? = nil, origin explicitOrigin: StateChangeOrigin? = nil,
+        consultsAutoStart: Bool = false, beginsNewSegment: Bool = false
     ) {
+        // Only `tick()` names an origin; every command takes the scoped one (see `commandOrigin`).
+        let origin = explicitOrigin ?? commandOrigin
         let wasActive = hasActiveSegment
         let priorCase = segmentCase(of: state)
         // Captured BEFORE any reset below — this is "was the segment that's completing (if any) a
@@ -633,7 +675,12 @@ final class SessionController {
         // `isOneShotOverrideSegment` immediately AFTER calling this, so its own override is not wiped
         // out by this reset.
         let newCase = segmentCase(of: state)
-        if priorCase != newCase, !isContinuationOfSameSegment(priorCase, newCase) {
+        let isCaseBoundary = priorCase != newCase && !isContinuationOfSameSegment(priorCase, newCase)
+        // The case boundary suffices for commands and ticks: each crosses at most one boundary
+        // per call, so every new segment they begin changes the case. Only `reconcile` can land
+        // on the case it left, and it says so through `beginsNewSegment`.
+        if beginsNewSegment || isCaseBoundary { segmentGeneration += 1 }
+        if isCaseBoundary {
             rhythmAtSegmentStart = lastAppliedSettings
             isOneShotOverrideSegment = false
             // Default: a genuine new focus boundary reached WITHOUT going through
```

### 5.7 The coordinator and the wake — pending from the notification on

Both diffs in full. `SessionPersistenceCoordinator` is the only path to the store and keeps it: the change is `awaitWakeSettled()` (ADR-0004) and the synchronous `beginWakeRealignment()`. `AppLifecycleObserver` now begins the realignment inside the notification's own delivery — `queue: nil`, no `Task` hop — so no press can be handled between the wake and the realignment being pending (review F4). A post from another thread falls back to the main queue instead of trapping (review round 2).

`App/FocusBar/Session/SessionPersistenceCoordinator.swift`

```diff
--- a/App/FocusBar/Session/SessionPersistenceCoordinator.swift
+++ b/App/FocusBar/Session/SessionPersistenceCoordinator.swift
@@ -399,8 +399,9 @@ final class SessionPersistenceCoordinator {
     /// `TransitionFanOutTracking` — see `fannedOutWriteGeneration`.
     var hasTransitionAwaitingFanOut: Bool { fannedOutWriteGeneration != owedWriteGeneration }
 
-    /// Bumped on the subset of the above that the ENGINEER caused — `StateChangeOrigin.command`,
-    /// i.e. everything except the tick loop.
+    /// Bumped on the subset of the above that the ENGINEER caused — `StateChangeOrigin.command` or
+    /// `.shortcut` (a global-shortcut press, global-hotkeys ADR-0003), i.e. everything except the
+    /// tick loop.
     ///
     /// **`restore()`'s counter.** Its question is different: "did the Engineer act during my read?"
     /// — used to tell "nothing has happened yet" from "the Engineer already acted", so a session
@@ -1026,7 +1027,13 @@ final class SessionPersistenceCoordinator {
             // ...but only a COMMAND is the Engineer acting. A case-crossing tick owes a write while
             // being nobody's action, and `restore()` must not read it as "the Engineer already
             // acted" (round 10, F112). See both counters' docs for the two questions they answer.
-            if origin == .command { self.userCommandGeneration += 1 }
+            // An exhaustive switch, not `== .command`: a shortcut press is the Engineer acting too
+            // (global-hotkeys ADR-0003), and the next origin added must be decided here, not
+            // silently left out of the restore arbitration.
+            switch origin {
+            case .command, .shortcut: self.userCommandGeneration += 1
+            case .timer: break
+            }
 
             // Writes are chained rather than fired independently, so they land in the order the
             // transitions happened and so `flushBeforeExit()` has a single handle to await
@@ -1197,7 +1204,7 @@ final class SessionPersistenceCoordinator {
             // The status item and popover are live while the read above was in flight, so the
             // Engineer may have started a focus in that window; applying the stored snapshot now
             // would clobber it. `userCommandGeneration > 0` is the sole signal (review F16, round 5
-            // F54) — ticks never bump it (`origin == .timer` is excluded, round 10 F112), and a
+            // F54) — ticks never bump it (`.timer` is the one origin the bump's switch excludes, round 10 F112), and a
             // racing wake can't either: `performWakeRealignment` refuses to run until
             // `hasCompletedRestore` is true, which this call has not yet set (its OWN guard, round
             // 11 F128 — see that guard's doc; not this function's `hasCompletedRestore` guard above,
@@ -1398,9 +1405,20 @@ final class SessionPersistenceCoordinator {
     /// it after a failed removal and drops it after a successful one, when the engine is idle and
     /// there is nothing left to realign.
     func realignAfterWake() async {
+        await beginWakeRealignment()?.value
+    }
+
+    /// The synchronous half of `realignAfterWake()`: defers the realignment or chains it onto
+    /// `pendingWake` before returning, and returns the chained task (`nil` when deferred).
+    /// `AppLifecycleObserver` calls this straight from the wake notification, with no `Task` hop
+    /// first, so the realignment is pending — and `awaitWakeSettled()` waits for it — from the
+    /// moment the notification is delivered. With the hop, a shortcut press handled in between
+    /// found nothing pending and acted on the pre-sleep state (global-hotkeys review F4).
+    @discardableResult
+    func beginWakeRealignment() -> Task<Void, Never>? {
         if localDataResetHold != .none {
             isLocalDataResetWakeDeferred = true
-            return
+            return nil
         }
         let previous = pendingWake
         let task = Task { @MainActor [weak self] in
@@ -1408,7 +1426,20 @@ final class SessionPersistenceCoordinator {
             await self?.performWakeRealignment()
         }
         pendingWake = task
-        await task.value
+        return task
+    }
+
+    /// Returns once no wake realignment is in flight (global-hotkeys ADR-0004, AC-09): a shortcut
+    /// press waits on this so it acts on the state the timer is in after catching up with sleep,
+    /// never on the pre-sleep one. Returns at once when nothing is pending — including when a reset
+    /// deferred the realignment (`realignAfterWake()` then sets no `pendingWake`; the reset holds
+    /// the start latch and no session runs, so there is nothing for a press to race). Loops so a
+    /// wake chained while it waited is awaited too. Waits indefinitely — the caller bounds it.
+    func awaitWakeSettled() async {
+        while let tail = pendingWake {
+            await tail.value
+            if pendingWake == tail { return }
+        }
     }
 
     private func performWakeRealignment() async {
```

`App/FocusBar/System/AppLifecycleObserver.swift`

```diff
--- a/App/FocusBar/System/AppLifecycleObserver.swift
+++ b/App/FocusBar/System/AppLifecycleObserver.swift
@@ -25,10 +25,24 @@ final class AppLifecycleObserver {
         wakeObserver = notificationCenter.addObserver(
             forName: NSWorkspace.didWakeNotification,
             object: nil,
-            queue: .main
+            // `nil`, not `.main`: with a queue the block is enqueued and runs later, leaving a
+            // window in which a shortcut press finds no realignment pending (global-hotkeys review
+            // F4). With `nil` it runs inside `post`, on the posting thread.
+            queue: nil
         ) { [weak self] _ in
-            guard let self else { return }
-            Task { @MainActor in await self.coordinator.realignAfterWake() }
+            // Synchronously, not through a `Task` hop: the realignment must be pending before
+            // anything else runs on the main actor — see `beginWakeRealignment()`. `NSWorkspace`
+            // posts its wake notification on the main thread in practice, but does not document
+            // it, so a post from any other thread hops to the main queue rather than trapping in
+            // `assumeIsolated` (review round 2).
+            guard Thread.isMainThread else {
+                DispatchQueue.main.async { [weak self] in self?.coordinator.beginWakeRealignment() }
+                return
+            }
+            MainActor.assumeIsolated {
+                guard let self else { return }
+                self.coordinator.beginWakeRealignment()
+            }
         }
     }
 
```

### 5.8 The origin's consumers — no permission request from a shortcut

Both diffs. Every consumer of `StateChangeOrigin` switches over it exhaustively, so adding `.shortcut` was a compile error until each said what it means. A shortcut is the Engineer's own action, as a popover command is, so it plays no completion sound; unlike a command, a shortcut focus start never raises the notification-permission request (AC-13).

`App/FocusBar/Notifications/NotificationManager.swift`

```diff
--- a/App/FocusBar/Notifications/NotificationManager.swift
+++ b/App/FocusBar/Notifications/NotificationManager.swift
@@ -199,8 +199,9 @@ final class NotificationManager: NSObject {
     /// segment ended; it simply carries no button that would be guaranteed to no-op.
     ///
     /// **The `.command` carve-out is decided here, synchronously, never inside the `Task`** (review
-    /// round 9, R9-F7). `observationPlan(for:origin:)` — a pure function, pinned for every state and
-    /// both origins by `NotificationManagerTests.observationPlanNeverDeliversForACommand` — turns
+    /// round 9, R9-F7). `observationPlan(for:origin:)` — a pure function, pinned for every state by
+    /// `NotificationManagerTests.observationPlanNeverDeliversForACommand` (`.command`/`.timer`) and
+    /// `ShortcutOriginTests.shortcutFocusRequestsNoPermission` (`.shortcut`) — turns
     /// the event into what is owed, and `run(_:generation:)` spawns the `Task` from that plan alone:
     /// neither `state` nor `origin` is in its scope, so nothing in the `Task` can deliver for a
     /// `.command` event. The carve-out used to be a `guard origin == .timer` inside the `Task`, where
@@ -220,7 +221,8 @@ final class NotificationManager: NSObject {
     struct ObservationPlan: Equatable {
         /// AC-10: "requested only at a focus start" — a MANUAL start (`.command`-origin arrival at
         /// `.focus`; a chained/auto-started one is `.timer`-origin and already covered by the manual
-        /// start that began its chain). `requestPermissionIfNeeded()` is itself a one-shot no matter
+        /// start that began its chain). A `.shortcut`-origin start is manual too but never prompts
+        /// (global-hotkeys AC-13): the request waits for the next `.command` start. `requestPermissionIfNeeded()` is itself a one-shot no matter
         /// how many focuses this is set for — spent before its `await`, so even while the first
         /// request is in flight (review round 16, R16-T1:
         /// `secondManualStartDuringAHeldPermissionRequestDoesNotRequestAgain`).
@@ -234,9 +236,18 @@ final class NotificationManager: NSObject {
     nonisolated static func observationPlan(
         for state: TimerState, origin: SessionController.StateChangeOrigin
     ) -> ObservationPlan {
-        let isManualFocusStart: Bool
-        if case .focus = state, origin == .command { isManualFocusStart = true } else { isManualFocusStart = false }
-        return ObservationPlan(requestsPermission: isManualFocusStart, deliverable: origin == .timer ? state : nil)
+        // Exhaustive per origin, never `==` (global-hotkeys ADR-0003): a `.shortcut` focus start is
+        // manual but must not prompt (AC-13) — the request waits for the next `.command` start.
+        let isFocus: Bool
+        if case .focus = state { isFocus = true } else { isFocus = false }
+        switch origin {
+        case .command:
+            return ObservationPlan(requestsPermission: isFocus, deliverable: nil)
+        case .shortcut:
+            return ObservationPlan(requestsPermission: false, deliverable: nil)
+        case .timer:
+            return ObservationPlan(requestsPermission: false, deliverable: state)
+        }
     }
 
     /// Spawns the one `Task` an observation needs, from its plan alone — see `observe`'s doc for why
```

`App/FocusBar/Sound/SoundPlayer.swift`

```diff
--- a/App/FocusBar/Sound/SoundPlayer.swift
+++ b/App/FocusBar/Sound/SoundPlayer.swift
@@ -62,12 +62,17 @@ final class SoundPlayer {
     /// `NotificationManager.observationPlan`'s carve-out (a manually-issued
     /// `finishOvertime`/`convertToBreak` is the Engineer's own action, not a segment boundary, and
     /// must not sound again for the same focus). A pure function (review round 9, R9-F7), pinned for
-    /// every state and both origins by `SoundPlayerTests.soundToPlayIsNilForEveryCommand`, so the
+    /// every state by `SoundPlayerTests.soundToPlayIsNilForEveryCommand` (`.command`/`.timer`) and
+    /// `ShortcutOriginTests.shortcutPlaysNoSound` (`.shortcut`), so the
     /// carve-out is asserted without a barrier: a delayed `.command` leak used to outrun every
     /// barrier test (mutation S2n).
     nonisolated static func soundToPlay(for state: TimerState, origin: SessionController.StateChangeOrigin) -> SystemSound? {
-        guard origin == .timer else { return nil }
-        return completionSound(for: state)
+        // Exhaustive, never `==` (global-hotkeys ADR-0003): a shortcut press is the Engineer's own
+        // action, like a popover command, and never a live boundary.
+        switch origin {
+        case .timer: return completionSound(for: state)
+        case .command, .shortcut: return nil
+        }
     }
 
     /// A segment reaching `.overtime` or `.awaitingNext` (the two "waiting for the Engineer" cases)
```

### 5.9 The confirmation and its panel

Both files in full. The lifetime rules live in `ShortcutConfirmation` behind an injected clock; the panel is the thin AppKit surface: never key, never main, ignores the mouse, joins all Spaces and full-screen apps, and posts the text as a high-priority announcement (AC-03).

`App/FocusBar/Shortcuts/ShortcutConfirmation.swift`

```swift
import FocusCore
import Foundation

/// Shows one text and announces it to assistive technology; `dismiss()` hides it. The adapter is
/// `ShortcutConfirmationPanel`; tests use a recording presenter.
@MainActor
protocol ConfirmationPresenting: AnyObject {
    /// Shows `text`, replacing whatever is shown, and posts it as an announcement.
    func present(_ text: String)
    func dismiss()
}

/// A cancellable delayed action.
struct ScheduledDelay {
    let cancel: @MainActor () -> Void
}

/// Runs an action after a delay — the confirmation's injected clock, so its lifetimes are tested
/// without waiting.
@MainActor
protocol DelayScheduling: AnyObject {
    func schedule(after delay: Duration, _ action: @escaping @MainActor () -> Void) -> ScheduledDelay
}

/// The production `DelayScheduling`: a main-actor `Task` that sleeps, cancelled on `cancel`.
@MainActor
final class TaskDelayScheduler: DelayScheduling {
    func schedule(after delay: Duration, _ action: @escaping @MainActor () -> Void) -> ScheduledDelay {
        let task = Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            action()
        }
        return ScheduledDelay { task.cancel() }
    }
}

/// The shortcut confirmation's lifetime rules (global-hotkeys AC-03, AC-14, AC-05): one text at a
/// time; a newer one replaces the current one at once and starts its own lifetime; a timed one
/// lasts 2 s, or 4 s when it carries the history notice; the "press again" text has no timer — it
/// stays exactly as long as its finish request can still be completed, and `requestLapsed()` ends
/// it.
@MainActor
final class ShortcutConfirmation {
    static let lifetime: Duration = .seconds(2)
    static let lifetimeWithHistoryNotice: Duration = .seconds(4)

    private let presenter: any ConfirmationPresenting
    private let scheduler: any DelayScheduling
    private var pendingDismissal: ScheduledDelay?
    private var isShowingPressAgain = false

    init(presenter: any ConfirmationPresenting, scheduler: any DelayScheduling) {
        self.presenter = presenter
        self.scheduler = scheduler
    }

    func show(_ text: String, carriesHistoryNotice: Bool = false) {
        replace(with: text)
        pendingDismissal = scheduler.schedule(
            after: carriesHistoryNotice ? Self.lifetimeWithHistoryNotice : Self.lifetime
        ) { [weak self] in self?.dismiss() }
    }

    func showPressAgain(_ text: String) {
        replace(with: text)
        isShowingPressAgain = true
    }

    /// The finish request lapsed. Dismisses the "press again" text if it is still the one shown;
    /// a confirmation that already replaced it keeps its own lifetime.
    func requestLapsed() {
        guard isShowingPressAgain else { return }
        dismiss()
    }

    private func replace(with text: String) {
        pendingDismissal?.cancel()
        pendingDismissal = nil
        isShowingPressAgain = false
        presenter.present(text)
    }

    private func dismiss() {
        pendingDismissal?.cancel()
        pendingDismissal = nil
        isShowingPressAgain = false
        presenter.dismiss()
    }
}

/// The confirmation's words (global-hotkeys AC-03, AC-04, AC-10, AC-14). Takes the command and the
/// state after it — never the session's title — so the task name can never appear over another
/// app (spec §6.1). Times use the menu bar's `mm:ss`.
enum ShortcutConfirmationText {
    static func performed(_ command: ShortcutCommand, newState: TimerState) -> String {
        switch command {
        case .endEarly: return "Focus ended early"
        case .finishOvertime: return "Focus finished"
        case .pause: return describe(newState, verb: "paused")
        case .resume: return describe(newState, verb: "resumed")
        case .startStoredLength, .startNext: return describe(newState, verb: "started")
        }
    }

    static func pressAgain(_ command: ShortcutCommand) -> String {
        command == .finishOvertime ? "Press again to finish the focus" : "Press again to end the focus early"
    }

    static func refused(_ reason: ShortcutRefusal) -> String {
        switch reason {
        case .overtimeEndsWithFinishOrConvert: return "Overtime ends with Finish or Convert to Break"
        case .noFocusToFinish: return "No focus to finish"
        case .resumeBeforeFinishing: return "Resume the focus before finishing it"
        case .breakIsNotFinished: return "A break is paused or stopped, not finished"
        case .startWaitsForReset: return "Starting waits for the reset to finish"
        }
    }

    /// A press held back by a wake realignment that did not settle in time (ADR-0004).
    static let catchingUpAfterSleep = "FocusBar is catching up after sleep — press again"

    /// AC-14: the popover's own history notice, added on a second line.
    static func withHistoryNotice(_ text: String) -> String {
        text + "\n" + NoticeBannerView.text(for: .historyUnavailable)
    }

    private static func describe(_ state: TimerState, verb: String) -> String {
        let segment: String
        switch state {
        case .focus, .overtime: segment = "Focus"
        case .breakRunning: segment = "Break"
        case .paused(let paused): segment = paused.segment == .focus ? "Focus" : "Break"
        case .idle, .awaitingNext: return "Ready"
        }
        return "\(segment) \(verb) · \(TitleFormatter.timeText(for: state))"
    }
}
```

`App/FocusBar/Shortcuts/ShortcutConfirmationPanel.swift`

```swift
import AppKit
import SwiftUI

/// The confirmation's surface (global-hotkeys AC-03): one borderless, non-activating panel owned
/// for the app's lifetime. It never becomes key or main and ignores the mouse, so a press in
/// another app leaves that app active and typing where it was; it joins every Space and shows over
/// full-screen apps; it is placed on the screen holding the pointer. Each shown text is posted as a
/// high-priority accessibility announcement, which interrupts an unfinished earlier one.
@MainActor
final class ShortcutConfirmationPanel: ConfirmationPresenting {
    let window: NSPanel
    private let label = NSTextField(labelWithString: "")

    init() {
        window = InertPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 56),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true
        )
        window.isFloatingPanel = true
        window.level = .statusBar
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.isReleasedWhenClosed = false

        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 12
        label.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize + 2, weight: .medium)
        label.alignment = .center
        label.maximumNumberOfLines = 3
        label.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 18),
            label.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -18),
            label.topAnchor.constraint(equalTo: background.topAnchor, constant: 12),
            label.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -12),
        ])
        window.contentView = background
    }

    func present(_ text: String) {
        label.stringValue = text
        let size = window.contentView?.fittingSize ?? NSSize(width: 320, height: 56)
        let screen = Self.screenHoldingThePointer()
        window.setFrame(Self.frame(for: NSSize(width: max(size.width, 220), height: size.height),
                                   in: screen?.visibleFrame ?? .zero), display: true)
        window.orderFrontRegardless()
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [
                .announcement: text,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
    }

    func dismiss() { window.orderOut(nil) }

    /// Centred horizontally, a fifth of the way up — where macOS shows its own volume and
    /// brightness indicators. Pure, so placement is tested without a screen.
    static func frame(for size: NSSize, in screenFrame: NSRect) -> NSRect {
        NSRect(x: screenFrame.midX - size.width / 2, y: screenFrame.minY + screenFrame.height / 5,
               width: size.width, height: size.height)
    }

    private static func screenHoldingThePointer() -> NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
    }
}

/// An `NSPanel` that refuses key and main status whatever AppKit asks.
private final class InertPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
```

### 5.10 The user-facing surface — the settings section and the labels

Both files in full: every string the Engineer reads in the section, including the hedged protected-typing sentence (F2), and the label provider with the dead-key mask the review corrected (F3).

`App/FocusBar/Shortcuts/GlobalShortcutsSection.swift`

```swift
import Observation
import SwiftUI

/// The "Global shortcuts" section of the settings window (global-hotkeys US-04): one switch for
/// both shortcuts, each listed with its action, its combination and — while on — why it is
/// unavailable, if it is.
///
/// The switch lives in the preferences domain (ADR-0005), so a change is saved before the setter
/// returns and survives a quit with the window still open, and a launch whose history cannot be
/// opened neither blocks nor loses it (AC-12). It does not go through
/// `SessionPersistenceCoordinator`: it is not a store write.
@MainActor
@Observable
final class GlobalShortcutsSettingsModel {
    private(set) var isOn: Bool

    @ObservationIgnored private let preferences: any AppChromePreferenceStoring
    @ObservationIgnored private let shortcuts: GlobalShortcutController
    @ObservationIgnored private let labels: ShortcutLabels

    nonisolated static let heading = "Global shortcuts"
    nonisolated static let switchLabel = "Use global shortcuts"
    nonisolated static let explanation = "Control FocusBar from any app. Finish needs a second press within two seconds."
    nonisolated static let startPauseAction = "Start, pause or resume"
    nonisolated static let finishAction = "Finish the focus (press twice)"
    nonisolated static let refusedText = "Unavailable: another app or macOS may already be using this combination."
    nonisolated static let clashText = "Unavailable: macOS already uses this combination for one of its own shortcuts."
    nonisolated static let protectedTypingText =
        "Shortcuts may not work while another app protects typing, such as a password field or a "
            + "terminal's secure keyboard entry."

    struct Row: Equatable, Identifiable {
        let shortcut: GlobalShortcut
        let action: String
        let combination: String
        /// The reason it is unavailable, or `nil` — available, or the switch is off.
        let status: String?
        var id: GlobalShortcut { shortcut }
    }

    init(preferences: any AppChromePreferenceStoring, shortcuts: GlobalShortcutController, labels: ShortcutLabels) {
        self.preferences = preferences
        self.shortcuts = shortcuts
        self.labels = labels
        isOn = preferences.globalShortcutsEnabled
    }

    /// Applies the saved choice — claims both combinations if on. The composition calls this once
    /// the launch restore has finished (AC-09).
    func apply() {
        shortcuts.setEnabled(isOn)
    }

    /// Saves the choice, then claims or releases both combinations, before returning (AC-06).
    func setOn(_ on: Bool) {
        preferences.globalShortcutsEnabled = on
        isOn = on
        shortcuts.setEnabled(on)
    }

    /// Re-reads the switch and applies it — after a reset cleared the preferences (AC-11), when it
    /// reads as on again.
    func reloadFromPreferences() {
        isOn = preferences.globalShortcutsEnabled
        apply()
    }

    var rows: [Row] {
        GlobalShortcut.allCases.map { shortcut in
            Row(
                shortcut: shortcut,
                action: shortcut == .startPause ? Self.startPauseAction : Self.finishAction,
                combination: labels.combination(for: shortcut),
                status: status(for: shortcuts.availability(of: shortcut))
            )
        }
    }

    private func status(for availability: ShortcutAvailability?) -> String? {
        switch availability {
        case .none, .available: return nil
        case .refusedBySystem: return Self.refusedText
        case .clashesWithSystemShortcut: return Self.clashText
        }
    }
}

/// The section's view. Reuses the settings form's `Toggle`, caption and subheadline conventions
/// (`AppChromeSectionView`); every action goes through `GlobalShortcutsSettingsModel`, which is
/// where it is tested — a hosted checkbox is not a control a test can click on this host
/// (`HostedToggleBridging`).
struct GlobalShortcutsSectionView: View {
    let model: GlobalShortcutsSettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(GlobalShortcutsSettingsModel.heading)
                .font(.subheadline)
            Toggle(GlobalShortcutsSettingsModel.switchLabel, isOn: Binding(
                get: { model.isOn },
                set: { model.setOn($0) }
            ))
            Text(GlobalShortcutsSettingsModel.explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(model.rows) { row in
                VStack(alignment: .leading, spacing: 1) {
                    HStack {
                        Text(row.action)
                        Spacer()
                        Text(row.combination)
                            .monospaced()
                            .foregroundStyle(model.isOn ? .primary : .secondary)
                    }
                    if let status = row.status {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            Text(GlobalShortcutsSettingsModel.protectedTypingText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
```

`App/FocusBar/Shortcuts/KeyLabelProviding.swift`

```swift
import Carbon.HIToolbox
import Foundation
import Observation

/// Names a physical key by the character it types (global-hotkeys AC-15). The shortcut stays on its
/// key code whatever the input source; only its LABEL follows the layout.
@MainActor
protocol KeyLabelProviding: AnyObject {
    /// What the key types, unmodified, in the Engineer's current Latin (ASCII-capable) layout, or
    /// `nil` when there is no such layout or the key types nothing.
    func character(forKeyCode keyCode: UInt32) -> String?
    /// Called when the input source changes, so labels on screen can be re-read.
    var onChange: (() -> Void)? { get set }
}

extension GlobalShortcut {
    /// The key's label: the upper-cased character it types in the Latin layout, or the US letter
    /// when that is missing or not a printable character (AC-15).
    @MainActor func keyLabel(using provider: any KeyLabelProviding) -> String {
        guard let typed = provider.character(forKeyCode: keyCode),
              let scalar = typed.unicodeScalars.first, typed.unicodeScalars.count == 1,
              !CharacterSet.whitespacesAndNewlines.contains(scalar), !CharacterSet.controlCharacters.contains(scalar)
        else { return usLetter }
        return typed.uppercased()
    }

    /// The whole combination as macOS menus write it — Control, Option, Command, then the key.
    @MainActor func combinationLabel(using provider: any KeyLabelProviding) -> String {
        var label = ""
        if modifiers.contains(.control) { label += "⌃" }
        if modifiers.contains(.option) { label += "⌥" }
        if modifiers.contains(.command) { label += "⌘" }
        return label + keyLabel(using: provider)
    }
}

/// The system `KeyLabelProviding`: reads the current ASCII-capable keyboard layout through the
/// Text Input Sources service and translates the key code with `UCKeyTranslate`. Read-only — it
/// changes no input source. Re-read on every call (cheap, and only on screen refreshes), and
/// `onChange` fires on the system's "selected input source changed" notification.
@MainActor
final class SystemKeyLabelProvider: KeyLabelProviding {
    /// The distributed notification macOS posts when the selected input source changes.
    static let inputSourceChanged = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)

    var onChange: (() -> Void)?
    private let notificationCenter: NotificationCenter
    private var observer: (any NSObjectProtocol)?

    /// `notificationCenter` defaults to the distributed centre the system posts on; a test passes
    /// its own.
    init(notificationCenter: NotificationCenter = DistributedNotificationCenter.default()) {
        self.notificationCenter = notificationCenter
        observer = notificationCenter.addObserver(forName: Self.inputSourceChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onChange?() }
        }
    }

    isolated deinit {
        if let observer { notificationCenter.removeObserver(observer) }
    }

    func character(forKeyCode keyCode: UInt32) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> String? in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var deadKeyState: UInt32 = 0
            var length = 0
            var chars = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(
                layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeyState, chars.count, &length, &chars
            )
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: chars, count: length)
        }
    }
}

/// The shortcuts' on-screen labels for views: wraps a `KeyLabelProviding` and bumps an observed
/// revision on every input-source change, so the settings window and the popover's hints re-read
/// their labels the moment the layout changes (AC-15).
@MainActor
@Observable
final class ShortcutLabels {
    private(set) var revision = 0
    @ObservationIgnored private let provider: any KeyLabelProviding

    init(provider: any KeyLabelProviding) {
        self.provider = provider
        provider.onChange = { [weak self] in self?.revision += 1 }
    }

    /// "⌃⌥⌘P" — read inside a view body, this registers the revision, so the view re-renders on a
    /// layout change.
    func combination(for shortcut: GlobalShortcut) -> String {
        _ = revision
        return shortcut.combinationLabel(using: provider)
    }
}
```

### 5.11 What turns it on — the composition

The whole diff. The system dependencies have no default: only `applicationDidFinishLaunching` passes `.system()`, so no test can claim the owner's real combinations. The claim waits for the launch restore (AC-09), and the quit path releases first, before any wait.

`App/FocusBar/FocusBarApp.swift`

```diff
--- a/App/FocusBar/FocusBarApp.swift
+++ b/App/FocusBar/FocusBarApp.swift
@@ -173,6 +173,30 @@ enum AppComposition {
         let appChromeModel: AppChromeSettingsModel
         let localDataReset: LocalDataReset
         let localDataResetPrompt: LocalDataResetPrompt
+        /// global-hotkeys T12: the shortcut controller, the settings section's model, and the task
+        /// that claims the combinations once the launch restore has finished (AC-09) — exposed so a
+        /// test can await the claim instead of sleeping.
+        let globalShortcuts: GlobalShortcutController
+        let globalShortcutsModel: GlobalShortcutsSettingsModel
+        let globalShortcutsClaimed: Task<Void, Never>
+    }
+
+    /// What the global shortcuts act on outside FocusBar (global-hotkeys ADR-0001): the system
+    /// hot-key service, the input sources, the confirmation's on-screen surface and its clock.
+    /// Required by `wirePersistence`, with no default: production passes the real ones from
+    /// `applicationDidFinishLaunching` only; a test passes doubles, so no test claims the owner's
+    /// real combinations or shows a panel over their screen.
+    struct GlobalShortcutDependencies {
+        let registrar: any GlobalShortcutRegistering
+        let labelProvider: any KeyLabelProviding
+        let presenter: any ConfirmationPresenting
+        let scheduler: any DelayScheduling
+
+        @MainActor
+        static func system() -> Self {
+            Self(registrar: SystemHotKeyRegistrar(), labelProvider: SystemKeyLabelProvider(),
+                 presenter: ShortcutConfirmationPanel(), scheduler: TaskDelayScheduler())
+        }
     }
 
     /// What the "App" settings section acts on outside FocusBar's own state: the preferences
@@ -266,6 +290,7 @@ enum AppComposition {
         /// the Engineer's real clipboard with it.
         todayModel: TodayModel,
         appChrome: AppChromeDependencies,
+        globalShortcuts shortcutDependencies: GlobalShortcutDependencies,
         notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
         notificationAuthorizationCenter: any UserNotificationCentering = UNUserNotificationCenter.current(),
         /// Threaded into `SettingsWindowController`'s own `commitTimeout` (review round 8, R8-1) —
@@ -312,11 +337,26 @@ enum AppComposition {
         // is shared: the side the Engineer sees must be the side the hooks reset.
         let popoverSides = PopoverSideModel(today: todayModel)
         let worklogSettingsModel = WorklogSettingsModel(coordinator: coordinator)
+        // global-hotkeys T12: built before the first popover swap so both swaps carry the hints.
+        // Nothing is claimed here — see `globalShortcutsClaimed` below.
+        let shortcutLabels = ShortcutLabels(provider: shortcutDependencies.labelProvider)
+        let globalShortcuts = GlobalShortcutController(
+            session: controller, persistence: coordinator, registrar: shortcutDependencies.registrar,
+            sides: popoverSides,
+            confirmation: ShortcutConfirmation(presenter: shortcutDependencies.presenter,
+                                               scheduler: shortcutDependencies.scheduler),
+            scheduler: shortcutDependencies.scheduler
+        )
+        let globalShortcutsModel = GlobalShortcutsSettingsModel(
+            preferences: appChrome.preferences, shortcuts: globalShortcuts, labels: shortcutLabels
+        )
+        let shortcutHints = ShortcutHints(shortcuts: globalShortcuts, labels: shortcutLabels)
         menuBar.setPopoverContent(PopoverView.persistenceAware(
             controller: controller, persistence: coordinator, notePrompt: notePrompt,
             enrichmentStore: enrichmentStore, onOpenSettings: nil, onQuit: menuBar.quitAction,
             popoverOpens: popoverOpens,
-            sides: popoverSides
+            sides: popoverSides,
+            shortcutHints: shortcutHints
         ))
         // today-worklog AC-17: a closed popover stops reading, and (below) every open starts on the
         // Timer side. Both go through the same call; the pre-open one is what the guarantee rests
@@ -389,7 +429,8 @@ enum AppComposition {
             owners: LocalDataReset.FirstLaunchOwners(
                 settingsController: settingsController, settingsForm: settingsFormModel,
                 sound: notificationSoundModel, worklog: worklogSettingsModel,
-                notePrompt: notePrompt, appChrome: appChromeModel
+                notePrompt: notePrompt, appChrome: appChromeModel,
+                globalShortcuts: globalShortcutsModel
             )
         )
         let localDataResetPrompt = LocalDataResetPrompt(
@@ -409,7 +450,8 @@ enum AppComposition {
                 persistence: coordinator,
                 notificationSoundModel: notificationSoundModel,
                 worklogModel: worklogSettingsModel,
-                appChrome: appChromeSection
+                appChrome: appChromeSection,
+                globalShortcuts: globalShortcutsModel
             ))
         }
         alertWindowSource = settingsWindowController
@@ -450,16 +492,27 @@ enum AppComposition {
             controller: controller, persistence: coordinator, notePrompt: notePrompt,
             enrichmentStore: enrichmentStore, onOpenSettings: openSettingsAction,
             onQuit: menuBar.quitAction, popoverOpens: popoverOpens,
-            sides: popoverSides
+            sides: popoverSides,
+            shortcutHints: shortcutHints
         ))
 
+        // AC-09: the combinations are claimed only once any running session has been restored, so
+        // a press can never race the restore. A launch whose store could not be opened still
+        // finishes its restore and claims them (AC-12).
+        let globalShortcutsClaimed = Task { @MainActor in
+            await restored.value
+            globalShortcutsModel.apply()
+        }
+
         return PersistenceWiring(
             coordinator: coordinator, lifecycleObserver: observer, restored: restored,
             settingsController: settingsController, settingsWindowController: settingsWindowController,
             settingsFormModel: settingsFormModel, openSettingsAction: openSettingsAction,
             todayModel: todayModel, popoverSides: popoverSides, worklogSettingsModel: worklogSettingsModel,
             appChromeModel: appChromeModel, localDataReset: localDataReset,
-            localDataResetPrompt: localDataResetPrompt
+            localDataResetPrompt: localDataResetPrompt,
+            globalShortcuts: globalShortcuts, globalShortcutsModel: globalShortcutsModel,
+            globalShortcutsClaimed: globalShortcutsClaimed
         )
     }
 
@@ -574,6 +627,8 @@ enum AppComposition {
         let settingsWindowController: SettingsWindowController
         let settingsMenuTarget: SettingsMenuTarget
         let appChromeModel: AppChromeSettingsModel
+        /// Released by the quit path (global-hotkeys AC-09).
+        let globalShortcuts: GlobalShortcutController
     }
 
     /// `wirePersistence` above, plus `installAppMenu`, as the ONE call
@@ -615,18 +670,19 @@ enum AppComposition {
         launchRestore: LaunchRestore,
         enrichmentStore: any SessionEnrichmentStoring,
         todayModel: TodayModel,
-        appChrome: AppChromeDependencies
+        appChrome: AppChromeDependencies,
+        globalShortcuts: GlobalShortcutDependencies
     ) async -> LaunchTail {
         let wiring = await wirePersistence(
             controller: controller, menuBar: menuBar, coordinator: coordinator,
             launchRestore: launchRestore, enrichmentStore: enrichmentStore, todayModel: todayModel,
-            appChrome: appChrome
+            appChrome: appChrome, globalShortcuts: globalShortcuts
         )
         let target = installAppMenu(windowController: wiring.settingsWindowController)
         return LaunchTail(
             lifecycleObserver: wiring.lifecycleObserver, settingsController: wiring.settingsController,
             settingsWindowController: wiring.settingsWindowController, settingsMenuTarget: target,
-            appChromeModel: wiring.appChromeModel
+            appChromeModel: wiring.appChromeModel, globalShortcuts: wiring.globalShortcuts
         )
     }
 
@@ -805,8 +861,15 @@ enum AppComposition {
         awaitingSettingsCommit settingsCommit: Task<Void, Never>? = nil,
         restoreTimeout: Duration = terminateRestoreTimeout,
         flushTimeout: Duration = terminateFlushTimeout,
+        releasing shortcuts: GlobalShortcutController? = nil,
         reply: @escaping @MainActor (Bool) -> Void
     ) -> NSApplication.TerminateReply {
+        // global-hotkeys AC-09: first and synchronously, before any wait below, so neither
+        // combination is held for the rest of the quit — whichever other app uses them gets them.
+        // `releaseAll()` also refuses every later claim, so the launch claim still waiting on the
+        // restore awaited below, or a reset finishing during the quit, cannot take them back
+        // (review F1, pinned by `GlobalShortcutCompositionTests.quitBeforeTheClaimStaysReleased`).
+        shortcuts?.releaseAll()
         guard let coordinator else { return .terminateNow }
         Task { @MainActor in
             await awaitWithTimeout(restored, timeout: restoreTimeout)
@@ -839,12 +902,14 @@ enum AppComposition {
         coordinator: SessionPersistenceCoordinator?,
         launchRestoreTask: Task<Void, Never>?,
         settingsWindowController: SettingsWindowController?,
+        globalShortcuts: GlobalShortcutController?,
         reply: @escaping @MainActor (Bool) -> Void
     ) -> NSApplication.TerminateReply {
         terminate(
             coordinator: coordinator,
             awaiting: launchRestoreTask,
             awaitingSettingsCommit: settingsWindowController?.pendingCloseCommit,
+            releasing: globalShortcuts,
             reply: reply
         )
     }
@@ -1311,7 +1376,8 @@ final class AppDelegate: NSObject, NSApplicationDelegate {
                     preferences: UserDefaultsAppChromePreferences(defaults: .standard),
                     loginItem: SystemLoginItem(),
                     presentation: ApplicationPresentation(application: NSApplication.shared)
-                )
+                ),
+                globalShortcuts: .system()
             )
         }
     }
@@ -1368,7 +1434,8 @@ final class AppDelegate: NSObject, NSApplicationDelegate {
         AppComposition.handleShouldTerminate(
             coordinator: persistenceCoordinator,
             launchRestoreTask: launchRestoreTask,
-            settingsWindowController: launchTail?.settingsWindowController
+            settingsWindowController: launchTail?.settingsWindowController,
+            globalShortcuts: launchTail?.globalShortcuts
         ) { success in
             NSApp.reply(toApplicationShouldTerminate: success)
         }
```

### 5.12 The pinning tests

Seven tests, in full. The privacy scan fails the build-time suite if any file installs a key monitor or an event tap (AC-08). The others pin the review's fixes; each was a good red before its fix or fails when the fix is removed (§6).

`App/FocusBarTests/KeyPrivacyTests.swift`

```swift
import Testing
import Foundation
@testable import FocusBar

/// T5 — global-hotkeys AC-08: FocusBar never receives a key press other than its own two
/// combinations. The registrar claims exactly those from the system hot-key service, which needs no
/// permission; a key-event global monitor or an event tap would see every key typed in every app
/// (and would need the Accessibility or Input Monitoring permission AC-08 rules out).
///
/// NAMED RESIDUAL — R-TEXT: a text scan of `App/FocusBar`, not a symbol analysis. A monitor reached
/// through a name not in `forbiddenTokens` (or other than `globalMonitorToken`) is not seen.
@Suite("Key privacy: no global key monitoring (AC-08)")
struct KeyPrivacyTests {

    private static let appSources: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // App/FocusBarTests
        .deletingLastPathComponent()   // App
        .appendingPathComponent("FocusBar")

    /// APIs that see input meant for other apps whatever they are asked for: any use is a violation.
    static let forbiddenTokens = [
        "CGEvent.tapCreate",
        "CGEventTapCreate",
        "tapCreateForPid",
        "IOHIDManager",
        "IOHIDRequestAccess",
    ]

    /// A global `NSEvent` monitor is allowed for mouse events — `MenuBarController.watchOutsideClicks`
    /// closes the popover on a click in another app — but never for keys. Its event mask must be a
    /// literal list (so the scan can read it) naming no key event; anything else is a violation.
    static let globalMonitorToken = "addGlobalMonitorForEvents"
    static let keyMaskWords = ["keyDown", "keyUp", "flagsChanged", ".any", "keyboard", "KeyDown", "KeyUp"]

    /// Violations in `text`, ignoring `//` comments: any forbidden token, and any global monitor
    /// whose mask is not a literal list or names a key event.
    static func violations(in text: String) -> [String] {
        let code = text.components(separatedBy: "\n")
            .map { $0.components(separatedBy: "//").first ?? "" }
            .joined(separator: "\n")
        var found = code.components(separatedBy: "\n").filter { line in
            forbiddenTokens.contains { line.contains($0) }
        }
        var rest = Substring(code)
        while let hit = rest.range(of: globalMonitorToken) {
            let after = rest[hit.upperBound...]
            // The mask is the `matching:` argument, before the handler's opening brace.
            let mask = after.prefix { $0 != "{" }
            let isLiteralList = mask.contains("[") && mask.contains("]")
            if !isLiteralList || keyMaskWords.contains(where: { mask.contains($0) }) {
                found.append(globalMonitorToken + String(mask.prefix(80)))
            }
            rest = after
        }
        return found
    }

    @Test("no file in App/FocusBar installs a global key monitor or an event tap")
    func noGlobalKeyMonitoring() throws {
        let walker = try #require(FileManager.default.enumerator(at: Self.appSources, includingPropertiesForKeys: nil))
        let files = (walker.allObjects as? [URL] ?? []).filter { $0.pathExtension == "swift" }
        try #require(files.count > 20, "the scan found too few sources to be scanning the app: \(files.count)")
        #expect(files.contains { $0.lastPathComponent == "SystemHotKeyRegistrar.swift" },
                "the registrar adapter must be among the scanned files")
        for file in files {
            let found = Self.violations(in: try String(contentsOf: file, encoding: .utf8))
            #expect(found.isEmpty, "\(file.lastPathComponent): \(found)")
        }
    }

    @Test("the scanner flags a seeded monitor and ignores one named in a comment")
    func scannerFlagsASeededMonitor() {
        #expect(Self.violations(in: "NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { _ in }").count == 1)
        #expect(Self.violations(in: "NSEvent.addGlobalMonitorForEvents(\n  matching: [.leftMouseDown, .keyUp]\n) { _ in }").count == 1)
        #expect(Self.violations(in: "NSEvent.addGlobalMonitorForEvents(matching: mask) { _ in }").count == 1,
                "a mask the scan cannot read is a violation")
        #expect(Self.violations(in: "NSEvent.addGlobalMonitorForEvents(\n  matching: [.leftMouseDown, .rightMouseDown]\n) { _ in }").isEmpty,
                "a mouse-only monitor is allowed")
        #expect(Self.violations(in: "let tap = CGEvent.tapCreate(tap: .cgSessionEventTap)").count == 1)
        #expect(Self.violations(in: "// never addGlobalMonitorForEvents here").isEmpty)
    }
}
```

`App/FocusBarTests/GlobalShortcutCompositionTests.swift — quitBeforeTheClaimStaysReleased`

```swift
/// Review F1: a quit while the launch restore is still running released nothing (nothing was
/// held yet), then the claim task — waiting on the same restore `terminate` waits on — claimed
/// both for the rest of the quit.
@Test("a quit during the launch restore leaves nothing held when the restore then finishes")
func quitBeforeTheClaimStaysReleased() async throws {
    let launch = try await GatedLaunch()
    defer { launch.preferences.discard() }
    _ = AppComposition.handleShouldTerminate(
        coordinator: launch.wiring.coordinator, launchRestoreTask: launch.wiring.restored,
        settingsWindowController: nil, globalShortcuts: launch.wiring.globalShortcuts
    ) { _ in }
    launch.releaseRestore()
    await launch.wiring.globalShortcutsClaimed.value
    #expect(launch.registrar.held.isEmpty, "the claim after the restore re-took the combinations during quit")
    launch.wiring.globalShortcutsModel.reloadFromPreferences()   // a reset finishing during quit
    #expect(launch.registrar.held.isEmpty)
}
```

`App/FocusBarTests/CoordinatorWakeSettledTests.swift — wakeIsPendingSynchronously`

```swift
/// Review F4: the wake notification used to reach `realignAfterWake()` only after a `Task`
/// hop, so a press handled in between found no `pendingWake` and acted on the pre-sleep state.
/// The observer now starts the realignment synchronously, so it is pending the moment the
/// notification has been delivered.
@Test("a realignment is pending as soon as the wake notification has been delivered")
func wakeIsPendingSynchronously() async throws {
    let center = NotificationCenter()
    let store = DelayedSessionStoring(loadDelay: .milliseconds(150))
    let coordinator = SessionPersistenceCoordinator(store: store)
    // Held for the test's length: the coordinator keeps its controller weakly, and a wake with
    // no controller has nothing to realign.
    let controller = SessionController(clock: TestClock(), tickInterval: .seconds(3600))
    coordinator.attach(to: controller)
    await coordinator.restore()
    let observer = AppLifecycleObserver(coordinator: coordinator, notificationCenter: center)

    center.post(name: NSWorkspace.didWakeNotification, object: nil)
    let start = ContinuousClock.now
    await coordinator.awaitWakeSettled()
    #expect(ContinuousClock.now - start >= .milliseconds(100),
            "the press-side wait returned before the wake's realignment had even begun")
    withExtendedLifetime((observer, controller)) {}
}
```

`App/FocusBarTests/GlobalShortcutControllerTests.swift — waitsForTheWake`

```swift
@Test("a press waits for a pending wake realignment and acts on the caught-up state")
func waitsForTheWake() async throws {
    // A 10 s focus, then 300 s asleep: until the realignment lands the timer still says
    // `.focus`, where start/pause would pause it; caught up, it is overtime, where start/pause
    // is refused (review F7 — the press must act on the state after the realignment).
    let rig = await Rig(loadDelay: .milliseconds(150), storedFocusRemaining: .seconds(10))
    try #require(rig.session.state == .focus(remaining: .seconds(10)))
    rig.sut.setEnabled(true)
    rig.clock.advance(by: .seconds(300))
    let waking = Task { @MainActor in await rig.coordinator.realignAfterWake() }
    try #require(await rig.store.waitUntilLoadBegins(atLeast: 2))
    await rig.press(.startPause)
    guard case .overtime = rig.session.state else {
        Issue.record("expected the caught-up overtime, got \(rig.session.state)")
        return
    }
    #expect(rig.presenter.shown.last == ShortcutConfirmationText.refused(.overtimeEndsWithFinishOrConvert))
    await waking.value
}
```

`App/FocusBarTests/GlobalShortcutControllerTests.swift — queuedInWindowPressFinishes`

```swift
@Test("a second press that went down inside the window finishes even when handled after it")
func queuedInWindowPressFinishes() async {
    let rig = await Rig()
    rig.sut.setEnabled(true)
    await rig.press(.startPause)
    let t0 = ContinuousClock.now
    await rig.press(.finish, at: t0)
    // The key goes down at 1.9 s, but the window's lapse fires before the queued press is
    // handled (review F5): the key-down time decides, not the lapse timer.
    rig.registrar.emit(.down(.finish, at: t0.advanced(by: .milliseconds(1900))))
    rig.registrar.emit(.up(.finish))
    rig.scheduler.advance(by: .milliseconds(2100))
    await rig.sut.awaitPressesHandled()
    guard case .awaitingNext = rig.session.state else {
        Issue.record("expected the focus ended, got \(rig.session.state)")
        return
    }
    #expect(rig.presenter.shown.last == "Focus ended early")
}
```

`App/FocusBarTests/GlobalShortcutControllerTests.swift — deferredLapseStillLapses`

```swift
@Test("a lapse deferred for a queued press still lapses the request if that press does not finish")
func deferredLapseStillLapses() async throws {
    let rig = await Rig(loadDelay: .milliseconds(600), wakeSettleTimeout: .milliseconds(50))
    rig.sut.setEnabled(true)
    await rig.press(.startPause)
    let t0 = ContinuousClock.now
    await rig.press(.finish, at: t0)
    let waking = Task { @MainActor in await rig.coordinator.realignAfterWake() }
    try #require(await rig.store.waitUntilLoadBegins(atLeast: 2))
    // The queued press is refused (still catching up), so the request it held open lapses.
    rig.registrar.emit(.down(.finish, at: t0.advanced(by: .milliseconds(1900))))
    rig.registrar.emit(.up(.finish))
    rig.scheduler.advance(by: .milliseconds(2100))
    await rig.sut.awaitPressesHandled()
    #expect(rig.presenter.shown.last == ShortcutConfirmationText.catchingUpAfterSleep)
    // Checked while the realignment is still loading (600 ms against the 50 ms bound), so it
    // is the deferred lapse that ended the request, not the realignment's own reconcile.
    #expect(!rig.sut.isFinishPending, "the lapse deferred for the refused press is applied after it")
    await waking.value
}
```

`App/FocusBarTests/GlobalShortcutControllerTests.swift — queuedPressAfterOffDoesNothing`

```swift
@Test("a press queued behind a wake does nothing once the switch goes off or the quit starts",
      arguments: [false, true])
func queuedPressAfterOffDoesNothing(quitting: Bool) async throws {
    // Review round 2, N1: `receive` checks the switch, but a press already queued behind a
    // realignment used to act up to 2 s later regardless (AC-06, AC-09).
    let rig = await Rig(loadDelay: .milliseconds(300))
    rig.sut.setEnabled(true)
    let waking = Task { @MainActor in await rig.coordinator.realignAfterWake() }
    try #require(await rig.store.waitUntilLoadBegins(atLeast: 2))
    rig.registrar.emit(.down(.startPause, at: .now))
    rig.registrar.emit(.up(.startPause))
    if quitting { rig.sut.releaseAll() } else { rig.sut.setEnabled(false) }
    await rig.sut.awaitPressesHandled()
    await waking.value
    #expect(rig.session.state == .idle, "the queued press must not start a focus")
    #expect(rig.presenter.shown.isEmpty, "nor confirm anything")
}
```

---

## 6. Testing / QA

- **Counts:** FocusCore 89 (unchanged); FocusData 88 (unchanged); app bundle **988**, up from 901.
- **Gate command:** `make vet && make test`.
- **Red first.** T1–T13 ran test-first, except T6 (the key labels), which has no recorded red run.
  The review fixes each had a test that failed before the fix, or that failed again with the fix
  reverted (mutation check):

  | Finding | Test | Red evidence |
  |---|---|---|
  | F1 re-claim during the quit | `GlobalShortcutCompositionTests.quitBeforeTheClaimStaysReleased` | good red before the fix, on both routes: `Expectation failed: launch.registrar.held.isEmpty` |
  | F4 a press before the realignment is pending | `CoordinatorWakeSettledTests.wakeIsPendingSynchronously` | mutation: putting the `Task` hop back makes it fail |
  | F5 a second press handled after the window | `GlobalShortcutControllerTests.queuedInWindowPressFinishes` | good red before the fix |
  | F5 the deferred lapse | `GlobalShortcutControllerTests.deferredLapseStillLapses` | mutation: removing `defer { applyDeferredLapse() }` makes it fail |
  | F7 a wake test that could not fail | `GlobalShortcutControllerTests.waitsForTheWake` (strengthened) | mutation: bypassing `wakeSettles()` makes it fail |
  | N1 a queued press after off or quit | `GlobalShortcutControllerTests.queuedPressAfterOffDoesNothing(quitting:)` | good red before the fix, both cases |
  | CI-only button count | `CompositionEnrichmentSurfaceTests.wiredSettingsWindowReadsTheRealEnrichmentStore` | failed on the CI runner only: 13 buttons, 12 expected (run 50607829599) |

  No failing test, by kind:
  - F2, F6 and F10 changed wording only.
  - F8 added coverage of behaviour that already worked; both tests passed on their first run.
  - F3 and F9 are in `SystemHotKeyRegistrar` and `SystemKeyLabelProvider`, which the test host
    does not exercise. They were checked by reading.

- **Runs:**

  | Where | Tree | Result |
  |---|---|---|
  | Development machine | `679112b` on the applied chain | exit 0 — FocusCore 89, FocusData 88, app bundle 988 (987 passed, 1 skipped), no test-host restart |
  | Development machine | `86d3515` on the feature branch | exit 0 — the same counts |
  | CI, workflow_dispatch, archive repository | `9844f5c` (pre-rewrite `24f6ed9`) — run 50607829599 | failure: the CI-only button count above |
  | CI, workflow_dispatch, archive repository | `a1f4266` (pre-rewrite `ce94526`) — run 50610072661 | success, both jobs; app bundle 987 of 987 passed |
  | CI, PR #1 | `86d3515` — run 50613967351, attempts 1 and 2 | failure in FocusData: `BENCH reset-removal` p95 2237.3 ms, then 2403.8 ms, over its 2 s budget. `make` stopped there, so the app bundle did not run |
  | CI, PR #1 | `4810369` — run 50614869988 | cancelled by the next push, after FocusData failed the same way (p95 2105.8 ms) |
  | CI, PR #1 | `8b3407e` — run 50616893442 | failure in FocusData only: `BENCH reset-removal` p95 2480.6 ms. The app bundle passed with no test-host restart (`BENCH app-reset` p95 1842.4 ms) |
  | CI, PR #1 | `875b8d3` — run 50616313127 | **success.** FocusCore 89 and FocusData 88 passed (`BENCH reset-removal` p95 1532.2 ms); the app bundle passed with no test-host restart (`BENCH app-reset` p95 1446.9 ms). Its test count is not in the log: `-quiet`, and the result bundle is uploaded only on failure |
  | CI, PR #1 | `0bfafec` — run 50615133275 | failure, on the reset budget only. FocusData: `BENCH reset-removal` p95 2650.9 ms. App bundle: 988 tests — 987 passed, 1 failed (`AppChromeBudgetTests.resetLatency`, `BENCH app-reset` p95 2512.8 ms), 0 skipped, no test-host restart. Every global-hotkeys test passed |

  The one skip on the development machine predates this feature. CI runs it.

  `0bfafec` and `4810369` change only `.github/workflows/ci.yml`: `make -k test`, so a failing
  package suite no longer stops the app bundle, and a step that prints the app bundle's `BENCH`
  lines from the result bundle. Their `App` and `Packages` are byte-identical to `679112b`.

**Measured NFRs** (spec §6). The rule is: measured inside the gated suite on the CI runner; a
developer-machine figure is labelled and does not close the row.

| Aspect | Target | Measured |
|---|---|---|
| Press received → new state and confirmation (AC-01, AC-02) | ≤ 100 ms p95 | **CI: p95 0.17 ms and 0.35 ms, n = 20** (runs 50616313127 and 50615133275, `BENCH shortcut-press`). Archive CI: 0.19 ms (run 50607829599), 0.16 ms (run 50610072661). Developer machine: 0.08 ms. In the test host against the recording registrar: the span starts at the registrar's raw event and ends when the press has been handled — the session's new state set and the confirmation handed to the presenter. The system service's delivery and the menu-bar title's redraw are outside it |
| Work added to launch — claiming both (AC-09) | ≤ 20 ms on the main thread | **CI: p95 0.002 ms and 0.005 ms, n = 20** (runs 50616313127 and 50615133275, `BENCH shortcut-claim`). Archive CI: 0.002 ms in both runs. Developer machine: 0.001 ms. It times the controller around the double's `claim(_:)`; `SystemHotKeyRegistrar`'s registration and clash check are **unmeasured** |
| The system service's delivery of a press | — (outside FocusBar) | **Unmeasured** — needs the real app |
| Confirmation lifetime and focus (AC-03, AC-05, AC-14) | 2 s, 4 s with the notice, dismissed at the lapse; 0 focus changes | Read from an injected clock (`ShortcutConfirmationTests`). The real panel is constructed in the test host and never becomes key or main, never activates the app and ignores the mouse. Focus over a real full-screen app is unmeasured |
| Switch applied (AC-06) | ≤ 1 s; 0 held after off | Synchronous in `setEnabled`: the recording registrar holds both after on and none after off when the call returns (`enableAndAvailability`) |
| Released at quit (AC-09) | 0 held | `terminateReleases`; `quitBeforeTheClaimStaysReleased` for a quit before the launch claim and a reset finishing during the quit |
| Key presses observed (AC-08) | 0 others; 0 prompts | Structural: `KeyPrivacyTests` scans `App/FocusBar` for key monitors and event taps, and proves it flags a seeded one. The prompt half is **unmeasured** — needs the real app |
| Status honesty (AC-07) | 0 shown available while not held | the substitute fails each combination in turn (`enableAndAvailability`) |
| Accidental finish (AC-02, AC-05) | 0 | the press sequence × timer state matrix in `ShortcutPressInterpreterTests`, plus the controller's queued and deferred cases |

**Not this feature's row, observed on this PR's runs.** `app-chrome-settings` spec §6 gives the
removal of all local data ≤ 2 s p95. Its FocusData benchmark measured, run by run on PR #1:
2237.3, 2403.8, 2105.8 and 2650.9 ms (failed), 1532.2 ms (passed), 2480.6 ms (failed). On the same runner image it
measured 1158.3 ms (run 50607829599) and 1026.4 ms (run 50610072661) in the archive repository,
and about 660 ms on the development machine. The app bundle's whole-reset benchmark
(`AppChromeBudgetTests.resetLatency`) ran three times on this repository's runner: 2512.8 ms
(failed, run 50615133275), 1446.9 ms and 1842.4 ms (passed, runs 50616313127 and 50616893442),
against 1047.6 and 1068.7 ms in the
archive runs and 659.5 ms on the development machine. No FocusData file differs between `0b4b47b`
and `679112b`. In the failing runs FocusData's other benchmarks were slower too: the whole
FocusData suite took 47.4–58.3 s against 25.2–27.6 s in the archive runs, and `recordTaskName`'s
p95 was 2.96–4.35 ms against 0.93–1.02 ms; in the passing run the suite took 34.7 s. The runner's
speed varies from run to run by more than the budget's margin. The budget is unchanged (§11).

---

## 7. Independent review

**Three clean-context rounds, PASS**
([`docs/features/global-hotkeys/_review/review-2026-12-20.md`](../../../docs/features/global-hotkeys/_review/review-2026-12-20.md)).

- **Round 1** reviewed the whole feature, T1–T13 (`73bf853..9844f5c`). It traced all five user
  stories and all 15 acceptance criteria to code and a test, and found **10 issues: 2 major, 8
  minor.**
- **Round 2** reviewed the fixes (`9844f5c..a1f4266`): 8 resolved, F2 partly, and **1 new minor
  issue** (N1).
- **Round 3** reviewed round 2's fix (`a1f4266..acf2e8b`): `REVIEW_CLEAN`, with one nit (a test's
  display name), fixed with the record. Every code fix was therefore seen by the reviewer.

| # | Severity | Defect | Fix |
|---|---|---|---|
| F1 | major | Quitting released both combinations, but the launch claim still waiting on the restore, or a reset finishing during the quit, could take them back | a termination latch: `releaseAll()` sets `isTerminating`, and `setEnabled(true)` stays off after it |
| F2 | major | "No shortcut during protected typing" was stated as fact; hot keys may still arrive under secure input | every text says "may": the adapter doc, the settings text, the user guide, spec AC-08, §2 and AC-03, `CONTEXT.md`, the SAD, the test plan |
| F3 | minor | `UCKeyTranslate` was passed the dead-keys bit index, not the mask | `kUCKeyTranslateNoDeadKeysMask` |
| F4 | minor | Between the wake notification and the `Task` that began the realignment, a press could act on the timer's state from before sleep | `beginWakeRealignment()` makes the wake pending synchronously; the observer delivers with `queue: nil` and no hop, falling back to the main queue off the main thread |
| F5 | minor | The lapse timer, not the key-down, decided a late-handled second press: a press that went down inside the window asked again | the lapse is deferred while a queued finish press with a key-down inside the window waits |
| F6 | minor | The claim benchmark timed the test double, not the real adapter | the docs and the test plan say both spans measure FocusBar's own share only |
| F7 | minor | `waitsForTheWake` passed with the wake gate removed | the rig restores a 10 s focus and advances 300 s; the press must find overtime |
| F8 | minor | No controller test for finishing overtime or recording a partial focus | `overtimeFinish`; `finishFlow` checks the recorded partial focus |
| F9 | minor | `SystemHotKeyRegistrar.releaseAll()` was dead code with a doc saying it ran at termination | deleted; releasing the last combination removes the event handler |
| F10 | minor | The `segmentGeneration` doc said it never moves within a segment; `reconcile` always moves it | the doc names the exception and its effect: a pending finish lapses across a wake |
| N1 | minor | A press queued behind a wake still acted after the switch went off or the quit began, up to 2 s later | `handle(_:)` checks the switch again after the wait |

**Why it took three rounds.** F1 and N1 were one class: something true when it was checked
stopped being true before the action — the quit's release (F1), then the switch itself (N1). F1's
fix made the quit refuse every later claim, but a press already queued behind the wake was a
different path to the same state, and only reading the queue found it. F2 was the other kind: a
claim about macOS the code could not back. Its first fix corrected the cited places, and round 2
found the same sentence still in the spec, the SAD and `CONTEXT.md`.

---

## 8. Verification — it actually runs

**Run against the real app:** nothing. The app was not launched. Launching this build on the
development machine would claim the owner's real ⌃⌥⌘P and ⌃⌥⌘F and read and write their real store
and preferences.

**Covered by tests in the test host:**

- Every press through the controller, with the recording registrar standing in for the system
  service: start, pause, resume, start next, end early, finish overtime, every refusal, the queue,
  the wake wait and its bound, the deferred lapse, the switch, the quit latch.
- The launch: no claim before the restore, a saved off honoured, a launch without the history still
  claiming; the reset turning the switch back on; the quit releasing before it replies.
- The confirmation's lifetimes on an injected clock, and the real `NSPanel`'s window properties.
- The settings section rendered inside the wired settings window; the popover's hints.
- The structural privacy scan.

**Deferred (honest):**

- **Real presses of ⌃⌥⌘P and ⌃⌥⌘F from another app**, and the system service's delivery latency.
- **The confirmation over a full-screen app**, on the screen that holds the pointer, without taking
  focus.
- **VoiceOver reading the confirmation.**
- **Presses during secure keyboard entry and in a password field.** This decides whether the "may
  not work" texts can drop "may".
- **Labels after switching to a non-US layout**, and to one without Latin letters.
- **That no permission prompt appears.**
- **That `CopySymbolicHotKeys` detects a clash** with an enabled system shortcut.
- **The real `SystemHotKeyRegistrar` claim time.**
- **The squashed commit ran on one host.** CI ran the feature branch, whose `App` and `Packages`
  are byte-identical to `679112b`. The commit itself has not run on the CI runner.

---

## 9. Release status — **reviewed, PR open, not merged**

| Step | State |
|---|---|
| Implementation | ✅ T1–T13, `46f90ae` … `9844f5c` on `sdd/global-hotkeys` |
| Review | ✅ PASS, three rounds; fixes `70ddfb1`, `a1f4266`, `acf2e8b`; record `c56f2fd` (§7) |
| Gate (`make vet && make test`) | ✅ at `679112b` and `86d3515` on the development machine; ✅ CI on PR #1, run 50616313127 (`875b8d3`); every other run red only on `app-chrome-settings`' reset budget (§6) |
| Changelog | ✅ `CHANGELOG.md` `[Unreleased]`; `docs/features/global-hotkeys/changelog.md` |
| PR | ✅ PR #1, open |
| Merge to `main` | — not merged; the owner's decision |
| Tag | — none |
| Patch series | ✅ structure verified through this part (`verify-patch-series.sh --skip-gate`); earlier parts' gates not re-run |

- **Migration / rollback:** no schema change and no new entitlement. One new preference key,
  `global-hotkeys.enabled`; absent means on. To roll back, revert; an earlier build ignores the key.
  A quit releases both combinations, so nothing is left held.
- **About this part's commit:** `679112b` carries the source change for `App` and `Packages` from
  `0b4b47b` to the feature branch at `86d3515`. The feature changes no other source path.
  `App` and `Packages` are byte-identical to `86d3515`. One line in it is not the feature's own: a
  commit hash inside a comment in `SessionPersistenceCoordinatorTests.swift`, renamed by the history
  rewrite below.
- **The repository was re-created on 2026-12-20.** The author e-mail addresses were rewritten in
  the whole history and the result published as a new public repository; the old one is kept
  private as `focusbar-archive`. Every commit hash changed. PR numbers #1–#18 cited by earlier
  parts are the archive's; PR #1 here is the new repository's. Hash citations in the tracked docs
  were moved to the new hashes; the old → new map is
  [`docs/history/commit-map-2026-12-20.tsv`](../../../docs/history/commit-map-2026-12-20.tsv), and
  the procedure is in [`docs/history/2026-12-20-author-email-rewrite.md`](../../../docs/history/2026-12-20-author-email-rewrite.md).

---

## 10. Evidence index

| Item | Value |
|------|-------|
| Milestone | Month 6 (`v1.0.0`), not released — `[Unreleased]` |
| Source commits | `46f90ae` … `9844f5c` (T1–T13), `70ddfb1`, `a1f4266`, `acf2e8b` on `sdd/global-hotkeys` |
| This part's commit | `679112b` (base `0b4b47b`), 51 files, +3305 / −74 |
| **Archived patch** | [`../patches/part16.patch`](../patches/part16.patch) · [`../diffs/code.diff`](../diffs/code.diff) · [`../15-patch.md`](../15-patch.md) |
| Spec · SAD · ADRs | `docs/features/global-hotkeys/` — `spec.md`, `sad.md`, `adr/0001`–`0005` |
| Review record | `docs/features/global-hotkeys/_review/review-2026-12-20.md` (PASS) |
| Task outcomes | `docs/features/global-hotkeys/tasks/t1`–`t13` |
| User guide | `docs/user-guide/global-shortcuts.md` |
| CI | archive runs 50607829599, 50610072661; PR #1 runs 50613967351, 50614869988, 50615133275, 50616313127, 50616893442 |
| Gate | `make vet && make test` → exit 0 — FocusCore 89, FocusData 88, app bundle 988 (987 passed, 1 skipped), no test-host restart |
| Benchmarks | `BENCH shortcut-press`, `BENCH shortcut-claim` (`GlobalShortcutBudgetTests`) |

---

## 11. Known issues & what's next

**Owed from this part:**

- **Nothing of it was seen in the running app.** The eight checks under §8 "Deferred" need a manual
  pass before the release is tagged.
- **Whether the shortcuts work during protected typing is not known.** The settings window, the
  user guide and the spec say "may not work" until the manual check decides it.
- **The real adapter is unmeasured and untested.** `SystemHotKeyRegistrar` and
  `SystemKeyLabelProvider` never run in the test host; the F3 and F9 fixes in them have no test. The
  press and claim budgets measure FocusBar's own share only.
- **T6 (the key labels) has no recorded red run.**
- **A press during a wake's catch-up waits up to 2 s, then is refused** and has to be pressed again.
  The 2 s is the author's choice.
- **The reset budget is flaky on the new repository's CI runner.** Its two benchmarks — the
  FocusData removal and the whole reset in the app bundle — have a 2 s budget. The removal failed
  it in five of the six PR #1 runs and attempts that reached it (p95 2105.8–2650.9 ms) and passed
  once (1532.2 ms); the whole reset failed once (2512.8 ms) and passed twice (1446.9, 1842.4 ms).
  The archive repository's runs on the same image measured about 1.0–1.2 s. A red run there can be the
  runner alone. The budget belongs to `app-chrome-settings` spec §6 and was not changed. What a
  run that fails only on it should mean is the owner's decision.
- **The app bundle's `BENCH` lines left the CI log when the duplicate job was removed** and are
  printed again from the result bundle by a separate step. `.github/workflows/ci.yml` is outside the
  patch sequence.

**Carried forward from the preceding parts, still open:**

- **Nothing of `app-chrome-settings` was seen in the running app** — the Dock icon, a real login,
  the approval path, VoiceOver on the menu-bar item, a notification click with the Dock icon on,
  Escape on the reset confirmation, a Finder launch with the Dock icon on. **Its round-2 fixes were
  not independently re-reviewed.** **A ⌘-Tab switch-in within 2 s of the launch opens nothing.**
  **A quit during a reset can take up to 20 s.** **A settings commit that hangs blocks a reset.**
  **The completeness test names `SchemaV4`.**
- **No independent review** of the fixes in the three parts before that (the note prompt's read and
  the retried task name; the three debts; the five real-app fixes of `v0.5.0`). **None of those
  code fixes was seen in the running app.**
- **The note prompt still reads the whole history on every popover open**, about 23 ms per 1000
  sessions on the development machine. **A production conformer of `SessionEnrichmentStoring` that
  does not override `resolvedSessionIDs`** falls back to one read per session unnoticed.
  **Kept task names are lost on quit.**
- **The 2000 ms upgrade budget is not enforced at runtime**; **launch blocks the main thread for up
  to 10 s** on a hung store open; **an abandoned open keeps running**; **only the note has an exit
  test.**
- **Other views were not audited** for content that takes the size it is offered; **the settings
  window does not scroll** — it now has one more section, Global shortcuts; **the global mouse
  monitor** rests on the owner's run, not a test; **the note prompt names an untitled session "your
  last focus", in quotes**; **`menu-bar-mvp` AC-08's wording is the author's.**
- **The author-default decisions of `today-worklog`** remain open to the owner — first among them,
  overtime inflated by a sleeping Mac counts towards the day's total.
- **The suite was not audited for sleeper-double races** beyond the two fixed before.
- **Toggle render sites are proven in CI only**, and a count only a bridging host can check can go
  stale unnoticed. This part added such a count (`HostedToggleBridging.globalShortcutsSectionButtons`),
  and it is the one that failed on CI first (§6).
- **Why CI was red from August is not known.** **`.github/workflows/ci.yml` is outside the patch
  sequence.**
- **The report contract's later-part check does not run on the development machine** (`rg` is not
  installed there, and the script passes without it).
- **The VoiceOver pass.** Owed since Part 1, now including the shortcut confirmation.
- **Unmeasured:** notification delivery latency; the Today side's drawing time; the real
  pasteboard write's duration; the `SchemaV3 → SchemaV4` migration's duration; settings-window
  first paint; the Dock icon's appearance; the system hot-key service's delivery and registration
  (this part).
- **Untestable seams, accepted:** the notification delegate method bodies, the focus picker's
  rendered start buttons, the note prompt's Save click, the `AppDelegate` activation and launch
  callbacks, the alert's modal key handling. This part adds the system hot-key adapter and the real
  layout lookup.
- **Dogfood KPIs:** session-flow's and today-worklog's 14-day windows have not run — `v0.5.0` was
  tagged without its; the `v0.2.0` KPI is unmet. Tags `v0.2.0` and `v0.3.0` do not exist.
- **The app-bundle wall-clock benchmarks are not isolated from cross-suite interleaving.** This now
  includes `BENCH shortcut-press` and `BENCH shortcut-claim`.
- **settings-presets AC-12 residency test residuals**; **`session-persistence` spec §8 open
  questions** (F18, F19, F20/F63, F161); **two FocusBar instances at once remains undefined**, now
  including which of them the shortcuts reach.

**Cleared in this part:** none of the carried items.

Restated from the preceding parts' §11 and not re-verified item by item. Nothing in this part's diff
touches them except where noted above.
