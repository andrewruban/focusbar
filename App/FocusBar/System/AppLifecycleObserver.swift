import AppKit

/// Turns macOS lifecycle notifications into calls on the persistence coordinator (sad.md §5).
/// Wake only — there is no sleep hook. Launch and terminate are wired in
/// `AppComposition.wirePersistence` / `AppComposition.terminate`, not here (review round 18, F160).
@MainActor
final class AppLifecycleObserver {
    private let coordinator: SessionPersistenceCoordinator
    /// Safe to touch from `deinit` (nonisolated by Swift's rules): both are only ever read there,
    /// at teardown, never written concurrently with the `@MainActor` init path.
    nonisolated(unsafe) private let notificationCenter: NotificationCenter
    nonisolated(unsafe) private var wakeObserver: NSObjectProtocol?

    /// `notificationCenter` defaults to the real system channel wake notifications arrive on in
    /// production. It exists as a parameter so a test can inject a private `NotificationCenter()`
    /// instead: `NSWorkspace.shared.notificationCenter` is process-global, and two suites posting a
    /// wake notification to simulate one meant one suite's post could fire `realignAfterWake()` on
    /// another suite's live coordinator (review 2026-08-05 round 4, F51).
    init(
        coordinator: SessionPersistenceCoordinator,
        notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter
    ) {
        self.coordinator = coordinator
        self.notificationCenter = notificationCenter
        wakeObserver = notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            // `nil`, not `.main`: with a queue the block is enqueued and runs later, leaving a
            // window in which a shortcut press finds no realignment pending (global-hotkeys review
            // F4). With `nil` it runs inside `post`, on the posting thread.
            queue: nil
        ) { [weak self] _ in
            // Synchronously, not through a `Task` hop: the realignment must be pending before
            // anything else runs on the main actor — see `beginWakeRealignment()`. `NSWorkspace`
            // posts its wake notification on the main thread in practice, but does not document
            // it, so a post from any other thread hops to the main queue rather than trapping in
            // `assumeIsolated` (review round 2).
            guard Thread.isMainThread else {
                DispatchQueue.main.async { [weak self] in self?.coordinator.beginWakeRealignment() }
                return
            }
            MainActor.assumeIsolated {
                guard let self else { return }
                self.coordinator.beginWakeRealignment()
            }
        }
    }

    deinit {
        if let wakeObserver {
            notificationCenter.removeObserver(wakeObserver)
        }
    }
}
