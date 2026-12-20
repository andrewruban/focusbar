import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

// Test support for app-chrome-settings T9/T11: the reset port and an enrichment store whose note
// write can be held in flight. Everything here is a double; none of it stands in for production.

/// What a scripted removal fails with — a dedicated type so a test can tell its own injected
/// failure from a real one.
struct LocalDataRemovalFailure: Error, Equatable {}

/// A `LocalDataResetting` over a real `LocalDataStore`: counts and removal are the real ones, and a
/// test can make the removal fail without touching anything (the failure is thrown before the real
/// removal runs, so the store is exactly as it was) and count the calls.
actor ScriptedLocalDataResetter: LocalDataResetting {
    private let real: LocalDataStore
    private(set) var removalCalls = 0
    private(set) var countCalls = 0
    private(set) var recordReadCalls = 0
    private var failsRemoval = false
    private var removalGateArmed = false
    private var heldRemoval: CheckedContinuation<Void, Never>?

    /// Whether a removal is parked at the gate right now.
    var isRemovalHeld: Bool { heldRemoval != nil }

    init(container: ModelContainer) {
        real = LocalDataStore(container: container)
    }

    func setFailsRemoval(_ fails: Bool) { failsRemoval = fails }

    /// Parks the next removal before it does anything, until `releaseRemoval()` — so a test can act
    /// while a reset is between its confirmation and its outcome.
    func armRemovalGate() { removalGateArmed = true }

    func releaseRemoval() {
        heldRemoval?.resume()
        heldRemoval = nil
    }

    func localDataCounts() async throws -> LocalDataCounts {
        countCalls += 1
        return try await real.localDataCounts()
    }

    func holdsAnyRecord() async throws -> Bool {
        recordReadCalls += 1
        return try await real.holdsAnyRecord()
    }

    func removeAllLocalData() async throws {
        removalCalls += 1
        if removalGateArmed {
            removalGateArmed = false
            await withCheckedContinuation { heldRemoval = $0 }
        }
        if failsRemoval { throw LocalDataRemovalFailure() }
        try await real.removeAllLocalData()
    }
}

/// The reset port for a composition test that never resets: every call fails, so a test that
/// reaches one by accident fails loudly instead of removing a store it did not mean to.
struct UnavailableLocalDataResetter: LocalDataResetting {
    func localDataCounts() async throws -> LocalDataCounts { throw LocalDataRemovalFailure() }
    func removeAllLocalData() async throws { throw LocalDataRemovalFailure() }
    func holdsAnyRecord() async throws -> Bool { throw LocalDataRemovalFailure() }
}

/// A real `SessionEnrichmentStore` whose `attachNote` can be held in flight until the test releases
/// it, and whose `recordTaskName` can be made to fail a given number of times.
actor GatedEnrichmentStore: SessionEnrichmentStoring {
    private let real: SessionEnrichmentStore
    private var armed = false
    private var gate: CheckedContinuation<Void, Never>?
    private(set) var attachNoteStarted = 0
    private var recordFailuresLeft = 0

    init(container: ModelContainer) {
        real = SessionEnrichmentStore(container: container)
    }

    /// The next `attachNote` waits for `release()` before writing.
    func armNoteGate() { armed = true }
    func release() {
        armed = false
        gate?.resume()
        gate = nil
    }
    func failNextRecords(_ count: Int) { recordFailuresLeft = count }

    func attachNote(_ text: String?, to sessionID: UUID) async throws {
        attachNoteStarted += 1
        if armed { await withCheckedContinuation { gate = $0 } }
        try await real.attachNote(text, to: sessionID)
    }
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool {
        try await real.noteResolutionStatus(for: sessionID)
    }
    func recentTaskNames() async throws -> [String] { try await real.recentTaskNames() }
    func recordTaskName(_ name: String) async throws {
        if recordFailuresLeft > 0 {
            recordFailuresLeft -= 1
            throw LocalDataRemovalFailure()
        }
        try await real.recordTaskName(name)
    }
    func removeTaskName(_ name: String) async throws { try await real.removeTaskName(name) }
    func loadSoundMuted() async throws -> Bool { try await real.loadSoundMuted() }
    func saveSoundMuted(_ muted: Bool) async throws { try await real.saveSoundMuted(muted) }
}

/// A real `SettingsStore` whose next `saveSettings` can be held in flight until the test releases
/// it — a settings commit already running when a reset begins (review 2026-12-19 round 2, R2-3).
actor GatedSettingsStore: SettingsStoring {
    private let real: SettingsStore
    private var armed = false
    private var gate: CheckedContinuation<Void, Never>?

    init(container: ModelContainer) {
        real = SettingsStore(container: container)
    }

    var isSaveHeld: Bool { gate != nil }
    func armSaveGate() { armed = true }
    func release() {
        gate?.resume()
        gate = nil
    }

    func loadSettings() async throws -> AppSettings? { try await real.loadSettings() }
    func saveSettings(_ settings: AppSettings) async throws {
        if armed {
            armed = false
            await withCheckedContinuation { gate = $0 }
        }
        try await real.saveSettings(settings)
    }
}
