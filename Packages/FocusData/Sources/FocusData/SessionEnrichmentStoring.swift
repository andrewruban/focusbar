import Foundation

/// Note/history/mute persistence — declared in `FocusData`, not `FocusCore/Ports/`, because
/// `TimerEngine` never consults note text, task-name history, or the sound-mute flag
/// (sad.md ADR-0002, ADR-0003). `SessionEnrichmentStore` implements this against `SchemaV3`'s
/// three new tables, sharing the app's one physical `ModelContainer`.
public protocol SessionEnrichmentStoring: Sendable {
    func attachNote(_ text: String?, to sessionID: UUID) async throws
    /// `true` once resolved — noted (non-nil text) or explicitly skipped (nil text); `false` when
    /// no row exists yet.
    func noteResolutionStatus(for sessionID: UUID) async throws -> Bool
    /// Most-recent-first, ≤20 entries.
    func recentTaskNames() async throws -> [String]
    /// Case-insensitively dedupes against an existing entry (bumping it to most-recent instead of
    /// duplicating it) and evicts the least-recently-used entry past 20.
    func recordTaskName(_ name: String) async throws
    func removeTaskName(_ name: String) async throws
    func loadSoundMuted() async throws -> Bool
    func saveSoundMuted(_ muted: Bool) async throws
}
