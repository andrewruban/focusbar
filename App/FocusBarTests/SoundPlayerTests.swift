import Testing
import Foundation
import FocusCore
import FocusData
@testable import FocusBar

@MainActor
final class SpySystemSoundPlaying: SystemSoundPlaying {
    private(set) var playCount = 0
    private(set) var playedSounds: [SystemSound] = []
    func play(_ sound: SystemSound) {
        playCount += 1
        playedSounds.append(sound)
    }
}

actor FakeSoundMuteStoring: SessionEnrichmentStoring {
    var stubbedMuted = false
    private(set) var loadCallCount = 0

    func attachNote(_ text: String?, to sessionID: UUID) async throws {}
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { false }
    func recentTaskNames() async throws -> [String] { [] }
    func recordTaskName(_ name: String) async throws {}
    func removeTaskName(_ name: String) async throws {}
    func loadSoundMuted() async throws -> Bool {
        loadCallCount += 1
        return stubbedMuted
    }
    func saveSoundMuted(_ muted: Bool) async throws { stubbedMuted = muted }
}

private struct StubError: Error {}

/// A mute store isolated to the MAIN actor (review round 8, R8-F7) — so
/// `SoundPlayer.playIfNotMuted`'s `await loadSoundMuted()`, issued from a main-actor Task, never
/// hops to another executor. `FakeSoundMuteStoring` is an `actor`: two players over two instances
/// each hop to a different actor and back, and nothing orders those returns, so a control-instance
/// barrier built on it did not hold its own stated premise. This mirrors
/// `FakeUserNotificationCentering`, which is `@MainActor` for the same reason.
///
/// `muted` is settable (review round 9, R9-F1) so one player can be driven through a muted boundary
/// and then an unmuted one, the unmuted play serving as the barrier for the muted one.
@MainActor
final class MainActorSoundMuteStoring: SessionEnrichmentStoring {
    var muted: Bool
    init(muted: Bool = false) { self.muted = muted }

    func attachNote(_ text: String?, to sessionID: UUID) async throws {}
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { false }
    func recentTaskNames() async throws -> [String] { [] }
    func recordTaskName(_ name: String) async throws {}
    func removeTaskName(_ name: String) async throws {}
    func loadSoundMuted() async throws -> Bool { muted }
    func saveSoundMuted(_ muted: Bool) async throws {}
}

/// Always throws on `loadSoundMuted` — pins the mute-read failure path (review round 2, R2-F14):
/// `FakeSoundMuteStoring` above never throws, so `playIfNotMuted`'s `(try? ... ) ?? false` fail-open
/// default was asserted by nothing.
actor ThrowingSoundMuteStoring: SessionEnrichmentStoring {
    func attachNote(_ text: String?, to sessionID: UUID) async throws {}
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool { false }
    func recentTaskNames() async throws -> [String] { [] }
    func recordTaskName(_ name: String) async throws {}
    func removeTaskName(_ name: String) async throws {}
    func loadSoundMuted() async throws -> Bool { throw StubError() }
    func saveSoundMuted(_ muted: Bool) async throws {}
}

/// T6 (AC-11): the app-played completion sound, and its mute toggle.
@MainActor
@Suite("SoundPlayer")
struct SoundPlayerTests {

    @Test("a live completion into .overtime plays the focus-end sound")
    func overtimeCompletionPlays() async throws {
        let player = SpySystemSoundPlaying()
        let enrichmentStore = FakeSoundMuteStoring()
        let sut = SoundPlayer(player: player, enrichmentStore: enrichmentStore)

        sut.observe(.overtime(elapsed: .zero), nil, .timer)
        try await Task.sleep(for: .milliseconds(20))

        #expect(player.playCount == 1)
        #expect(player.playedSounds == [.focusEnd])
    }

    @Test("a live completion into awaitingNext(.shortBreak/.longBreak) — a focus ending — plays the focus-end sound; into awaitingNext(.focus) — a break ending — plays the break-end sound (spec §8 OQ4, AC-11)")
    func awaitingNextCompletionPlaysTheMatchingSound() async throws {
        let player = SpySystemSoundPlaying()
        let enrichmentStore = FakeSoundMuteStoring()
        let sut = SoundPlayer(player: player, enrichmentStore: enrichmentStore)

        sut.observe(.awaitingNext(next: .shortBreak), nil, .timer)
        sut.observe(.awaitingNext(next: .longBreak), nil, .timer)
        sut.observe(.awaitingNext(next: .focus), nil, .timer)
        try await Task.sleep(for: .milliseconds(20))

        #expect(player.playedSounds == [.focusEnd, .focusEnd, .breakEnd])
    }

    @Test("an auto-start-chained completion still plays the sound, matching which segment actually ended — .breakRunning (a focus ended) plays focus-end, .focus (a break ended) plays break-end — independent of any notification (AC-11)")
    func autoStartChainedCompletionPlaysTheMatchingSound() async throws {
        let player = SpySystemSoundPlaying()
        let enrichmentStore = FakeSoundMuteStoring()
        let sut = SoundPlayer(player: player, enrichmentStore: enrichmentStore)

        sut.observe(.breakRunning(.shortBreak, remaining: .seconds(300)), nil, .timer)
        sut.observe(.focus(remaining: .seconds(1500)), nil, .timer)
        try await Task.sleep(for: .milliseconds(20))

        #expect(player.playCount == 2)
        #expect(player.playedSounds == [.focusEnd, .breakEnd])
    }

    @Test("muted silences the sound entirely")
    func mutedSilencesSound() async throws {
        let mutedPlayer = SpySystemSoundPlaying()
        let mutedSut = SoundPlayer(player: mutedPlayer, enrichmentStore: MainActorSoundMuteStoring(muted: true))

        // Positive barrier for a negative assertion (review round 5, R5-F10). A fixed sleep followed
        // only by `playCount == 0` passes VACUOUSLY if the observe Task had not been scheduled yet.
        //
        // The barrier is a SEPARATE, unmuted player driven with the same event at the same time —
        // not this one unmuted afterwards. Mutating the mute state mid-flight is itself a race: the
        // first attempt at this barrier flipped `saveSoundMuted(false)` while the muted observe's
        // own async mute-read was still in flight, so it read `false` and the sound played twice.
        // Two independent players share no state, and the control sounding proves the muted one's
        // Task already ran. PREMISE (labelled in review round 18, R18-N2 — this stated it as fact):
        // the pipeline never leaves the main actor — both stores are `MainActorSoundMuteStoring` —
        // and both are main-actor Tasks started FIFO, which is sufficient, not shown necessary (see
        // `NotificationManagerTests.observeIgnoresCommandOrigin`'s premise). Corrected
        // (review round 8, R8-F7): each used to get its own `FakeSoundMuteStoring`, an `actor`, and
        // two Tasks hopping to two different actors can return in either order.
        let controlPlayer = SpySystemSoundPlaying()
        let controlSut = SoundPlayer(player: controlPlayer, enrichmentStore: MainActorSoundMuteStoring())

        mutedSut.observe(.overtime(elapsed: .zero), nil, .timer)
        controlSut.observe(.overtime(elapsed: .zero), nil, .timer)

        let controlSounded = await eventually { controlPlayer.playCount == 1 }
        #expect(controlSounded, "the unmuted control must have sounded — without it, the muted assertion below cannot distinguish 'silenced' from 'not yet run'. Saw \(controlPlayer.playCount)")
        #expect(mutedPlayer.playCount == 0, "muting must silence the sound entirely, while the identical unmuted control sounded")
    }

    /// Parameterised over the states the Engineer's commands actually PRODUCE (review round 9,
    /// R9-F4 — R8-F4's fix, which parameterised only the notification side). This drove
    /// `.breakRunning` only, so letting a `.command` event in `.awaitingNext` sound passed the full
    /// bundle (mutation S-d, executed round 9): Finish, which lands in `.awaitingNext(.shortBreak)`
    /// and maps to `.focusEnd`, replayed the completion sound. `SessionFlowIntegrationTests.overtimeActionsDoNotNotifyAgain`
    /// drives Finish and Convert to Break themselves through the real controller.
    @Test(
        "a .command-origin transition (finishOvertime/convertToBreak, the Engineer's own action) never re-sounds for the same focus",
        arguments: [
            TimerState.overtime(elapsed: .zero),
            .breakRunning(.shortBreak, remaining: .seconds(300)), // convertToBreak, startNext
            .awaitingNext(next: .shortBreak),                    // finishOvertime, auto-start off
        ]
    )
    func commandOriginNeverSounds(state: TimerState) async throws {
        let player = SpySystemSoundPlaying()
        let sut = SoundPlayer(player: player, enrichmentStore: MainActorSoundMuteStoring())

        // Control-instance barrier (review round 7, R7-F5). Round 5's version drove a `.timer`
        // event through THIS sut as the barrier and asserted `playedSounds == [.focusEnd]` — but
        // `completionSound(for:)` maps BOTH that `.overtime` and the `.command` `.breakRunning` to
        // `.focusEnd`, so the check was a count, satisfied the instant it reached 1 on its way to 2
        // (executed: with the `.command` sound delayed 20 ms the regression stayed green). Round 6's
        // sweep for this shape named this test as the deterministic contrast and missed it.
        //
        // Now the sut gets only the `.command` event and a separate player —
        // `mutedSilencesSound`'s pattern — takes a `.timer` event as the barrier. Same premise as
        // `NotificationManagerTests.observeIgnoresCommandOrigin` states: a pipeline that never leaves
        // the main actor, with FIFO start order of the two main-actor Tasks sufficient but not shown
        // necessary (review round 18, R18-Q1).
        // The main-actor part holds only because both players use `MainActorSoundMuteStoring` (review
        // round 8, R8-F7): round 7 gave each its own `FakeSoundMuteStoring`, an `actor`, so each
        // Task hopped to a different actor inside `playIfNotMuted` and could return in either order.
        // The carve-out itself is pinned with no barrier by `soundToPlayIsNilForEveryCommand` below,
        // on the pure function `observe` decides through (review round 9, R9-F7).
        sut.observe(state, nil, .command)

        let controlPlayer = SpySystemSoundPlaying()
        let controlSut = SoundPlayer(player: controlPlayer, enrichmentStore: MainActorSoundMuteStoring())
        controlSut.observe(state, nil, .timer)

        let controlSounded = await eventually { controlPlayer.playCount == 1 }
        #expect(controlSounded, "the control's .timer-origin event must have sounded — without it, the assertion below cannot distinguish 'silent' from 'not yet run'. Saw \(controlPlayer.playCount)")
        #expect(player.playCount == 0, "a .command-origin transition must never sound — the identical .timer event on the control did. Played: \(player.playedSounds)")
    }

    /// The `.command` carve-out, asserted with no barrier (review round 9, R9-F7): `observe`'s
    /// `guard` on this pure function returns before any `Task` exists for a `.command` event
    /// (wording corrected in review round 11, R11-F7).
    @Test(
        "soundToPlay is nil for every .command-origin transition, and the state's completion sound for a .timer one (AC-11, review round 9 R9-F7)",
        arguments: [
            (TimerState.idle, nil),
            (.focus(remaining: .seconds(1500)), SystemSound.breakEnd),
            (.paused(Paused(segment: .focus, remaining: .seconds(10))), nil),
            (.overtime(elapsed: .zero), .focusEnd),
            (.breakRunning(.shortBreak, remaining: .seconds(300)), .focusEnd),
            (.awaitingNext(next: .shortBreak), .focusEnd),
            (.awaitingNext(next: .longBreak), .focusEnd),
            (.awaitingNext(next: .focus), .breakEnd),
        ] as [(TimerState, SystemSound?)]
    )
    func soundToPlayIsNilForEveryCommand(state: TimerState, timerSound: SystemSound?) {
        #expect(SoundPlayer.soundToPlay(for: state, origin: .command) == nil, "a .command-origin transition must never sound (AC-11's carve-out)")
        #expect(SoundPlayer.soundToPlay(for: state, origin: .timer) == timerSound)
    }

    @Test("OQ4's resolved system sound names are exactly \"Glass\" (focus-end) and \"Pop\" (break-end) — renaming either raw value must be caught, not just its enum case (review round 2, R2-F14)")
    func systemSoundRawValuesMatchOQ4() {
        #expect(SystemSound.focusEnd.rawValue == "Glass")
        #expect(SystemSound.breakEnd.rawValue == "Pop")
    }

    @Test("a failed mute READ fails open — the sound still plays rather than throwing or crashing (review round 2, R2-F14)")
    func failedMuteReadFailsOpenAndStillPlays() async throws {
        let player = SpySystemSoundPlaying()
        let enrichmentStore = ThrowingSoundMuteStoring()
        let sut = SoundPlayer(player: player, enrichmentStore: enrichmentStore)

        sut.observe(.overtime(elapsed: .zero), nil, .timer)
        try await Task.sleep(for: .milliseconds(20))

        #expect(player.playCount == 1, "a throwing mute-read must not silently suppress the sound — the chosen default is fail-open (play), not fail-silent")
    }

    @Test("a non-boundary state (.idle, .paused) plays nothing")
    func nonBoundaryStatesPlayNothing() async throws {
        let player = SpySystemSoundPlaying()
        let enrichmentStore = FakeSoundMuteStoring()
        let sut = SoundPlayer(player: player, enrichmentStore: enrichmentStore)

        sut.observe(.idle, nil, .timer)
        sut.observe(.paused(Paused(segment: .focus, remaining: .seconds(10))), nil, .timer)

        // Positive barrier after a negative assertion (review round 5, R5-F10). A fixed sleep
        // followed only by `playCount == 0` passes VACUOUSLY if the observe Task had not been
        // scheduled yet. Following it with a boundary that MUST sound, and requiring the total to be
        // exactly 1, proves both halves: the window was long enough for a sound to land, and the
        // silenced event did not produce one. A regression that wrongly sounds shows up as 2.
        sut.observe(.overtime(elapsed: .zero), nil, .timer)
        let sounded = await eventually { player.playCount == 1 }

        #expect(sounded, "exactly one sound must have played — the boundary one. 0 means the pipeline never ran; 2+ means a non-boundary state sounded. Saw \(player.playCount)")
        #expect(player.playedSounds == [.focusEnd], "only the boundary state may sound")
    }
}
