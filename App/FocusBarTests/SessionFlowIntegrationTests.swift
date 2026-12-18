import Testing
import Foundation
import UserNotifications
import FocusCore
import FocusData
@testable import FocusBar

/// T15: app-bundle integration tests for session-flow — real composition-root entry points
/// (`AppComposition.resolveLaunchStores`, and — as of review round 2, R2-F1 — `wireNotificationAndSound`
/// itself, not a hand-built `NotificationManager` standing in for it). Most AC-07/08/09/10 tests
/// below construct their `NotificationManager`/`SoundPlayer` directly and register them via
/// `coordinator.addObserver`, deliberately — they are exercising the coordinator's live-vs-reconciled
/// dispatch and the staleness token, not the composition wiring itself. The wiring path is proven
/// by the tests that call `wireNotificationAndSound`: `wireNotificationAndSoundInstallsItselfAsTheNotificationDelegate`
/// pins the delegate, and `wireNotificationAndSoundWiresBothObserversTheControllerAndTheMuteStore`
/// pins the observers, the controller and the mute store (review round 9, R9-F1 — the delegate
/// test alone was once described as proving the whole path, while four one-line deletions in it
/// passed). The rest that go through it do so because what they pin is wiring too: the tap for each
/// action through the installed delegate (`delegateEntryTapIssuesItsOwnCommand(tap:)`, review round
/// 11, R11-F3) and the notifier's `transitionFanOut`, on both the tap and the delivery side
/// (`staleTapDuringAnInFlightWriteIsANoOp`, R11-F5; both users of the
/// `completionFannedOutBehindLaterCommands` setup, R12-F1/F8) — each of these fails with the
/// `transitionFanOut` assignment deleted. `currentTapWorksWhileTheStoreIsFailing` (R12-F2) also goes
/// through it, but what it pins is the coordinator's side: the fan-out gate reopens after a failed
/// write. A positive test, it passes with that assignment deleted, so it is not one of its guards
/// (corrected, review round 14, R14-T1). No count is kept here — a count goes stale on the next such
/// test (review round 13, R13-S3).
@MainActor
@Suite("session-flow — app-bundle integration (T15)")
struct SessionFlowIntegrationTests {

    // MARK: R2-F1 — wireNotificationAndSound actually installs the delegate

    @Test("wireNotificationAndSound installs the notifier as UNUserNotificationCenter's delegate — without this, a tapped notification action can never reach the app (AC-07/AC-09, review round 2 R2-F1)")
    func wireNotificationAndSoundInstallsItselfAsTheNotificationDelegate() async throws {
        let controller = SessionController(clock: TestClock())
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        let fakeCenter = FakeUserNotificationCentering()
        let enrichmentStore = FakeIntegrationEnrichmentStoring()

        let wiring = AppComposition.wireNotificationAndSound(
            coordinator: coordinator, controller: controller,
            enrichmentStore: enrichmentStore, notificationCenter: fakeCenter,
            soundPlayer: SpySystemSoundPlaying()
        )

        #expect(fakeCenter.delegate === wiring.notifier, "the real composition path must install the notifier itself as the delegate, or a tapped notification action has nowhere to go")
    }

    // MARK: R9-F1 — what else wireNotificationAndSound connects

    /// Everything `wireNotificationAndSound` connects besides the delegate, observed through the
    /// function itself (review round 9, R9-F1). Every other AC-07/AC-11 test builds its own notifier
    /// and player, so each of these one-line deletions in the function passed the full bundle
    /// (executed round 9): the notifier's `addObserver` (mutation WS-notif — the app never
    /// notifies), the player's (WS-sound — never sounds), `notifier.controller = controller`
    /// (NC-ctl — every tapped action a no-op), and the player built over a NoOp store instead of
    /// `enrichmentStore` (SND-noop — mute ignored).
    ///
    /// Barrier for the muted boundary: the unmuted boundary after it must play. Both players' Tasks
    /// are main-actor Tasks started from the coordinator's one fan-out context, and
    /// `MainActorSoundMuteStoring` never suspends off the main actor, so they run in order — the
    /// unmuted play landing proves the muted boundary's Task already ran (the premise
    /// `SoundPlayerTests.commandOriginNeverSounds` states).
    @Test("wireNotificationAndSound registers the notifier and the player, hands the notifier the controller, and builds the player over the given mute store (AC-07/AC-11, review round 9 R9-F1)")
    func wireNotificationAndSoundWiresBothObserversTheControllerAndTheMuteStore() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(
            AppSettings(
                focusDuration: .seconds(1), shortBreakDuration: .seconds(1), longBreakDuration: .seconds(1),
                focusesBeforeLongBreak: 4, overtimeEnabled: true, autoStartEnabled: false
            ),
            isLaunchSeed: true
        )
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring())
        let fakeCenter = FakeUserNotificationCentering()
        let soundSpy = SpySystemSoundPlaying()
        let muteStore = MainActorSoundMuteStoring()
        let wiring = AppComposition.wireNotificationAndSound(
            coordinator: coordinator, controller: controller,
            enrichmentStore: muteStore, notificationCenter: fakeCenter, soundPlayer: soundSpy
        )
        coordinator.attach(to: controller)

        // 1. A live overtime crossing reaches BOTH observers.
        controller.start(focusDuration: .seconds(1), title: "deep work")
        clock.advance(by: .seconds(1))
        controller.tick()
        let notified = await eventually { fakeCenter.addedRequests.count == 1 }
        #expect(notified, "the notifier wireNotificationAndSound builds must be registered with the coordinator — a live overtime crossing delivered nothing")
        let sounded = await eventually { soundSpy.playCount == 1 }
        #expect(sounded, "the player wireNotificationAndSound builds must be registered with the coordinator — a live overtime crossing played nothing")

        // 2. A tapped action reaches the controller — through the delegate this function installed,
        // entering where the OS's `didReceive` callback enters (review round 10, R10-F1).
        let overtimeID = try #require(wiring.notifier.currentActionableNotificationID, "sanity: the overtime notification is actionable")
        let delegate = try #require(fakeCenter.delegate as? NotificationManager, "sanity: the installed delegate is the notifier")
        let completed = await awaitCallback { resume in
            delegate.receiveTappedAction(
                notificationID: overtimeID, actionIdentifier: NotificationManager.finishOvertimeActionIdentifier,
                completion: { Task { @MainActor in resume() } }
            )
        }
        #expect(completed, "the delegate must call the OS's completion handler once the tap is handled")
        guard case .awaitingNext = controller.state else {
            Issue.record("a tapped Finish must reach the controller wireNotificationAndSound was given — the state is still \(controller.state)")
            return
        }

        // 3. Muted, the break's own timer boundary is silent...
        muteStore.muted = true
        controller.startNext() // → .breakRunning (a command: no sound either way)
        clock.advance(by: .seconds(1))
        controller.tick()      // → .awaitingNext(next: .focus), a live boundary
        // The player reads mute when its Task RUNS, not when the boundary fires, so mute must stay
        // on until that Task has run. The fan-out happens after the coordinator's store write, at a
        // time the test does not control; its notification landing shows it happened, and the
        // player's Task was enqueued in that same fan-out right behind the notifier's — so one
        // main-actor Task enqueued now runs after it.
        let breakEndNotified = await eventually { fakeCenter.addedRequests.count == 2 }
        try #require(breakEndNotified, "sanity: the break's own timer boundary must notify")
        await Task { @MainActor in }.value
        // 4. ...and unmuted, the next one plays — the barrier for step 3.
        muteStore.muted = false
        controller.startNext() // → .focus (a command)
        clock.advance(by: .seconds(1))
        controller.tick()      // → .overtime, a live boundary
        // The barrier is THIS boundary's own fan-out (its notification, then one drained Task), not
        // a play count: with mute ignored, the muted boundary's play alone reaches a count of 2
        // before this one lands — a count barrier passed mutation SND-noop.
        let overtimeNotified = await eventually { fakeCenter.addedRequests.count == 3 }
        try #require(overtimeNotified, "sanity: the second overtime crossing must notify")
        await Task { @MainActor in }.value
        #expect(
            soundSpy.playedSounds == [.focusEnd, .focusEnd],
            "the player wireNotificationAndSound builds must read the mute store it was given — silent on the muted break end (.breakEnd), playing on both overtime crossings (plays: \(soundSpy.playedSounds))"
        )
    }

    enum DelegateTap: String, CaseIterable, Sendable { case convertFromOvertime, finishFromOvertime, startNextFromAwaiting }

    /// Every action, entered where the OS's `didReceive` enters (review round 11, R11-F3). The
    /// wiring test above taps Finish only, so `receiveTappedAction` forwarding the Finish identifier
    /// in place of the tapped one (mutation TAP-hardFinish) passed the full bundle: "Start Break"
    /// would have issued a `finishOvertime()` the engine rejects from `.awaitingNext`, and "Convert
    /// to Break" would have finished instead. R10-F1's and R9-F1's recorded fixes both asked for a
    /// tapped `startNext`; this is where it lands. With auto-start off, each command reaches a
    /// state the other two would not reach from the same setup.
    @Test("a tap entering through the installed delegate issues its own action's command — Convert, Finish, and Start Break (AC-07, review round 11 R11-F3)", arguments: DelegateTap.allCases)
    func delegateEntryTapIssuesItsOwnCommand(tap: DelegateTap) async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(
            AppSettings(
                focusDuration: .seconds(1), shortBreakDuration: .seconds(300), longBreakDuration: .seconds(900),
                focusesBeforeLongBreak: 4, overtimeEnabled: tap != .startNextFromAwaiting, autoStartEnabled: false
            ),
            isLaunchSeed: true
        )
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring())
        let fakeCenter = FakeUserNotificationCentering()
        let wiring = AppComposition.wireNotificationAndSound(
            coordinator: coordinator, controller: controller,
            enrichmentStore: FakeIntegrationEnrichmentStoring(), notificationCenter: fakeCenter,
            soundPlayer: SpySystemSoundPlaying()
        )
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1), title: nil)
        clock.advance(by: .seconds(1))
        controller.tick() // live: .overtime, or .awaitingNext(.shortBreak) with overtime off
        let armed = await eventually { wiring.notifier.currentActionableNotificationID != nil }
        let notificationID = try #require(wiring.notifier.currentActionableNotificationID, "sanity: the live completion's notification is actionable (armed: \(armed))")

        let actionIdentifier: String
        switch tap {
        case .convertFromOvertime: actionIdentifier = NotificationManager.convertToBreakActionIdentifier
        case .finishFromOvertime: actionIdentifier = NotificationManager.finishOvertimeActionIdentifier
        case .startNextFromAwaiting: actionIdentifier = NotificationManager.startNextActionIdentifier
        }
        let delegate = try #require(fakeCenter.delegate as? NotificationManager, "sanity: the installed delegate is the notifier")
        let completed = await awaitCallback { resume in
            delegate.receiveTappedAction(
                notificationID: notificationID, actionIdentifier: actionIdentifier,
                completion: { Task { @MainActor in resume() } }
            )
        }
        try #require(completed, "the delegate must call the OS's completion handler once the tap is handled")

        switch tap {
        case .convertFromOvertime, .startNextFromAwaiting:
            guard case .breakRunning(.shortBreak, _) = controller.state else {
                Issue.record("\(tap.rawValue) must start the short break — got \(controller.state)")
                return
            }
        case .finishFromOvertime:
            #expect(controller.state == .awaitingNext(next: .shortBreak), "Finish must end the overtime and await the break — got \(controller.state)")
        }
        await coordinator.drainPendingOperations()
    }

    // MARK: AC-06 — SessionEnrichmentStore shares the one physical container

    @Test("SessionEnrichmentStore shares the SAME physical container as SessionStore/SettingsStore — the real production entry point (AC-06, mirrors settings-presets' AC-12 test)")
    func enrichmentStoreSharesOnePhysicalContainer() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("focusbar-sessionflow-makestores-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("store.sqlite")

        let (controller, _) = AppComposition.makeMenuBar(clock: TestClock())
        guard let (_, stores, coordinator) = AppComposition.resolveLaunchStores(controller: controller, clock: SystemClock(), url: url) else {
            Issue.record("resolveLaunchStores must succeed against a writable scratch URL")
            return
        }

        try await stores.session.saveLiveSnapshot(
            makeSnapshot(state: .focus(remaining: .seconds(1500)), capturedAt: Date()), markingPending: nil
        )
        try await stores.enrichment.recordTaskName("deep work")
        // Through the COORDINATOR `resolveLaunchStores` returned, not the store directly (review
        // round 7, R7-F2): dropping `enrichmentStore:` from its `makePersistence` call left every
        // enrichment write reporting `.saved` while writing nothing (spec §8, R2-F17), and no test
        // read enrichment behaviour through this coordinator. `makePersistence` now requires the
        // argument; this pins that the one it receives is THIS launch's store.
        let muteSaved = await coordinator.saveSoundMuted(true)

        // Reopen the SAME url from scratch, through wholly independent store instances — proving
        // the write landed in the one physical file `resolveLaunchStores` resolved, not a second,
        // undiscovered container.
        let reopened = try AppComposition.makeStoreContainer(url: url)
        let rereadSession = SessionStore(container: reopened.container)
        let rereadEnrichment = SessionEnrichmentStore(container: reopened.container)

        let liveSnapshot = try await rereadSession.loadLiveSnapshot()
        let names = try await rereadEnrichment.recentTaskNames()
        let rereadMuted = try await rereadEnrichment.loadSoundMuted()

        #expect(liveSnapshot != nil, "the session write must be visible through the one physical container")
        #expect(names == ["deep work"], "the enrichment write must be visible through the SAME physical container the session store used")
        #expect(muteSaved, "sanity: a durable launch's coordinator reports the mute write saved")
        #expect(
            rereadMuted,
            "a write through the launch coordinator must land in the launch's own enrichment store — false here means the coordinator was built over no store (or another one) and reported .saved for a write that never happened (R2-F17)"
        )
    }

    // MARK: AC-07 vs AC-08 — live completion notifies, a reconciled one never does

    @Test("a LIVE completion fires the notifier and the sound player (AC-07/AC-11), through the real wiring")
    func liveCompletionFiresNotifierAndSound() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        let fakeCenter = FakeUserNotificationCentering()
        let notifier = NotificationManager(center: fakeCenter)
        notifier.controller = controller
        let soundSpy = SpySystemSoundPlaying()
        let enrichmentStore = FakeIntegrationEnrichmentStoring()
        let sound = SoundPlayer(player: soundSpy, enrichmentStore: enrichmentStore)
        coordinator.addObserver(notifier.observe)
        coordinator.addObserver(sound.observe)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1), title: "deep work")
        clock.advance(by: .seconds(1))
        controller.tick() // live: crosses into overtime (MVP default overtime on)
        try await Task.sleep(for: .milliseconds(30))

        #expect(fakeCenter.addedRequests.count == 1)
        #expect(soundSpy.playCount == 1)
    }

    /// AC-07: "does not trigger a second notification for the same focus" — for the two actions
    /// the overtime notification offers, through the real controller and coordinator (review round
    /// 8, R8-F4). `NotificationManagerTests.observeIgnoresCommandOrigin` sent a `.command` event in
    /// `.overtime`, a state neither Finish nor Convert to Break produces: Convert lands in
    /// `.breakRunning`, Finish in `.awaitingNext`. Letting `.command` events in either of THOSE
    /// states through `observe` — with no delay at all — passed the full bundle (mutations M11c,
    /// M11d, executed round 8).
    ///
    /// The same holds for the completion sound (review round 9, R9-F4): round 8 attached no player
    /// here, and letting a `.command` event in `.awaitingNext` sound passed (mutation S-d) — Finish
    /// replayed the focus-end sound. A spy player is registered alongside the notifier.
    ///
    /// Barrier: after the command, the break runs out on a `tick()` — a `.timer` boundary that
    /// must notify. Its delivery proves the command's observer Tasks already ran, on the premise
    /// `observeIgnoresCommandOrigin` states (the fakes never suspend off the main actor; FIFO start
    /// order is sufficient, not shown necessary — review round 18, R18-Q1); a leaked delivery would
    /// therefore already be in the list. The player's Task for the break's boundary is enqueued in
    /// that same fan-out right behind the notifier's; one further drained main-actor Task puts its
    /// play in the list too — the same PREMISE, sufficient, not shown necessary (labelled, review
    /// round 19, R19-Q2).
    @Test(
        "Finish / Convert to Break after an overtime notification deliver no notification or sound of their own — only the next timer boundary does (AC-07/AC-11, review round 8 R8-F4, round 9 R9-F4)",
        arguments: ["finishOvertime", "convertToBreak"]
    )
    func overtimeActionsDoNotNotifyAgain(action: String) async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(
            AppSettings(
                focusDuration: .seconds(1), shortBreakDuration: .seconds(1), longBreakDuration: .seconds(1),
                focusesBeforeLongBreak: 4, overtimeEnabled: true, autoStartEnabled: false
            ),
            isLaunchSeed: true
        )
        let coordinator = SessionPersistenceCoordinator(store: SpySessionStoring())
        let fakeCenter = FakeUserNotificationCentering()
        let notifier = NotificationManager(center: fakeCenter)
        notifier.controller = controller
        let soundSpy = SpySystemSoundPlaying()
        let sound = SoundPlayer(player: soundSpy, enrichmentStore: MainActorSoundMuteStoring())
        coordinator.addObserver(notifier.observe)
        coordinator.addObserver(sound.observe)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1), title: "deep work")
        clock.advance(by: .seconds(1))
        controller.tick() // live: the focus crosses into overtime
        let overtimeNotified = await eventually { fakeCenter.addedRequests.count == 1 }
        try #require(overtimeNotified, "sanity: the live overtime crossing must notify")

        if action == "finishOvertime" {
            controller.finishOvertime() // → .awaitingNext(next: .shortBreak), auto-start off
            controller.startNext()      // → .breakRunning — also the Engineer's own command
        } else {
            controller.convertToBreak() // → .breakRunning
        }
        guard case .breakRunning = controller.state else {
            Issue.record("sanity: \(action) must leave a break running, got \(controller.state)")
            return
        }
        clock.advance(by: .seconds(1))
        controller.tick() // live: the break runs out → .awaitingNext(next: .focus), notifies

        let barrierDelivered = await eventually { fakeCenter.addedRequests.count >= 2 }
        #expect(barrierDelivered, "the break's own timer boundary must notify — without it the assertion below cannot tell 'ignored' from 'not yet run'")
        #expect(
            fakeCenter.addedRequests.map(\.content.categoryIdentifier) == ["session-flow.overtime", "session-flow.awaitingFocus"],
            "\(action) is the Engineer's own action on the overtime notification — it must add no notification of its own. Delivered: \(fakeCenter.addedRequests.map(\.content.categoryIdentifier))"
        )
        await Task { @MainActor in }.value
        #expect(
            soundSpy.playedSounds == [.focusEnd, .breakEnd],
            "\(action) must play no sound of its own — only the overtime crossing (focus-end) and the break's own end (break-end) do. Played: \(soundSpy.playedSounds)"
        )
    }

    @Test("a RECONCILED completion (restore, app was closed) fires NEITHER the notifier NOR the sound player, though the session is still recorded (AC-08)")
    func reconciledCompletionFiresNeitherNotifierNorSound() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_700_010_000))
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        // Overtime OFF, planned 1500s, captured long enough ago that the focus finished while closed.
        await store.setStubbedSnapshot(Snapshot(
            schemaVersion: TimerEngine.currentSchemaVersion,
            state: .focus(remaining: .seconds(1500)),
            latched: LatchedSettings(
                focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
                longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4, overtimeEnabled: false
            ),
            cycle: Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase),
            capturedAt: Date(timeIntervalSince1970: 1_700_008_000),
            title: "deep-work block"
        ))
        let fakeCenter = FakeUserNotificationCentering()
        let notifier = NotificationManager(center: fakeCenter)
        notifier.controller = controller
        let soundSpy = SpySystemSoundPlaying()
        let enrichmentStore = FakeIntegrationEnrichmentStoring()
        // review round 4, R4-F4: the coordinator is built WITH the enrichment store. Without it,
        // `performEnrichmentWrite` short-circuited on its nil-store guard, so
        // `FakeIntegrationEnrichmentStoring.recordedNames` could never populate and the assertion
        // round 3 asked for was not merely missing — it was impossible to write here.
        let coordinator = SessionPersistenceCoordinator(store: store, enrichmentStore: enrichmentStore)
        let sound = SoundPlayer(player: soundSpy, enrichmentStore: enrichmentStore)
        coordinator.addObserver(notifier.observe)
        coordinator.addObserver(sound.observe)
        coordinator.attach(to: controller)

        await coordinator.restore()
        try await Task.sleep(for: .milliseconds(30))

        #expect(await store.recordedSessions.count == 1, "sanity: the reconciled focus IS recorded normally")
        #expect(fakeCenter.addedRequests.isEmpty, "AC-08: no notification for a reconciled completion")
        #expect(soundSpy.playCount == 0, "AC-08: no sound for a reconciled completion")

        // AC-04/AC-08 (review round 4, R4-F4): the focus completed across a full quit/relaunch, so
        // no in-memory intent survives — `restore()` must fall back to the engine's own restored
        // `emitted.title` to get the name into recent-task history. The stubbed snapshot carries
        // "deep-work block", so this fallback is the ONLY thing that can satisfy this assertion;
        // before it was asserted, deleting `?? emitted?.title` left the whole gate green.
        #expect(
            await enrichmentStore.recordedNames == ["deep-work block"],
            "a focus reconciled across a relaunch must still record its name into recent-task history — the in-memory intent is gone, so the restored session's own title is the only source"
        )
    }

    enum ReconcilePath: String, CaseIterable, Sendable { case wake, relaunch }

    /// AC-08 past the reconcile itself (review round 10, R10-F3). A reconcile is silent because the
    /// coordinator realigns `lastCase` to the reconciled state; the NEXT `tick()` — which always
    /// reports a state change — then reads as no transition. Delete that realignment in
    /// `performWakeRealignment` (mutation W-lastCase) and the first tick after wake looked like a
    /// live `.focus` → `.overtime` crossing: a "Focus complete" notification with Finish / Convert
    /// and the focus-end sound, for a focus that ended while the lid was closed. The full bundle
    /// passed, because every test of a reconcile asserted right after it and none ticked. Overtime
    /// ON here, the production default — a reconcile into `.overtime` records nothing, so only the
    /// fan-out can observe it. `restore()`'s own realignment is the sibling, covered by `.relaunch`.
    ///
    /// Barrier for "nothing fired": a later live boundary that MUST notify and sound (the break's
    /// end), then one drained main-actor Task. PREMISE (labelled, review round 19, R19-Q2 — this
    /// stated it as fact): observer Tasks start in fan-out order from the coordinator's serialized
    /// fan-out, so a spurious post-reconcile fan-out would come first — sufficient, not shown
    /// necessary, as `NotificationManagerTests.observeIgnoresCommandOrigin`'s premise explains.
    @Test("the first tick after a reconcile into overtime neither notifies nor sounds — wake and relaunch (AC-08, review round 10 R10-F3)", arguments: ReconcilePath.allCases)
    func firstTickAfterReconcileIntoOvertimeIsSilent(path: ReconcilePath) async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_700_010_000))
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(
            AppSettings(
                focusDuration: .seconds(1), shortBreakDuration: .seconds(1), longBreakDuration: .seconds(1),
                focusesBeforeLongBreak: 4, overtimeEnabled: true, autoStartEnabled: false
            ),
            isLaunchSeed: true
        )
        let store = SpySessionStoring()
        if path == .relaunch {
            // A focus that ran out while the app was closed, overtime on — relaunch reconciles it
            // into `.overtime`.
            await store.setStubbedSnapshot(Snapshot(
                schemaVersion: TimerEngine.currentSchemaVersion,
                state: .focus(remaining: .seconds(1500)),
                latched: LatchedSettings(
                    focusDuration: .seconds(1500), shortBreakDuration: .seconds(1),
                    longBreakDuration: .seconds(1), focusesBeforeLongBreak: 4, overtimeEnabled: true
                ),
                cycle: Cycle(currentSegment: .focus, longBreakTally: 0, position: .focusPhase),
                capturedAt: Date(timeIntervalSince1970: 1_700_008_000),
                title: nil
            ))
        }
        let fakeCenter = FakeUserNotificationCentering()
        let notifier = NotificationManager(center: fakeCenter)
        notifier.controller = controller
        let soundSpy = SpySystemSoundPlaying()
        let coordinator = SessionPersistenceCoordinator(store: store)
        let sound = SoundPlayer(player: soundSpy, enrichmentStore: FakeIntegrationEnrichmentStoring())
        coordinator.addObserver(notifier.observe)
        coordinator.addObserver(sound.observe)
        coordinator.attach(to: controller)
        await coordinator.restore()

        if path == .wake {
            controller.start(focusDuration: .seconds(1), title: nil)
            await coordinator.drainPendingOperations()
            // The lid closes mid-focus and reopens after it ran out: wake's reconcile, not a tick,
            // moves it into overtime.
            await store.setStubbedSnapshot(controller.snapshot())
            clock.advance(by: .seconds(2))
            await coordinator.realignAfterWake()
        }
        guard case .overtime = controller.state else {
            Issue.record("sanity: the \(path.rawValue) reconcile must land in .overtime — got \(controller.state)")
            return
        }

        // The tick under test.
        clock.advance(by: .seconds(1))
        controller.tick()
        await coordinator.drainPendingOperations()

        // The barrier: Finish and Start Break are commands (silent by AC-07's carve-out); the
        // break's own end is a live boundary that notifies and sounds.
        controller.finishOvertime()
        controller.startNext()
        clock.advance(by: .seconds(1))
        controller.tick()
        let breakEndNotified = await eventually { !fakeCenter.addedRequests.isEmpty }
        try #require(breakEndNotified, "sanity: the break's own live end must notify")
        await coordinator.drainPendingOperations()
        await Task { @MainActor in }.value

        #expect(
            fakeCenter.addedRequests.count == 1,
            "AC-08: the \(path.rawValue) reconcile's first tick must not notify — only the break's live end may (requests: \(fakeCenter.addedRequests.map(\.content.title)))"
        )
        #expect(
            soundSpy.playedSounds == [.breakEnd],
            "AC-08: the \(path.rawValue) reconcile's first tick must not sound — only the break's live end may (plays: \(soundSpy.playedSounds))"
        )
    }

    // MARK: AC-09 — a stale notification action, through the real coordinator + controller

    @Test("a notification action tapped after a LATER transition (of any origin) is a no-op through the real wiring (AC-09)")
    func staleNotificationActionIsANoOpThroughRealWiring() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(
            AppSettings(
                focusDuration: .seconds(1), shortBreakDuration: .seconds(300), longBreakDuration: .seconds(900),
                focusesBeforeLongBreak: 4, overtimeEnabled: false, autoStartEnabled: false
            ),
            isLaunchSeed: true
        )
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        let fakeCenter = FakeUserNotificationCentering()
        let notifier = NotificationManager(center: fakeCenter)
        notifier.controller = controller
        coordinator.addObserver(notifier.observe)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1), title: "session A")
        clock.advance(by: .seconds(1))
        controller.tick() // -> .awaitingNext(next: .shortBreak)
        try await Task.sleep(for: .milliseconds(30))
        let staleID = try #require(notifier.currentActionableNotificationID)

        controller.cancel() // an ordinary, unrelated transition
        try await Task.sleep(for: .milliseconds(30))

        notifier.handleTappedAction(notificationID: staleID, actionIdentifier: NotificationManager.startNextActionIdentifier)

        #expect(controller.state == .idle, "the stale tap must not have chained startNext()")
    }

    /// The write window (review round 11, R11-F5). The coordinator fans a transition out only after
    /// its store write lands, and the token used to be cleared only by that fan-out — so while a
    /// write was in flight, the previous notification's token still matched, and a tap dispatched
    /// against a state the Engineer had already moved on from. Session A's "Start Break" is showing;
    /// the Engineer cancels, starts focus B and ends it early (→ `.awaitingNext(.shortBreak)` again),
    /// then taps A's button before the writes land: that started B's break. Entered through the
    /// delegate `wireNotificationAndSound` installs, as the OS's `didReceive` enters.
    @Test("a stale notification tap is a no-op while the later transitions' store writes are still in flight (AC-09, review round 11 R11-F5)")
    func staleTapDuringAnInFlightWriteIsANoOp() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(
            AppSettings(
                focusDuration: .seconds(1), shortBreakDuration: .seconds(300), longBreakDuration: .seconds(900),
                focusesBeforeLongBreak: 4, overtimeEnabled: false, autoStartEnabled: false
            ),
            isLaunchSeed: true
        )
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        let fakeCenter = FakeUserNotificationCentering()
        let wiring = AppComposition.wireNotificationAndSound(
            coordinator: coordinator, controller: controller,
            enrichmentStore: FakeIntegrationEnrichmentStoring(), notificationCenter: fakeCenter,
            soundPlayer: SpySystemSoundPlaying()
        )
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1), title: "session A")
        clock.advance(by: .seconds(1))
        controller.tick() // -> .awaitingNext(next: .shortBreak), A's live completion
        let notified = await eventually { wiring.notifier.currentActionableNotificationID != nil }
        let staleID = try #require(wiring.notifier.currentActionableNotificationID, "sanity: A's completion arms a token (notified: \(notified))")

        // Every write from here on is held long enough for the tap to land inside it.
        await store.setWriteDelay(.milliseconds(500))
        controller.cancel()
        controller.start(focusDuration: .seconds(1), title: "session B")
        controller.endFocus()
        try #require(controller.state == .awaitingNext(next: .shortBreak), "sanity: B ended early awaits a break, as A did — got \(controller.state)")
        try #require(wiring.notifier.currentActionableNotificationID == staleID, "sanity: no chained write has run yet, so no fan-out has cleared A's token")

        let delegate = try #require(fakeCenter.delegate as? NotificationManager, "sanity: the installed delegate is the notifier")
        let completed = await awaitCallback { resume in
            delegate.receiveTappedAction(
                notificationID: staleID, actionIdentifier: NotificationManager.startNextActionIdentifier,
                completion: { Task { @MainActor in resume() } }
            )
        }
        try #require(completed, "the delegate must call the OS's completion handler for a stale tap too")
        // Some write still in flight (review round 12, R12-F4): the precondition above runs before any
        // chained write starts, so it holds at any delay; this shows the tap was handled before the
        // LAST of B's three held writes fanned out. It does not show the tap beat the FIRST — the
        // untouched-token expectation below does (review round 13, R13-T2).
        try #require(coordinator.hasTransitionAwaitingFanOut, "the tap must have landed while some of B's writes were still in flight")

        #expect(
            controller.state == .awaitingNext(next: .shortBreak),
            "A's stale Start Break must not start B's break while B's writes are in flight — got \(controller.state)"
        )
        // Which guard rejected the tap (review round 13, R13-T2). The cancel's fan-out clears A's token
        // after the first held write, while `hasTransitionAwaitingFanOut` stays true until the last, so
        // a tap stalled between the two passes the check above and is rejected by the id check instead.
        // A rejected tap never clears the token and only a fan-out does, so an untouched token shows no
        // fan-out ran before the tap — the fan-out gate, not an already-cleared token, rejected it.
        // After the state expectation, so a deleted gate still reports the behavioural failure first.
        #expect(
            wiring.notifier.currentActionableNotificationID == staleID,
            "A's token must be untouched: nil means the tap was accepted, or it was handled after the cancel's fan-out cleared the token and the id check rejected it — then this test proved nothing about the in-flight gate"
        )
        await coordinator.drainPendingOperations()
    }

    /// Session A's live completion, fanned out while the Engineer's later commands are still queued
    /// behind its held write: they start the break, stop, start focus B and end it early, all before
    /// A's write lands. Shared by the delivery (R12-F8) and tap (R12-F1) sides of the same window.
    private func completionFannedOutBehindLaterCommands() async throws -> (SessionController, SessionPersistenceCoordinator, FakeUserNotificationCentering, AppComposition.NotificationAndSound) {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(
            AppSettings(
                focusDuration: .seconds(1), shortBreakDuration: .seconds(300), longBreakDuration: .seconds(900),
                focusesBeforeLongBreak: 4, overtimeEnabled: false, autoStartEnabled: false
            ),
            isLaunchSeed: true
        )
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        let fakeCenter = FakeUserNotificationCentering()
        let wiring = AppComposition.wireNotificationAndSound(
            coordinator: coordinator, controller: controller,
            enrichmentStore: FakeIntegrationEnrichmentStoring(), notificationCenter: fakeCenter,
            soundPlayer: SpySystemSoundPlaying()
        )
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1), title: "session A")
        await coordinator.drainPendingOperations()
        await store.setWriteDelay(.milliseconds(500))
        clock.advance(by: .seconds(1))
        controller.tick()       // A's live completion; its write is held
        controller.startNext()  // the Engineer, from the popover, before A's write lands
        controller.cancel()
        controller.start(focusDuration: .seconds(1), title: "session B")
        controller.endFocus()   // -> .awaitingNext(.shortBreak), as A's completion was
        try #require(controller.state == .awaitingNext(next: .shortBreak), "sanity: B ended early awaits a break — got \(controller.state)")
        let delivered = await eventually { !fakeCenter.addedRequests.isEmpty }
        try #require(delivered, "sanity: A's completion is delivered once its write lands")
        try #require(coordinator.hasTransitionAwaitingFanOut, "sanity: B's writes are still queued when A's notification is delivered")
        // Which clause downgraded A (review round 13, R13-S2). Something pending is not enough: had A's
        // `observe` `Task` stalled past `startNext`'s fan-out, the generation check would downgrade A
        // and the fan-out clause would go untested. `SpySessionStoring` counts a write after its delay
        // and before its fan-out, so two attempts — A's start and A's completion — show `startNext`'s
        // write had not finished, so no later `observe` had bumped the generation when A was delivered.
        let attemptsAtDelivery = await store.writeAttempts
        try #require(attemptsAtDelivery == 2, "A must be delivered before any later write finishes, or the generation check, not the fan-out clause, did the downgrade — write attempts: \(attemptsAtDelivery)")
        return (controller, coordinator, fakeCenter, wiring)
    }

    /// The delivery side of R11-F5's window (review round 12, R12-F8). The tap side rejects a tap
    /// while a later transition awaits fan-out, but delivery only downgraded a notification a newer
    /// `observe` had superseded — so A's notification still offered "Start Break", a button the tap
    /// side was then guaranteed to reject: the dead buttons R5-F12 chose informational copy to avoid.
    @Test("a completion delivered while a later transition awaits fan-out is informational and arms no token (AC-07/AC-09, review round 12 R12-F8)")
    func completionDeliveredBehindAPendingTransitionIsInformational() async throws {
        let (_, coordinator, fakeCenter, wiring) = try await completionFannedOutBehindLaterCommands()

        #expect(
            fakeCenter.addedRequests.map(\.content.categoryIdentifier) == ["session-flow.informational"],
            "the Engineer already moved on — A's notification must carry no button the tap would reject (categories: \(fakeCenter.addedRequests.map(\.content.categoryIdentifier)))"
        )
        #expect(wiring.notifier.currentActionableNotificationID == nil, "and must arm no staleness token")
        await coordinator.drainPendingOperations()
    }

    /// The tap side of the same window, and the invariant under it (review round 12, R12-F1): the
    /// fan-out generation is captured when the transition happens, not read when its write lands.
    /// Read late (`= self.owedWriteGeneration` inside the chained `Task`, mutation F5-lateCapture),
    /// A's fan-out records every queued write as already fanned out, the gate reports nothing
    /// pending, and A's "Start Break" starts B's break — the full bundle passed, because
    /// `staleTapDuringAnInFlightWriteIsANoOp` holds its writes only after A's token is armed. The id
    /// tapped is the delivered notification's own, whatever category it was delivered with.
    @Test("a tap on a notification fanned out behind the Engineer's later commands is a no-op (AC-09, review round 12 R12-F1)")
    func tapOnACompletionFannedOutBehindLaterCommandsIsANoOp() async throws {
        let (controller, coordinator, fakeCenter, _) = try await completionFannedOutBehindLaterCommands()
        let deliveredID = try #require(fakeCenter.addedRequests.first?.identifier)

        let delegate = try #require(fakeCenter.delegate as? NotificationManager, "sanity: the installed delegate is the notifier")
        let completed = await awaitCallback { resume in
            delegate.receiveTappedAction(
                notificationID: deliveredID, actionIdentifier: NotificationManager.startNextActionIdentifier,
                completion: { Task { @MainActor in resume() } }
            )
        }
        try #require(completed, "the delegate must call the OS's completion handler for a stale tap too")

        #expect(controller.state == .awaitingNext(next: .shortBreak), "A's Start Break must not start B's break — got \(controller.state)")
        await coordinator.drainPendingOperations()
    }

    /// Fan-out is owed whatever the write's outcome (review round 12, R12-F2) — `fannedOutWriteGeneration`'s
    /// doc said so, and nothing tested it. Advancing the counter only for a write that landed
    /// (mutation VAL-fanOnlyOnLanded) passed the full bundle, while in the "can't be saved" state it
    /// would leave the gate shut for good: every notification button silently dead.
    @Test("a CURRENT notification's button still issues its command while the store is failing writes (AC-07, review round 12 R12-F2)")
    func currentTapWorksWhileTheStoreIsFailing() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        controller.applyCommittedSettings(
            AppSettings(
                focusDuration: .seconds(1), shortBreakDuration: .seconds(300), longBreakDuration: .seconds(900),
                focusesBeforeLongBreak: 4, overtimeEnabled: false, autoStartEnabled: false
            ),
            isLaunchSeed: true
        )
        let store = SpySessionStoring()
        await store.setShouldThrowOnWrite(true)
        let coordinator = SessionPersistenceCoordinator(store: store)
        let fakeCenter = FakeUserNotificationCentering()
        let wiring = AppComposition.wireNotificationAndSound(
            coordinator: coordinator, controller: controller,
            enrichmentStore: FakeIntegrationEnrichmentStoring(), notificationCenter: fakeCenter,
            soundPlayer: SpySystemSoundPlaying()
        )
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1), title: nil)
        clock.advance(by: .seconds(1))
        controller.tick() // live completion; its write fails
        let armed = await eventually { wiring.notifier.currentActionableNotificationID != nil }
        let notificationID = try #require(wiring.notifier.currentActionableNotificationID, "the live completion must arm a token though its write failed — the fan-out gate reopens whatever the write's outcome, or every button is dead while the store fails (armed: \(armed))")

        let delegate = try #require(fakeCenter.delegate as? NotificationManager, "sanity: the installed delegate is the notifier")
        let completed = await awaitCallback { resume in
            delegate.receiveTappedAction(
                notificationID: notificationID, actionIdentifier: NotificationManager.startNextActionIdentifier,
                completion: { Task { @MainActor in resume() } }
            )
        }
        try #require(completed, "the delegate must call the OS's completion handler once the tap is handled")

        guard case .breakRunning = controller.state else {
            Issue.record("a current Start Break must start the break while writes fail — got \(controller.state)")
            return
        }
        await coordinator.drainPendingOperations()
    }

    // MARK: AC-10 — declined notification permission never blocks sound/note-eligibility

    /// AC-10: "sound, the note prompt, and focus intent continue to work exactly as if permission had
    /// never been requested". Review round 18 (R18-S1): this test used to stub only a `.denied`
    /// STATUS while its permission request still granted, never asserted the focus intent (the title
    /// it starts with) at all, and waited with fixed sleeps. It now declines the request itself — the
    /// AC's own Given — requires the recorded session to carry its intent, and waits boundedly.
    @Test("a DECLINED notification permission never blocks the sound player, note-prompt eligibility or focus intent — only the notification itself is skipped (AC-10)")
    func deniedPermissionNeverBlocksSoundOrNoteEligibility() async throws {
        let clock = TestClock()
        let controller = SessionController(clock: clock)
        let store = SpySessionStoring()
        let coordinator = SessionPersistenceCoordinator(store: store)
        let fakeCenter = FakeUserNotificationCentering()
        fakeCenter.stubbedRequestAuthorizationResult = false // the Engineer declines the prompt …
        fakeCenter.stubbedAuthorizationStatus = .denied // … which is what every later check then reads
        let notifier = NotificationManager(center: fakeCenter)
        notifier.controller = controller
        let soundSpy = SpySystemSoundPlaying()
        let enrichmentStore = FakeIntegrationEnrichmentStoring()
        let sound = SoundPlayer(player: soundSpy, enrichmentStore: enrichmentStore)
        coordinator.addObserver(notifier.observe)
        coordinator.addObserver(sound.observe)
        coordinator.attach(to: controller)

        controller.start(focusDuration: .seconds(1), title: "deep work")
        let asked = await eventually { fakeCenter.requestAuthorizationCallCount == 1 }
        try #require(asked, "sanity: the manual focus start asks for permission, which the Engineer declines")
        clock.advance(by: .seconds(1))
        controller.tick() // live completion; overtime on by MVP defaults
        let sounded = await eventually { soundSpy.playCount == 1 }
        let checked = await eventually { fakeCenter.currentAuthorizationStatusCallCount == 1 }
        try #require(checked, "sanity: the live completion's delivery has read the authorization status")

        #expect(fakeCenter.addedRequests.isEmpty, "sanity: permission is declined, so no notification is delivered")
        #expect(sounded, "AC-10: sound continues working normally despite declined permission — played \(soundSpy.playCount) times")

        controller.finishOvertime()
        let recorded = await eventually { await store.recordedSessions.count == 1 }
        try #require(recorded, "AC-10: the completed focus is still recorded normally, eligible for the note prompt")
        let session = await store.recordedSessions[0].0
        #expect(
            session.title == "deep work",
            "AC-10: the focus intent survives a declined permission exactly as if it had never been requested — got \(String(describing: session.title))"
        )

        // "the note prompt … continue[s] to work" (review round 19, R19-S5 — this was only the record
        // count above). A real `NotePromptModel` over the same stores offers the session the declined
        // flow recorded. The spy's history is stubbed, not recorded, so it is handed that session:
        // this checks the model offers it, not the store's history read.
        await store.setStubbedHistory(HistoryLoadResult(sessions: [session], hadDamagedRecords: false))
        let notePrompt = NotePromptModel.forTesting(
            sessionStore: store, enrichmentStore: enrichmentStore, boundaryStore: FakeNotePromptBoundaryStoring()
        )
        await notePrompt.refresh()
        #expect(notePrompt.pendingSession?.id == session.id, "AC-10: the declined flow's focus must still be offered for a note")

        // "not asked again" (review round 19, R19-Q3 — this was checked with no later start, so it
        // could not fail). The Engineer cancels and starts a second focus by hand; its live completion
        // is the positive barrier — its delivery reads the status a second time, after the second
        // start's observation (FIFO-or-wait premise, as `observeIgnoresCommandOrigin` states).
        controller.cancel()
        try #require(controller.state == .idle, "sanity: the Engineer can start again by hand — got \(controller.state)")
        controller.start(focusDuration: .seconds(1), title: nil)
        clock.advance(by: .seconds(1))
        controller.tick()
        let secondChecked = await eventually { fakeCenter.currentAuthorizationStatusCallCount == 2 }
        try #require(secondChecked, "sanity: the second focus's completion reached its authorization check")
        #expect(fakeCenter.requestAuthorizationCallCount == 1, "AC-10: a second manual start after the decline must not ask again — asked \(fakeCenter.requestAuthorizationCallCount) times")
    }
}

/// Reuses `FakeUserNotificationCentering` (`NotificationManagerTests.swift`) and
/// `SpySystemSoundPlaying` (`SoundPlayerTests.swift`) — same test target, no re-declaration.
actor FakeIntegrationEnrichmentStoring: SessionEnrichmentStoring {
    private(set) var recordedNames: [String] = []
    var stubbedMuted = false

    func attachNote(_ text: String?, to sessionID: UUID) async throws {}
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { false }
    func recentTaskNames() async throws -> [String] { [] }
    func recordTaskName(_ name: String) async throws { recordedNames.append(name) }
    func removeTaskName(_ name: String) async throws {}
    func loadSoundMuted() async throws -> Bool { stubbedMuted }
    func saveSoundMuted(_ muted: Bool) async throws { stubbedMuted = muted }
}
