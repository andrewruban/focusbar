import Testing
import Foundation
import SwiftData
import FocusCore
import FocusData
@testable import FocusBar

/// app-chrome-settings T11 — spec §6 "Reset completeness": after a reset no record of any kind is
/// left, and FocusBar's preferences equal those of a fresh install after its first launch. The
/// kinds checked are `SchemaV4.models`, guarded by a check that the container holds exactly that
/// many entities: a later schema version makes the guard fail until this test is moved to it, and a
/// kind added to `SchemaV4` itself is checked without editing this test. Each kind must hold a row
/// before the reset, so an unseeded kind fails rather than passing as "removed" (review 2026-12-19,
/// finding 7, corrected the earlier claim that the kinds were read from the schema the app opens).
@MainActor
@Suite(.serialized) struct LocalDataResetCompletenessTests {

    /// A key in the same preferences domain that FocusBar does not own.
    static let foreignKey = "focusbar-tests.not-focusbar"

    @Test("every stored kind is empty and the preferences equal a fresh install's after its first launch")
    func resetLeavesNothingBehind() async throws {
        let rig = try await LocalDataResetTests.Rig(login: .on)
        try await rig.recordOneFocus()
        await rig.changeEverySetting()
        await rig.notePrompt.establishBoundaryIfNeeded()
        rig.throwaway.defaults.set(true, forKey: Self.foreignKey)

        let kinds = SchemaV4.models
        #expect(Schema(versionedSchema: SchemaV4.self).entities.count == rig.container.schema.entities.count,
                "the kinds checked here are the kinds the container holds")
        for kind in kinds {
            #expect(try Self.count(kind, in: rig.container) > 0, "precondition: \(kind) has a row")
        }
        for key in FocusBarPreferenceKeys.all where key != FocusBarPreferenceKeys.notePromptBoundarySessionID {
            #expect(rig.throwaway.defaults.object(forKey: key) != nil, "precondition: \(key) is set")
        }

        #expect(await rig.reset.confirm() == .done)

        for kind in kinds {
            #expect(try Self.count(kind, in: rig.container) == 0, "\(kind) still has rows")
        }
        #expect(rig.throwaway.defaults.bool(forKey: Self.foreignKey), "a key FocusBar does not own survives")
        rig.throwaway.defaults.removeObject(forKey: Self.foreignKey)

        let reset = rig.throwaway.defaults.persistentDomain(forName: rig.throwaway.suiteName) ?? [:]
        let fresh = try await Self.freshInstallPreferencesAfterFirstLaunch()
        #expect(NSDictionary(dictionary: reset) == NSDictionary(dictionary: fresh),
                "reset: \(reset) fresh: \(fresh)")
    }

    /// What a first launch leaves in an empty preferences domain over an empty store: the launch
    /// establishes the note-prompt boundary (`NotePromptModel.establishBoundaryIfNeeded()`); the
    /// App section's preferences are only read.
    static func freshInstallPreferencesAfterFirstLaunch() async throws -> [String: Any] {
        let throwaway = ThrowawayAppChromePreferences()
        defer { throwaway.discard() }
        let container = try makeWorklogTestContainer()
        let sessions = SessionStore(container: container)
        let enrichment = SessionEnrichmentStore(container: container)
        let coordinator = SessionPersistenceCoordinator(store: sessions, enrichmentStore: enrichment)
        _ = AppChromeSettingsModel(
            preferences: throwaway.preferences, loginItem: FakeLoginItem(), presentation: RecordingPresentation())
        let notePrompt = NotePromptModel(
            sessionStore: sessions, enrichmentStore: enrichment, coordinator: coordinator,
            boundaryStore: throwaway.defaults)
        await notePrompt.establishBoundaryIfNeeded()
        return throwaway.defaults.persistentDomain(forName: throwaway.suiteName) ?? [:]
    }

    static func count<T: PersistentModel>(_ kind: T.Type, in container: ModelContainer) throws -> Int {
        try ModelContext(container).fetchCount(FetchDescriptor<T>())
    }
}
