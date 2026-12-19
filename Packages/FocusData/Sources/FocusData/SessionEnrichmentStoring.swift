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
    /// The members of `sessionIDs` that are resolved, in the sense of `noteResolutionStatus` — in
    /// one call, so a caller checking many sessions does not pay a store round-trip for each. The
    /// note prompt does this on every popover open (fix record session-flow
    /// 2026-12-19-note-prompt-refresh-unbounded).
    func resolvedSessionIDs(among sessionIDs: [UUID]) async throws -> Set<UUID>
    /// Most-recent-first, ≤20 entries.
    func recentTaskNames() async throws -> [String]
    /// Case-insensitively dedupes against an existing entry (bumping it to most-recent instead of
    /// duplicating it) and evicts the least-recently-used entry past 20.
    func recordTaskName(_ name: String) async throws
    func removeTaskName(_ name: String) async throws
    func loadSoundMuted() async throws -> Bool
    func saveSoundMuted(_ muted: Bool) async throws
}

extension SessionEnrichmentStoring {
    /// One `noteResolutionStatus` call per id — correct, and exactly the per-session cost the
    /// requirement exists to avoid. It is here so the many test stand-ins that never look at notes
    /// need not each spell it out. `SessionEnrichmentStore` answers with one fetch of its own,
    /// pinned by `SessionEnrichmentStoreTests`.
    public func resolvedSessionIDs(among sessionIDs: [UUID]) async throws -> Set<UUID> {
        var resolved: Set<UUID> = []
        for id in sessionIDs where try await noteResolutionStatus(for: id) { resolved.insert(id) }
        return resolved
    }
}
