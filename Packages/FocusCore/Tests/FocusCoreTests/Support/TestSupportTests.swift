import Foundation
import Testing

@testable import FocusCore

/// T4 — self-test for the shared test infrastructure: a controllable `TestClock` (advance +
/// reverse, for the AC-11 backward-clock property) and the value builders.
@Suite("Test support — clock + builders")
struct TestSupportTests {

    @Test("TestClock advances and reverses deterministically")
    func clockMovesBothWays() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = TestClock(now: start)
        #expect(clock.now == start)

        clock.advance(by: .seconds(60))
        #expect(clock.now == start.addingTimeInterval(60))

        clock.reverse(by: .seconds(90))
        #expect(clock.now == start.addingTimeInterval(-30))
    }

    @Test("TestClock is usable through the Clock port")
    func clockConformsToPort() {
        let clock: any Clock = TestClock(now: Date(timeIntervalSince1970: 1))
        #expect(clock.now == Date(timeIntervalSince1970: 1))
    }

    @Test("makeSettings gives a valid default and honours overrides")
    func settingsBuilder() {
        let settings = makeSettings()
        #expect(settings.focusDuration > .zero)
        #expect(settings.autoStartEnabled == false)

        let overridden = makeSettings(focus: .seconds(10), autoStart: true)
        #expect(overridden.focusDuration == .seconds(10))
        #expect(overridden.autoStartEnabled)
    }

    @Test("makeFocusSession seeds a non-PII title by default")
    func focusSessionBuilder() {
        #expect(makeFocusSession().title == "deep-work block")
        #expect(makeFocusSession(planned: .seconds(5), actual: .seconds(5)).planned == .seconds(5))
    }

    @Test("makeSnapshot defaults to schemaVersion 1 and honours state + invalid overrides")
    func snapshotBuilder() {
        let snap = makeSnapshot(state: .focus(remaining: .seconds(100)))
        #expect(snap.schemaVersion == 1)
        #expect(snap.state == .focus(remaining: .seconds(100)))

        // AC-14 invalid variant: an unrecognised schema version.
        #expect(makeSnapshot(schemaVersion: 999).schemaVersion == 999)
    }
}
