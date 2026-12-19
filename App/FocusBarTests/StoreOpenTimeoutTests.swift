import Testing
import Foundation
import SwiftData
import FocusData
@testable import FocusBar

/// Opening the store at launch has a bound (settings-presets AC-11 "the app does not block";
/// `sad.md` §10 QG-3 and its §11 debt row; fix record
/// `docs/features/settings-presets/_fixes/2026-12-19-store-open-unbounded.md`). The open ran on the
/// main thread with no limit, so a migration that hung kept the app frozen for as long as it hung.
@Suite("AppComposition — the store open at launch is bounded", .timeLimit(.minutes(1)))
struct StoreOpenTimeoutTests {

    /// What a slow open would eventually hand back: a working container, which the old code would
    /// have reported as durable after waiting the whole time for it.
    private static func slowOpen(_ seconds: TimeInterval) -> @Sendable (URL?) -> ModelContainer? {
        { _ in
            Thread.sleep(forTimeInterval: seconds)
            let schema = Schema(versionedSchema: SchemaV4.self)
            return try? ModelContainer(
                for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            )
        }
    }

    @Test("an open that outlasts the bound falls back to memory, reported as not durable, without waiting for it")
    func openPastTheBoundFallsBack() throws {
        let started = ContinuousClock.now
        let resolved = try AppComposition.makeStoreContainer(
            url: nil, openTimeout: .milliseconds(200), openOnDisk: Self.slowOpen(3)
        )
        let waited = ContinuousClock.now - started

        #expect(!resolved.isDurable,
                "an open cut off by the bound must be reported, so AC-11's notice fires")
        #expect(waited < .seconds(2), "launch waited \(waited) for an open bounded at 200 ms")
    }

    @Test("an open that finishes within the bound is used as the durable store")
    func openWithinTheBoundIsUsed() throws {
        let resolved = try AppComposition.makeStoreContainer(
            url: nil, openTimeout: .seconds(5), openOnDisk: Self.slowOpen(0.05)
        )
        #expect(resolved.isDurable)
    }
}
