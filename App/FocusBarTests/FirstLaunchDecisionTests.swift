import Testing
import Foundation
@testable import FocusBar

/// first-run-onboarding T2 (ADR-0001, ADR-0002; spec AC-06, AC-13): the pure first-launch rule over
/// its facts, the welcome record, and the preference presence check that tells an Engineer's saved
/// choice — even one saved at its default — from FocusBar's own bookkeeping.
@MainActor
@Suite("First launch — the rule, the record and the presence check (first-run-onboarding T2)")
struct FirstLaunchDecisionTests {

    // MARK: The rule

    @Test("of every combination of the facts, exactly one is a first launch")
    func exactlyOneCombinationShowsTheWelcome() {
        var showing: [FirstLaunchFacts] = []
        var combinations = 0
        for storedData in [StoredDataFact.notRead, .unreachable, .holdsNoRecord, .holdsARecord] {
            for idle in [true, false] {
                for preference in [true, false] {
                    for finished in [true, false] {
                        combinations += 1
                        let facts = FirstLaunchFacts(
                            storedData: storedData, restoredTimerIsIdle: idle,
                            holdsAnyEngineerPreference: preference, welcomeFinished: finished)
                        if FirstLaunchDecision.showsWelcome(facts) { showing.append(facts) }
                    }
                }
            }
        }
        #expect(combinations == 32)
        #expect(showing == [FirstLaunchFacts(
            storedData: .holdsNoRecord, restoredTimerIsIdle: true,
            holdsAnyEngineerPreference: false, welcomeFinished: false)])
    }

    @Test("each fact alone keeps the welcome shut", arguments: [
        ("stored data not read", FirstLaunchFacts(storedData: .notRead, restoredTimerIsIdle: true, holdsAnyEngineerPreference: false, welcomeFinished: false)),
        ("stored data not reachable this launch", FirstLaunchFacts(storedData: .unreachable, restoredTimerIsIdle: true, holdsAnyEngineerPreference: false, welcomeFinished: false)),
        ("a record of any kind", FirstLaunchFacts(storedData: .holdsARecord, restoredTimerIsIdle: true, holdsAnyEngineerPreference: false, welcomeFinished: false)),
        ("a session restored", FirstLaunchFacts(storedData: .holdsNoRecord, restoredTimerIsIdle: false, holdsAnyEngineerPreference: false, welcomeFinished: false)),
        ("an Engineer preference", FirstLaunchFacts(storedData: .holdsNoRecord, restoredTimerIsIdle: true, holdsAnyEngineerPreference: true, welcomeFinished: false)),
        ("the welcome already finished", FirstLaunchFacts(storedData: .holdsNoRecord, restoredTimerIsIdle: true, holdsAnyEngineerPreference: false, welcomeFinished: true)),
    ])
    func eachFactKeepsItShut(_ named: (String, FirstLaunchFacts)) {
        #expect(!FirstLaunchDecision.showsWelcome(named.1), "\(named.0) showed the welcome")
    }

    // MARK: The welcome record

    @Test("the welcome record reads false until written, is listed for the reset and cleared by it")
    func welcomeRecord() {
        let throwaway = ThrowawayAppChromePreferences()
        defer { throwaway.discard() }
        let prefs = throwaway.preferences
        #expect(prefs.welcomeFinished == false)
        prefs.welcomeFinished = true
        #expect(throwaway.defaults.object(forKey: FocusBarPreferenceKeys.welcomeFinished) as? Bool == true)
        #expect(FocusBarPreferenceKeys.all.contains(FocusBarPreferenceKeys.welcomeFinished),
                "listed, so a reset brings the welcome back (spec AC-10)")
        prefs.clearFocusBarPreferences()
        #expect(prefs.welcomeFinished == false)
    }

    // MARK: The presence check

    @Test("an empty preferences domain holds no Engineer preference")
    func emptyHoldsNone() {
        let throwaway = ThrowawayAppChromePreferences()
        defer { throwaway.discard() }
        #expect(throwaway.preferences.holdsAnyEngineerPreference == false)
    }

    @Test("each Engineer preference counts, even saved at its default value", arguments: [
        "Dock icon", "menu-bar title format", "global shortcuts",
    ])
    func eachPreferenceAtItsDefaultCounts(_ which: String) {
        let throwaway = ThrowawayAppChromePreferences()
        defer { throwaway.discard() }
        let prefs = throwaway.preferences
        switch which {
        case "Dock icon": prefs.showsDockIcon = false
        case "menu-bar title format": prefs.menuBarTitleFormat = .default
        default: prefs.globalShortcutsEnabled = true
        }
        #expect(prefs.holdsAnyEngineerPreference, "\(which) saved at its default was not counted")
    }

    @Test("the note-prompt bookkeeping and the welcome record are not Engineer preferences")
    func bookkeepingIsNotCounted() {
        let throwaway = ThrowawayAppChromePreferences()
        defer { throwaway.discard() }
        throwaway.defaults.notePromptBoundaryEstablished = true
        throwaway.defaults.notePromptBoundarySessionID = UUID()
        throwaway.preferences.welcomeFinished = true
        #expect(throwaway.preferences.holdsAnyEngineerPreference == false)
    }

    @Test("every key FocusBar defines is either an Engineer preference or named bookkeeping")
    func everyKeyIsClassified() {
        let bookkeeping: Set<String> = [
            FocusBarPreferenceKeys.notePromptBoundaryEstablished,
            FocusBarPreferenceKeys.notePromptBoundarySessionID,
            FocusBarPreferenceKeys.welcomeFinished,
        ]
        #expect(Set(FocusBarPreferenceKeys.engineerPreferenceKeys).union(bookkeeping) == Set(FocusBarPreferenceKeys.all))
        #expect(Set(FocusBarPreferenceKeys.engineerPreferenceKeys).isDisjoint(with: bookkeeping))
    }

    @Test("the in-memory test double reports presence the way the real adapter does")
    func inMemoryDoubleMatches() {
        let prefs = InMemoryAppChromePreferences()
        #expect(!prefs.holdsAnyEngineerPreference)
        prefs.welcomeFinished = true
        #expect(!prefs.holdsAnyEngineerPreference)
        prefs.showsDockIcon = false
        #expect(prefs.holdsAnyEngineerPreference)
        prefs.clearFocusBarPreferences()
        #expect(!prefs.holdsAnyEngineerPreference && !prefs.welcomeFinished)
    }
}
