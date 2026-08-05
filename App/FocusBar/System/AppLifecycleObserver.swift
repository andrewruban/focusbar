import AppKit

/// Turns macOS lifecycle notifications into calls on the persistence coordinator (sad.md §5).
/// Sleep/wake here (T8); launch/terminate added by T9/T11.
@MainActor
final class AppLifecycleObserver {
    private let coordinator: SessionPersistenceCoordinator
    /// Safe to touch from `deinit` (nonisolated by Swift's rules): the token is only ever removed
    /// there, at teardown, never read/written concurrently with the `@MainActor` init path.
    nonisolated(unsafe) private var wakeObserver: NSObjectProtocol?

    init(coordinator: SessionPersistenceCoordinator) {
        self.coordinator = coordinator
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in await self.coordinator.realignAfterWake() }
        }
    }

    deinit {
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
    }
}
