import Foundation

/// What the reset confirmation names (app-chrome-settings spec AC-09): how many recorded sessions,
/// notes and recent task names a reset would remove. Numbers only — the confirmation never shows a
/// task name or a note (SAD §8, privacy).
public struct LocalDataCounts: Equatable, Sendable {
    public let sessions: Int
    public let notes: Int
    public let recentTaskNames: Int

    public init(sessions: Int, notes: Int, recentTaskNames: Int) {
        self.sessions = sessions
        self.notes = notes
        self.recentTaskNames = recentTaskNames
    }
}

/// The reset port (app-chrome-settings ADR-0002). Declared here rather than in `FocusCore` because
/// the engine never consults it (`session-flow` ADR-0002's rule), and given no default
/// implementations so that a conformer missing a method is a compile error.
///
/// **Only `SessionPersistenceCoordinator` may hold a conformer.** `removeAllLocalData()` deletes
/// rows of every kind the other four adapters own; called from anywhere else it would run outside
/// the coordinator's latch and drain (ADR-0003), and a write in flight could land after it.
public protocol LocalDataResetting: Sendable {
    /// The counts the confirmation shows. Read-only.
    func localDataCounts() async throws -> LocalDataCounts

    /// Removes every row of every kind of the current schema, all-or-nothing: either the call
    /// returns and nothing is left, or it throws and nothing was removed.
    func removeAllLocalData() async throws

    /// Whether any row of any kind of the current schema other than the live snapshot exists — the
    /// stored half of "a first launch" (first-run-onboarding ADR-0001). The live snapshot is left
    /// out because every quit writes an idle one (`flushBeforeExit`), so its presence says nothing
    /// about the Engineer; any other row — a session, a note, a recent task name, the rhythm, the
    /// sound or worklog preference, even one saved back to its default — does (spec AC-06).
    /// Read-only. Same holder rule as the rest of this port: the coordinator's
    /// `holdsAnyRecord()` is the only caller.
    func holdsAnyRecord() async throws -> Bool
}
