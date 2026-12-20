import Foundation
@testable import FocusBar

/// A `GlobalShortcutRegistering` that grants every claim unless `outcomes` says otherwise, records
/// what it holds, and delivers key events only for held shortcuts — as the system service does.
@MainActor
final class RecordingShortcutRegistrar: GlobalShortcutRegistering {
    var onEvent: ((ShortcutKeyEvent) -> Void)?
    /// The availability a claim of each shortcut returns; absent means `.available`.
    var outcomes: [GlobalShortcut: ShortcutAvailability] = [:]
    private(set) var held: Set<GlobalShortcut> = []
    private(set) var claimCount = 0

    func claim(_ shortcut: GlobalShortcut) -> ShortcutAvailability {
        claimCount += 1
        let outcome = outcomes[shortcut] ?? .available
        if outcome == .available { held.insert(shortcut) } else { held.remove(shortcut) }
        return outcome
    }

    func release(_ shortcut: GlobalShortcut) { held.remove(shortcut) }

    /// Delivers `event` as the service would: dropped unless its shortcut is held.
    func emit(_ event: ShortcutKeyEvent) {
        guard held.contains(event.shortcut) else { return }
        onEvent?(event)
    }
}

/// A `KeyLabelProviding` with a fixed layout: `characters` maps a key code to what it types.
@MainActor
final class FixedKeyLabelProvider: KeyLabelProviding {
    var characters: [UInt32: String]
    var onChange: (() -> Void)?

    init(characters: [UInt32: String] = [0x23: "p", 0x03: "f"]) { self.characters = characters }

    func character(forKeyCode keyCode: UInt32) -> String? { characters[keyCode] }

    /// Simulates an input-source switch.
    func change(to characters: [UInt32: String]) {
        self.characters = characters
        onChange?()
    }
}

/// A `ConfirmationPresenting` that records every shown (and so announced) text.
@MainActor
final class RecordingConfirmationPresenter: ConfirmationPresenting {
    private(set) var shown: [String] = []
    private(set) var isShowing = false

    func present(_ text: String) {
        shown.append(text)
        isShowing = true
    }

    func dismiss() { isShowing = false }
}

/// A `DelayScheduling` driven by hand: `advance(by:)` runs every action whose delay has elapsed.
@MainActor
final class ManualDelayScheduler: DelayScheduling {
    private var now: Duration = .zero
    private var pending: [(id: Int, due: Duration, action: @MainActor () -> Void)] = []
    private var nextID = 0

    func schedule(after delay: Duration, _ action: @escaping @MainActor () -> Void) -> ScheduledDelay {
        nextID += 1
        let id = nextID
        pending.append((id, now + delay, action))
        return ScheduledDelay { [weak self] in self?.pending.removeAll { $0.id == id } }
    }

    func advance(by duration: Duration) {
        now += duration
        let due = pending.filter { $0.due <= now }.sorted { $0.due < $1.due }
        pending.removeAll { $0.due <= now }
        for item in due { item.action() }
    }
}

extension AppComposition.GlobalShortcutDependencies {
    /// Doubles for all four: no test claims the owner's real combinations, reads their input
    /// source, shows a panel over their screen or waits on a real clock.
    @MainActor
    static func forTesting(
        registrar: any GlobalShortcutRegistering = RecordingShortcutRegistrar(),
        labelProvider: any KeyLabelProviding = FixedKeyLabelProvider(),
        presenter: any ConfirmationPresenting = RecordingConfirmationPresenter(),
        scheduler: any DelayScheduling = ManualDelayScheduler()
    ) -> Self {
        Self(registrar: registrar, labelProvider: labelProvider, presenter: presenter, scheduler: scheduler)
    }
}
