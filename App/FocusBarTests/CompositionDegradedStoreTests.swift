import Testing
import Foundation
import FocusCore
import FocusData
@testable import FocusBar

/// AC-10 closes with "FocusBar never silently presents an unsaved session as a protected one".
/// makeStoreContainer swallowed an on-disk container failure and returned an in-memory container,
/// so every later write SUCCEEDED: consecutiveFailures stayed 0, no notice could ever fire, and the
/// Engineer ran a whole day believing sessions were being saved while everything was discarded at
/// quit. sad.md §11's own mitigation for that risk row is the AC-10 notice — which the code never
/// delivered (review 2026-08-05, F02).
@MainActor
@Suite("A non-durable store announces itself (AC-10, F02)")
struct CompositionDegradedStoreTests {

    /// Exercises the production resolution path, but at an injected temp URL.
    ///
    /// Calling `makeStoreContainer()` bare used SwiftData's DEFAULT location, which on the
    /// unsandboxed test host is `~/Library/Application Support/default.store` — so `make test`
    /// wrote a real FocusBar session store outside any sandbox container, to a user-visible path
    /// shared with every other SwiftData app that takes the default. AC-08 says the data "lives
    /// only inside FocusBar's private sandbox container [and] is never written to a shared or
    /// user-visible location" (review 2026-08-05 round 2, F27).
    @Test("the composition reports whether the store it built is durable")
    func containerReportsDurability() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-composition-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) } // review round 11, R11-9
        let url = dir.appendingPathComponent("store.sqlite")

        let resolved = try AppComposition.makeStoreContainer(url: url)

        // On a healthy test host the on-disk container builds fine.
        #expect(resolved.isDurable)
        #expect(FileManager.default.fileExists(atPath: url.path),
                "the resolution must honour the injected URL — otherwise this test is writing somewhere else")
    }

    /// The guard that keeps F27 from coming back: no test may leave a store at SwiftData's default
    /// location. Scoped to a store carrying THIS feature's entities, so an unrelated app's
    /// `default.store` cannot fail the suite.
    @Test("the test run leaves no FocusBar store outside a sandbox container")
    func testRunWritesNoStoreToTheDefaultLocation() throws {
        let appSupport = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false
        )

        // All three companions, not just `default.store`. A freshly created SwiftData store keeps
        // its schema in the -wal until a checkpoint (normally at process close), so a leak created
        // by *this* run leaves the main file effectively empty — checking it alone deferred
        // detection to the next run, and test ordering could put this case before the leaking one
        // (review 2026-08-05 round 3, F40).
        let candidates = ["default.store", "default.store-wal", "default.store-shm"]
            .map(appSupport.appendingPathComponent)

        for stray in candidates where FileManager.default.fileExists(atPath: stray.path) {
            // `.mappedIfSafe` rather than a full read: an unrelated app's `default.store` is
            // routinely hundreds of MB, and this guard has no business loading all of it into
            // memory. `try?` rather than `try`: if the file is unreadable for a reason that has
            // nothing to do with FocusBar (another process holds an exclusive lock, a permissions
            // quirk), that must not redden this gate — it isn't evidence of a leak, just of a file
            // this guard cannot inspect (review 2026-08-05 round 4, F49).
            guard let bytes = try? Data(contentsOf: stray, options: .mappedIfSafe) else { continue }
            // A store file is a SQLite db; the entity tables are named Z<ENTITY>. `ZSTOREDSETTINGS`
            // added (review round 4, F18): a settings-only container leak — possible since T14
            // (`AppComposition.makeStores(from:)`) — would otherwise carry no session entity at all
            // and slip past this guard undetected.
            let holdsOurEntities = bytes.range(of: Data("ZSTOREDFOCUSSESSION".utf8)) != nil
                || bytes.range(of: Data("ZSTOREDLIVESNAPSHOT".utf8)) != nil
                || bytes.range(of: Data("ZSTOREDSETTINGS".utf8)) != nil
            #expect(holdsOurEntities == false, """
                \(stray.path) holds FocusBar's entities, so something resolved SwiftData's default \
                location instead of the sandbox container (AC-08). Delete the file and find the caller.
                """)
        }
    }

    @Test("a coordinator told its store is not durable warns at the next popover open, correctly attributed (AC-11)")
    func degradedStoreQueuesHistoryUnavailableNotice() async throws {
        let container = try makeTestContainer()
        let controller = SessionController(clock: TestClock())
        let coordinator = AppComposition.makePersistence(
            controller: controller,
            store: SessionStore(container: container),
            settingsStore: SettingsStore(container: container),
            enrichmentStore: NoOpSessionEnrichmentStoring(), worklogStore: UnavailableWorklogStore(), localDataResetter: UnavailableLocalDataResetter(), clock: SystemClock(), storeIsDurable: false
        )

        // Nothing has failed — an in-memory store accepts every write happily. That is exactly the
        // trap: without this signal the Engineer is never warned.
        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(30))
        #expect(coordinator.consecutiveFailures == 0, "the in-memory store does not fail writes")
        // AC-11's "does not block" clause (review 2026-08-22, F9): a degraded store must not
        // prevent the Engineer from actually using the app. Asserted explicitly here, not just
        // implied by `start` not crashing.
        #expect(controller.state == .focus(remaining: .seconds(1500)), "focus must still start against a degraded store")

        await coordinator.refreshPendingNotice()
        // T8 misattribution fix: the truth is that the history could not be opened and has not
        // been discarded — not that the current session may not be saved (spec AC-11).
        #expect(coordinator.pendingNotice == .historyUnavailable,
                "history that could not be opened must be reported as such, not as a session-write failure")
        #expect(NoticeBannerView.text(for: .historyUnavailable) != NoticeBannerView.text(for: .writeFailure))

        // The rhythm can still be edited in-memory, too — a `SettingsController` commit against
        // the same degraded coordinator must not block or throw (F9).
        let settingsController = SettingsController(loaded: AppSettings(
            focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
            longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
            overtimeEnabled: true, autoStartEnabled: false
        ))
        settingsController.onCommit = { [weak coordinator] settings in await coordinator?.commitSettings(settings) ?? true }
        settingsController.selectPreset(.sprint)
        // `selectPreset` above already mutated `focusDuration` synchronously, before this commit
        // ever ran — the OLD assertion here (checking only `focusDuration`) could not fail from
        // anything on the commit path. AC-11's actual promise is that the edit is BOTH accepted in
        // memory AND its failure to persist durably is reported — assert the commit's own outcome
        // too (review round 7, R7-14).
        let committed = await settingsController.commitOnClose()
        #expect(committed == false, "AC-11: a commit against a degraded store must report it was not made durable")
        #expect(settingsController.focusDuration == RhythmPreset.sprint.focusDuration, "editing the rhythm in-memory must not be blocked by a degraded store")
        #expect(coordinator.pendingSettingsNotice == .settingsWriteFailure, "the settings-scoped seam must surface the write failure")

        withExtendedLifetime(controller) {}
    }

    @Test("a durable store raises no such warning")
    func durableStoreIsSilent() async throws {
        let container = try makeTestContainer()
        let controller = SessionController(clock: TestClock())
        let coordinator = AppComposition.makePersistence(
            controller: controller,
            store: SessionStore(container: container), settingsStore: nil,
            enrichmentStore: NoOpSessionEnrichmentStoring(), worklogStore: UnavailableWorklogStore(), localDataResetter: UnavailableLocalDataResetter(), clock: SystemClock(), storeIsDurable: true
        )

        controller.start(focusDuration: .seconds(1500), title: nil)
        try await Task.sleep(for: .milliseconds(30))
        await coordinator.refreshPendingNotice()
        #expect(coordinator.pendingNotice == nil)
        withExtendedLifetime(controller) {}
    }
}
