import Foundation

/// What the stored data says at a launch, for the first-launch decision (first-run-onboarding
/// ADR-0001). Not a `Bool`: "nothing stored" and "could not tell" must not look alike, or a launch
/// whose store cannot be opened would show the welcome every time (spec AC-06).
enum StoredDataFact: Equatable, Sendable {
    /// Not read: a cheaper fact — the welcome record, an Engineer preference, a restored session —
    /// already keeps the welcome shut (SAD §6, "A launch that is not a first launch").
    case notRead
    /// Stored data is not reachable this launch — the store fell back to memory, or the read threw.
    case unreachable
    /// The store holds no row of any kind except the live snapshot, which every quit writes.
    case holdsNoRecord
    /// The store holds a recorded session, a note, a recent task name, the rhythm, or the sound or
    /// worklog preference — anything the Engineer recorded or changed.
    case holdsARecord
}

/// Everything the first-launch decision reads, gathered after the launch restore has returned
/// (ADR-0001). Open at login is deliberately absent: macOS holds it, not local data, so an Engineer
/// whose only trace is open at login on is on a first launch (spec AC-06's last sentence) — a fact
/// the rule cannot consult is one it cannot get wrong.
struct FirstLaunchFacts: Equatable, Sendable {
    var storedData: StoredDataFact
    /// The restore left the timer idle: no session — running, paused, overtime, a break or resting
    /// between segments — was restored.
    var restoredTimerIsIdle: Bool
    /// `AppChromePreferenceStoring.holdsAnyEngineerPreference`: a preference saved before, even at
    /// its default value; FocusBar's own bookkeeping excluded.
    var holdsAnyEngineerPreference: Bool
    /// `AppChromePreferenceStoring.welcomeFinished` — Start, Skip or closing ended the welcome before.
    var welcomeFinished: Bool
}

/// The rule of ADR-0001, pure so every combination is a unit test
/// (`FirstLaunchDecisionTests.exactlyOneCombinationShowsTheWelcome`).
enum FirstLaunchDecision {
    /// A first launch is a launch with no trace of the Engineer at all, in a launch that can tell.
    static func showsWelcome(_ facts: FirstLaunchFacts) -> Bool {
        facts.storedData == .holdsNoRecord
            && facts.restoredTimerIsIdle
            && !facts.holdsAnyEngineerPreference
            && !facts.welcomeFinished
    }
}
