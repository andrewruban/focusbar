import Foundation
import Testing
import SwiftData
import FocusCore
@testable import FocusData

/// The gate must be deterministic. Before this suite, ~20 cases across 4 suites each built their
/// own `ModelContainer`, and Swift Testing runs cases concurrently by default — which crashed the
/// FocusData bundle with `EXC_BAD_ACCESS` roughly once in seven `make test` runs (review
/// 2026-08-05 round 2, F29). The fault was inside store creation itself
/// (`addPersistentStoreWithType: → createTablesForEntities: → _generateTriggerSQL`), i.e. Core
/// Data mutating process-global model state from several threads at once — not, as the earlier
/// `StorageBudgetTests` comment guessed, a store file being deleted under a live container.
///
/// This suite pins the invariant that made the gate flaky: building containers concurrently is
/// safe. It is deliberately NOT `.serialized` — running its own cases in parallel is the point.
@Suite("Container creation is concurrency-safe")
struct ContainerCreationSafetyTests {

    /// Fans out far wider than the real suites do, so the race — if it is ever reintroduced —
    /// fails the gate every run instead of once in seven.
    @Test("many containers can be created concurrently without corrupting Core Data's model state")
    func concurrentContainerCreation() async throws {
        let containers = try await withThrowingTaskGroup(of: Bool.self) { group in
            for _ in 0..<32 {
                group.addTask {
                    let container = try makeTestStoreContainer()
                    let store = SessionStore(container: container)
                    // Touch the store so the schema's tables are actually materialized — creation
                    // alone can be lazy, and the crash lived in table generation.
                    try await store.saveLiveSnapshot(makeSnapshot())
                    return try await store.loadLiveSnapshot() != nil
                }
            }
            var results: [Bool] = []
            for try await ok in group { results.append(ok) }
            return results
        }

        #expect(containers.count == 32)
        #expect(containers.allSatisfy { $0 }, "every concurrently-built container must be usable")
    }

    /// The on-disk path is the one that actually crashed (`StorageBudgetTests` builds real sqlite
    /// stores), so it gets its own concurrent fan-out rather than relying on the in-memory case.
    @Test("concurrent on-disk container creation is safe")
    func concurrentOnDiskContainerCreation() async throws {
        let ok = try await withThrowingTaskGroup(of: Bool.self) { group in
            for _ in 0..<16 {
                group.addTask {
                    let dir = URL(fileURLWithPath: NSTemporaryDirectory())
                        .appendingPathComponent("focusbar-concurrency-\(UUID().uuidString)", isDirectory: true)
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    let container = try makeStoreContainer(
                        at: dir.appendingPathComponent("store.sqlite")
                    )
                    let store = SessionStore(container: container)
                    try await store.recordCompletedFocus(makeFocusSession(), advancingTo: makeSnapshot())
                    return try await store.loadHistory().sessions.count == 1
                }
            }
            var results: [Bool] = []
            for try await result in group { results.append(result) }
            return results
        }

        #expect(ok.count == 16)
        #expect(ok.allSatisfy { $0 }, "every concurrently-built on-disk container must be usable")
    }
}
