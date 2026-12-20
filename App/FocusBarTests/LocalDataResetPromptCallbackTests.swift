import Testing
import FocusCore
import FocusData
@testable import FocusBar

/// first-run-onboarding T9 — the reset prompt's "done" callback (spec AC-10, SAD §6 "A reset brings
/// the welcome back"). The welcome comes back only once a reset that actually ran has had its
/// outcome message dismissed, so it never opens under that message, and never after a reset that
/// did not run.
@MainActor
@Suite(.serialized) struct LocalDataResetPromptCallbackTests {

    /// Writes every alert and every callback into one timeline, so the callback's place relative to
    /// the outcome message is read, not inferred.
    @MainActor
    final class TimelineAlerts: ResetAlertPresenting {
        var confirms = true
        /// Runs while the confirmation is up, before it is answered.
        var whileConfirming: (() -> Void)?
        private(set) var timeline: [String] = []

        func confirmReset(counts: LocalDataCounts) async -> Bool {
            timeline.append("confirm")
            whileConfirming?()
            return confirms
        }

        func inform(title: String, message: String) async {
            timeline.append("inform: \(title)")
            // Still up while the message shows: the callback must not have run yet.
            timeline.append("dismissed: \(title)")
        }

        func record(_ event: String) { timeline.append(event) }
    }

    static func prompt(_ rig: LocalDataResetTests.Rig) -> (LocalDataResetPrompt, TimelineAlerts) {
        let alerts = TimelineAlerts()
        let prompt = LocalDataResetPrompt(reset: rig.reset, alerts: alerts, onResetDone: { alerts.record("done callback") })
        return (prompt, alerts)
    }

    @Test("a reset that is done calls back once, after its message is dismissed (AC-10)")
    func doneCallsBackAfterTheMessage() async throws {
        let rig = try await LocalDataResetTests.Rig()
        try await rig.recordOneFocus()
        let (prompt, alerts) = Self.prompt(rig)
        await prompt.run()
        #expect(alerts.timeline == [
            "confirm",
            "inform: \(LocalDataResetPrompt.resetTitle)",
            "dismissed: \(LocalDataResetPrompt.resetTitle)",
            "done callback",
        ])
        #expect(try await rig.counts() == LocalDataResetTests.empty)
    }

    @Test("a reset done with open at login still on calls back once, after its message (AC-10)")
    func doneWithLoginStillOnCallsBack() async throws {
        let rig = try await LocalDataResetTests.Rig(login: .on)
        rig.loginItem.refusesUnregister = true
        let (prompt, alerts) = Self.prompt(rig)
        await prompt.run()
        #expect(alerts.timeline == [
            "confirm",
            "inform: \(LocalDataResetPrompt.resetTitle)",
            "dismissed: \(LocalDataResetPrompt.resetTitle)",
            "done callback",
        ])
    }

    @Test("a cancelled confirmation never calls back (AC-10)")
    func cancelNeverCallsBack() async throws {
        let rig = try await LocalDataResetTests.Rig()
        try await rig.recordOneFocus()
        let (prompt, alerts) = Self.prompt(rig)
        alerts.confirms = false
        await prompt.run()
        #expect(alerts.timeline == ["confirm"])
    }

    @Test("a failed reset never calls back (AC-10)")
    func failureNeverCallsBack() async throws {
        let rig = try await LocalDataResetTests.Rig()
        await rig.resetter.setFailsRemoval(true)
        let (prompt, alerts) = Self.prompt(rig)
        await prompt.run()
        #expect(alerts.timeline == [
            "confirm",
            "inform: \(LocalDataResetPrompt.notResetTitle)",
            "dismissed: \(LocalDataResetPrompt.notResetTitle)",
        ])
    }

    @Test("a reset refused before or at confirmation never calls back (AC-10)")
    func refusalNeverCallsBack() async throws {
        let before = try await LocalDataResetTests.Rig()
        let (beforePrompt, beforeAlerts) = Self.prompt(before)
        before.controller.start(focusDuration: .seconds(60), title: nil)
        await beforePrompt.run()
        #expect(beforeAlerts.timeline == [
            "inform: \(LocalDataResetPrompt.notResetTitle)",
            "dismissed: \(LocalDataResetPrompt.notResetTitle)",
        ], "refused before the confirmation")

        let at = try await LocalDataResetTests.Rig()
        try await at.recordOneFocus()
        let (atPrompt, atAlerts) = Self.prompt(at)
        atAlerts.whileConfirming = { at.controller.startNext() }
        await atPrompt.run()
        #expect(atAlerts.timeline == [
            "confirm",
            "inform: \(LocalDataResetPrompt.notResetTitle)",
            "dismissed: \(LocalDataResetPrompt.notResetTitle)",
        ], "refused at the confirmation")
    }

    @Test("two resets call back once each")
    func eachDoneResetCallsBackOnce() async throws {
        let rig = try await LocalDataResetTests.Rig()
        let (prompt, alerts) = Self.prompt(rig)
        await prompt.run()
        await prompt.run()
        #expect(alerts.timeline.filter { $0 == "done callback" }.count == 2)
    }
}
