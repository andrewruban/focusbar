import Testing
import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// The state under restore, paired with a label for assertion messages. File-scope (not
/// `@MainActor`) so `@Test(arguments:)` can evaluate `matrixCases` outside the actor.
struct RestoreMatrixCase {
    let label: String
    let state: TimerState
}

/// `makeSnapshot`'s default `latched` (Builders.swift) is used for every case — it equals
/// `matrixStoredRhythmUnchanged` below exactly, so the "unchanged" half of the matrix is a
/// genuine no-op comparison, not a coincidence dodged by construction.
let matrixCases: [RestoreMatrixCase] = [
    RestoreMatrixCase(label: "idle", state: .idle),
    RestoreMatrixCase(label: "focus", state: .focus(remaining: .seconds(900))),
    RestoreMatrixCase(label: "overtime", state: .overtime(elapsed: .seconds(120))),
    RestoreMatrixCase(label: "breakRunning", state: .breakRunning(.shortBreak, remaining: .seconds(200))),
    RestoreMatrixCase(label: "paused", state: .paused(Paused(segment: .focus, remaining: .seconds(600)))),
    RestoreMatrixCase(label: "awaitingNext", state: .awaitingNext(next: .shortBreak)),
]

let matrixStoredRhythmUnchanged = AppSettings(
    focusDuration: .seconds(1500), shortBreakDuration: .seconds(300),
    longBreakDuration: .seconds(900), focusesBeforeLongBreak: 4,
    overtimeEnabled: true, autoStartEnabled: false
)

let matrixStoredRhythmChanged = AppSettings(
    focusDuration: .seconds(3000), shortBreakDuration: .seconds(600),
    longBreakDuration: .seconds(1800), focusesBeforeLongBreak: 3,
    overtimeEnabled: false, autoStartEnabled: true
)

/// T15: the restore-and-rhythm scenario matrix — every non-idle timer state, restored
/// (interrupted: quit/crashed and reopened) through the real coordinator + a real `SettingsStore`,
/// crossed with whether the stored rhythm changed while the session was interrupted. `.idle` is
/// included once as the degenerate baseline (nothing latched, so no diff is ever possible).
///
/// **Scope note** (honesty per CLAUDE.md): the "not interrupted" half of the interrupted/not axis —
/// a session continuing LIVE within the same launch, never restored — is exercised by
/// `SessionControllerRestoredDifferencesTests` (T10) and `SessionControllerSettingsForwardingTests`
/// (T9) directly against `SessionController`, not re-duplicated here; this file's matrix is the
/// restored/interrupted half, driven through the real launch path (`restore()` + `SettingsStore`),
/// which those two suites do not cover (they never call `restore()`).
@MainActor
@Suite("Restore-and-rhythm scenario matrix (AC-09)")
struct SettingsRestoreMatrixTests {

    @Test("restore, rhythm UNCHANGED while closed: every state reports no differing values", arguments: matrixCases)
    func restoreWithUnchangedRhythm(_ testCase: RestoreMatrixCase) async throws {
        let container = try makeTestContainer()
        let sessionStore = SessionStore(container: container)
        let settingsStore = SettingsStore(container: container)
        try await settingsStore.saveSettings(matrixStoredRhythmUnchanged)
        try await sessionStore.saveLiveSnapshot(makeSnapshot(state: testCase.state))

        let controller = SessionController(clock: TestClock())
        let coordinator = SessionPersistenceCoordinator(store: sessionStore, settingsStore: settingsStore)
        coordinator.attach(to: controller)
        await coordinator.restore()
        let loadedRhythm = await coordinator.loadSettingsAtLaunch()
        // Mirrors `AppComposition.wirePersistence`'s own launch-seed call (review round 3, H13):
        // without this, `controller.lastAppliedSettings` stays `nil` throughout, and the
        // comparison `SettingsView.restoredDifferencesText` ACTUALLY uses in production
        // (`lastAppliedSettings ?? storedRhythmAtLaunch`) is never exercised — only the lower-level
        // method with an argument passed explicitly, bypassing the seeding step T14 performs.
        controller.applyCommittedSettings(loadedRhythm, isLaunchSeed: true)

        let diffs = controller.restoredValuesDiffering(fromStoredRhythm: try #require(controller.lastAppliedSettings))
        #expect(diffs.isEmpty, "\(testCase.label): an unchanged rhythm must report no differences")
        withExtendedLifetime(controller) {}
    }

    @Test("restore, rhythm CHANGED while closed: every non-idle state reports exactly its differing fields, auto-start never included", arguments: matrixCases)
    func restoreWithChangedRhythm(_ testCase: RestoreMatrixCase) async throws {
        let container = try makeTestContainer()
        let sessionStore = SessionStore(container: container)
        let settingsStore = SettingsStore(container: container)
        try await settingsStore.saveSettings(matrixStoredRhythmChanged)
        try await sessionStore.saveLiveSnapshot(makeSnapshot(state: testCase.state))

        let controller = SessionController(clock: TestClock())
        let coordinator = SessionPersistenceCoordinator(store: sessionStore, settingsStore: settingsStore)
        coordinator.attach(to: controller)
        await coordinator.restore()
        let loadedRhythm = await coordinator.loadSettingsAtLaunch()
        // Mirrors `AppComposition.wirePersistence`'s own launch-seed call (review round 3, H13) —
        // see `restoreWithUnchangedRhythm` above for why this must not be skipped.
        controller.applyCommittedSettings(loadedRhythm, isLaunchSeed: true)

        let diffs = controller.restoredValuesDiffering(fromStoredRhythm: try #require(controller.lastAppliedSettings))
        switch testCase.state {
        case .idle, .awaitingNext:
            // Neither has a CURRENT segment to compare (idle: nothing ever latched;
            // awaitingNext: the prior segment already completed) — SessionController.hasActiveSegment
            // (T9/T10) excludes both by design.
            #expect(diffs.isEmpty, "\(testCase.label): no active segment, so nothing can differ")
        default:
            #expect(diffs == [.focusDuration, .shortBreakDuration, .longBreakDuration, .focusesBeforeLongBreak, .overtimeEnabled],
                    "\(testCase.label): all four rhythm numbers plus overtime differ")
        }
        withExtendedLifetime(controller) {}
    }
}
