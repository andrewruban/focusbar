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
        let player = SpySystemSoundPlaying()
        let enrichmentStore = FakeSoundMuteStoring()
        try await enrichmentStore.saveSoundMuted(true)
        let sut = SoundPlayer(player: player, enrichmentStore: enrichmentStore)

        sut.observe(.overtime(elapsed: .zero), nil, .timer)
        try await Task.sleep(for: .milliseconds(20))

        #expect(player.playCount == 0)
    }

    @Test("a .command-origin transition (finishOvertime/convertToBreak, the Engineer's own action) never re-sounds for the same focus")
    func commandOriginNeverSounds() async throws {
        let player = SpySystemSoundPlaying()
        let enrichmentStore = FakeSoundMuteStoring()
        let sut = SoundPlayer(player: player, enrichmentStore: enrichmentStore)

        sut.observe(.breakRunning(.shortBreak, remaining: .seconds(300)), nil, .command)
        try await Task.sleep(for: .milliseconds(20))

        #expect(player.playCount == 0)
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
        try await Task.sleep(for: .milliseconds(20))

        #expect(player.playCount == 0)
    }
}
