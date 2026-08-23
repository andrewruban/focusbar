import Foundation
import SwiftData
import FocusCore

/// The `SettingsStoring` implementation (ADR-0002/0003, sad.md §4 point 4). Actor-isolated like
/// `SessionStore` — Swift's built-in write serialization stands in for a cache tier. Read-back
/// values are returned exactly as stored, per-field, with one crash-safety exception: a non-finite
/// or absurdly large seconds value would trap converting to `Duration`, so it is substituted with
/// `.zero` instead — itself non-positive, so AC-04b's floor validation at the app/domain boundary
/// (App/FocusBar/Settings/RhythmValidation.swift) still rejects it. This store never interprets
/// "corrupted" itself; it only guarantees it never crashes on one.
public actor SettingsStore: SettingsStoring {
    private let container: ModelContainer

    public init(container: ModelContainer) {
        self.container = container
    }

    public func loadSettings() throws -> AppSettings? {
        let context = ModelContext(container)
        guard let row = try fetchSettingsRow(in: context) else { return nil }
        return AppSettings(
            focusDuration: Self.safeDuration(fromSeconds: row.focusSeconds),
            shortBreakDuration: Self.safeDuration(fromSeconds: row.shortBreakSeconds),
            longBreakDuration: Self.safeDuration(fromSeconds: row.longBreakSeconds),
            focusesBeforeLongBreak: row.focusesBeforeLongBreak,
            overtimeEnabled: row.overtimeEnabled,
            autoStartEnabled: row.autoStartEnabled
        )
    }

    public func saveSettings(_ settings: AppSettings) throws {
        let context = ModelContext(container)
        if let existing = try fetchSettingsRow(in: context) {
            existing.focusSeconds = settings.focusDuration.asSeconds
            existing.shortBreakSeconds = settings.shortBreakDuration.asSeconds
            existing.longBreakSeconds = settings.longBreakDuration.asSeconds
            existing.focusesBeforeLongBreak = settings.focusesBeforeLongBreak
            existing.overtimeEnabled = settings.overtimeEnabled
            existing.autoStartEnabled = settings.autoStartEnabled
        } else {
            context.insert(StoredSettings(
                focusSeconds: settings.focusDuration.asSeconds,
                shortBreakSeconds: settings.shortBreakDuration.asSeconds,
                longBreakSeconds: settings.longBreakDuration.asSeconds,
                focusesBeforeLongBreak: settings.focusesBeforeLongBreak,
                overtimeEnabled: settings.overtimeEnabled,
                autoStartEnabled: settings.autoStartEnabled
            ))
        }
        try context.save()
    }

    // MARK: Private

    private func fetchSettingsRow(in context: ModelContext) throws -> StoredSettings? {
        let id = SettingsStoreIdentifiers.settings
        let descriptor = FetchDescriptor<StoredSettings>(predicate: #Predicate { $0.id == id })
        return try context.fetch(descriptor).first
    }

    /// The crash-safety ceiling `safeDuration` guards against, exposed so the app-level input
    /// validator (`App/FocusBar/Settings/RhythmValidation.swift`) can read the SAME value instead
    /// of duplicating the literal (review round 4, F22): the two used to carry independent `1e15`
    /// copies with a comment claiming they "mirror" each other, but nothing enforced that — if the
    /// two ever drifted, a value that passed input validation could still come back `.zero` after a
    /// round-trip, reported to the Engineer as a corrupted rhythm they never corrupted (the exact
    /// F11 failure the original comment was written to prevent).
    public static let maxFiniteSeconds: Double = 1e15

    /// Never traps: NaN/±infinity/out-of-Int64-range become `.zero` instead of crashing
    /// `Duration.seconds(_:)`'s internal `Int64(Double)` conversion.
    private static func safeDuration(fromSeconds seconds: Double) -> Duration {
        guard seconds.isFinite, abs(seconds) < maxFiniteSeconds else { return .zero }
        return .seconds(seconds)
    }
}
