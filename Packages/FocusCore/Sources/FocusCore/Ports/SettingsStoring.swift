import Foundation

/// The settings persistence port (sad.md §4 point 4, ADR-0002/0003). Mirrors `SessionStoring`'s
/// shape — a protocol here, an adapter (`FocusData`'s `SettingsStore`) outside the core,
/// constructor-injected at the composition root — but plainer: a single durable row, no events,
/// no notice queue. Only `FocusCore` domain types appear in the signature — no SwiftData, no
/// AppKit. Read-back values are returned exactly as stored, unvalidated: floor-only validation
/// (AC-03/AC-04/AC-04b) is enforced at the app/domain boundary, not here (data-model.md).
public protocol SettingsStoring: Sendable {
    /// The stored rhythm, or `nil` if none was ever stored (a fresh install — distinct from a
    /// stored-but-invalid rhythm, which loads fine and is validated by the caller, AC-04b).
    func loadSettings() async throws -> AppSettings?

    /// Upsert the stored rhythm. Never inserts a second row.
    func saveSettings(_ settings: AppSettings) async throws
}
