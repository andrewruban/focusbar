import Testing
import Foundation
import FocusCore
import FocusData
@testable import FocusBar

@MainActor
final class SpySystemSoundPlaying: SystemSoundPlaying {
    private(set) var playCount = 0
    func play() { playCount += 1 }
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

/// T6 (AC-11): the app-played completion sound, and its mute toggle.
@MainActor
@Suite("SoundPlayer")
struct SoundPlayerTests {

    @Test("a live completion into .overtime plays the sound")
    func overtimeCompletionPlays() async throws {
        let player = SpySystemSoundPlaying()
        let enrichmentStore = FakeSoundMuteStoring()
        let sut = SoundPlayer(player: player, enrichmentStore: enrichmentStore)

        sut.observe(.overtime(elapsed: .zero), nil, .timer)
        try await Task.sleep(for: .milliseconds(20))

        #expect(player.playCount == 1)
    }

    @Test("a live completion into awaitingNext plays the sound")
    func awaitingNextCompletionPlays() async throws {
        let player = SpySystemSoundPlaying()
        let enrichmentStore = FakeSoundMuteStoring()
        let sut = SoundPlayer(player: player, enrichmentStore: enrichmentStore)

        sut.observe(.awaitingNext(next: .shortBreak), nil, .timer)
        try await Task.sleep(for: .milliseconds(20))

        #expect(player.playCount == 1)
    }

    @Test("an auto-start-chained completion (into .breakRunning or .focus) still plays the sound — independent of any notification (AC-11)")
    func autoStartChainedCompletionStillPlays() async throws {
        let player = SpySystemSoundPlaying()
        let enrichmentStore = FakeSoundMuteStoring()
        let sut = SoundPlayer(player: player, enrichmentStore: enrichmentStore)

        sut.observe(.breakRunning(.shortBreak, remaining: .seconds(300)), nil, .timer)
        sut.observe(.focus(remaining: .seconds(1500)), nil, .timer)
        try await Task.sleep(for: .milliseconds(20))

        #expect(player.playCount == 2)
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
